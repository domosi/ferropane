use crate::entry::{format_mode, DirEntry};
use crate::ops::{
    ConflictCheckResult, CreateFileResult, FileConflictItem, FileOpResult, OverwritePolicy,
};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs::{self, File};
use std::io::{Read, Write};
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const VFS_SCHEMES: &[&str] = &[
    "sftp", "ftp", "ftps", "smb", "s3", "webdav", "webdavs",
];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedRemoteUri {
    pub scheme: String,
    pub profile_id: String,
    pub remote_path: String, // Always starts with '/', no trailing '/' unless "/"
}

impl ParsedRemoteUri {
    pub fn to_uri_string(&self) -> String {
        format!("{}://{}{}", self.scheme, self.profile_id, self.remote_path)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VfsProfile {
    pub id: String,
    pub name: String,
    pub protocol: String,
    pub host: String,
    pub port: u16,
    pub username: String,
    #[serde(default)]
    pub initial_path: String,
    #[serde(default)]
    pub region: String,
    #[serde(default)]
    pub endpoint: String,
    #[serde(default)]
    pub ssh_key_path: String,
    #[serde(default)]
    pub insecure_tls: bool,
}

impl VfsProfile {
    pub fn root_uri(&self) -> String {
        let scheme = normalize_scheme(&self.protocol);
        let init = normalize_remote_path(&self.initial_path);
        format!("{scheme}://{}{init}", self.id)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SshHostEntry {
    pub alias: String,
    pub hostname: String,
    pub user: String,
    pub port: u16,
    pub identity_file: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VfsTempDownloadResult {
    pub ok: bool,
    pub local_path: String,
    pub remote_uri: String,
    pub size: u64,
    pub modified_sec: i64,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VfsAsyncPollResponse {
    pub req_id: u64,
    pub status: String, // "idle", "running", "completed", "cancelled", "failed"
    pub uri: String,
    pub count: usize,
    pub error: Option<String>,
}

struct VfsRegistryState {
    profiles: HashMap<String, VfsProfile>,
    /// In-memory-only credential cache mirrored from macOS Keychain (`Security.framework`).
    /// Never written to disk.
    secrets: HashMap<String, String>,
}

static VFS_REGISTRY: OnceLock<Mutex<VfsRegistryState>> = OnceLock::new();

fn vfs_registry() -> &'static Mutex<VfsRegistryState> {
    VFS_REGISTRY.get_or_init(|| {
        Mutex::new(VfsRegistryState {
            profiles: HashMap::new(),
            secrets: HashMap::new(),
        })
    })
}

struct AsyncListJob {
    req_id: u64,
    uri: String,
    status: String,
    entries: Option<Vec<DirEntry>>,
    error: Option<String>,
    cancel_flag: Arc<AtomicBool>,
}

struct VfsAsyncManager {
    next_id: AtomicU64,
    jobs_by_pane: Mutex<HashMap<u32, AsyncListJob>>,
}

static VFS_ASYNC: OnceLock<Arc<VfsAsyncManager>> = OnceLock::new();

fn vfs_async_mgr() -> &'static Arc<VfsAsyncManager> {
    VFS_ASYNC.get_or_init(|| {
        Arc::new(VfsAsyncManager {
            next_id: AtomicU64::new(1),
            jobs_by_pane: Mutex::new(HashMap::new()),
        })
    })
}

pub fn normalize_scheme(raw: &str) -> String {
    let lower = raw.trim().trim_end_matches("://").to_ascii_lowercase();
    if VFS_SCHEMES.contains(&lower.as_str()) {
        lower
    } else {
        "sftp".to_string()
    }
}

pub fn normalize_remote_path(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed == "/" {
        return "/".to_string();
    }
    let mut parts: Vec<&str> = Vec::new();
    for seg in trimmed.split('/') {
        if seg.is_empty() || seg == "." {
            continue;
        }
        if seg == ".." {
            parts.pop();
        } else {
            parts.push(seg);
        }
    }
    if parts.is_empty() {
        "/".to_string()
    } else {
        format!("/{}", parts.join("/"))
    }
}

pub fn is_remote_uri(path: &str) -> bool {
    let trimmed = path.trim();
    let Some(idx) = trimmed.find("://") else {
        return false;
    };
    let scheme = trimmed[..idx].to_ascii_lowercase();
    VFS_SCHEMES.contains(&scheme.as_str())
}

pub fn parse_remote_uri(uri: &str) -> Option<ParsedRemoteUri> {
    let trimmed = uri.trim();
    let idx = trimmed.find("://")?;
    let scheme = trimmed[..idx].to_ascii_lowercase();
    if !VFS_SCHEMES.contains(&scheme.as_str()) {
        return None;
    }
    let rest = &trimmed[idx + 3..];
    if rest.is_empty() {
        return None;
    }
    let (profile_id, raw_path) = match rest.find('/') {
        Some(slash_idx) => (&rest[..slash_idx], &rest[slash_idx..]),
        None => (rest, "/"),
    };
    if profile_id.is_empty() {
        return None;
    }
    Some(ParsedRemoteUri {
        scheme,
        profile_id: profile_id.to_string(),
        remote_path: normalize_remote_path(raw_path),
    })
}

pub fn parent_remote_uri(uri: &str) -> Option<String> {
    let mut parsed = parse_remote_uri(uri)?;
    if parsed.remote_path == "/" {
        return None;
    }
    if let Some(pos) = parsed.remote_path.rfind('/') {
        if pos == 0 {
            parsed.remote_path = "/".to_string();
        } else {
            parsed.remote_path = parsed.remote_path[..pos].to_string();
        }
        Some(parsed.to_uri_string())
    } else {
        None
    }
}

pub fn join_remote_uri(base_uri: &str, child: &str) -> Option<String> {
    if is_remote_uri(child) {
        return parse_remote_uri(child).map(|p| p.to_uri_string());
    }
    let mut parsed = parse_remote_uri(base_uri)?;
    let trimmed = child.trim();
    if trimmed.is_empty() {
        return Some(parsed.to_uri_string());
    }
    if trimmed.starts_with('/') {
        parsed.remote_path = normalize_remote_path(trimmed);
    } else if parsed.remote_path == "/" {
        parsed.remote_path = normalize_remote_path(&format!("/{trimmed}"));
    } else {
        parsed.remote_path = normalize_remote_path(&format!("{}/{trimmed}", parsed.remote_path));
    }
    Some(parsed.to_uri_string())
}

pub fn remote_item_name(uri_or_path: &str) -> Option<String> {
    if let Some(parsed) = parse_remote_uri(uri_or_path) {
        if parsed.remote_path == "/" {
            return Some(parsed.profile_id);
        }
        return parsed
            .remote_path
            .rsplit('/')
            .find(|s| !s.is_empty())
            .map(|s| s.to_string());
    }
    Path::new(uri_or_path)
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
}

// ============================================================================
// Profile & In-Memory Vault Management
// ============================================================================

pub fn upsert_profile(mut profile: VfsProfile) {
    profile.protocol = normalize_scheme(&profile.protocol);
    if profile.initial_path.is_empty() {
        profile.initial_path = "/".to_string();
    } else {
        profile.initial_path = normalize_remote_path(&profile.initial_path);
    }
    let mut guard = vfs_registry().lock().unwrap();
    guard.profiles.insert(profile.id.clone(), profile);
}

pub fn remove_profile(profile_id: &str) -> bool {
    let mut guard = vfs_registry().lock().unwrap();
    guard.secrets.remove(profile_id);
    guard.profiles.remove(profile_id).is_some()
}

pub fn list_profiles() -> Vec<VfsProfile> {
    let guard = vfs_registry().lock().unwrap();
    let mut list: Vec<VfsProfile> = guard.profiles.values().cloned().collect();
    list.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    list
}

pub fn get_profile(profile_id: &str) -> Option<VfsProfile> {
    let guard = vfs_registry().lock().unwrap();
    guard.profiles.get(profile_id).cloned()
}

pub fn set_profile_secret(profile_id: &str, secret: &str) {
    let mut guard = vfs_registry().lock().unwrap();
    if secret.is_empty() {
        guard.secrets.remove(profile_id);
    } else {
        guard
            .secrets
            .insert(profile_id.to_string(), secret.to_string());
    }
}

pub fn get_profile_secret(profile_id: &str) -> String {
    let guard = vfs_registry().lock().unwrap();
    guard.secrets.get(profile_id).cloned().unwrap_or_default()
}

fn resolve_profile_and_secret(uri: &str) -> Result<(ParsedRemoteUri, VfsProfile, String), String> {
    let parsed = parse_remote_uri(uri).ok_or_else(|| format!("Invalid remote VFS URI: {uri}"))?;
    let guard = vfs_registry().lock().unwrap();
    let profile = guard
        .profiles
        .get(&parsed.profile_id)
        .cloned()
        .ok_or_else(|| {
            format!(
                "Unknown remote connection profile '{}' (open Remote Connections to configure)",
                parsed.profile_id
            )
        })?;
    let secret = guard
        .secrets
        .get(&parsed.profile_id)
        .cloned()
        .unwrap_or_default();
    Ok((parsed, profile, secret))
}

// ============================================================================
// Async Non-Blocking Remote Directory Listing Manager
// ============================================================================

pub fn start_async_list(pane_id: u32, uri: &str) -> u64 {
    let normalized = parse_remote_uri(uri)
        .map(|p| p.to_uri_string())
        .unwrap_or_else(|| uri.trim().to_string());
    let mgr = vfs_async_mgr();
    let req_id = mgr.next_id.fetch_add(1, Ordering::Relaxed);
    let cancel_flag = Arc::new(AtomicBool::new(false));

    {
        let mut guard = mgr.jobs_by_pane.lock().unwrap();
        if let Some(prev) = guard.remove(&pane_id) {
            prev.cancel_flag.store(true, Ordering::Relaxed);
        }
        guard.insert(
            pane_id,
            AsyncListJob {
                req_id,
                uri: normalized.clone(),
                status: "running".to_string(),
                entries: None,
                error: None,
                cancel_flag: Arc::clone(&cancel_flag),
            },
        );
    }

    let mgr_clone = Arc::clone(mgr);
    let uri_clone = normalized;
    std::thread::Builder::new()
        .name(format!("ferropane-vfs-list-{req_id}"))
        .spawn(move || {
            let result = list_dir(&uri_clone, Some(&cancel_flag));
            let cancelled = cancel_flag.load(Ordering::Relaxed);
            let mut guard = mgr_clone.jobs_by_pane.lock().unwrap();
            if let Some(job) = guard.get_mut(&pane_id) {
                if job.req_id == req_id {
                    if cancelled {
                        job.status = "cancelled".to_string();
                        job.error = Some("Remote directory load cancelled".to_string());
                    } else {
                        match result {
                            Ok(entries) => {
                                job.status = "completed".to_string();
                                job.entries = Some(entries);
                            }
                            Err(err) => {
                                job.status = "failed".to_string();
                                job.error = Some(err);
                            }
                        }
                    }
                }
            }
        })
        .ok();

    req_id
}

pub fn cancel_async_list(pane_id: u32) -> bool {
    let mgr = vfs_async_mgr();
    let mut guard = mgr.jobs_by_pane.lock().unwrap();
    if let Some(job) = guard.get_mut(&pane_id) {
        job.cancel_flag.store(true, Ordering::Relaxed);
        job.status = "cancelled".to_string();
        return true;
    }
    false
}

/// Polls an async remote list request. When `completed`, takes ownership of the fetched
/// `Vec<DirEntry>` so `lib.rs` can atomically apply them to `PaneState`.
pub fn take_async_list_result(
    pane_id: u32,
    req_id: u64,
) -> (VfsAsyncPollResponse, Option<Vec<DirEntry>>) {
    let mgr = vfs_async_mgr();
    let mut guard = mgr.jobs_by_pane.lock().unwrap();
    let Some(job) = guard.get_mut(&pane_id) else {
        return (
            VfsAsyncPollResponse {
                req_id,
                status: "idle".to_string(),
                uri: String::new(),
                count: 0,
                error: None,
            },
            None,
        );
    };

    if req_id != 0 && job.req_id != req_id {
        return (
            VfsAsyncPollResponse {
                req_id,
                status: "cancelled".to_string(),
                uri: job.uri.clone(),
                count: 0,
                error: Some("Superseded by newer navigation".to_string()),
            },
            None,
        );
    }

    let status = job.status.clone();
    let uri = job.uri.clone();
    let error = job.error.clone();
    let actual_id = job.req_id;

    if status == "running" {
        return (
            VfsAsyncPollResponse {
                req_id: actual_id,
                status,
                uri,
                count: 0,
                error: None,
            },
            None,
        );
    }

    let finished = guard.remove(&pane_id).unwrap();
    let entries = finished.entries;
    let count = entries.as_ref().map(|e| e.len()).unwrap_or(0);
    (
        VfsAsyncPollResponse {
            req_id: actual_id,
            status,
            uri,
            count,
            error,
        },
        entries,
    )
}

// ============================================================================
// Private Secure Staging Directory & Child Process Runner
// ============================================================================

fn private_vfs_temp_root() -> Result<PathBuf, String> {
    let uid = unsafe { libc::geteuid() };
    let root = std::env::temp_dir().join(format!("ferropane_vfs_{uid}"));
    if !root.exists() {
        fs::create_dir_all(&root)
            .map_err(|e| format!("Failed to create private VFS directory: {e}"))?;
    }
    let _ = fs::set_permissions(&root, fs::Permissions::from_mode(0o700));
    Ok(root)
}

struct CmdOutput {
    status_code: i32,
    stdout: Vec<u8>,
    stderr: String,
}

fn run_command_with_cancel(
    mut cmd: Command,
    stdin_payload: Option<&[u8]>,
    cancel_flag: Option<&AtomicBool>,
    timeout: Duration,
) -> Result<CmdOutput, String> {
    cmd.stdin(if stdin_payload.is_some() {
        Stdio::piped()
    } else {
        Stdio::null()
    });
    cmd.stdout(Stdio::piped());
    cmd.stderr(Stdio::piped());

    let mut child = cmd
        .spawn()
        .map_err(|e| format!("Failed to spawn protocol helper: {e}"))?;

    if let Some(payload) = stdin_payload {
        if let Some(mut sin) = child.stdin.take() {
            let _ = sin.write_all(payload);
            let _ = sin.flush();
        }
    }

    // Drain stdout & stderr on reader threads so large directory listings never deadlock pipe buffers
    let mut out_pipe = child.stdout.take();
    let mut err_pipe = child.stderr.take();
    let out_handle = std::thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(ref mut p) = out_pipe {
            let _ = p.read_to_end(&mut buf);
        }
        buf
    });
    let err_handle = std::thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(ref mut p) = err_pipe {
            let _ = p.read_to_end(&mut buf);
        }
        String::from_utf8_lossy(&buf).into_owned()
    });

