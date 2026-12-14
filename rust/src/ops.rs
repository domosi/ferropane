use serde::{Deserialize, Serialize};
use std::collections::VecDeque;
use std::ffi::CString;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::time::UNIX_EPOCH;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum OverwritePolicy {
    Overwrite,
    Skip,
    OverwriteOlder,
    AutoRename,
}

impl OverwritePolicy {
    pub fn from_str(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "skip" => Self::Skip,
            "overwrite_older" | "older" => Self::OverwriteOlder,
            "auto_rename" | "rename" => Self::AutoRename,
            _ => Self::Overwrite,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FileOpResult {
    pub ok: bool,
    pub processed_count: usize,
    pub skipped_count: usize,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateFileResult {
    pub ok: bool,
    pub created_new: bool,
    pub full_path: String,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FileConflictItem {
    pub src_path: String,
    pub dst_path: String,
    pub name: String,
    pub is_dir: bool,
    pub src_size: u64,
    pub dst_size: u64,
    pub src_modified: i64,
    pub dst_modified: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConflictCheckResult {
    pub has_conflicts: bool,
    pub conflict_count: usize,
    pub total_sources: usize,
    pub total_bytes: u64,
    pub items: Vec<FileConflictItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TransferJobSnapshot {
    pub job_id: u64,
    pub op_kind: String,
    pub status: String, // "queued", "running", "completed", "cancelled", "failed"
    pub current_item: String,
    pub dest_dir: String,
    pub processed_items: usize,
    pub total_items: usize,
    pub processed_bytes: u64,
    pub total_bytes: u64,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TransferQueueStatus {
    pub active_job: Option<TransferJobSnapshot>,
    pub queued_jobs: Vec<TransferJobSnapshot>,
    pub recent_finished: Vec<TransferJobSnapshot>,
    pub completed_epoch: u64,
}

struct QueuedJobInternal {
    snapshot: TransferJobSnapshot,
    sources: Vec<String>,
    policy: OverwritePolicy,
    use_trash: bool,
    cancel_flag: Arc<AtomicBool>,
}

struct TransferManager {
    state: Mutex<TransferManagerState>,
    cvar: Condvar,
    next_id: AtomicU64,
}

struct TransferManagerState {
    queue: VecDeque<QueuedJobInternal>,
    active: Option<QueuedJobInternal>,
    recent_finished: VecDeque<TransferJobSnapshot>,
    completed_epoch: u64,
}

static TRANSFER_MANAGER: OnceLock<Arc<TransferManager>> = OnceLock::new();

fn transfer_manager() -> &'static Arc<TransferManager> {
    TRANSFER_MANAGER.get_or_init(|| {
        let mgr = Arc::new(TransferManager {
            state: Mutex::new(TransferManagerState {
                queue: VecDeque::new(),
                active: None,
                recent_finished: VecDeque::new(),
                completed_epoch: 0,
            }),
            cvar: Condvar::new(),
            next_id: AtomicU64::new(1),
        });
        let worker_mgr = Arc::clone(&mgr);
        std::thread::Builder::new()
            .name("ferropane-transfer-worker".to_string())
            .spawn(move || transfer_worker_loop(worker_mgr))
            .expect("failed to spawn transfer worker");
        mgr
    })
}

fn transfer_worker_loop(mgr: Arc<TransferManager>) {
    loop {
        let mut job = {
            let mut guard = mgr.state.lock().unwrap();
            while guard.queue.is_empty() {
                guard = mgr.cvar.wait(guard).unwrap();
            }
            let mut popped = guard.queue.pop_front().unwrap();
            if popped.cancel_flag.load(Ordering::Relaxed) {
                popped.snapshot.status = "cancelled".to_string();
                popped.snapshot.message = "Cancelled while queued".to_string();
                push_recent_finished(&mut guard, popped.snapshot);
                continue;
            }
            popped.snapshot.status = "running".to_string();
            guard.active = Some(QueuedJobInternal {
                snapshot: popped.snapshot.clone(),
                sources: popped.sources.clone(),
                policy: popped.policy,
                use_trash: popped.use_trash,
                cancel_flag: Arc::clone(&popped.cancel_flag),
            });
            popped
        };

        let progress_cb = |current_item: &str, done_items: usize, done_bytes: u64| {
            let mut guard = mgr.state.lock().unwrap();
            if let Some(ref mut active) = guard.active {
                active.snapshot.current_item = current_item.to_string();
                active.snapshot.processed_items = done_items;
                active.snapshot.processed_bytes = done_bytes;
            }
        };

        let res = match job.snapshot.op_kind.as_str() {
            "copy" => copy_items_internal(
                &job.sources,
                &job.snapshot.dest_dir,
                job.policy,
                Some(&job.cancel_flag),
                Some(&progress_cb),
            ),
            "move" => move_items_internal(
                &job.sources,
                &job.snapshot.dest_dir,
                job.policy,
                Some(&job.cancel_flag),
                Some(&progress_cb),
            ),
            "delete" => delete_items_internal(
                &job.sources,
                job.use_trash,
                Some(&job.cancel_flag),
                Some(&progress_cb),
            ),
            other => FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: format!("Unknown job operation: {other}"),
            },
        };

        let cancelled = job.cancel_flag.load(Ordering::Relaxed);
        let mut guard = mgr.state.lock().unwrap();
        let mut final_snap = guard
            .active
            .take()
            .map(|a| a.snapshot)
            .unwrap_or_else(|| job.snapshot.clone());

        if cancelled {
            final_snap.status = "cancelled".to_string();
            final_snap.message = format!(
                "Cancelled ({} item(s) processed before stop)",
                res.processed_count
            );
        } else if res.ok {
            final_snap.status = "completed".to_string();
            final_snap.processed_items = final_snap.total_items;
            final_snap.processed_bytes = final_snap.total_bytes;
            final_snap.message = res.message;
        } else {
            final_snap.status = "failed".to_string();
            final_snap.message = res.message;
        }
        job.snapshot = final_snap.clone();
        push_recent_finished(&mut guard, final_snap);
    }
}

fn push_recent_finished(guard: &mut TransferManagerState, snap: TransferJobSnapshot) {
    guard.completed_epoch = guard.completed_epoch.wrapping_add(1);
    guard.recent_finished.push_front(snap);
    while guard.recent_finished.len() > 8 {
        guard.recent_finished.pop_back();
    }
}

pub fn enqueue_transfer_job(
    op_kind: &str,
    sources: &[String],
    dest_dir: &str,
    policy: OverwritePolicy,
    use_trash: bool,
) -> u64 {
    let mgr = transfer_manager();
    let job_id = mgr.next_id.fetch_add(1, Ordering::Relaxed);
    let (total_items, total_bytes) = estimate_sources_totals(sources);

    let first_label = sources
        .first()
        .and_then(|s| Path::new(s).file_name())
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();

    let snap = TransferJobSnapshot {
        job_id,
        op_kind: op_kind.to_string(),
        status: "queued".to_string(),
        current_item: first_label,
        dest_dir: dest_dir.to_string(),
        processed_items: 0,
        total_items: total_items.max(sources.len()),
        processed_bytes: 0,
        total_bytes,
        message: format!("Queued {} ({} items)", op_kind, sources.len()),
    };

    let internal = QueuedJobInternal {
        snapshot: snap,
        sources: sources.to_vec(),
        policy,
        use_trash,
        cancel_flag: Arc::new(AtomicBool::new(false)),
    };

    {
        let mut guard = mgr.state.lock().unwrap();
        guard.queue.push_back(internal);
    }
    mgr.cvar.notify_one();
    job_id
}

pub fn get_transfer_queue_snapshot() -> TransferQueueStatus {
    let mgr = transfer_manager();
    let guard = mgr.state.lock().unwrap();
    TransferQueueStatus {
        active_job: guard.active.as_ref().map(|a| a.snapshot.clone()),
        queued_jobs: guard.queue.iter().map(|q| q.snapshot.clone()).collect(),
        recent_finished: guard.recent_finished.iter().cloned().collect(),
        completed_epoch: guard.completed_epoch,
    }
}

pub fn cancel_transfer_job(job_id: u64) -> bool {
    let mgr = transfer_manager();
    let mut guard = mgr.state.lock().unwrap();
    if let Some(ref active) = guard.active {
        if job_id == 0 || active.snapshot.job_id == job_id {
            active.cancel_flag.store(true, Ordering::Relaxed);
            return true;
        }
    }
    for queued in guard.queue.iter_mut() {
        if job_id == 0 || queued.snapshot.job_id == job_id {
            queued.cancel_flag.store(true, Ordering::Relaxed);
            queued.snapshot.status = "cancelled".to_string();
            return true;
        }
    }
    false
}

pub fn clear_finished_transfer_jobs() {
    let mgr = transfer_manager();
    let mut guard = mgr.state.lock().unwrap();
    guard.recent_finished.clear();
}

fn estimate_sources_totals(sources: &[String]) -> (usize, u64) {
    let mut count = 0usize;
    let mut bytes = 0u64;
    let mut stack: Vec<PathBuf> = Vec::new();
    for s in sources {
        if crate::vfs::is_remote_uri(s) {
            count += 1;
        } else {
            stack.push(PathBuf::from(s));
        }
    }
    while let Some(p) = stack.pop() {
        if count > 100_000 {
            break;
        }
        let Ok(meta) = fs::symlink_metadata(&p) else {
            continue;
        };
        count += 1;
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            if let Ok(rd) = fs::read_dir(&p) {
                for entry in rd.flatten() {
                    stack.push(entry.path());
                }
            }
        } else {
            bytes = bytes.saturating_add(meta.len());
        }
    }
    (count, bytes)
}

fn mtime_sec(meta: &fs::Metadata) -> i64 {
    meta.modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn is_same_inode(a: &Path, b: &Path) -> bool {
    if let (Ok(ma), Ok(mb)) = (fs::symlink_metadata(a), fs::symlink_metadata(b)) {
        ma.dev() == mb.dev() && ma.ino() == mb.ino()
    } else {
        false
    }
}

pub fn check_conflicts(sources: &[String], dest_dir: &str, is_move: bool) -> ConflictCheckResult {
    if crate::vfs::is_remote_uri(dest_dir) || sources.iter().any(|s| crate::vfs::is_remote_uri(s)) {
        return crate::vfs::check_vfs_conflicts(sources, dest_dir);
    }
    let dst_root = PathBuf::from(dest_dir);
    let mut items = Vec::new();
    let (_, total_bytes) = estimate_sources_totals(sources);

    // Single-item rename/move directly to a specific target file path
    if is_move && sources.len() == 1 && !dst_root.is_dir() {
        let src_path = PathBuf::from(&sources[0]);
        if let Ok(dst_meta) = fs::symlink_metadata(&dst_root) {
            if !is_same_inode(&src_path, &dst_root) {
                if let Ok(src_meta) = fs::symlink_metadata(&src_path) {
                    let name = dst_root
                        .file_name()
                        .map(|s| s.to_string_lossy().into_owned())
                        .unwrap_or_else(|| dest_dir.to_string());
                    items.push(FileConflictItem {
                        src_path: sources[0].clone(),
                        dst_path: dst_root.to_string_lossy().into_owned(),
                        name,
                        is_dir: src_meta.is_dir() || dst_meta.is_dir(),
                        src_size: if src_meta.is_dir() { 0 } else { src_meta.len() },
                        dst_size: if dst_meta.is_dir() { 0 } else { dst_meta.len() },
                        src_modified: mtime_sec(&src_meta),
                        dst_modified: mtime_sec(&dst_meta),
                    });
                }
            }
        }
        return ConflictCheckResult {
            has_conflicts: !items.is_empty(),
            conflict_count: items.len(),
            total_sources: sources.len(),
            total_bytes,
            items,
        };
    }

    let canon_dst_root = resolve_canonical_or_clean(&dst_root);
    for src_str in sources {
        let src_path = PathBuf::from(src_str);
        let Some(file_name) = src_path.file_name() else {
            continue;
        };
        let target_path = dst_root.join(file_name);
        let canon_src = resolve_canonical_or_clean(&src_path);
        let canon_target = canon_dst_root.join(file_name);

        // Same-folder copy duplicates as "<name> copy"; same-folder move is a no-op
        if target_path == src_path
            || canon_target == canon_src
            || is_same_inode(&src_path, &target_path)
        {
            continue;
        }

        if let (Ok(src_meta), Ok(dst_meta)) = (
            fs::symlink_metadata(&src_path),
            fs::symlink_metadata(&target_path),
        ) {
            items.push(FileConflictItem {
                src_path: src_str.clone(),
                dst_path: target_path.to_string_lossy().into_owned(),
                name: file_name.to_string_lossy().into_owned(),
                is_dir: src_meta.is_dir() || dst_meta.is_dir(),
                src_size: if src_meta.is_dir() { 0 } else { src_meta.len() },
                dst_size: if dst_meta.is_dir() { 0 } else { dst_meta.len() },
                src_modified: mtime_sec(&src_meta),
                dst_modified: mtime_sec(&dst_meta),
            });
        }
    }

    ConflictCheckResult {
        has_conflicts: !items.is_empty(),
        conflict_count: items.len(),
        total_sources: sources.len(),
        total_bytes,
        items,
    }
}

#[cfg(target_os = "macos")]
fn macos_try_clone_only(src: &Path, dst: &Path) -> bool {
    let (Ok(src_c), Ok(dst_c)) = (
        CString::new(src.to_string_lossy().as_bytes()),
        CString::new(dst.to_string_lossy().as_bytes()),
    ) else {
        return false;
    };
    unsafe {
        if dst.exists() {
            let _ = fs::remove_file(dst);
        }
        libc::clonefile(src_c.as_ptr(), dst_c.as_ptr(), 0) == 0
    }
}

#[cfg(not(target_os = "macos"))]
fn macos_try_clone_only(_src: &Path, _dst: &Path) -> bool {
    false
}

#[cfg(target_os = "macos")]
fn macos_preserve_metadata_only(src: &Path, dst: &Path) {
    let (Ok(src_c), Ok(dst_c)) = (
        CString::new(src.to_string_lossy().as_bytes()),
        CString::new(dst.to_string_lossy().as_bytes()),
    ) else {
        return;
    };
    unsafe {
        // COPYFILE_ACL | COPYFILE_STAT | COPYFILE_XATTR = 1 | 2 | 4 = 7 (metadata without re-copying DATA)
        let _ = libc::copyfile(src_c.as_ptr(), dst_c.as_ptr(), std::ptr::null_mut(), 7);
    }
}

#[cfg(not(target_os = "macos"))]
fn macos_preserve_metadata_only(src: &Path, dst: &Path) {
    if let Ok(m) = fs::metadata(src) {
        let _ = fs::set_permissions(dst, m.permissions());
    }
}

fn copy_single_file_with_progress(
    src: &Path,
    dst: &Path,
    cancel_flag: Option<&AtomicBool>,
    done_items: usize,
    done_bytes: &mut u64,
    progress_cb: Option<&dyn Fn(&str, usize, u64)>,
) -> std::io::Result<()> {
    if let Some(flag) = cancel_flag {
        if flag.load(Ordering::Relaxed) {
            return Err(std::io::Error::new(
                std::io::ErrorKind::Interrupted,
                "Transfer cancelled",
            ));
        }
    }

    let label = src
        .file_name()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default();
    if let Some(cb) = progress_cb {
        cb(&label, done_items, *done_bytes);
    }

    let file_len = fs::metadata(src).map(|m| m.len()).unwrap_or(0);
    if macos_try_clone_only(src, dst) {
        *done_bytes = done_bytes.saturating_add(file_len);
        if let Some(cb) = progress_cb {
            cb(&label, done_items, *done_bytes);
        }
        return Ok(());
    }

    // Chunked streaming copy with cancellation check + metadata/xattr preservation
    let mut reader = File::open(src)?;
    if dst.exists() {
        let _ = fs::remove_file(dst);
    }
    let mut writer = File::create(dst)?;
    let mut buf = vec![0u8; 256 * 1024];
    loop {
        if let Some(flag) = cancel_flag {
            if flag.load(Ordering::Relaxed) {
                drop(writer);
                let _ = fs::remove_file(dst);
                return Err(std::io::Error::new(
                    std::io::ErrorKind::Interrupted,
                    "Transfer cancelled",
                ));
            }
        }
        let n = reader.read(&mut buf)?;
        if n == 0 {
            break;
        }
        writer.write_all(&buf[..n])?;
        *done_bytes = done_bytes.saturating_add(n as u64);
        if let Some(cb) = progress_cb {
            cb(&label, done_items, *done_bytes);
        }
    }
    writer.flush()?;
    drop(writer);
    macos_preserve_metadata_only(src, dst);
    Ok(())
}

fn should_proceed_on_existing_file(src: &Path, dst: &Path, policy: OverwritePolicy) -> Option<PathBuf> {
    if fs::symlink_metadata(dst).is_err() {
        return Some(dst.to_path_buf());
    }
    match policy {
        OverwritePolicy::Overwrite => Some(dst.to_path_buf()),
        OverwritePolicy::Skip => None,
        OverwritePolicy::OverwriteOlder => {
            let src_m = fs::symlink_metadata(src).map(|m| mtime_sec(&m)).unwrap_or(0);
            let dst_m = fs::symlink_metadata(dst).map(|m| mtime_sec(&m)).unwrap_or(0);
            if src_m > dst_m {
                Some(dst.to_path_buf())
            } else {
                None
            }
        }
        OverwritePolicy::AutoRename => {
            let parent = dst.parent().unwrap_or_else(|| Path::new("."));
            Some(unique_duplicate_target(parent, dst))
        }
    }
}

fn copy_path_recursive(
    src: &Path,
    dst: &Path,
    policy: OverwritePolicy,
    cancel_flag: Option<&AtomicBool>,
    done_items: &mut usize,
    skipped_items: &mut usize,
    done_bytes: &mut u64,
    progress_cb: Option<&dyn Fn(&str, usize, u64)>,
) -> std::io::Result<()> {
    if let Some(flag) = cancel_flag {
        if flag.load(Ordering::Relaxed) {
            return Err(std::io::Error::new(
                std::io::ErrorKind::Interrupted,
                "Transfer cancelled",
            ));
        }
    }

    let meta = fs::symlink_metadata(src)?;
    if meta.file_type().is_symlink() {
        let Some(effective_dst) = should_proceed_on_existing_file(src, dst, policy) else {
            *skipped_items += 1;
            return Ok(());
        };
        let target = fs::read_link(src)?;
        if fs::symlink_metadata(&effective_dst).is_ok() {
            let _ = fs::remove_file(&effective_dst);
        }
        #[cfg(unix)]
        std::os::unix::fs::symlink(target, &effective_dst)?;
        *done_items += 1;
        return Ok(());
    }

    if meta.is_dir() {
        let effective_dir = if dst.exists() && policy == OverwritePolicy::AutoRename {
            let parent = dst.parent().unwrap_or_else(|| Path::new("."));
            unique_duplicate_target(parent, dst)
        } else {
            dst.to_path_buf()
        };
        fs::create_dir_all(&effective_dir)?;
        *done_items += 1;
        for entry in fs::read_dir(src)? {
            let entry = entry?;
            let child_src = entry.path();
            let child_dst = effective_dir.join(entry.file_name());
            copy_path_recursive(
                &child_src,
                &child_dst,
                policy,
                cancel_flag,
                done_items,
                skipped_items,
                done_bytes,
                progress_cb,
            )?;
        }
        Ok(())
    } else {
        let Some(effective_dst) = should_proceed_on_existing_file(src, dst, policy) else {
            *skipped_items += 1;
            return Ok(());
        };
        if let Some(parent) = effective_dst.parent() {
            fs::create_dir_all(parent)?;
        }
        copy_single_file_with_progress(
            src,
            &effective_dst,
            cancel_flag,
            *done_items,
            done_bytes,
            progress_cb,
        )?;
        *done_items += 1;
        Ok(())
    }
}

fn resolve_canonical_or_clean(path: &Path) -> PathBuf {
    if let Ok(canon) = fs::canonicalize(path) {
        return canon;
    }
    if let (Some(parent), Some(name)) = (path.parent(), path.file_name()) {
        if let Ok(canon_parent) = fs::canonicalize(parent) {
            return canon_parent.join(name);
        }
    }
    path.to_path_buf()
}

fn is_descendant_of_dir(candidate_target: &Path, src_dir: &Path) -> bool {
    let is_real_dir = fs::symlink_metadata(src_dir)
        .map(|m| m.is_dir() && !m.file_type().is_symlink())
        .unwrap_or(false);
    if !is_real_dir {
        return false;
    }
    let canon_src = resolve_canonical_or_clean(src_dir);
    let canon_dst = resolve_canonical_or_clean(candidate_target);
    canon_dst == canon_src || canon_dst.starts_with(&canon_src)
}

pub fn unique_duplicate_target(dst_root: &Path, src_path: &Path) -> PathBuf {
    let is_dir = src_path.is_dir();
    let file_name = src_path
        .file_name()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_else(|| "item".to_string());

    let (stem, ext) = if is_dir && !file_name.to_ascii_lowercase().ends_with(".app") {
        (file_name, String::new())
    } else {
        let s = src_path
            .file_stem()
            .map(|x| x.to_string_lossy().into_owned())
            .unwrap_or_else(|| "item".to_string());
        let e = src_path
            .extension()
            .map(|x| format!(".{}", x.to_string_lossy()))
            .unwrap_or_default();
        (s, e)
    };

    let first = dst_root.join(format!("{stem} copy{ext}"));
    if !first.exists() {
        return first;
    }
    for n in 2..10_000 {
        let candidate = dst_root.join(format!("{stem} copy {n}{ext}"));
        if !candidate.exists() {
            return candidate;
        }
    }
    first
}

pub fn copy_items(sources: &[String], dest_dir: &str) -> FileOpResult {
    copy_items_with_policy(sources, dest_dir, OverwritePolicy::Overwrite)
}

pub fn copy_items_with_policy(
    sources: &[String],
    dest_dir: &str,
    policy: OverwritePolicy,
) -> FileOpResult {
    copy_items_internal(sources, dest_dir, policy, None, None)
}

fn copy_items_internal(
    sources: &[String],
    dest_dir: &str,
    policy: OverwritePolicy,
    cancel_flag: Option<&AtomicBool>,
    progress_cb: Option<&dyn Fn(&str, usize, u64)>,
) -> FileOpResult {
    if crate::vfs::is_remote_uri(dest_dir) || sources.iter().any(|s| crate::vfs::is_remote_uri(s)) {
        return crate::vfs::copy_vfs_items(sources, dest_dir, policy, cancel_flag, progress_cb);
    }
    let dst_root = PathBuf::from(dest_dir);
    for src_str in sources {
        let src_path = PathBuf::from(src_str);
        if is_descendant_of_dir(&dst_root, &src_path) {
            return FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: format!(
                    "Cannot copy folder \"{}\" into itself",
                    src_path
                        .file_name()
                        .map(|n| n.to_string_lossy().into_owned())
                        .unwrap_or_else(|| src_path.display().to_string())
                ),
            };
        }
    }

    if !dst_root.exists() {
        if let Err(e) = fs::create_dir_all(&dst_root) {
            return FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: format!("Failed to create destination {}: {}", dest_dir, e),
            };
        }
    }

    let canon_dst_root = resolve_canonical_or_clean(&dst_root);
    let mut total_copied = 0usize;
    let mut total_skipped = 0usize;
    let mut total_bytes = 0u64;

    for src_str in sources {
        let src_path = PathBuf::from(src_str);
        let Some(file_name) = src_path.file_name() else {
            continue;
        };
        let mut target_path = dst_root.join(file_name);
        let canon_src = resolve_canonical_or_clean(&src_path);
        let canon_target = canon_dst_root.join(file_name);
        let mut item_policy = policy;

        // If copying into the exact same directory, create "<name> copy" (or "<name> copy 2", ...)
        if target_path == src_path
            || canon_target == canon_src
            || is_same_inode(&src_path, &target_path)
        {
            target_path = unique_duplicate_target(&dst_root, &src_path);
            item_policy = OverwritePolicy::Overwrite;
        } else if is_descendant_of_dir(&target_path, &src_path) {
            return FileOpResult {
                ok: false,
                processed_count: total_copied,
                skipped_count: total_skipped,
                message: format!("Cannot copy {} into itself", src_path.display()),
            };
        }

        if let Err(e) = copy_path_recursive(
            &src_path,
            &target_path,
            item_policy,
            cancel_flag,
            &mut total_copied,
            &mut total_skipped,
            &mut total_bytes,
            progress_cb,
        ) {
            return FileOpResult {
                ok: false,
                processed_count: total_copied,
                skipped_count: total_skipped,
                message: format!("Error copying {}: {}", src_path.display(), e),
            };
        }
    }

    let msg = if total_skipped > 0 {
        format!(
            "Copied {} item(s), skipped {} existing",
            total_copied, total_skipped
        )
    } else {
        format!("Copied {} item(s)", sources.len())
    };

    FileOpResult {
        ok: true,
        processed_count: total_copied,
        skipped_count: total_skipped,
        message: msg,
    }
}

pub fn move_items(sources: &[String], dest_dir: &str) -> FileOpResult {
    move_items_with_policy(sources, dest_dir, OverwritePolicy::Overwrite)
}

pub fn move_items_with_policy(
    sources: &[String],
    dest_dir: &str,
    policy: OverwritePolicy,
) -> FileOpResult {
    move_items_internal(sources, dest_dir, policy, None, None)
}

fn move_items_internal(
    sources: &[String],
    dest_dir: &str,
    policy: OverwritePolicy,
    cancel_flag: Option<&AtomicBool>,
    progress_cb: Option<&dyn Fn(&str, usize, u64)>,
) -> FileOpResult {
    if crate::vfs::is_remote_uri(dest_dir) || sources.iter().any(|s| crate::vfs::is_remote_uri(s)) {
        return crate::vfs::move_vfs_items(sources, dest_dir, policy, cancel_flag, progress_cb);
    }
    let dst_root = PathBuf::from(dest_dir);

    // Single-source rename/move where dest_dir is a file path or non-existent target path
    if sources.len() == 1 && !dst_root.is_dir() {
        let src_path = PathBuf::from(&sources[0]);
        if is_descendant_of_dir(&dst_root, &src_path) {
            return FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: format!("Cannot move {} into itself", src_path.display()),
            };
        }
        let target_to_use = if fs::symlink_metadata(&dst_root).is_ok()
            && !is_same_inode(&src_path, &dst_root)
        {
            match should_proceed_on_existing_file(&src_path, &dst_root, policy) {
                Some(p) => p,
                None => {
                    return FileOpResult {
                        ok: true,
                        processed_count: 0,
                        skipped_count: 1,
                        message: format!("Skipped existing {}", dst_root.display()),
                    };
                }
            }
        } else {
            dst_root.clone()
        };

        if let Some(parent) = target_to_use.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if fs::rename(&src_path, &target_to_use).is_ok() {
            return FileOpResult {
                ok: true,
                processed_count: 1,
                skipped_count: 0,
                message: format!("Renamed to {}", target_to_use.display()),
            };
        }
        // Cross-volume fallback for single-file rename/move
        let mut copied = 0usize;
        let mut skipped = 0usize;
        let mut bytes = 0u64;
        return match copy_path_recursive(
            &src_path,
            &target_to_use,
            OverwritePolicy::Overwrite,
            cancel_flag,
            &mut copied,
            &mut skipped,
            &mut bytes,
            progress_cb,
        ) {
            Ok(()) => {
                let rm = if src_path.is_dir() {
                    fs::remove_dir_all(&src_path)
                } else {
                    fs::remove_file(&src_path)
                };
                match rm {
                    Ok(()) => FileOpResult {
                        ok: true,
                        processed_count: 1,
                        skipped_count: 0,
                        message: format!("Moved to {}", target_to_use.display()),
                    },
                    Err(e) => FileOpResult {
                        ok: false,
                        processed_count: 0,
                        skipped_count: 0,
                        message: format!("Copied but failed to remove source: {e}"),
                    },
                }
            }
            Err(e) => FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: format!("Failed to move/rename: {e}"),
            },
        };
    }

    if !dst_root.exists() {
        if let Err(e) = fs::create_dir_all(&dst_root) {
            return FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: format!("Failed to create destination {}: {}", dest_dir, e),
            };
        }
    }