    let started = Instant::now();
    let exit_status = loop {
        if let Some(flag) = cancel_flag {
            if flag.load(Ordering::Relaxed) {
                let _ = child.kill();
                let _ = child.wait();
                return Err("Operation cancelled".to_string());
            }
        }
        if started.elapsed() > timeout {
            let _ = child.kill();
            let _ = child.wait();
            return Err(format!("Remote connection timed out after {}s", timeout.as_secs()));
        }
        match child.try_wait() {
            Ok(Some(st)) => break st,
            Ok(None) => std::thread::sleep(Duration::from_millis(12)),
            Err(e) => {
                let _ = child.kill();
                return Err(format!("Error waiting on protocol helper: {e}"));
            }
        }
    };

    let stdout = out_handle.join().unwrap_or_default();
    let stderr = err_handle.join().unwrap_or_default();
    let status_code = exit_status.code().unwrap_or(-1);

    Ok(CmdOutput {
        status_code,
        stdout,
        stderr,
    })
}

fn escape_curl_config_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 4);
    for ch in s.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            _ => out.push(ch),
        }
    }
    out
}

fn build_curl_stdin_config(url: &str, username: &str, secret: &str) -> String {
    let mut cfg = format!("url = \"{}\"\n", escape_curl_config_str(url));
    if !username.is_empty() || !secret.is_empty() {
        let cred = format!("{username}:{secret}");
        cfg.push_str(&format!("user = \"{}\"\n", escape_curl_config_str(&cred)));
    }
    cfg
}