    let canon_dst_root = resolve_canonical_or_clean(&dst_root);
    let mut moved = 0usize;
    let mut skipped = 0usize;
    let mut done_bytes = 0u64;

    for src_str in sources {
        if let Some(flag) = cancel_flag {
            if flag.load(Ordering::Relaxed) {
                return FileOpResult {
                    ok: false,
                    processed_count: moved,
                    skipped_count: skipped,
                    message: "Move cancelled".to_string(),
                };
            }
        }

        let src_path = PathBuf::from(src_str);
        let Some(file_name) = src_path.file_name() else {
            continue;
        };
        let raw_target = dst_root.join(file_name);
        let canon_src = resolve_canonical_or_clean(&src_path);
        let canon_target = canon_dst_root.join(file_name);
        if raw_target == src_path
            || canon_target == canon_src
            || is_same_inode(&src_path, &raw_target)
        {
            continue;
        }
        if is_descendant_of_dir(&dst_root, &src_path)
            || is_descendant_of_dir(&raw_target, &src_path)
        {
            return FileOpResult {
                ok: false,
                processed_count: moved,
                skipped_count: skipped,
                message: format!(
                    "Cannot move folder \"{}\" into itself",
                    file_name.to_string_lossy()
                ),
            };
        }

        let target_exists = fs::symlink_metadata(&raw_target).is_ok();
        let src_is_dir = fs::symlink_metadata(&src_path)
            .map(|m| m.is_dir() && !m.file_type().is_symlink())
            .unwrap_or(false);
        let dst_is_dir = fs::symlink_metadata(&raw_target)
            .map(|m| m.is_dir() && !m.file_type().is_symlink())
            .unwrap_or(false);

        // Determine effective target when destination file already exists
        let target_path = if target_exists && !(src_is_dir && dst_is_dir) {
            match should_proceed_on_existing_file(&src_path, &raw_target, policy) {
                Some(p) => p,
                None => {
                    skipped += 1;
                    continue;
                }
            }
        } else if target_exists && src_is_dir && dst_is_dir && policy == OverwritePolicy::AutoRename
        {
            unique_duplicate_target(&dst_root, &src_path)
        } else {
            raw_target
        };

        // Fast atomic rename when not merging two existing directories
        let merging_dirs = src_is_dir && target_path.is_dir();
        if !merging_dirs && fs::rename(&src_path, &target_path).is_ok() {
            moved += 1;
            if let Some(cb) = progress_cb {
                cb(&file_name.to_string_lossy(), moved, done_bytes);
            }
        } else {
            let mut sub_copied = 0usize;
            let mut sub_skipped = 0usize;
            match copy_path_recursive(
                &src_path,
                &target_path,
                policy,
                cancel_flag,
                &mut sub_copied,
                &mut sub_skipped,
                &mut done_bytes,
                progress_cb,
            ) {
                Ok(()) => {
                    skipped += sub_skipped;
                    // Only remove original source completely if nothing inside it was skipped!
                    if sub_skipped == 0 {
                        let remove_res = if src_path.is_dir() {
                            fs::remove_dir_all(&src_path)
                        } else {
                            fs::remove_file(&src_path)
                        };
                        if let Err(e) = remove_res {
                            return FileOpResult {
                                ok: false,
                                processed_count: moved,
                                skipped_count: skipped,
                                message: format!(
                                    "Copied {} but failed to remove original: {}",
                                    src_path.display(),
                                    e
                                ),
                            };
                        }
                    }
                    if sub_copied > 0 {
                        moved += 1;
                    }
                }
                Err(e) => {
                    return FileOpResult {
                        ok: false,
                        processed_count: moved,
                        skipped_count: skipped,
                        message: format!("Failed to move {}: {}", src_path.display(), e),
                    };
                }
            }
        }
    }

    let msg = if skipped > 0 {
        format!("Moved {} item(s), skipped {} existing", moved, skipped)
    } else {
        format!("Moved {} item(s)", moved)
    };

    FileOpResult {
        ok: true,
        processed_count: moved,
        skipped_count: skipped,
        message: msg,
    }
}

pub fn create_directory(base_dir: &str, name: &str) -> FileOpResult {
    let trimmed = name.trim();
    if trimmed.is_empty() {
        return FileOpResult {
            ok: false,
            processed_count: 0,
            skipped_count: 0,
            message: "Directory name cannot be empty".to_string(),
        };
    }
    if crate::vfs::is_remote_uri(base_dir) || crate::vfs::is_remote_uri(trimmed) {
        let Some(target_uri) = crate::vfs::join_remote_uri(base_dir, trimmed) else {
            return FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: "Invalid remote directory URI".to_string(),
            };
        };
        return match crate::vfs::mkdir_remote(&target_uri, None) {
            Ok(()) => FileOpResult {
                ok: true,
                processed_count: 1,
                skipped_count: 0,
                message: format!("Created {target_uri}"),
            },
            Err(e) => FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: format!("Failed to create remote directory: {e}"),
            },
        };
    }
    let target = if Path::new(trimmed).is_absolute() {
        PathBuf::from(trimmed)
    } else {
        PathBuf::from(base_dir).join(trimmed)
    };

    match fs::create_dir_all(&target) {
        Ok(()) => FileOpResult {
            ok: true,
            processed_count: 1,
            skipped_count: 0,
            message: format!("Created {}", target.display()),
        },
        Err(e) => FileOpResult {
            ok: false,
            processed_count: 0,
            skipped_count: 0,
            message: format!("Failed to create directory {}: {}", target.display(), e),
        },
    }
}