pub fn percent_encode_segment(seg: &str) -> String {
    let mut out = String::with_capacity(seg.len());
    for &b in seg.as_bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

pub fn percent_encode_path(path: &str) -> String {
    if path.is_empty() || path == "/" {
        return "/".to_string();
    }
    let encoded: Vec<String> = path
        .split('/')
        .filter(|s| !s.is_empty())
        .map(percent_encode_segment)
        .collect();
    format!("/{}", encoded.join("/"))
}

pub fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(h), Some(l)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                out.push((h << 4) | l);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn split_stem_ext(name: &str) -> (String, String) {
    if let Some(dot_pos) = name.rfind('.') {
        if dot_pos > 0 && dot_pos < name.len() - 1 {
            return (
                name[..dot_pos].to_string(),
                name[dot_pos + 1..].to_string(),
            );
        }
    }
    (name.to_string(), String::new())
}

pub fn make_vfs_dir_entry(
    parent_uri: &str,
    name: &str,
    is_dir: bool,
    is_symlink: bool,
    size: u64,
    modified_sec: i64,
    permissions: Option<String>,
) -> DirEntry {
    let full_path = join_remote_uri(parent_uri, name).unwrap_or_else(|| format!("{parent_uri}/{name}"));
    let is_hidden = name.starts_with('.');
    let (stem, ext) = if is_dir {
        (name.to_string(), String::new())
    } else {
        split_stem_ext(name)
    };
    let perms = permissions.unwrap_or_else(|| {
        let default_mode = if is_dir { 0o755 } else { 0o644 };
        format_mode(default_mode, is_dir, is_symlink)
    });

    DirEntry {
        name: name.to_string(),
        stem,
        ext,
        full_path,
        rel_path: name.to_string(),
        depth: 0,
        has_children: false,
        is_expanded: false,
        is_last_sibling: false,
        tree_guides: Vec::new(),
        size: if is_dir { 0 } else { size },
        size_calculated: !is_dir,
        modified_sec,
        is_dir,
        is_parent: false,
        is_symlink,
        is_hidden,
        permissions: perms,
        selected: false,
    }
}

// ============================================================================
// Unified VFS Backend Operations
// ============================================================================

pub fn list_dir(uri: &str, cancel_flag: Option<&AtomicBool>) -> Result<Vec<DirEntry>, String> {
    let (parsed, profile, secret) = resolve_profile_and_secret(uri)?;
    let canonical_uri = parsed.to_uri_string();
    match parsed.scheme.as_str() {
        "webdav" | "webdavs" => webdav_list_dir(&canonical_uri, &parsed, &profile, &secret, cancel_flag),
        "s3" => s3_list_dir(&canonical_uri, &parsed, &profile, &secret, cancel_flag),
        "ftp" | "ftps" => ftp_list_dir(&canonical_uri, &parsed, &profile, &secret, cancel_flag),
        "sftp" => sftp_list_dir(&canonical_uri, &parsed, &profile, &secret, cancel_flag),
        "smb" => smb_list_dir(&canonical_uri, &parsed, &profile, &secret, cancel_flag),
        other => Err(format!("Unsupported VFS protocol: {other}")),
    }
}

pub fn download_to_local(
    remote_uri: &str,
    local_dst: &Path,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (parsed, profile, secret) = resolve_profile_and_secret(remote_uri)?;
    if let Some(parent) = local_dst.parent() {
        fs::create_dir_all(parent)
            .map_err(|e| format!("Cannot create local parent folder {}: {e}", parent.display()))?;
    }
    match parsed.scheme.as_str() {
        "webdav" | "webdavs" => webdav_download(&parsed, &profile, &secret, local_dst, cancel_flag),
        "s3" => s3_download(&parsed, &profile, &secret, local_dst, cancel_flag),
        "ftp" | "ftps" => ftp_download(&parsed, &profile, &secret, local_dst, cancel_flag),
        "sftp" => sftp_download(&parsed, &profile, &secret, local_dst, cancel_flag),
        "smb" => smb_download(&parsed, &profile, &secret, local_dst, cancel_flag),
        other => Err(format!("Unsupported VFS protocol: {other}")),
    }
}

pub fn upload_from_local(
    local_src: &Path,
    remote_uri: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    if !local_src.exists() {
        return Err(format!("Local file does not exist: {}", local_src.display()));
    }
    let (parsed, profile, secret) = resolve_profile_and_secret(remote_uri)?;
    match parsed.scheme.as_str() {
        "webdav" | "webdavs" => webdav_upload(local_src, &parsed, &profile, &secret, cancel_flag),
        "s3" => s3_upload(local_src, &parsed, &profile, &secret, cancel_flag),
        "ftp" | "ftps" => ftp_upload(local_src, &parsed, &profile, &secret, cancel_flag),
        "sftp" => sftp_upload(local_src, &parsed, &profile, &secret, cancel_flag),
        "smb" => smb_upload(local_src, &parsed, &profile, &secret, cancel_flag),
        other => Err(format!("Unsupported VFS protocol: {other}")),
    }
}

pub fn mkdir_remote(remote_uri: &str, cancel_flag: Option<&AtomicBool>) -> Result<(), String> {
    let (parsed, profile, secret) = resolve_profile_and_secret(remote_uri)?;
    match parsed.scheme.as_str() {
        "webdav" | "webdavs" => webdav_mkdir(&parsed, &profile, &secret, cancel_flag),
        "s3" => s3_mkdir(&parsed, &profile, &secret, cancel_flag),
        "ftp" | "ftps" => ftp_mkdir(&parsed, &profile, &secret, cancel_flag),
        "sftp" => sftp_mkdir(&parsed, &profile, &secret, cancel_flag),
        "smb" => smb_mkdir(&parsed, &profile, &secret, cancel_flag),
        other => Err(format!("Unsupported VFS protocol: {other}")),
    }
}

pub fn delete_remote(
    remote_uri: &str,
    is_dir: Option<bool>,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (parsed, profile, secret) = resolve_profile_and_secret(remote_uri)?;
    match parsed.scheme.as_str() {
        "webdav" | "webdavs" => webdav_delete(&parsed, &profile, &secret, is_dir.unwrap_or(false), cancel_flag),
        "s3" => s3_delete(&parsed, &profile, &secret, is_dir, cancel_flag),
        "ftp" | "ftps" => ftp_delete(&parsed, &profile, &secret, is_dir, cancel_flag),
        "sftp" => sftp_delete(&parsed, &profile, &secret, is_dir, cancel_flag),
        "smb" => smb_delete(&parsed, &profile, &secret, cancel_flag),
        other => Err(format!("Unsupported VFS protocol: {other}")),
    }
}

pub fn rename_remote(
    src_uri: &str,
    dst_uri: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (src_parsed, profile, secret) = resolve_profile_and_secret(src_uri)?;
    let (dst_parsed, _, _) = resolve_profile_and_secret(dst_uri)?;
    if src_parsed.scheme != dst_parsed.scheme || src_parsed.profile_id != dst_parsed.profile_id {
        return Err("Cross-server move requires copy + delete".to_string());
    }
    match src_parsed.scheme.as_str() {
        "webdav" | "webdavs" => webdav_rename(&src_parsed, &dst_parsed, &profile, &secret, cancel_flag),
        "s3" => s3_rename(&src_parsed, &dst_parsed, &profile, &secret, cancel_flag),
        "ftp" | "ftps" => ftp_rename(&src_parsed, &dst_parsed, &profile, &secret, cancel_flag),
        "sftp" => sftp_rename(&src_parsed, &dst_parsed, &profile, &secret, cancel_flag),
        "smb" => smb_rename(&src_parsed, &dst_parsed, &profile, &secret),
        other => Err(format!("Unsupported VFS protocol: {other}")),
    }
}

pub fn download_to_temp_cache(remote_uri: &str, purpose: &str) -> VfsTempDownloadResult {
    let root = match private_vfs_temp_root() {
        Ok(r) => r,
        Err(e) => {
            return VfsTempDownloadResult {
                ok: false,
                local_path: String::new(),
                remote_uri: remote_uri.to_string(),
                size: 0,
                modified_sec: 0,
                message: e,
            };
        }
    };

    let clean_purpose: String = purpose
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
        .collect();
    let subdir = root.join(if clean_purpose.is_empty() {
        "cache"
    } else {
        &clean_purpose
    });
    if let Err(e) = fs::create_dir_all(&subdir) {
        return VfsTempDownloadResult {
            ok: false,
            local_path: String::new(),
            remote_uri: remote_uri.to_string(),
            size: 0,
            modified_sec: 0,
            message: format!("Failed to create cache subdir: {e}"),
        };
    }
    let _ = fs::set_permissions(&subdir, fs::Permissions::from_mode(0o700));

    let base_name = remote_item_name(remote_uri).unwrap_or_else(|| "remote_file".to_string());
    let mut hash: u64 = 0xcbf29ce484222325;
    for &b in remote_uri.as_bytes() {
        hash ^= b as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    let local_file = subdir.join(format!("{hash:016x}_{base_name}"));
    match download_to_local(remote_uri, &local_file, None) {
        Ok(()) => {
            let meta = fs::metadata(&local_file);
            let size = meta.as_ref().map(|m| m.len()).unwrap_or(0);
            let modified_sec = meta
                .ok()
                .and_then(|m| m.modified().ok())
                .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0);
            VfsTempDownloadResult {
                ok: true,
                local_path: local_file.to_string_lossy().into_owned(),
                remote_uri: remote_uri.to_string(),
                size,
                modified_sec,
                message: format!("Downloaded {base_name}"),
            }
        }
        Err(err) => VfsTempDownloadResult {
            ok: false,
            local_path: String::new(),
            remote_uri: remote_uri.to_string(),
            size: 0,
            modified_sec: 0,
            message: err,
        },
    }
}

// ============================================================================
// 1. WebDAV / WebDAVS Backend (RFC 4918 via libcurl)
// ============================================================================

fn webdav_base_http_url(parsed: &ParsedRemoteUri, profile: &VfsProfile) -> String {
    if !profile.endpoint.trim().is_empty() {
        return profile.endpoint.trim().trim_end_matches('/').to_string();
    }
    let host_trim = profile.host.trim().trim_end_matches('/');
    if host_trim.starts_with("http://") || host_trim.starts_with("https://") {
        return host_trim.to_string();
    }
    let http_scheme = if parsed.scheme == "webdavs" {
        "https"
    } else {
        "http"
    };
    if profile.port > 0 && !host_trim.contains(':') {
        format!("{http_scheme}://{host_trim}:{}", profile.port)
    } else {
        format!("{http_scheme}://{host_trim}")
    }
}

fn webdav_full_url(parsed: &ParsedRemoteUri, profile: &VfsProfile, trailing_slash: bool) -> String {
    let base = webdav_base_http_url(parsed, profile);
    let enc_path = percent_encode_path(&parsed.remote_path);
    if trailing_slash && !enc_path.ends_with('/') {
        format!("{base}{enc_path}/")
    } else {
        format!("{base}{enc_path}")
    }
}

fn webdav_base_path_prefix(parsed: &ParsedRemoteUri, profile: &VfsProfile) -> String {
    let base = webdav_base_http_url(parsed, profile);
    if let Some(idx) = base.find("://") {
        let rest = &base[idx + 3..];
        if let Some(slash) = rest.find('/') {
            return normalize_remote_path(&rest[slash..]);
        }
    }
    "/".to_string()
}

fn run_webdav_curl(
    extra_args: &[&str],
    url: &str,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
    timeout_secs: u64,
) -> Result<(u16, Vec<u8>), String> {
    let mut cmd = Command::new("/usr/bin/curl");
    cmd.arg("-sS")
        .arg("--connect-timeout")
        .arg("10")
        .arg("-w")
        .arg("\n__FERRO_HTTP__:%{http_code}");
    if profile.insecure_tls {
        cmd.arg("-k");
    }
    for a in extra_args {
        cmd.arg(a);
    }
    cmd.arg("--config").arg("-");

    let stdin_cfg = build_curl_stdin_config(url, &profile.username, secret);
    let out = run_command_with_cancel(
        cmd,
        Some(stdin_cfg.as_bytes()),
        cancel_flag,
        Duration::from_secs(timeout_secs),
    )?;
    if out.status_code != 0 {
        return Err(format!(
            "WebDAV curl error (exit {}): {}",
            out.status_code,
            out.stderr.trim()
        ));
    }
    split_http_code_trailer(&out.stdout)
}

fn split_http_code_trailer(raw: &[u8]) -> Result<(u16, Vec<u8>), String> {
    let marker = b"\n__FERRO_HTTP__:";
    if let Some(pos) = raw
        .windows(marker.len())
        .rposition(|w| w == marker)
    {
        let code_str = String::from_utf8_lossy(&raw[pos + marker.len()..]);
        let code: u16 = code_str.trim().parse().unwrap_or(0);
        return Ok((code, raw[..pos].to_vec()));
    }
    Ok((200, raw.to_vec()))
}

fn webdav_list_dir(
    canonical_uri: &str,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<Vec<DirEntry>, String> {
    let url = webdav_full_url(parsed, profile, true);
    let body_xml = r#"<?xml version="1.0" encoding="utf-8"?><D:propfind xmlns:D="DAV:"><D:prop><D:resourcetype/><D:getcontentlength/><D:getlastmodified/><D:displayname/></D:prop></D:propfind>"#;
    let (http_code, body) = run_webdav_curl(
        &[
            "-L",
            "-X",
            "PROPFIND",
            "-H",
            "Depth: 1",
            "-H",
            "Content-Type: application/xml; charset=utf-8",
            "--data-binary",
            body_xml,
        ],
        &url,
        profile,
        secret,
        cancel_flag,
        30,
    )?;

    if !(200..300).contains(&http_code) {
        let snippet = String::from_utf8_lossy(&body);
        return Err(format!(
            "WebDAV PROPFIND HTTP {http_code}: {}",
            snippet.chars().take(180).collect::<String>().trim()
        ));
    }

    let xml = String::from_utf8_lossy(&body);
    let base_prefix = webdav_base_path_prefix(parsed, profile);
    let expected_full_dir = if base_prefix == "/" {
        parsed.remote_path.clone()
    } else if parsed.remote_path == "/" {
        base_prefix.clone()
    } else {
        format!("{}{}", base_prefix, parsed.remote_path)
    };

    Ok(parse_webdav_multistatus(&xml, canonical_uri, &expected_full_dir))
}

pub fn parse_webdav_multistatus(
    xml: &str,
    parent_uri: &str,
    requested_server_dir: &str,
) -> Vec<DirEntry> {
    let mut out = Vec::new();
    let req_norm = normalize_remote_path(requested_server_dir);

    for resp_block in extract_xml_blocks(xml, "response") {
        let Some(raw_href) = extract_first_xml_text(resp_block, "href") else {
            continue;
        };
        let href_trimmed = xml_unescape(raw_href.trim());
        let path_part = if let Some(idx) = href_trimmed.find("://") {
            let rest = &href_trimmed[idx + 3..];
            match rest.find('/') {
                Some(slash) => &rest[slash..],
                None => "/",
            }
        } else {
            href_trimmed.as_str()
        };
        let href_ended_slash = path_part.len() > 1 && path_part.ends_with('/');
        let decoded_path = normalize_remote_path(&percent_decode(path_part));
        if decoded_path == req_norm {
            continue; // Skip self collection entry
        }

        let Some(name) = decoded_path.rsplit('/').find(|s| !s.is_empty()) else {
            continue;
        };
        if name == "." || name == ".." {
            continue;
        }

        let is_collection = contains_xml_tag(resp_block, "collection") || href_ended_slash;
        let size: u64 = extract_first_xml_text(resp_block, "getcontentlength")
            .and_then(|s| s.trim().parse().ok())
            .unwrap_or(0);
        let modified_sec = extract_first_xml_text(resp_block, "getlastmodified")
            .map(|s| parse_any_timestamp(s.trim()))
            .unwrap_or(0);

        out.push(make_vfs_dir_entry(
            parent_uri,
            name,
            is_collection,
            false,
            size,
            modified_sec,
            None,
        ));
    }
    out
}

fn webdav_download(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    local_dst: &Path,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let url = webdav_full_url(parsed, profile, false);
    let dst_str = local_dst.to_string_lossy().into_owned();
    let (code, _) = run_webdav_curl(
        &["-L", "-o", &dst_str],
        &url,
        profile,
        secret,
        cancel_flag,
        600,
    )?;
    if !(200..300).contains(&code) {
        let _ = fs::remove_file(local_dst);
        return Err(format!("WebDAV GET failed with HTTP {code}"));
    }
    Ok(())
}

fn webdav_upload(
    local_src: &Path,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let url = webdav_full_url(parsed, profile, false);
    let src_str = local_src.to_string_lossy().into_owned();
    let (code, body) = run_webdav_curl(
        &["-L", "-T", &src_str],
        &url,
        profile,
        secret,
        cancel_flag,
        600,
    )?;
    if !(200..300).contains(&code) {
        let msg = String::from_utf8_lossy(&body);
        return Err(format!(
            "WebDAV PUT failed with HTTP {code}: {}",
            msg.chars().take(160).collect::<String>().trim()
        ));
    }
    Ok(())
}

fn webdav_mkdir(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let url = webdav_full_url(parsed, profile, true);
    let (code, body) = run_webdav_curl(
        &["-X", "MKCOL"],
        &url,
        profile,
        secret,
        cancel_flag,
        30,
    )?;
    // 201 Created, 200 OK, or 405 Method Not Allowed (collection already exists)
    if (200..300).contains(&code) || code == 405 {
        Ok(())
    } else {
        let msg = String::from_utf8_lossy(&body);
        Err(format!(
            "WebDAV MKCOL HTTP {code}: {}",
            msg.chars().take(160).collect::<String>().trim()
        ))
    }
}

fn webdav_delete(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    is_dir: bool,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let url = webdav_full_url(parsed, profile, is_dir);
    let (code, body) = run_webdav_curl(
        &["-X", "DELETE"],
        &url,
        profile,
        secret,
        cancel_flag,
        60,
    )?;
    if (200..300).contains(&code) || code == 404 {
        Ok(())
    } else {
        let msg = String::from_utf8_lossy(&body);
        Err(format!(
            "WebDAV DELETE HTTP {code}: {}",
            msg.chars().take(160).collect::<String>().trim()
        ))
    }
}

fn webdav_rename(
    src_parsed: &ParsedRemoteUri,
    dst_parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let src_url = webdav_full_url(src_parsed, profile, false);
    let dst_url = webdav_full_url(dst_parsed, profile, false);
    let dest_header = format!("Destination: {dst_url}");
    let (code, body) = run_webdav_curl(
        &["-X", "MOVE", "-H", &dest_header, "-H", "Overwrite: T"],
        &src_url,
        profile,
        secret,
        cancel_flag,
        30,
    )?;
    if (200..300).contains(&code) {
        Ok(())
    } else {
        let msg = String::from_utf8_lossy(&body);
        Err(format!(
            "WebDAV MOVE HTTP {code}: {}",
            msg.chars().take(160).collect::<String>().trim()
        ))
    }
}

// ============================================================================
// 2. S3-Compatible Cloud Backend (AWS S3, Cloudflare R2, MinIO, Spaces, B2)
// ============================================================================

fn s3_region(profile: &VfsProfile) -> String {
    let r = profile.region.trim();
    if !r.is_empty() {
        return r.to_string();
    }
    if profile.host.contains("r2.cloudflarestorage.com")
        || profile.endpoint.contains("r2.cloudflarestorage.com")
    {
        return "auto".to_string();
    }
    "us-east-1".to_string()
}

fn s3_endpoint_base(profile: &VfsProfile) -> String {
    if !profile.endpoint.trim().is_empty() {
        return profile.endpoint.trim().trim_end_matches('/').to_string();
    }
    let host = profile.host.trim().trim_end_matches('/');
    if host.starts_with("http://") || host.starts_with("https://") {
        return host.to_string();
    }
    if !host.is_empty() && host != "s3.amazonaws.com" {
        if profile.port > 0 && !host.contains(':') {
            return format!("https://{host}:{}", profile.port);
        }
        return format!("https://{host}");
    }
    let reg = s3_region(profile);
    format!("https://s3.{reg}.amazonaws.com")
}

/// Splits `/bucket/sub/key` -> `Some(("bucket", "sub/key"))` or `/` -> `None`
fn split_s3_bucket_and_key(remote_path: &str) -> Option<(String, String)> {
    let trimmed = remote_path.trim_matches('/');
    if trimmed.is_empty() {
        return None;
    }
    match trimmed.find('/') {
        Some(slash) => Some((
            trimmed[..slash].to_string(),
            trimmed[slash + 1..].to_string(),
        )),
        None => Some((trimmed.to_string(), String::new())),
    }
}

fn run_s3_curl(
    extra_args: &[&str],
    url: &str,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
    timeout_secs: u64,
) -> Result<(u16, Vec<u8>), String> {
    let region = s3_region(profile);
    let sigv4 = format!("aws:amz:{region}:s3");

    let mut cmd = Command::new("/usr/bin/curl");
    cmd.arg("-sS")
        .arg("--connect-timeout")
        .arg("10")
        .arg("-w")
        .arg("\n__FERRO_HTTP__:%{http_code}");
    if profile.insecure_tls {
        cmd.arg("-k");
    }
    if !profile.username.is_empty() || !secret.is_empty() {
        cmd.arg("--aws-sigv4").arg(&sigv4);
    }
    for a in extra_args {
        cmd.arg(a);
    }
    cmd.arg("--config").arg("-");

    let stdin_cfg = build_curl_stdin_config(url, &profile.username, secret);
    let out = run_command_with_cancel(
        cmd,
        Some(stdin_cfg.as_bytes()),
        cancel_flag,
        Duration::from_secs(timeout_secs),
    )?;
    if out.status_code != 0 {
        return Err(format!(
            "S3 curl error (exit {}): {}",
            out.status_code,
            out.stderr.trim()
        ));
    }
    split_http_code_trailer(&out.stdout)
}

fn s3_list_dir(
    canonical_uri: &str,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<Vec<DirEntry>, String> {
    let endpoint = s3_endpoint_base(profile);
    let Some((bucket, prefix_raw)) = split_s3_bucket_and_key(&parsed.remote_path) else {
        // Root `/` lists all buckets accessible to the account
        let url = format!("{endpoint}/");
        let (code, body) = run_s3_curl(&[], &url, profile, secret, cancel_flag, 30)?;
        if !(200..300).contains(&code) {
            let xml = String::from_utf8_lossy(&body);
            let s3_msg = extract_first_xml_text(&xml, "Message").unwrap_or_else(|| xml.trim());
            return Err(format!("S3 ListBuckets HTTP {code}: {s3_msg}"));
        }
        let xml = String::from_utf8_lossy(&body);
        return Ok(parse_s3_buckets_xml(&xml, canonical_uri));
    };

    let prefix_with_slash = if prefix_raw.is_empty() {
        String::new()
    } else {
        format!("{}/", prefix_raw.trim_end_matches('/'))
    };

    let mut all_entries = Vec::new();
    let mut continuation_token: Option<String> = None;

    for _page in 0..10 {
        let mut query_parts = vec![
            ("delimiter", "/".to_string()),
            ("list-type", "2".to_string()),
        ];
        if let Some(ref tok) = continuation_token {
            query_parts.insert(0, ("continuation-token", tok.clone()));
        }
        if !prefix_with_slash.is_empty() {
            query_parts.push(("prefix", prefix_with_slash.clone()));
        }
        // Sort query parameters alphabetically for deterministic AWS SigV4 canonical query string
        query_parts.sort_by(|a, b| a.0.cmp(b.0));
        let qs: String = query_parts
            .iter()
            .map(|(k, v)| format!("{}={}", percent_encode_segment(k), percent_encode_segment(v)))
            .collect::<Vec<_>>()
            .join("&");

        let enc_bucket = percent_encode_segment(&bucket);
        let url = format!("{endpoint}/{enc_bucket}?{qs}");
        let (code, body) = run_s3_curl(&[], &url, profile, secret, cancel_flag, 30)?;
        if !(200..300).contains(&code) {
            let xml = String::from_utf8_lossy(&body);
            let s3_msg = extract_first_xml_text(&xml, "Message").unwrap_or_else(|| xml.trim());
            return Err(format!("S3 ListObjectsV2 HTTP {code}: {s3_msg}"));
        }
        let xml = String::from_utf8_lossy(&body);
        let (mut page_entries, next_tok) =
            parse_s3_list_objects_xml(&xml, canonical_uri, &prefix_with_slash);
        all_entries.append(&mut page_entries);
        if let Some(tok) = next_tok {
            if !tok.is_empty() {
                continuation_token = Some(tok);
                continue;
            }
        }
        break;
    }

    Ok(all_entries)
}

pub fn parse_s3_buckets_xml(xml: &str, parent_uri: &str) -> Vec<DirEntry> {
    let mut out = Vec::new();
    for b_block in extract_xml_blocks(xml, "Bucket") {
        let Some(raw_name) = extract_first_xml_text(b_block, "Name") else {
            continue;
        };
        let name = xml_unescape(raw_name.trim());
        if name.is_empty() {
            continue;
        }
        let mtime = extract_first_xml_text(b_block, "CreationDate")
            .map(|s| parse_any_timestamp(s.trim()))
            .unwrap_or(0);
        out.push(make_vfs_dir_entry(
            parent_uri,
            &name,
            true,
            false,
            0,
            mtime,
            None,
        ));
    }
    out
}

pub fn parse_s3_list_objects_xml(
    xml: &str,
    parent_uri: &str,
    prefix_with_slash: &str,
) -> (Vec<DirEntry>, Option<String>) {
    let mut out = Vec::new();
    let mut seen_dirs = std::collections::HashSet::new();

    for cp_block in extract_xml_blocks(xml, "CommonPrefixes") {
        let Some(raw_p) = extract_first_xml_text(cp_block, "Prefix") else {
            continue;
        };
        let p = xml_unescape(raw_p.trim());
        let rel = p.strip_prefix(prefix_with_slash).unwrap_or(&p);
        let dir_name = rel.trim_matches('/');
        if !dir_name.is_empty() && seen_dirs.insert(dir_name.to_string()) {
            out.push(make_vfs_dir_entry(
                parent_uri, dir_name, true, false, 0, 0, None,
            ));
        }
    }

    for c_block in extract_xml_blocks(xml, "Contents") {
        let Some(raw_key) = extract_first_xml_text(c_block, "Key") else {
            continue;
        };
        let key = xml_unescape(raw_key.trim());
        if key == prefix_with_slash {
            continue; // Folder marker object for current prefix
        }
        let rel = key.strip_prefix(prefix_with_slash).unwrap_or(&key);
        if rel.is_empty() {
            continue;
        }
        let is_folder_marker = rel.ends_with('/');
        let clean_name = rel.trim_end_matches('/');
        if clean_name.contains('/') || clean_name.is_empty() {
            continue;
        }
        let size: u64 = extract_first_xml_text(c_block, "Size")
            .and_then(|s| s.trim().parse().ok())
            .unwrap_or(0);
        let mtime = extract_first_xml_text(c_block, "LastModified")
            .map(|s| parse_any_timestamp(s.trim()))
            .unwrap_or(0);

        if is_folder_marker {
            if seen_dirs.insert(clean_name.to_string()) {
                out.push(make_vfs_dir_entry(
                    parent_uri, clean_name, true, false, 0, mtime, None,
                ));
            }
        } else {
            out.push(make_vfs_dir_entry(
                parent_uri, clean_name, false, false, size, mtime, None,
            ));
        }
    }

    let is_truncated = extract_first_xml_text(xml, "IsTruncated")
        .map(|s| s.trim().eq_ignore_ascii_case("true"))
        .unwrap_or(false);
    let next_tok = if is_truncated {
        extract_first_xml_text(xml, "NextContinuationToken").map(|s| xml_unescape(s.trim()))
    } else {
        None
    };

    (out, next_tok)
}

fn s3_object_url(parsed: &ParsedRemoteUri, profile: &VfsProfile, trailing_slash: bool) -> Result<String, String> {
    let (bucket, key) = split_s3_bucket_and_key(&parsed.remote_path)
        .ok_or_else(|| "S3 operation requires a bucket name in path (e.g. s3://profile/bucket/file)".to_string())?;
    if key.is_empty() && !trailing_slash {
        return Err("S3 object key cannot be empty".to_string());
    }
    let endpoint = s3_endpoint_base(profile);
    let enc_bucket = percent_encode_segment(&bucket);
    if key.is_empty() {
        return Ok(format!("{endpoint}/{enc_bucket}"));
    }
    let enc_key = percent_encode_path(&format!("/{key}"));
    if trailing_slash && !enc_key.ends_with('/') {
        Ok(format!("{endpoint}/{enc_bucket}{enc_key}/"))
    } else {
        Ok(format!("{endpoint}/{enc_bucket}{enc_key}"))
    }
}

fn s3_download(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    local_dst: &Path,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let url = s3_object_url(parsed, profile, false)?;
    let dst_str = local_dst.to_string_lossy().into_owned();
    let (code, _) = run_s3_curl(&["-L", "-o", &dst_str], &url, profile, secret, cancel_flag, 600)?;
    if !(200..300).contains(&code) {
        let _ = fs::remove_file(local_dst);
        return Err(format!("S3 GET failed with HTTP {code}"));
    }
    Ok(())
}

fn s3_upload(
    local_src: &Path,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let url = s3_object_url(parsed, profile, false)?;
    let src_str = local_src.to_string_lossy().into_owned();
    let (code, body) = run_s3_curl(
        &["-T", &src_str],
        &url,
        profile,
        secret,
        cancel_flag,
        600,
    )?;
    if !(200..300).contains(&code) {
        let xml = String::from_utf8_lossy(&body);
        let msg = extract_first_xml_text(&xml, "Message").unwrap_or_else(|| xml.trim());
        return Err(format!("S3 PUT failed with HTTP {code}: {msg}"));
    }
    Ok(())
}

fn s3_mkdir(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (bucket, key) = split_s3_bucket_and_key(&parsed.remote_path)
        .ok_or_else(|| "Folder name cannot be empty".to_string())?;
    let endpoint = s3_endpoint_base(profile);
    let enc_bucket = percent_encode_segment(&bucket);
    let url = if key.is_empty() {
        // Create bucket
        format!("{endpoint}/{enc_bucket}")
    } else {
        // Create 0-byte prefix placeholder object `<key>/`
        let enc_key = percent_encode_path(&format!("/{key}"));
        format!("{endpoint}/{enc_bucket}{enc_key}/")
    };
    let (code, body) = run_s3_curl(
        &["-X", "PUT", "-H", "Content-Length: 0", "--data-binary", ""],
        &url,
        profile,
        secret,
        cancel_flag,
        30,
    )?;
    if (200..300).contains(&code) {
        Ok(())
    } else {
        let xml = String::from_utf8_lossy(&body);
        let msg = extract_first_xml_text(&xml, "Message").unwrap_or_else(|| xml.trim());
        Err(format!("S3 MkDir HTTP {code}: {msg}"))
    }
}

fn s3_delete(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    is_dir: Option<bool>,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    if is_dir.unwrap_or(false) {
        let uri_str = parsed.to_uri_string();
        if let Ok(children) = s3_list_dir(&uri_str, parsed, profile, secret, cancel_flag) {
            for child in children {
                delete_remote(&child.full_path, Some(child.is_dir), cancel_flag)?;
            }
        }
        // Also delete trailing-slash folder placeholder if present
        if let Ok(folder_url) = s3_object_url(parsed, profile, true) {
            let _ = run_s3_curl(&["-X", "DELETE"], &folder_url, profile, secret, cancel_flag, 30);
        }
        return Ok(());
    }
    let url = s3_object_url(parsed, profile, false)?;
    let (code, body) = run_s3_curl(&["-X", "DELETE"], &url, profile, secret, cancel_flag, 30)?;
    if (200..300).contains(&code) || code == 404 {
        Ok(())
    } else {
        let xml = String::from_utf8_lossy(&body);
        let msg = extract_first_xml_text(&xml, "Message").unwrap_or_else(|| xml.trim());
        Err(format!("S3 DELETE HTTP {code}: {msg}"))
    }
}

fn s3_rename(
    src_parsed: &ParsedRemoteUri,
    dst_parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (src_bucket, src_key) = split_s3_bucket_and_key(&src_parsed.remote_path)
        .ok_or_else(|| "Cannot rename S3 root".to_string())?;
    if src_key.is_empty() {
        return Err("Cannot rename an S3 bucket directly".to_string());
    }
    let dst_url = s3_object_url(dst_parsed, profile, false)?;
    let copy_src_hdr = format!(
        "x-amz-copy-source: /{}/{}",
        percent_encode_segment(&src_bucket),
        percent_encode_path(&format!("/{src_key}")).trim_start_matches('/')
    );
    let (code, body) = run_s3_curl(
        &["-X", "PUT", "-H", &copy_src_hdr, "-H", "Content-Length: 0"],
        &dst_url,
        profile,
        secret,
        cancel_flag,
        60,
    )?;
    if !(200..300).contains(&code) {
        let xml = String::from_utf8_lossy(&body);
        let msg = extract_first_xml_text(&xml, "Message").unwrap_or_else(|| xml.trim());
        return Err(format!("S3 CopyObject HTTP {code}: {msg}"));
    }
    s3_delete(src_parsed, profile, secret, Some(false), cancel_flag)
}

// ============================================================================
// 3. FTP / FTPS Backend (RFC 959 / RFC 3659 MLSD / RFC 4217 via libcurl)
// ============================================================================

fn ftp_root_url(parsed: &ParsedRemoteUri, profile: &VfsProfile) -> (String, bool) {
    let host = profile.host.trim();
    let is_ftps = parsed.scheme == "ftps";
    let implicit_tls = is_ftps && profile.port == 990;
    let url_scheme = if implicit_tls { "ftps" } else { "ftp" };
    let url = if profile.port > 0 {
        format!("{url_scheme}://{host}:{}", profile.port)
    } else {
        format!("{url_scheme}://{host}")
    };
    (url, is_ftps && !implicit_tls)
}

fn run_ftp_curl(
    extra_args: &[&str],
    url: &str,
    explicit_ssl_reqd: bool,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
    timeout_secs: u64,
) -> Result<Vec<u8>, String> {
    let mut cmd = Command::new("/usr/bin/curl");
    cmd.arg("-sS")
        .arg("--fail")
        .arg("--connect-timeout")
        .arg("10")
        .arg("--ftp-pasv");
    if explicit_ssl_reqd {
        cmd.arg("--ssl-reqd");
    }
    if profile.insecure_tls {
        cmd.arg("-k");
    }
    for a in extra_args {
        cmd.arg(a);
    }
    cmd.arg("--config").arg("-");

    let user = if profile.username.trim().is_empty() {
        "anonymous"
    } else {
        profile.username.trim()
    };
    let pass = if profile.username.trim().is_empty() && secret.is_empty() {
        "ferropane@local"
    } else {
        secret
    };
    let stdin_cfg = build_curl_stdin_config(url, user, pass);
    let out = run_command_with_cancel(
        cmd,
        Some(stdin_cfg.as_bytes()),
        cancel_flag,
        Duration::from_secs(timeout_secs),
    )?;
    if out.status_code != 0 {
        return Err(format!(
            "FTP error (exit {}): {}",
            out.status_code,
            out.stderr.trim()
        ));
    }
    Ok(out.stdout)
}

fn ftp_list_dir(
    canonical_uri: &str,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<Vec<DirEntry>, String> {
    let (base, explicit_tls) = ftp_root_url(parsed, profile);
    let enc_path = percent_encode_path(&parsed.remote_path);
    let dir_url = if enc_path.ends_with('/') {
        format!("{base}{enc_path}")
    } else {
        format!("{base}{enc_path}/")
    };

    // Prefer RFC 3659 MLSD when supported by server; fall back cleanly to LIST
    if let Ok(mlsd_bytes) = run_ftp_curl(
        &["-X", "MLSD"],
        &dir_url,
        explicit_tls,
        profile,
        secret,
        cancel_flag,
        20,
    ) {
        let text = String::from_utf8_lossy(&mlsd_bytes);
        if let Some(entries) = try_parse_ftp_mlsd(&text, canonical_uri) {
            return Ok(entries);
        }
    }

    let list_bytes = run_ftp_curl(
        &[],
        &dir_url,
        explicit_tls,
        profile,
        secret,
        cancel_flag,
        30,
    )?;
    let text = String::from_utf8_lossy(&list_bytes);
    Ok(parse_posix_or_dos_listing(&text, canonical_uri))
}

pub fn try_parse_ftp_mlsd(text: &str, parent_uri: &str) -> Option<Vec<DirEntry>> {
    let mut out = Vec::new();
    let mut saw_mlsd_fact = false;
    for raw_line in text.lines() {
        let line = raw_line.trim_end_matches('\r');
        if line.trim().is_empty() {
            continue;
        }
        let Some((facts_str, name_part)) = line.split_once(' ') else {
            return None;
        };
        if !facts_str.contains('=') {
            return None;
        }
        saw_mlsd_fact = true;
        let name = name_part.trim_start_matches(' ');
        if name.is_empty() || name == "." || name == ".." {
            continue;
        }
        let mut is_dir = false;
        let mut is_symlink = false;
        let mut is_self_or_parent = false;
        let mut size: u64 = 0;
        let mut mtime: i64 = 0;
        let mut mode_opt: Option<u32> = None;

        for fact in facts_str.split(';') {
            if fact.is_empty() {
                continue;
            }
            if let Some((k, v)) = fact.split_once('=') {
                match k.to_ascii_lowercase().as_str() {
                    "type" => {
                        let vl = v.to_ascii_lowercase();
                        if vl == "cdir" || vl == "pdir" {
                            is_self_or_parent = true;
                        } else if vl == "dir" {
                            is_dir = true;
                        } else if vl.starts_with("os.unix=slink") || vl == "symlink" {
                            is_symlink = true;
                        }
                    }
                    "size" | "sizd" => {
                        size = v.parse().unwrap_or(0);
                    }
                    "modify" => {
                        mtime = parse_ftp_modify_timestamp(v);
                    }
                    "unix.mode" => {
                        if let Ok(m) = u32::from_str_radix(v.trim_start_matches('0'), 8) {
                            mode_opt = Some(m);
                        }
                    }
                    _ => {}
                }
            }
        }
        if is_self_or_parent {
            continue;
        }
        let perms = mode_opt.map(|m| format_mode(m, is_dir, is_symlink));
        out.push(make_vfs_dir_entry(
            parent_uri, name, is_dir, is_symlink, size, mtime, perms,
        ));
    }
    if saw_mlsd_fact || text.trim().is_empty() {
        Some(out)
    } else {
        None
    }
}

fn ftp_download(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    local_dst: &Path,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (base, explicit_tls) = ftp_root_url(parsed, profile);
    let url = format!("{base}{}", percent_encode_path(&parsed.remote_path));
    let dst_str = local_dst.to_string_lossy().into_owned();
    run_ftp_curl(
        &["-o", &dst_str],
        &url,
        explicit_tls,
        profile,
        secret,
        cancel_flag,
        600,
    )?;
    Ok(())
}

fn ftp_upload(
    local_src: &Path,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (base, explicit_tls) = ftp_root_url(parsed, profile);
    let url = format!("{base}{}", percent_encode_path(&parsed.remote_path));
    let src_str = local_src.to_string_lossy().into_owned();
    run_ftp_curl(
        &["--ftp-create-dirs", "-T", &src_str],
        &url,
        explicit_tls,
        profile,
        secret,
        cancel_flag,
        600,
    )?;
    Ok(())
}

fn ftp_mkdir(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (base, explicit_tls) = ftp_root_url(parsed, profile);
    let root_url = format!("{base}/");
    let mkd_cmd = format!("MKD {}", parsed.remote_path);
    run_ftp_curl(
        &["-Q", &mkd_cmd, "--nobody"],
        &root_url,
        explicit_tls,
        profile,
        secret,
        cancel_flag,
        30,
    )?;
    Ok(())
}

fn ftp_delete(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    is_dir: Option<bool>,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (base, explicit_tls) = ftp_root_url(parsed, profile);
    let root_url = format!("{base}/");
    if is_dir.unwrap_or(false) {
        let uri_str = parsed.to_uri_string();
        if let Ok(children) = ftp_list_dir(&uri_str, parsed, profile, secret, cancel_flag) {
            for child in children {
                delete_remote(&child.full_path, Some(child.is_dir), cancel_flag)?;
            }
        }
        let rmd_cmd = format!("RMD {}", parsed.remote_path);
        run_ftp_curl(
            &["-Q", &rmd_cmd, "--nobody"],
            &root_url,
            explicit_tls,
            profile,
            secret,
            cancel_flag,
            30,
        )?;
    } else {
        let dele_cmd = format!("DELE {}", parsed.remote_path);
        if run_ftp_curl(
            &["-Q", &dele_cmd, "--nobody"],
            &root_url,
            explicit_tls,
            profile,
            secret,
            cancel_flag,
            30,
        )
        .is_err()
            && is_dir.is_none()
        {
            return ftp_delete(parsed, profile, secret, Some(true), cancel_flag);
        }
    }
    Ok(())
}

fn ftp_rename(
    src_parsed: &ParsedRemoteUri,
    dst_parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let (base, explicit_tls) = ftp_root_url(src_parsed, profile);
    let root_url = format!("{base}/");
    let rnfr = format!("RNFR {}", src_parsed.remote_path);
    let rnto = format!("RNTO {}", dst_parsed.remote_path);
    run_ftp_curl(
        &["-Q", &rnfr, "-Q", &rnto, "--nobody"],
        &root_url,
        explicit_tls,
        profile,
        secret,
        cancel_flag,
        30,
    )?;
    Ok(())
}

// ============================================================================
// 4. SFTP Backend (OpenSSH Multiplexed sftp -b - with Keychain SSH_ASKPASS)
// ============================================================================

struct EphemeralAskPass {
    path: PathBuf,
}

impl EphemeralAskPass {
    fn create() -> Result<Self, String> {
        let root = private_vfs_temp_root()?;
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let script_path = root.join(format!("askpass_{}_{}.sh", std::process::id(), nanos));
        let mut f = File::create(&script_path)
            .map_err(|e| format!("Failed to create SSH_ASKPASS helper: {e}"))?;
        f.write_all(b"#!/bin/sh\nprintf '%s\\n' \"$FERROPANE_SSH_SECRET\"\n")
            .map_err(|e| format!("Failed to write SSH_ASKPASS helper: {e}"))?;
        f.flush().ok();
        drop(f);
        fs::set_permissions(&script_path, fs::Permissions::from_mode(0o700))
            .map_err(|e| format!("Failed to chmod SSH_ASKPASS helper: {e}"))?;
        Ok(Self { path: script_path })
    }
}

impl Drop for EphemeralAskPass {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

fn escape_sftp_batch_arg(path: &str) -> String {
    let mut out = String::with_capacity(path.len() + 2);
    out.push('"');
    for ch in path.chars() {
        if ch == '\\' || ch == '"' {
            out.push('\\');
        }
        out.push(ch);
    }
    out.push('"');
    out
}

fn expand_tilde(path: &str) -> String {
    if let Some(rest) = path.strip_prefix("~/") {
        if let Ok(home) = std::env::var("HOME") {
            return format!("{home}/{rest}");
        }
    }
    path.to_string()
}

fn run_sftp_batch(
    batch_script: &str,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
    timeout_secs: u64,
) -> Result<String, String> {
    let host = profile.host.trim();
    if host.is_empty() {
        return Err("SFTP host cannot be empty".to_string());
    }

    let uid = unsafe { libc::geteuid() };
    let ctl_path = format!("/tmp/ferropane_cm_{uid}_%C");

    let mut cmd = Command::new("/usr/bin/sftp");
    cmd.arg("-q")
        .arg("-b")
        .arg("-")
        .arg("-o")
        .arg("ControlMaster=auto")
        .arg("-o")
        .arg(format!("ControlPath={ctl_path}"))
        .arg("-o")
        .arg("ControlPersist=120")
        .arg("-o")
        .arg("ConnectTimeout=10")
        .arg("-o")
        .arg("ServerAliveInterval=30")
        .arg("-o")
        .arg("StrictHostKeyChecking=accept-new");

    if profile.port > 0 {
        cmd.arg("-P").arg(profile.port.to_string());
    }
    if !profile.ssh_key_path.trim().is_empty() {
        cmd.arg("-i").arg(expand_tilde(profile.ssh_key_path.trim()));
    }

    let _askpass_guard = if secret.is_empty() {
        cmd.arg("-o").arg("BatchMode=yes");
        None
    } else {
        let guard = EphemeralAskPass::create()?;
        cmd.arg("-o").arg("BatchMode=no");
        cmd.arg("-o")
            .arg("PreferredAuthentications=publickey,keyboard-interactive,password");
        cmd.env("SSH_ASKPASS", &guard.path);
        cmd.env("SSH_ASKPASS_REQUIRE", "force");
        cmd.env("DISPLAY", "ferropane:0");
        cmd.env("FERROPANE_SSH_SECRET", secret);
        Some(guard)
    };

    let target = if profile.username.trim().is_empty() {
        host.to_string()
    } else {
        format!("{}@{host}", profile.username.trim())
    };
    cmd.arg(&target);

    let out = run_command_with_cancel(
        cmd,
        Some(batch_script.as_bytes()),
        cancel_flag,
        Duration::from_secs(timeout_secs),
    )?;
    if out.status_code != 0 {
        let err = out.stderr.trim();
        let out_txt = String::from_utf8_lossy(&out.stdout);
        return Err(format!(
            "SFTP error: {}",
            if !err.is_empty() {
                err.to_string()
            } else {
                out_txt.trim().to_string()
            }
        ));
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

fn sftp_list_dir(
    canonical_uri: &str,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<Vec<DirEntry>, String> {
    let batch = format!("ls -la {}\n", escape_sftp_batch_arg(&parsed.remote_path));
    let output = run_sftp_batch(&batch, profile, secret, cancel_flag, 30)?;
    Ok(parse_posix_or_dos_listing(&output, canonical_uri))
}

fn sftp_download(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    local_dst: &Path,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let batch = format!(
        "get -p {} {}\n",
        escape_sftp_batch_arg(&parsed.remote_path),
        escape_sftp_batch_arg(&local_dst.to_string_lossy())
    );
    run_sftp_batch(&batch, profile, secret, cancel_flag, 600)?;
    Ok(())
}

fn sftp_upload(
    local_src: &Path,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let batch = format!(
        "put -p {} {}\n",
        escape_sftp_batch_arg(&local_src.to_string_lossy()),
        escape_sftp_batch_arg(&parsed.remote_path)
    );
    run_sftp_batch(&batch, profile, secret, cancel_flag, 600)?;
    Ok(())
}

fn sftp_mkdir(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let batch = format!("mkdir {}\n", escape_sftp_batch_arg(&parsed.remote_path));
    run_sftp_batch(&batch, profile, secret, cancel_flag, 30)?;
    Ok(())
}

fn sftp_delete(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    is_dir: Option<bool>,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    if is_dir.unwrap_or(false) {
        let uri_str = parsed.to_uri_string();
        if let Ok(children) = sftp_list_dir(&uri_str, parsed, profile, secret, cancel_flag) {
            for child in children {
                delete_remote(&child.full_path, Some(child.is_dir), cancel_flag)?;
            }
        }
        let batch = format!("rmdir {}\n", escape_sftp_batch_arg(&parsed.remote_path));
        run_sftp_batch(&batch, profile, secret, cancel_flag, 30)?;
    } else {
        let batch = format!("rm {}\n", escape_sftp_batch_arg(&parsed.remote_path));
        if run_sftp_batch(&batch, profile, secret, cancel_flag, 30).is_err() && is_dir.is_none() {
            return sftp_delete(parsed, profile, secret, Some(true), cancel_flag);
        }
    }
    Ok(())
}

fn sftp_rename(
    src_parsed: &ParsedRemoteUri,
    dst_parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    let batch = format!(
        "rename {} {}\n",
        escape_sftp_batch_arg(&src_parsed.remote_path),
        escape_sftp_batch_arg(&dst_parsed.remote_path)
    );
    run_sftp_batch(&batch, profile, secret, cancel_flag, 30)?;
    Ok(())
}

// ============================================================================
// 5. SMB Backend (macOS Mounted smbfs /Volumes/<share> + libcurl SMB wire)
// ============================================================================

fn resolve_smb_local_path(parsed: &ParsedRemoteUri, profile: &VfsProfile) -> Option<PathBuf> {
    // 1. If profile.endpoint points to a local mounted SMB volume root (set by macOS NetFS mount)
    let ep = profile.endpoint.trim();
    if !ep.is_empty() && ep.starts_with('/') && Path::new(ep).exists() {
        let rel = parsed.remote_path.trim_start_matches('/');
        // If remote_path starts with the share name that matches endpoint's basename, strip share prefix
        let mount_base = Path::new(ep);
        if let Some(mount_name) = mount_base.file_name().and_then(|n| n.to_str()) {
            if rel == mount_name {
                return Some(mount_base.to_path_buf());
            }
            if let Some(after_share) = rel.strip_prefix(&format!("{mount_name}/")) {
                return Some(mount_base.join(after_share));
            }
        }
        return Some(if rel.is_empty() {
            mount_base.to_path_buf()
        } else {
            mount_base.join(rel)
        });
    }

    // 2. Check /Volumes/<share> when remote_path is `/<share>[/<subpath>]` or initial_path has share
    let trimmed = parsed.remote_path.trim_matches('/');
    if !trimmed.is_empty() {
        let (share, sub) = match trimmed.find('/') {
            Some(idx) => (&trimmed[..idx], &trimmed[idx + 1..]),
            None => (trimmed, ""),
        };
        let vol_share = Path::new("/Volumes").join(share);
        if vol_share.is_dir() {
            return Some(if sub.is_empty() {
                vol_share
            } else {
                vol_share.join(sub)
            });
        }
    }
    None
}

fn smb_wire_url(parsed: &ParsedRemoteUri, profile: &VfsProfile) -> String {
    let host = profile.host.trim();
    let enc_path = percent_encode_path(&parsed.remote_path);
    if profile.port > 0 {
        format!("smb://{host}:{}{enc_path}", profile.port)
    } else {
        format!("smb://{host}{enc_path}")
    }
}

fn smb_list_dir(
    canonical_uri: &str,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    _secret: &str,
    _cancel_flag: Option<&AtomicBool>,
) -> Result<Vec<DirEntry>, String> {
    if let Some(local_mount_path) = resolve_smb_local_path(parsed, profile) {
        let rd = fs::read_dir(&local_mount_path).map_err(|e| {
            format!(
                "Cannot read SMB share path {}: {e}",
                local_mount_path.display()
            )
        })?;
        let mut out = Vec::new();
        for item in rd.flatten() {
            let name = item.file_name().to_string_lossy().into_owned();
            if name.is_empty() || name == "." || name == ".." {
                continue;
            }
            let p = item.path();
            let sym = fs::symlink_metadata(&p);
            let is_symlink = sym.as_ref().map(|m| m.file_type().is_symlink()).unwrap_or(false);
            let meta = fs::metadata(&p).or(sym);
            let (is_dir, size, mtime, perms) = match meta {
                Ok(m) => {
                    let is_d = m.is_dir();
                    let sz = if is_d { 0 } else { m.len() };
                    let mt = m
                        .modified()
                        .ok()
                        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                        .map(|d| d.as_secs() as i64)
                        .unwrap_or(0);
                    (is_d, sz, mt, Some(format_mode(m.mode(), is_d, is_symlink)))
                }
                Err(_) => (false, 0, 0, None),
            };
            out.push(make_vfs_dir_entry(
                canonical_uri,
                &name,
                is_dir,
                is_symlink,
                size,
                mtime,
                perms,
            ));
        }
        return Ok(out);
    }

    Err(format!(
        "SMB share {} is not mounted yet — click 'Mount & Open SMB Share' in Remote Connections to mount via macOS NetFS",
        smb_wire_url(parsed, profile)
    ))
}

fn smb_download(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    local_dst: &Path,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    if let Some(src_path) = resolve_smb_local_path(parsed, profile) {
        fs::copy(&src_path, local_dst)
            .map_err(|e| format!("SMB copy failed from {}: {e}", src_path.display()))?;
        return Ok(());
    }
    let url = smb_wire_url(parsed, profile);
    let dst_str = local_dst.to_string_lossy().into_owned();
    let mut cmd = Command::new("/usr/bin/curl");
    cmd.arg("-sS")
        .arg("--fail")
        .arg("--connect-timeout")
        .arg("10")
        .arg("-o")
        .arg(&dst_str)
        .arg("--config")
        .arg("-");
    let stdin_cfg = build_curl_stdin_config(&url, &profile.username, secret);
    let out = run_command_with_cancel(
        cmd,
        Some(stdin_cfg.as_bytes()),
        cancel_flag,
        Duration::from_secs(600),
    )?;
    if out.status_code != 0 {
        return Err(format!("SMB download failed: {}", out.stderr.trim()));
    }
    Ok(())
}

fn smb_upload(
    local_src: &Path,
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    secret: &str,
    cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    if let Some(dst_path) = resolve_smb_local_path(parsed, profile) {
        if let Some(parent) = dst_path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        fs::copy(local_src, &dst_path)
            .map_err(|e| format!("SMB upload failed to {}: {e}", dst_path.display()))?;
        return Ok(());
    }
    let url = smb_wire_url(parsed, profile);
    let src_str = local_src.to_string_lossy().into_owned();
    let mut cmd = Command::new("/usr/bin/curl");
    cmd.arg("-sS")
        .arg("--fail")
        .arg("--connect-timeout")
        .arg("10")
        .arg("-T")
        .arg(&src_str)
        .arg("--config")
        .arg("-");
    let stdin_cfg = build_curl_stdin_config(&url, &profile.username, secret);
    let out = run_command_with_cancel(
        cmd,
        Some(stdin_cfg.as_bytes()),
        cancel_flag,
        Duration::from_secs(600),
    )?;
    if out.status_code != 0 {
        return Err(format!("SMB upload failed: {}", out.stderr.trim()));
    }
    Ok(())
}

fn smb_mkdir(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    _secret: &str,
    _cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    if let Some(dst_path) = resolve_smb_local_path(parsed, profile) {
        fs::create_dir_all(&dst_path)
            .map_err(|e| format!("SMB mkdir failed at {}: {e}", dst_path.display()))?;
        return Ok(());
    }
    Err("SMB share must be mounted via macOS NetFS to create directories".to_string())
}

fn smb_delete(
    parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    _secret: &str,
    _cancel_flag: Option<&AtomicBool>,
) -> Result<(), String> {
    if let Some(target) = resolve_smb_local_path(parsed, profile) {
        let res = if target.is_dir() {
            fs::remove_dir_all(&target)
        } else {
            fs::remove_file(&target)
        };
        return res.map_err(|e| format!("SMB delete failed at {}: {e}", target.display()));
    }
    Err("SMB share must be mounted via macOS NetFS to delete items".to_string())
}

fn smb_rename(
    src_parsed: &ParsedRemoteUri,
    dst_parsed: &ParsedRemoteUri,
    profile: &VfsProfile,
    _secret: &str,
) -> Result<(), String> {
    if let (Some(src), Some(dst)) = (
        resolve_smb_local_path(src_parsed, profile),
        resolve_smb_local_path(dst_parsed, profile),
    ) {
        return fs::rename(&src, &dst)
            .map_err(|e| format!("SMB rename failed ({} -> {}): {e}", src.display(), dst.display()));
    }
    Err("SMB share must be mounted via macOS NetFS to rename items".to_string())
}

// ============================================================================
// Cross-VFS Recursive Copy / Move / Conflict Check
// ============================================================================

pub fn check_vfs_conflicts(sources: &[String], dest_dir: &str) -> ConflictCheckResult {
    let mut existing_map: HashMap<String, (bool, u64, i64, String)> = HashMap::new();
    if is_remote_uri(dest_dir) {
        if let Ok(entries) = list_dir(dest_dir, None) {
            for e in entries {
                existing_map.insert(
                    e.name.clone(),
                    (e.is_dir, e.size, e.modified_sec, e.full_path),
                );
            }
        }
    } else {
        let dst_path = Path::new(dest_dir);
        if let Ok(rd) = fs::read_dir(dst_path) {
            for item in rd.flatten() {
                let name = item.file_name().to_string_lossy().into_owned();
                if let Ok(m) = fs::symlink_metadata(item.path()) {
                    let is_d = m.is_dir();
                    let sz = if is_d { 0 } else { m.len() };
                    let mt = m
                        .modified()
                        .ok()
                        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                        .map(|d| d.as_secs() as i64)
                        .unwrap_or(0);
                    existing_map.insert(
                        name,
                        (is_d, sz, mt, item.path().to_string_lossy().into_owned()),
                    );
                }
            }
        }
    }

    let mut items = Vec::new();
    let mut total_bytes = 0u64;
    for src in sources {
        let Some(name) = remote_item_name(src) else {
            continue;
        };
        let (src_is_dir, src_sz, src_mt) = if is_remote_uri(src) {
            (false, 0u64, 0i64)
        } else if let Ok(m) = fs::symlink_metadata(src) {
            let is_d = m.is_dir();
            let sz = if is_d { 0 } else { m.len() };
            total_bytes = total_bytes.saturating_add(sz);
            let mt = m
                .modified()
                .ok()
                .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0);
            (is_d, sz, mt)
        } else {
            (false, 0, 0)
        };

        if let Some((dst_is_dir, dst_sz, dst_mt, dst_full)) = existing_map.get(&name) {
            if src == dst_full {
                continue;
            }
            items.push(FileConflictItem {
                src_path: src.clone(),
                dst_path: dst_full.clone(),
                name,
                is_dir: src_is_dir || *dst_is_dir,
                src_size: src_sz,
                dst_size: *dst_sz,
                src_modified: src_mt,
                dst_modified: *dst_mt,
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

fn auto_rename_name(existing_names: &std::collections::HashSet<String>, orig_name: &str, is_dir: bool) -> String {
    let (stem, ext) = if is_dir {
        (orig_name.to_string(), String::new())
    } else {
        let (s, e) = split_stem_ext(orig_name);
        if e.is_empty() {
            (s, String::new())
        } else {
            (s, format!(".{e}"))
        }
    };
    let first = format!("{stem} copy{ext}");
    if !existing_names.contains(&first) {
        return first;
    }
    for n in 2..10_000 {
        let cand = format!("{stem} copy {n}{ext}");
        if !existing_names.contains(&cand) {
            return cand;
        }
    }
    first
}

pub fn copy_vfs_items(
    sources: &[String],
    dest_dir: &str,
    policy: OverwritePolicy,
    cancel_flag: Option<&AtomicBool>,
    progress_cb: Option<&dyn Fn(&str, usize, u64)>,
) -> FileOpResult {
    let dst_is_remote = is_remote_uri(dest_dir);
    if !dst_is_remote {
        if let Err(e) = fs::create_dir_all(dest_dir) {
            return FileOpResult {
                ok: false,
                processed_count: 0,
                skipped_count: 0,
                message: format!("Cannot create local destination {dest_dir}: {e}"),
            };
        }
    }

    // Snapshot destination entries for Skip / OverwriteOlder / AutoRename checks
    let mut dst_existing: HashMap<String, (bool, i64)> = HashMap::new();
    if dst_is_remote {
        if let Ok(entries) = list_dir(dest_dir, cancel_flag) {
            for e in entries {
                dst_existing.insert(e.name, (e.is_dir, e.modified_sec));
            }
        }
    } else if let Ok(rd) = fs::read_dir(dest_dir) {
        for item in rd.flatten() {
            let name = item.file_name().to_string_lossy().into_owned();
            if let Ok(m) = fs::symlink_metadata(item.path()) {
                let mt = m
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_secs() as i64)
                    .unwrap_or(0);
                dst_existing.insert(name, (m.is_dir(), mt));
            }
        }
    }

    let mut processed = 0usize;
    let mut skipped = 0usize;
    let mut done_bytes = 0u64;

    for src in sources {
        if let Some(flag) = cancel_flag {
            if flag.load(Ordering::Relaxed) {
                return FileOpResult {
                    ok: false,
                    processed_count: processed,
                    skipped_count: skipped,
                    message: "Transfer cancelled".to_string(),
                };
            }
        }

        let Some(orig_name) = remote_item_name(src) else {
            continue;
        };
        let src_is_remote = is_remote_uri(src);
        let (src_is_dir, src_mtime) = inspect_vfs_or_local_kind(src, cancel_flag);

        let mut target_name = orig_name.clone();
        if let Some(&(_dst_dir, dst_mtime)) = dst_existing.get(&orig_name) {
            match policy {
                OverwritePolicy::Overwrite => {}
                OverwritePolicy::Skip => {
                    skipped += 1;
                    continue;
                }
                OverwritePolicy::OverwriteOlder => {
                    if src_mtime > 0 && dst_mtime > 0 && src_mtime <= dst_mtime {
                        skipped += 1;
                        continue;
                    }
                }
                OverwritePolicy::AutoRename => {
                    let names: std::collections::HashSet<String> =
                        dst_existing.keys().cloned().collect();
                    target_name = auto_rename_name(&names, &orig_name, src_is_dir);
                }
            }
        }

        if let Some(cb) = progress_cb {
            cb(&target_name, processed, done_bytes);
        }

        let target_loc = if dst_is_remote {
            join_remote_uri(dest_dir, &target_name).unwrap_or_else(|| format!("{dest_dir}/{target_name}"))
        } else {
            Path::new(dest_dir)
                .join(&target_name)
                .to_string_lossy()
                .into_owned()
        };

        let res = transfer_single_tree(
            src,
            src_is_remote,
            src_is_dir,
            &target_loc,
            dst_is_remote,
            cancel_flag,
            &mut processed,
            &mut done_bytes,
            progress_cb,
        );
        if let Err(err) = res {
            return FileOpResult {
                ok: false,
                processed_count: processed,
                skipped_count: skipped,
                message: err,
            };
        }
        dst_existing.insert(target_name, (src_is_dir, src_mtime));
    }

    let msg = if skipped > 0 {
        format!("Transferred {processed} item(s), skipped {skipped} existing")
    } else {
        format!("Transferred {processed} item(s)")
    };

    FileOpResult {
        ok: true,
        processed_count: processed,
        skipped_count: skipped,
        message: msg,
    }
}

fn inspect_vfs_or_local_kind(loc: &str, cancel_flag: Option<&AtomicBool>) -> (bool, i64) {
    if !is_remote_uri(loc) {
        if let Ok(m) = fs::symlink_metadata(loc) {
            let mt = m
                .modified()
                .ok()
                .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0);
            return (m.is_dir(), mt);
        }
        return (false, 0);
    }

    // Check parent listing first to inspect exact DirEntry metadata without extra ambiguity
    if let (Some(parent), Some(name)) = (parent_remote_uri(loc), remote_item_name(loc)) {
        if let Ok(siblings) = list_dir(&parent, cancel_flag) {
            if let Some(found) = siblings.into_iter().find(|e| e.name == name) {
                return (found.is_dir, found.modified_sec);
            }
        }
    }
    (false, 0)
}

#[allow(clippy::too_many_arguments)]
fn transfer_single_tree(
    src: &str,
    src_is_remote: bool,
    src_is_dir: bool,
    dst: &str,
    dst_is_remote: bool,
    cancel_flag: Option<&AtomicBool>,
    processed: &mut usize,
    done_bytes: &mut u64,
    progress_cb: Option<&dyn Fn(&str, usize, u64)>,
) -> Result<(), String> {
    if let Some(flag) = cancel_flag {
        if flag.load(Ordering::Relaxed) {
            return Err("Transfer cancelled".to_string());
        }
    }

    if src_is_dir {
        if dst_is_remote {
            mkdir_remote(dst, cancel_flag)?;
        } else {
            fs::create_dir_all(dst)
                .map_err(|e| format!("Failed to create folder {dst}: {e}"))?;
        }
        *processed += 1;

        if src_is_remote {
            let children = list_dir(src, cancel_flag)?;
            for child in children {
                let child_dst = if dst_is_remote {
                    join_remote_uri(dst, &child.name)
                        .unwrap_or_else(|| format!("{dst}/{}", child.name))
                } else {
                    Path::new(dst)
                        .join(&child.name)
                        .to_string_lossy()
                        .into_owned()
                };
                transfer_single_tree(
                    &child.full_path,
                    true,
                    child.is_dir,
                    &child_dst,
                    dst_is_remote,
                    cancel_flag,
                    processed,
                    done_bytes,
                    progress_cb,
                )?;
            }
        } else {
            let rd = fs::read_dir(src).map_err(|e| format!("Cannot read {src}: {e}"))?;
            for item in rd.flatten() {
                let name = item.file_name().to_string_lossy().into_owned();
                let child_src_path = item.path();
                let child_is_dir = fs::symlink_metadata(&child_src_path)
                    .map(|m| m.is_dir() && !m.file_type().is_symlink())
                    .unwrap_or(false);
                let child_dst = if dst_is_remote {
                    join_remote_uri(dst, &name).unwrap_or_else(|| format!("{dst}/{name}"))
                } else {
                    Path::new(dst).join(&name).to_string_lossy().into_owned()
                };
                transfer_single_tree(
                    &child_src_path.to_string_lossy(),
                    false,
                    child_is_dir,
                    &child_dst,
                    dst_is_remote,
                    cancel_flag,
                    processed,
                    done_bytes,
                    progress_cb,
                )?;
            }
        }
        return Ok(());
    }

    // Single file transfer across Local->Remote, Remote->Local, or Remote->Remote
    let label = remote_item_name(src).unwrap_or_default();
    if let Some(cb) = progress_cb {
        cb(&label, *processed, *done_bytes);
    }

    match (src_is_remote, dst_is_remote) {
        (false, true) => {
            let local_p = Path::new(src);
            let sz = fs::metadata(local_p).map(|m| m.len()).unwrap_or(0);
            upload_from_local(local_p, dst, cancel_flag)?;
            *done_bytes = done_bytes.saturating_add(sz);
        }
        (true, false) => {
            let local_p = Path::new(dst);
            download_to_local(src, local_p, cancel_flag)?;
            let sz = fs::metadata(local_p).map(|m| m.len()).unwrap_or(0);
            *done_bytes = done_bytes.saturating_add(sz);
        }
        (true, true) => {
            let root = private_vfs_temp_root()?;
            let nanos = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_nanos())
                .unwrap_or(0);
            let relay = root.join(format!("relay_{}_{}", std::process::id(), nanos));
            let dl = download_to_local(src, &relay, cancel_flag);
            if let Err(e) = dl {
                let _ = fs::remove_file(&relay);
                return Err(e);
            }
            let sz = fs::metadata(&relay).map(|m| m.len()).unwrap_or(0);
            let ul = upload_from_local(&relay, dst, cancel_flag);
            let _ = fs::remove_file(&relay);
            ul?;
            *done_bytes = done_bytes.saturating_add(sz);
        }
        (false, false) => {
            fs::copy(src, dst).map_err(|e| format!("Local copy failed: {e}"))?;
        }
    }

    *processed += 1;
    if let Some(cb) = progress_cb {
        cb(&label, *processed, *done_bytes);
    }
    Ok(())
}

pub fn move_vfs_items(
    sources: &[String],
    dest_dir: &str,
    policy: OverwritePolicy,
    cancel_flag: Option<&AtomicBool>,
    progress_cb: Option<&dyn Fn(&str, usize, u64)>,
) -> FileOpResult {
    // Fast atomic server-side rename when moving/renaming on the same remote profile!
    if sources.len() == 1 && is_remote_uri(&sources[0]) && is_remote_uri(dest_dir) {
        if let (Some(sp), Some(dp)) = (parse_remote_uri(&sources[0]), parse_remote_uri(dest_dir)) {
            if sp.scheme == dp.scheme && sp.profile_id == dp.profile_id {
                // Determine if dest_dir is an existing remote directory or a target rename URI
                let dst_is_existing_dir = if dp.remote_path == "/" {
                    true
                } else {
                    inspect_vfs_or_local_kind(dest_dir, cancel_flag).0
                };
                let target_uri = if dst_is_existing_dir {
                    let name = remote_item_name(&sources[0]).unwrap_or_default();
                    join_remote_uri(dest_dir, &name).unwrap_or_else(|| dest_dir.to_string())
                } else {
                    dp.to_uri_string()
                };
                if target_uri == sp.to_uri_string() {
                    return FileOpResult {
                        ok: true,
                        processed_count: 0,
                        skipped_count: 0,
                        message: "Source and destination are identical".to_string(),
                    };
                }
                if let Ok(()) = rename_remote(&sources[0], &target_uri, cancel_flag) {
                    return FileOpResult {
                        ok: true,
                        processed_count: 1,
                        skipped_count: 0,
                        message: format!("Moved to {target_uri}"),
                    };
                }
            }
        }
    }

    let copy_res = copy_vfs_items(sources, dest_dir, policy, cancel_flag, progress_cb);
    if !copy_res.ok {
        return copy_res;
    }
    if copy_res.skipped_count == 0 {
        for src in sources {
            if is_remote_uri(src) {
                let (is_d, _) = inspect_vfs_or_local_kind(src, cancel_flag);
                if let Err(e) = delete_remote(src, Some(is_d), cancel_flag) {
                    return FileOpResult {
                        ok: false,
                        processed_count: copy_res.processed_count,
                        skipped_count: 0,
                        message: format!("Transferred but failed to delete remote source {src}: {e}"),
                    };
                }
            } else {
                let p = Path::new(src);
                let rm = if p.is_dir() {
                    fs::remove_dir_all(p)
                } else {
                    fs::remove_file(p)
                };
                if let Err(e) = rm {
                    return FileOpResult {
                        ok: false,
                        processed_count: copy_res.processed_count,
                        skipped_count: 0,
                        message: format!("Transferred but failed to delete local source {src}: {e}"),
                    };
                }
            }
        }
    }

    FileOpResult {
        ok: true,
        processed_count: copy_res.processed_count,
        skipped_count: copy_res.skipped_count,
        message: format!("Moved {} item(s)", copy_res.processed_count),
    }
}

pub fn create_vfs_empty_file(base_dir: &str, name: &str) -> CreateFileResult {
    let trimmed = name.trim();
    if trimmed.is_empty() || trimmed == "." || trimmed == ".." || trimmed.ends_with('/') {
        return CreateFileResult {
            ok: false,
            created_new: false,
            full_path: String::new(),
            message: "Invalid remote file name".to_string(),
        };
    }
    let Some(target_uri) = join_remote_uri(base_dir, trimmed) else {
        return CreateFileResult {
            ok: false,
            created_new: false,
            full_path: String::new(),
            message: "Invalid remote base URI".to_string(),
        };
    };

    let root = match private_vfs_temp_root() {
        Ok(r) => r,
        Err(e) => {
            return CreateFileResult {
                ok: false,
                created_new: false,
                full_path: String::new(),
                message: e,
            };
        }
    };
    let empty_tmp = root.join(format!("empty_{}", std::process::id()));
    if let Err(e) = fs::write(&empty_tmp, b"") {
        return CreateFileResult {
            ok: false,
            created_new: false,
            full_path: String::new(),
            message: format!("Failed to prepare empty staging file: {e}"),
        };
    }
    let res = upload_from_local(&empty_tmp, &target_uri, None);
    let _ = fs::remove_file(&empty_tmp);
    match res {
        Ok(()) => CreateFileResult {
            ok: true,
            created_new: true,
            full_path: target_uri.clone(),
            message: format!("Created {target_uri}"),
        },
        Err(err) => CreateFileResult {
            ok: false,
            created_new: false,
            full_path: String::new(),
            message: err,
        },
    }
}

// ============================================================================
// ~/.ssh/config Host Discovery
// ============================================================================

pub fn discover_ssh_config_hosts() -> Vec<SshHostEntry> {
    let Ok(home) = std::env::var("HOME") else {
        return Vec::new();
    };
    let config_path = Path::new(&home).join(".ssh/config");
    let Ok(text) = fs::read_to_string(&config_path) else {
        return Vec::new();
    };
    parse_ssh_config_str(&text)
}

pub fn parse_ssh_config_str(text: &str) -> Vec<SshHostEntry> {
    let mut results: Vec<SshHostEntry> = Vec::new();
    let mut current_aliases: Vec<String> = Vec::new();
    let mut hostname = String::new();
    let mut user = String::new();
    let mut port: u16 = 22;
    let mut identity_file = String::new();

    let flush_current = |aliases: &[String],
                         hname: &str,
                         usr: &str,
                         prt: u16,
                         id_file: &str,
                         out: &mut Vec<SshHostEntry>| {
        for alias in aliases {
            if alias.contains('*') || alias.contains('?') || alias.starts_with('!') {
                continue;
            }
            out.push(SshHostEntry {
                alias: alias.clone(),
                hostname: if hname.is_empty() {
                    alias.clone()
                } else {
                    hname.to_string()
                },
                user: usr.to_string(),
                port: prt,
                identity_file: id_file.to_string(),
            });
        }
    };

    for raw_line in text.lines() {
        let line = raw_line.split('#').next().unwrap_or("").trim();
        if line.is_empty() {
            continue;
        }
        let mut parts = line.splitn(2, |c: char| c.is_whitespace() || c == '=');
        let Some(key) = parts.next() else {
            continue;
        };
        let val = parts
            .next()
            .unwrap_or("")
            .trim()
            .trim_start_matches('=')
            .trim()
            .trim_matches('"');
        if val.is_empty() {
            continue;
        }

        match key.to_ascii_lowercase().as_str() {
            "host" => {
                flush_current(
                    &current_aliases,
                    &hostname,
                    &user,
                    port,
                    &identity_file,
                    &mut results,
                );
                current_aliases = val
                    .split_whitespace()
                    .map(|s| s.trim_matches('"').to_string())
                    .collect();
                hostname.clear();
                user.clear();
                port = 22;
                identity_file.clear();
            }
            "match" => {
                flush_current(
                    &current_aliases,
                    &hostname,
                    &user,
                    port,
                    &identity_file,
                    &mut results,
                );
                current_aliases.clear();
            }
            "hostname" => hostname = val.to_string(),
            "user" => user = val.to_string(),
            "port" => port = val.parse().unwrap_or(22),
            "identityfile" => {
                if identity_file.is_empty() {
                    identity_file = val.to_string();
                }
            }
            _ => {}
        }
    }

    flush_current(
        &current_aliases,
        &hostname,
        &user,
        port,
        &identity_file,
        &mut results,
    );
    results
}

// ============================================================================
// POSIX `ls -la`, DOS FTP `LIST`, XML & Date Parsing Helpers
// ============================================================================

pub fn parse_posix_or_dos_listing(text: &str, parent_uri: &str) -> Vec<DirEntry> {
    let mut out = Vec::new();
    for raw_line in text.lines() {
        let line = raw_line.trim_end_matches('\r');
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with("total ") || trimmed.starts_with("sftp>") {
            continue;
        }

        // 1. POSIX `ls -la` line: `drwxr-xr-x   5 root  wheel   160 May 10 14:22 log_dir`
        let first_ch = trimmed.chars().next().unwrap_or(' ');
        if matches!(first_ch, '-' | 'd' | 'l' | 'c' | 'b' | 'p' | 's') && trimmed.len() > 20 {
            if let Some(entry) = try_parse_posix_ls_line(trimmed, parent_uri) {
                out.push(entry);
                continue;
            }
        }

        // 2. Windows / IIS DOS FTP line: `05-10-26  02:22PM       <DIR>          Documents`
        if first_ch.is_ascii_digit() {
            if let Some(entry) = try_parse_dos_ftp_line(trimmed, parent_uri) {
                out.push(entry);
            }
        }
    }
    out
}

fn try_parse_posix_ls_line(line: &str, parent_uri: &str) -> Option<DirEntry> {
    // Tokenize first 8 whitespace-separated columns; remainder is filename (preserving spaces!)
    let mut cols: Vec<&str> = Vec::with_capacity(8);
    let mut idx = 0usize;
    let bytes = line.as_bytes();
    let n = bytes.len();

    while cols.len() < 8 && idx < n {
        while idx < n && bytes[idx].is_ascii_whitespace() {
            idx += 1;
        }
        if idx >= n {
            break;
        }
        let start = idx;
        while idx < n && !bytes[idx].is_ascii_whitespace() {
            idx += 1;
        }
        cols.push(&line[start..idx]);
    }
    if cols.len() < 8 {
        return None;
    }
    while idx < n && bytes[idx].is_ascii_whitespace() {
        idx += 1;
    }
    if idx >= n {
        return None;
    }

    let perms_token = cols[0];
    if perms_token.len() < 10 {
        return None;
    }
    let kind_ch = perms_token.as_bytes()[0];
    let is_dir = kind_ch == b'd';
    let is_symlink = kind_ch == b'l';
    let perms_10 = perms_token.chars().take(10).collect::<String>();

    let size: u64 = cols[4].parse().unwrap_or(0);
    let mtime = parse_ls_date_tokens(cols[5], cols[6], cols[7]);

    let mut raw_name = &line[idx..];
    if is_symlink {
        if let Some((link_name, _target)) = raw_name.split_once(" -> ") {
            raw_name = link_name;
        }
    }
    // `sftp` `ls -la /some/dir` sometimes prefixes the directory path onto each printed entry
    let clean_name = raw_name.rsplit('/').next().unwrap_or(raw_name);
    if clean_name.is_empty() || clean_name == "." || clean_name == ".." {
        return None;
    }

    Some(make_vfs_dir_entry(
        parent_uri,
        clean_name,
        is_dir,
        is_symlink,
        size,
        mtime,
        Some(perms_10),
    ))
}

fn try_parse_dos_ftp_line(line: &str, parent_uri: &str) -> Option<DirEntry> {
    // Format: `MM-DD-YY  HH:MMAM       <DIR>          Folder Name`
    // or:     `MM-DD-YY  HH:MMAM                12345 File Name.txt`
    let mut cols: Vec<&str> = Vec::with_capacity(3);
    let mut idx = 0usize;
    let bytes = line.as_bytes();
    let n = bytes.len();
    while cols.len() < 3 && idx < n {
        while idx < n && bytes[idx].is_ascii_whitespace() {
            idx += 1;
        }
        let start = idx;
        while idx < n && !bytes[idx].is_ascii_whitespace() {
            idx += 1;
        }
        if idx > start {
            cols.push(&line[start..idx]);
        }
    }
    if cols.len() < 3 {
        return None;
    }
    while idx < n && bytes[idx].is_ascii_whitespace() {
        idx += 1;
    }
    let name = line.get(idx..)?.trim();
    if name.is_empty() || name == "." || name == ".." {
        return None;
    }
    let is_dir = cols[2].eq_ignore_ascii_case("<DIR>");
    let size = if is_dir {
        0
    } else {
        cols[2].parse().unwrap_or(0)
    };
    Some(make_vfs_dir_entry(
        parent_uri, name, is_dir, false, size, 0, None,
    ))
}

/// Namespace-agnostic XML block slicer: matches `<tag ...>...</tag>` or `<ns:tag ...>...</ns:tag>`
fn extract_xml_blocks<'a>(xml: &'a str, local_tag: &str) -> Vec<&'a str> {
    let mut blocks = Vec::new();
    let lower_xml = xml.to_ascii_lowercase();
    let needle = local_tag.to_ascii_lowercase();
    let mut cursor = 0usize;

    while let Some(rel_lt) = lower_xml[cursor..].find('<') {
        let lt = cursor + rel_lt;
        let rest = &lower_xml[lt + 1..];
        if rest.starts_with('/') || rest.starts_with('?') || rest.starts_with('!') {
            cursor = lt + 2;
            continue;
        }
        let tag_end = rest
            .find(|c: char| c.is_ascii_whitespace() || c == '>' || c == '/')
            .unwrap_or(rest.len());
        let raw_qname = &rest[..tag_end];
        let local = raw_qname.rsplit(':').next().unwrap_or(raw_qname);
        if local != needle {
            cursor = lt + 1 + tag_end;
            continue;
        }
        let Some(rel_gt) = lower_xml[lt..].find('>') else {
            break;
        };
        let open_gt = lt + rel_gt;
        if lower_xml[..open_gt].ends_with('/') {
            // Self-closing tag
            cursor = open_gt + 1;
            continue;
        }
        let close_pat = format!("</{raw_qname}>");
        if let Some(rel_close) = lower_xml[open_gt + 1..].find(&close_pat) {
            let content_start = open_gt + 1;
            let content_end = content_start + rel_close;
            blocks.push(&xml[content_start..content_end]);
            cursor = content_end + close_pat.len();
        } else {
            cursor = open_gt + 1;
        }
    }
    blocks
}

fn extract_first_xml_text<'a>(xml: &'a str, local_tag: &str) -> Option<&'a str> {
    extract_xml_blocks(xml, local_tag).into_iter().next()
}

fn contains_xml_tag(xml: &str, local_tag: &str) -> bool {
    let lower_xml = xml.to_ascii_lowercase();
    let needle = local_tag.to_ascii_lowercase();
    let mut cursor = 0usize;
    while let Some(rel_lt) = lower_xml[cursor..].find('<') {
        let lt = cursor + rel_lt;
        let rest = &lower_xml[lt + 1..];
        let trimmed = rest.trim_start_matches('/');
        let tag_end = trimmed
            .find(|c: char| c.is_ascii_whitespace() || c == '>' || c == '/')
            .unwrap_or(trimmed.len());
        let raw_qname = &trimmed[..tag_end];
        let local = raw_qname.rsplit(':').next().unwrap_or(raw_qname);
        if local == needle {
            return true;
        }
        cursor = lt + 1 + tag_end.max(1);
    }
    false
}

fn xml_unescape(s: &str) -> String {
    s.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
}

fn month_abbrev_to_num(m: &str) -> Option<u32> {
    match m.to_ascii_lowercase().as_str() {
        "jan" => Some(1),
        "feb" => Some(2),
        "mar" => Some(3),
        "apr" => Some(4),
        "may" => Some(5),
        "jun" => Some(6),
        "jul" => Some(7),
        "aug" => Some(8),
        "sep" => Some(9),
        "oct" => Some(10),
        "nov" => Some(11),
        "dec" => Some(12),
        _ => None,
    }
}

/// Civil calendar date (UTC) -> Unix epoch seconds (Howard Hinnant algorithm)
fn ymd_hms_to_unix(year: i32, month: u32, day: u32, hour: u32, min: u32, sec: u32) -> i64 {
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) || year < 1970 {
        return 0;
    }
    let y = year as i64 - if month <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let m = month as i64;
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + day as i64 - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146097 + doe - 719468;
    days * 86400 + (hour as i64) * 3600 + (min as i64) * 60 + (sec as i64)
}

fn parse_ftp_modify_timestamp(s: &str) -> i64 {
    // YYYYMMDDHHMMSS[.sss]
    let digits = s.split('.').next().unwrap_or(s).trim();
    if digits.len() >= 14 {
        let yr: i32 = digits[0..4].parse().unwrap_or(0);
        let mo: u32 = digits[4..6].parse().unwrap_or(0);
        let dy: u32 = digits[6..8].parse().unwrap_or(0);
        let hr: u32 = digits[8..10].parse().unwrap_or(0);
        let mn: u32 = digits[10..12].parse().unwrap_or(0);
        let sc: u32 = digits[12..14].parse().unwrap_or(0);
        return ymd_hms_to_unix(yr, mo, dy, hr, mn, sc);
    }
    0
}

fn parse_ls_date_tokens(t1: &str, t2: &str, t3: &str) -> i64 {
    // Standard `May 10 14:22` or `May 10 2025`, or ISO `2026-05-10 14:22`
    if let Some(mo) = month_abbrev_to_num(t1) {
        let day: u32 = t2.parse().unwrap_or(1);
        if let Some((h_s, m_s)) = t3.split_once(':') {
            let hr: u32 = h_s.parse().unwrap_or(0);
            let mn: u32 = m_s.parse().unwrap_or(0);
            // Approximate current year from SystemTime
            let now_secs = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs() as i64)
                .unwrap_or(1_767_225_600);
            let cur_year = 1970 + (now_secs / 31_557_600) as i32;
            let cand = ymd_hms_to_unix(cur_year, mo, day, hr, mn, 0);
            if cand > now_secs + 86400 * 2 {
                return ymd_hms_to_unix(cur_year - 1, mo, day, hr, mn, 0);
            }
            return cand;
        } else if let Ok(yr) = t3.parse::<i32>() {
            return ymd_hms_to_unix(yr, mo, day, 0, 0, 0);
        }
    }
    0
}

fn parse_any_timestamp(s: &str) -> i64 {
    // 1. ISO-8601 (S3): `2026-05-10T14:22:33.000Z`
    if s.len() >= 19 && s.as_bytes().get(4) == Some(&b'-') && s.as_bytes().get(7) == Some(&b'-') {
        let yr: i32 = s[0..4].parse().unwrap_or(0);
        let mo: u32 = s[5..7].parse().unwrap_or(0);
        let dy: u32 = s[8..10].parse().unwrap_or(0);
        let hr: u32 = s[11..13].parse().unwrap_or(0);
        let mn: u32 = s[14..16].parse().unwrap_or(0);
        let sc: u32 = s[17..19].parse().unwrap_or(0);
        return ymd_hms_to_unix(yr, mo, dy, hr, mn, sc);
    }
    // 2. RFC 2822 / HTTP-date (WebDAV): `Sun, 10 May 2026 14:22:33 GMT`
    let parts: Vec<&str> = s.split_whitespace().collect();
    if parts.len() >= 5 {
        if let (Ok(dy), Some(mo), Ok(yr)) = (
            parts[1].parse::<u32>(),
            month_abbrev_to_num(parts[2]),
            parts[3].parse::<i32>(),
        ) {
            let mut hms = parts[4].split(':');
            let hr: u32 = hms.next().and_then(|x| x.parse().ok()).unwrap_or(0);
            let mn: u32 = hms.next().and_then(|x| x.parse().ok()).unwrap_or(0);
            let sc: u32 = hms.next().and_then(|x| x.parse().ok()).unwrap_or(0);
            return ymd_hms_to_unix(yr, mo, dy, hr, mn, sc);
        }
    }
    0
}

// ============================================================================
// Loopback TCP Protocol & Unit Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{BufRead, BufReader};
    use std::net::{TcpListener, TcpStream};

    struct MiniHttpReq {
        method: String,
        target: String,
        headers: HashMap<String, String>,
        body: Vec<u8>,
    }

    fn read_http_req(stream: &mut TcpStream) -> Option<MiniHttpReq> {
        let mut reader = BufReader::new(stream.try_clone().ok()?);
        let mut req_line = String::new();
        if reader.read_line(&mut req_line).ok()? == 0 {
            return None;
        }
        let mut rl_parts = req_line.trim().split_whitespace();
        let method = rl_parts.next()?.to_string();
        let target = rl_parts.next()?.to_string();

        let mut headers = HashMap::new();
        loop {
            let mut line = String::new();
            if reader.read_line(&mut line).ok()? == 0 || line == "\r\n" || line == "\n" {
                break;
            }
            if let Some((k, v)) = line.split_once(':') {
                headers.insert(k.trim().to_ascii_lowercase(), v.trim().to_string());
            }
        }

        // Handle Expect: 100-continue sent by libcurl on PUT -T
        if let Some(exp) = headers.get("expect") {
            if exp.to_ascii_lowercase().contains("100-continue") {
                let _ = stream.write_all(b"HTTP/1.1 100 Continue\r\n\r\n");
                let _ = stream.flush();
            }
        }

        let content_len: usize = headers
            .get("content-length")
            .and_then(|v| v.parse().ok())
            .unwrap_or(0);
        let mut body = vec![0u8; content_len];
        if content_len > 0 {
            reader.read_exact(&mut body).ok()?;
        }

        Some(MiniHttpReq {
            method,
            target,
            headers,
            body,
        })
    }

    fn write_http_resp(stream: &mut TcpStream, status: &str, content_type: &str, body: &[u8]) {
        let hdr = format!(
            "HTTP/1.1 {status}\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            body.len()
        );
        let _ = stream.write_all(hdr.as_bytes());
        let _ = stream.write_all(body);
        let _ = stream.flush();
    }

    #[test]
    fn test_webdav_loopback_propfind_put_get_mkcol_move_delete() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let store: Arc<Mutex<HashMap<String, (bool, Vec<u8>)>>> = Arc::new(Mutex::new(HashMap::from([
            ("/docs".to_string(), (true, Vec::new())),
            (
                "/readme.txt".to_string(),
                (false, b"Hello from WebDAV VFS!".to_vec()),
            ),
        ])));
        let store_srv = Arc::clone(&store);
        let stop = Arc::new(AtomicBool::new(false));
        let stop_srv = Arc::clone(&stop);

        let handle = std::thread::spawn(move || {
            for conn in listener.incoming() {
                if stop_srv.load(Ordering::Relaxed) {
                    break;
                }
                let Ok(mut stream) = conn else { break };
                let Some(req) = read_http_req(&mut stream) else {
                    continue;
                };
                // Verify Basic Auth arrived via curl --config - stdin
                assert!(
                    req.headers.contains_key("authorization"),
                    "WebDAV request missing Authorization header"
                );
                let path = normalize_remote_path(&percent_decode(&req.target));
                match req.method.as_str() {
                    "PROPFIND" => {
                        let guard = store_srv.lock().unwrap();
                        let mut xml = String::from(
                            r#"<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:">"#,
                        );
                        xml.push_str(&format!(
                            "<D:response><D:href>{path}/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response>"
                        ));
                        for (k, (is_d, data)) in guard.iter() {
                            let parent = Path::new(k)
                                .parent()
                                .map(|p| p.to_string_lossy().into_owned())
                                .unwrap_or_else(|| "/".to_string());
                            if normalize_remote_path(&parent) == path {
                                if *is_d {
                                    xml.push_str(&format!(
                                        "<D:response><D:href>{k}/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype><D:getlastmodified>Sun, 10 May 2026 14:22:33 GMT</D:getlastmodified></D:prop></D:propstat></D:response>"
                                    ));
                                } else {
                                    xml.push_str(&format!(
                                        "<D:response><D:href>{k}</D:href><D:propstat><D:prop><D:resourcetype/><D:getcontentlength>{}</D:getcontentlength><D:getlastmodified>Sun, 10 May 2026 14:22:33 GMT</D:getlastmodified></D:prop></D:propstat></D:response>",
                                        data.len()
                                    ));
                                }
                            }
                        }
                        xml.push_str("</D:multistatus>");
                        write_http_resp(&mut stream, "207 Multi-Status", "application/xml", xml.as_bytes());
                    }
                    "GET" => {
                        let guard = store_srv.lock().unwrap();
                        if let Some((_, bytes)) = guard.get(&path) {
                            write_http_resp(&mut stream, "200 OK", "application/octet-stream", bytes);
                        } else {
                            write_http_resp(&mut stream, "404 Not Found", "text/plain", b"not found");
                        }
                    }
                    "PUT" => {
                        store_srv.lock().unwrap().insert(path, (false, req.body));
                        write_http_resp(&mut stream, "201 Created", "text/plain", b"");
                    }
                    "MKCOL" => {
                        store_srv.lock().unwrap().insert(path, (true, Vec::new()));
                        write_http_resp(&mut stream, "201 Created", "text/plain", b"");
                    }
                    "MOVE" => {
                        let dest_hdr = req.headers.get("destination").cloned().unwrap_or_default();
                        let dst_path = if let Some(idx) = dest_hdr.find("://") {
                            let r = &dest_hdr[idx + 3..];
                            let s = r.find('/').map(|i| &r[i..]).unwrap_or("/");
                            normalize_remote_path(&percent_decode(s))
                        } else {
                            normalize_remote_path(&dest_hdr)
                        };
                        let mut guard = store_srv.lock().unwrap();
                        if let Some(val) = guard.remove(&path) {
                            guard.insert(dst_path, val);
                            write_http_resp(&mut stream, "201 Created", "text/plain", b"");
                        } else {
                            write_http_resp(&mut stream, "404 Not Found", "text/plain", b"");
                        }
                    }
                    "DELETE" => {
                        store_srv.lock().unwrap().remove(&path);
                        write_http_resp(&mut stream, "204 No Content", "text/plain", b"");
                    }
                    _ => write_http_resp(&mut stream, "405 Method Not Allowed", "text/plain", b""),
                }
            }
        });

        upsert_profile(VfsProfile {
            id: "test-dav".to_string(),
            name: "Loopback WebDAV".to_string(),
            protocol: "webdav".to_string(),
            host: "127.0.0.1".to_string(),
            port,
            username: "alice".to_string(),
            initial_path: "/".to_string(),
            region: String::new(),
            endpoint: String::new(),
            ssh_key_path: String::new(),
            insecure_tls: false,
        });
        set_profile_secret("test-dav", "s3cr3t-token!");

        // 1. List root
        let entries = list_dir("webdav://test-dav/", None).unwrap();
        assert_eq!(entries.len(), 2);
        assert!(entries.iter().any(|e| e.name == "docs" && e.is_dir));
        assert!(entries
            .iter()
            .any(|e| e.name == "readme.txt" && !e.is_dir && e.size == 22));

        // 2. Download to temp cache (F3 Lister / F4 Edit path)
        let dl = download_to_temp_cache("webdav://test-dav/readme.txt", "test");
        assert!(dl.ok);
        assert_eq!(
            fs::read_to_string(&dl.local_path).unwrap(),
            "Hello from WebDAV VFS!"
        );

        // 3. Edit locally & re-upload (F4 auto-upload workflow)
        fs::write(&dl.local_path, b"Updated via FerroPane F4!").unwrap();
        upload_from_local(Path::new(&dl.local_path), "webdav://test-dav/readme.txt", None).unwrap();
        let _ = fs::remove_file(&dl.local_path);

        // 4. MkDir, Rename, and Delete
        mkdir_remote("webdav://test-dav/releases", None).unwrap();
        rename_remote(
            "webdav://test-dav/readme.txt",
            "webdav://test-dav/MANUAL.txt",
            None,
        )
        .unwrap();
        let after = list_dir("webdav://test-dav/", None).unwrap();
        assert!(after.iter().any(|e| e.name == "releases" && e.is_dir));
        assert!(after
            .iter()
            .any(|e| e.name == "MANUAL.txt" && e.size == 25));

        delete_remote("webdav://test-dav/MANUAL.txt", Some(false), None).unwrap();
        let final_list = list_dir("webdav://test-dav/", None).unwrap();
        assert!(!final_list.iter().any(|e| e.name == "MANUAL.txt"));

        stop.store(true, Ordering::Relaxed);
        let _ = TcpStream::connect(("127.0.0.1", port));
        let _ = handle.join();
        remove_profile("test-dav");
    }

    #[test]
    fn test_s3_sigv4_loopback_buckets_list_upload_download() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let objects: Arc<Mutex<HashMap<String, Vec<u8>>>> = Arc::new(Mutex::new(HashMap::from([
            ("logs/app.log".to_string(), b"line1\nline2\n".to_vec()),
            ("logs/archive/2026.gz".to_string(), vec![1, 2, 3, 4]),
        ])));
        let obj_srv = Arc::clone(&objects);
        let stop = Arc::new(AtomicBool::new(false));
        let stop_srv = Arc::clone(&stop);

        let handle = std::thread::spawn(move || {
            for conn in listener.incoming() {
                if stop_srv.load(Ordering::Relaxed) {
                    break;
                }
                let Ok(mut stream) = conn else { break };
                let Some(req) = read_http_req(&mut stream) else {
                    continue;
                };
                // Verify curl --aws-sigv4 signed the request with AWS4-HMAC-SHA256
                let auth = req.headers.get("authorization").cloned().unwrap_or_default();
                assert!(
                    auth.starts_with("AWS4-HMAC-SHA256"),
                    "Expected AWS SigV4 header, got: {auth}"
                );

                let (path_only, query) = req
                    .target
                    .split_once('?')
                    .unwrap_or((req.target.as_str(), ""));
                if req.method == "GET" && path_only == "/" {
                    let xml = r#"<?xml version="1.0" encoding="UTF-8"?><ListAllMyBucketsResult><Buckets><Bucket><Name>prod-bucket</Name><CreationDate>2026-05-01T10:00:00.000Z</CreationDate></Bucket></Buckets></ListAllMyBucketsResult>"#;
                    write_http_resp(&mut stream, "200 OK", "application/xml", xml.as_bytes());
                } else if req.method == "GET" && query.contains("list-type=2") {
                    let mut prefix = String::new();
                    for kv in query.split('&') {
                        if let Some(v) = kv.strip_prefix("prefix=") {
                            prefix = percent_decode(v);
                        }
                    }
                    let guard = obj_srv.lock().unwrap();
                    let mut sub_prefixes = std::collections::BTreeSet::new();
                    let mut contents_xml = String::new();
                    for (k, v) in guard.iter() {
                        if let Some(rest) = k.strip_prefix(&prefix) {
                            if let Some(slash) = rest.find('/') {
                                sub_prefixes.insert(format!("{prefix}{}/", &rest[..slash]));
                            } else if !rest.is_empty() {
                                contents_xml.push_str(&format!(
                                    "<Contents><Key>{k}</Key><LastModified>2026-05-10T12:00:00.000Z</LastModified><Size>{}</Size></Contents>",
                                    v.len()
                                ));
                            }
                        }
                    }
                    let mut cp_xml = String::new();
                    for sp in sub_prefixes {
                        cp_xml.push_str(&format!("<CommonPrefixes><Prefix>{sp}</Prefix></CommonPrefixes>"));
                    }
                    let xml = format!(
                        r#"<?xml version="1.0" encoding="UTF-8"?><ListBucketResult><IsTruncated>false</IsTruncated>{cp_xml}{contents_xml}</ListBucketResult>"#
                    );
                    write_http_resp(&mut stream, "200 OK", "application/xml", xml.as_bytes());
                } else if req.method == "PUT" {
                    let key = percent_decode(path_only.trim_start_matches("/prod-bucket/"));
                    obj_srv.lock().unwrap().insert(key, req.body);
                    write_http_resp(&mut stream, "200 OK", "application/xml", b"");
                } else if req.method == "GET" {
                    let key = percent_decode(path_only.trim_start_matches("/prod-bucket/"));
                    let guard = obj_srv.lock().unwrap();
                    if let Some(bytes) = guard.get(&key) {
                        write_http_resp(&mut stream, "200 OK", "application/octet-stream", bytes);
                    } else {
                        write_http_resp(&mut stream, "404 Not Found", "application/xml", b"<Error><Message>NoSuchKey</Message></Error>");
                    }
                } else {
                    write_http_resp(&mut stream, "200 OK", "application/xml", b"");
                }
            }
        });

        upsert_profile(VfsProfile {
            id: "test-s3".to_string(),
            name: "Loopback S3".to_string(),
            protocol: "s3".to_string(),
            host: "127.0.0.1".to_string(),
            port,
            username: "AKIAIOSFODNN7EXAMPLE".to_string(),
            initial_path: "/".to_string(),
            region: "us-east-1".to_string(),
            endpoint: format!("http://127.0.0.1:{port}"),
            ssh_key_path: String::new(),
            insecure_tls: false,
        });
        set_profile_secret("test-s3", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY");

        let buckets = list_dir("s3://test-s3/", None).unwrap();
        assert_eq!(buckets.len(), 1);
        assert_eq!(buckets[0].name, "prod-bucket");
        assert!(buckets[0].is_dir);

        let logs_dir = list_dir("s3://test-s3/prod-bucket/logs", None).unwrap();
        assert_eq!(logs_dir.len(), 2);
        assert!(logs_dir.iter().any(|e| e.name == "archive" && e.is_dir));
        assert!(logs_dir
            .iter()
            .any(|e| e.name == "app.log" && !e.is_dir && e.size == 12));

        // Cross-VFS copy from S3 -> local temp directory & local -> S3
        let tmp_local = std::env::temp_dir().join(format!("ferro_s3_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp_local);
        fs::create_dir_all(&tmp_local).unwrap();

        let dl_res = copy_vfs_items(
            &["s3://test-s3/prod-bucket/logs/app.log".to_string()],
            &tmp_local.to_string_lossy(),
            OverwritePolicy::Overwrite,
            None,
            None,
        );
        assert!(dl_res.ok);
        assert_eq!(
            fs::read_to_string(tmp_local.join("app.log")).unwrap(),
            "line1\nline2\n"
        );

        let new_local = tmp_local.join("metrics.json");
        fs::write(&new_local, b"{\"fps\":120}").unwrap();
        let ul_res = copy_vfs_items(
            &[new_local.to_string_lossy().into_owned()],
            "s3://test-s3/prod-bucket/logs",
            OverwritePolicy::Overwrite,
            None,
            None,
        );
        assert!(ul_res.ok);
        let updated = list_dir("s3://test-s3/prod-bucket/logs", None).unwrap();
        assert!(updated.iter().any(|e| e.name == "metrics.json" && e.size == 11));

        let _ = fs::remove_dir_all(&tmp_local);
        stop.store(true, Ordering::Relaxed);
        let _ = TcpStream::connect(("127.0.0.1", port));
        let _ = handle.join();
        remove_profile("test-s3");
    }

    #[test]
    fn test_ftp_mlsd_posix_ls_and_ssh_config_parsers() {
        let mlsd = "type=cdir;modify=20260510120000; .\r\n\
                    type=pdir;modify=20260510120000; ..\r\n\
                    type=dir;modify=20260510120000;UNIX.mode=0755; pub\r\n\
                    type=file;size=4096;modify=20260510123000;UNIX.mode=0644; release notes.txt\r\n";
        let parsed_mlsd = try_parse_ftp_mlsd(mlsd, "ftp://nas/").unwrap();
        assert_eq!(parsed_mlsd.len(), 2);
        assert_eq!(parsed_mlsd[0].name, "pub");
        assert!(parsed_mlsd[0].is_dir);
        assert_eq!(parsed_mlsd[1].name, "release notes.txt");
        assert_eq!(parsed_mlsd[1].size, 4096);

        let ls_out = "total 24\n\
                      drwxr-xr-x   4 root  wheel   128 May 10 14:22 .\n\
                      drwxr-xr-x  10 root  wheel   320 May 10 14:00 ..\n\
                      drwxr-x---   2 deploy staff   64 May 10 14:22 configs\n\
                      -rw-r--r--   1 deploy staff 8192 May 10 14:22 my report 2026.pdf\n\
                      lrwxrwxrwx   1 deploy staff   11 May 10 14:22 current -> releases/v2\n";
        let parsed_ls = parse_posix_or_dos_listing(ls_out, "sftp://prod/srv");
        assert_eq!(parsed_ls.len(), 3);
        assert_eq!(parsed_ls[0].full_path, "sftp://prod/srv/configs");
        assert!(parsed_ls[0].is_dir);
        assert_eq!(parsed_ls[1].name, "my report 2026.pdf");
        assert_eq!(parsed_ls[1].size, 8192);
        assert_eq!(parsed_ls[2].name, "current");
        assert!(parsed_ls[2].is_symlink);

        let ssh_cfg = "\
            # Comment line\n\
            Host *\n\
                ServerAliveInterval 30\n\
            Host prod-api staging-api\n\
                HostName 10.20.30.40\n\
                User ubuntu\n\
                Port 2222\n\
                IdentityFile ~/.ssh/id_ed25519_prod\n";
        let hosts = parse_ssh_config_str(ssh_cfg);
        assert_eq!(hosts.len(), 2);
        assert_eq!(hosts[0].alias, "prod-api");
        assert_eq!(hosts[0].hostname, "10.20.30.40");
        assert_eq!(hosts[0].user, "ubuntu");
        assert_eq!(hosts[0].port, 2222);
        assert_eq!(hosts[0].identity_file, "~/.ssh/id_ed25519_prod");
    }
}