/// Total Commander `Shift+F4`: creates an empty file (and any missing parent directories)
/// without truncating an existing file.
pub fn create_empty_file(base_dir: &str, name: &str) -> CreateFileResult {
    let trimmed = name.trim();
    if crate::vfs::is_remote_uri(base_dir) || crate::vfs::is_remote_uri(trimmed) {
        return crate::vfs::create_vfs_empty_file(base_dir, trimmed);
    }
    if trimmed.is_empty() || trimmed == "." || trimmed == ".." || trimmed.ends_with('/') {
        return CreateFileResult {
            ok: false,
            created_new: false,
            full_path: String::new(),
            message: "Invalid file name".to_string(),
        };
    }

    let target = if Path::new(trimmed).is_absolute() {
        PathBuf::from(trimmed)
    } else {
        PathBuf::from(base_dir).join(trimmed)
    };

    if target.is_dir() {
        return CreateFileResult {
            ok: false,
            created_new: false,
            full_path: target.to_string_lossy().into_owned(),
            message: format!("A folder named \"{}\" already exists", trimmed),
        };
    }

    if let Some(parent) = target.parent() {
        if let Err(e) = fs::create_dir_all(parent) {
            return CreateFileResult {
                ok: false,
                created_new: false,
                full_path: String::new(),
                message: format!("Failed to create parent folder: {e}"),
            };
        }
    }

    match OpenOptions::new().write(true).create_new(true).open(&target) {
        Ok(f) => {
            #[cfg(unix)]
            {
                let _ = f.set_permissions(fs::Permissions::from_mode(0o644));
            }
            CreateFileResult {
                ok: true,
                created_new: true,
                full_path: target.to_string_lossy().into_owned(),
                message: format!("Created {}", target.display()),
            }
        }
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => CreateFileResult {
            ok: true,
            created_new: false,
            full_path: target.to_string_lossy().into_owned(),
            message: format!("Opened existing {}", target.display()),
        },
        Err(e) => CreateFileResult {
            ok: false,
            created_new: false,
            full_path: String::new(),
            message: format!("Failed to create {}: {}", target.display(), e),
        },
    }
}

pub fn delete_items(sources: &[String], use_trash: bool) -> FileOpResult {
    delete_items_internal(sources, use_trash, None, None)
}

fn delete_items_internal(
    sources: &[String],
    use_trash: bool,
    cancel_flag: Option<&AtomicBool>,
    progress_cb: Option<&dyn Fn(&str, usize, u64)>,
) -> FileOpResult {
    if sources.is_empty() {
        return FileOpResult {
            ok: false,
            processed_count: 0,
            skipped_count: 0,
            message: "No items selected".to_string(),
        };
    }

    if sources.iter().any(|s| crate::vfs::is_remote_uri(s)) {
        let mut deleted = 0usize;
        for src_str in sources {
            if let Some(flag) = cancel_flag {
                if flag.load(Ordering::Relaxed) {
                    return FileOpResult {
                        ok: false,
                        processed_count: deleted,
                        skipped_count: 0,
                        message: "Delete cancelled".to_string(),
                    };
                }
            }
            if let Some(cb) = progress_cb {
                let lbl = crate::vfs::remote_item_name(src_str).unwrap_or_default();
                cb(&lbl, deleted, 0);
            }
            if crate::vfs::is_remote_uri(src_str) {
                if let Err(e) = crate::vfs::delete_remote(src_str, None, cancel_flag) {
                    return FileOpResult {
                        ok: false,
                        processed_count: deleted,
                        skipped_count: 0,
                        message: format!("Failed to delete {src_str}: {e}"),
                    };
                }
                deleted += 1;
            } else {
                let p = PathBuf::from(src_str);
                let res = match fs::symlink_metadata(&p) {
                    Ok(m) if m.is_dir() && !m.file_type().is_symlink() => fs::remove_dir_all(&p),
                    _ => fs::remove_file(&p),
                };
                if let Err(e) = res {
                    return FileOpResult {
                        ok: false,
                        processed_count: deleted,
                        skipped_count: 0,
                        message: format!("Failed to delete {}: {e}", p.display()),
                    };
                }
                deleted += 1;
            }
        }
        return FileOpResult {
            ok: true,
            processed_count: deleted,
            skipped_count: 0,
            message: format!("Deleted {deleted} remote item(s)"),
        };
    }

    if use_trash {
        let mut non_symlinks: Vec<String> = Vec::new();
        let mut removed_symlinks = 0usize;

        for src_str in sources {
            if let Some(flag) = cancel_flag {
                if flag.load(Ordering::Relaxed) {
                    return FileOpResult {
                        ok: false,
                        processed_count: removed_symlinks,
                        skipped_count: 0,
                        message: "Trash cancelled".to_string(),
                    };
                }
            }
            let p = PathBuf::from(src_str);
            let is_symlink = fs::symlink_metadata(&p)
                .map(|m| m.file_type().is_symlink())
                .unwrap_or(false);
            if is_symlink {
                match fs::remove_file(&p) {
                    Ok(()) => removed_symlinks += 1,
                    Err(err) => {
                        return FileOpResult {
                            ok: false,
                            processed_count: removed_symlinks,
                            skipped_count: 0,
                            message: format!("Failed to unlink symlink {}: {}", p.display(), err),
                        };
                    }
                }
            } else {
                non_symlinks.push(src_str.clone());
            }
        }

        if non_symlinks.is_empty() {
            return FileOpResult {
                ok: true,
                processed_count: removed_symlinks,
                skipped_count: 0,
                message: format!("Removed {} symlink(s)", removed_symlinks),
            };
        }

        #[cfg(target_os = "macos")]
        let trash_res = {
            use trash::macos::{DeleteMethod, TrashContextExtMacos};
            let mut ctx = trash::TrashContext::default();
            ctx.set_delete_method(DeleteMethod::NsFileManager);
            ctx.delete_all(&non_symlinks)
        };

        #[cfg(not(target_os = "macos"))]
        let trash_res = trash::delete_all(&non_symlinks);

        match trash_res {
            Ok(()) => {
                let total = removed_symlinks + non_symlinks.len();
                return FileOpResult {
                    ok: true,
                    processed_count: total,
                    skipped_count: 0,
                    message: format!("Moved {} item(s) to Trash", total),
                };
            }
            Err(err) => {
                return FileOpResult {
                    ok: false,
                    processed_count: removed_symlinks,
                    skipped_count: 0,
                    message: format!("Trash failed: {}", err),
                };
            }
        }
    }

    let mut deleted = 0usize;
    for src_str in sources {
        if let Some(flag) = cancel_flag {
            if flag.load(Ordering::Relaxed) {
                return FileOpResult {
                    ok: false,
                    processed_count: deleted,
                    skipped_count: 0,
                    message: "Delete cancelled".to_string(),
                };
            }
        }
        let p = PathBuf::from(src_str);
        if let Some(cb) = progress_cb {
            let lbl = p
                .file_name()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_default();
            cb(&lbl, deleted, 0);
        }
        let res = match fs::symlink_metadata(&p) {
            Ok(m) if m.is_dir() && !m.file_type().is_symlink() => fs::remove_dir_all(&p),
            _ => fs::remove_file(&p),
        };
        match res {
            Ok(()) => deleted += 1,
            Err(e) => {
                return FileOpResult {
                    ok: false,
                    processed_count: deleted,
                    skipped_count: 0,
                    message: format!("Failed to delete {}: {}", p.display(), e),
                };
            }
        }
    }

    FileOpResult {
        ok: true,
        processed_count: deleted,
        skipped_count: 0,
        message: format!("Permanently deleted {} item(s)", deleted),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, SystemTime};

    fn make_temp_dir(prefix: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir =
            std::env::temp_dir().join(format!("{}_{}_{}", prefix, std::process::id(), nanos));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn blocks_copy_and_move_into_self_or_subfolder() {
        let root = make_temp_dir("ferro_ops_self");
        let alpha = root.join("alpha");
        let sub = alpha.join("nested");
        fs::create_dir_all(&sub).unwrap();
        fs::write(alpha.join("doc.txt"), b"hello").unwrap();

        let copy_res = copy_items(
            &[alpha.to_string_lossy().into_owned()],
            &sub.to_string_lossy(),
        );
        assert!(!copy_res.ok);
        assert!(copy_res.message.contains("into itself"));

        let move_res = move_items(
            &[alpha.to_string_lossy().into_owned()],
            &sub.to_string_lossy(),
        );
        assert!(!move_res.ok);
        assert!(move_res.message.contains("into itself"));
        assert!(alpha.join("doc.txt").exists());

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn duplicates_in_same_dir_increment_suffixes() {
        let root = make_temp_dir("ferro_ops_dup");
        let note = root.join("note.txt");
        fs::write(&note, b"v1").unwrap();

        let r1 = copy_items(
            &[note.to_string_lossy().into_owned()],
            &root.to_string_lossy(),
        );
        assert!(r1.ok);
        assert!(root.join("note copy.txt").exists());

        fs::write(&note, b"v2").unwrap();
        let r2 = copy_items(
            &[note.to_string_lossy().into_owned()],
            &root.to_string_lossy(),
        );
        assert!(r2.ok);
        assert!(root.join("note copy 2.txt").exists());
        assert_eq!(fs::read_to_string(root.join("note copy.txt")).unwrap(), "v1");
        assert_eq!(
            fs::read_to_string(root.join("note copy 2.txt")).unwrap(),
            "v2"
        );

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn conflict_detection_and_overwrite_policies_prevent_data_loss() {
        let src_dir = make_temp_dir("ferro_ops_csrc");
        let dst_dir = make_temp_dir("ferro_ops_cdst");

        let src_file = src_dir.join("config.toml");
        let dst_file = dst_dir.join("config.toml");
        fs::write(&src_file, b"new_value = 42").unwrap();
        fs::write(&dst_file, b"existing_precious = 1").unwrap();

        // 1. Check conflicts detects colliding config.toml
        let check = check_conflicts(
            &[src_file.to_string_lossy().into_owned()],
            &dst_dir.to_string_lossy(),
            false,
        );
        assert!(check.has_conflicts);
        assert_eq!(check.conflict_count, 1);
        assert_eq!(check.items[0].name, "config.toml");

        // 2. Skip policy preserves existing destination file untouched
        let skip_res = copy_items_with_policy(
            &[src_file.to_string_lossy().into_owned()],
            &dst_dir.to_string_lossy(),
            OverwritePolicy::Skip,
        );
        assert!(skip_res.ok);
        assert_eq!(skip_res.skipped_count, 1);
        assert_eq!(fs::read_to_string(&dst_file).unwrap(), "existing_precious = 1");

        // 3. AutoRename policy keeps existing file AND creates "config copy.toml"
        let ren_res = copy_items_with_policy(
            &[src_file.to_string_lossy().into_owned()],
            &dst_dir.to_string_lossy(),
            OverwritePolicy::AutoRename,
        );
        assert!(ren_res.ok);
        assert_eq!(fs::read_to_string(&dst_file).unwrap(), "existing_precious = 1");
        assert_eq!(
            fs::read_to_string(dst_dir.join("config copy.toml")).unwrap(),
            "new_value = 42"
        );

        // 4. create_empty_file (Shift+F4) creates nested file and never truncates existing file
        let created = create_empty_file(&src_dir.to_string_lossy(), "sub/fresh.md");
        assert!(created.ok && created.created_new);
        assert!(src_dir.join("sub/fresh.md").exists());

        let reopened = create_empty_file(&src_dir.to_string_lossy(), "config.toml");
        assert!(reopened.ok && !reopened.created_new);
        assert_eq!(fs::read_to_string(&src_file).unwrap(), "new_value = 42");

        // 5. Background transfer queue executes job asynchronously
        let job_id = enqueue_transfer_job(
            "copy",
            &[src_dir.join("sub/fresh.md").to_string_lossy().into_owned()],
            &dst_dir.to_string_lossy(),
            OverwritePolicy::Overwrite,
            false,
        );
        assert!(job_id >= 1);
        for _ in 0..50 {
            let snap = get_transfer_queue_snapshot();
            if snap.active_job.is_none() && snap.queued_jobs.is_empty() {
                break;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        assert!(dst_dir.join("fresh.md").exists());

        let _ = fs::remove_dir_all(&src_dir);
        let _ = fs::remove_dir_all(&dst_dir);
    }
}
