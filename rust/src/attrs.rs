use crate::entry::format_mode;
use crate::ops::FileOpResult;
use serde::{Deserialize, Serialize};
use std::ffi::CString;
use std::fs;
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FileAttributesInfo {
    pub ok: bool,
    pub item_count: usize,
    pub primary_path: String,
    pub primary_name: String,
    pub is_dir: bool,
    pub is_symlink: bool,
    pub mode_bits: u32,
    pub mode_octal: String,
    pub mode_symbolic: String,
    pub uid: u32,
    pub gid: u32,
    pub size: u64,
    pub modified_sec: i64,
    pub has_quarantine: bool,
    pub xattrs: Vec<String>,
    pub error: Option<String>,
}

pub fn inspect_attributes(paths: &[String]) -> FileAttributesInfo {
    if paths.is_empty() {
        return FileAttributesInfo {
            ok: false,
            item_count: 0,
            primary_path: String::new(),
            primary_name: String::new(),
            is_dir: false,
            is_symlink: false,
            mode_bits: 0,
            mode_octal: "000".to_string(),
            mode_symbolic: "----------".to_string(),
            uid: 0,
            gid: 0,
            size: 0,
            modified_sec: 0,
            has_quarantine: false,
            xattrs: Vec::new(),
            error: Some("No items selected".to_string()),
        };
    }

    let first = Path::new(&paths[0]);
    let sym_meta = match fs::symlink_metadata(first) {
        Ok(m) => m,
        Err(e) => {
            return FileAttributesInfo {
                ok: false,
                item_count: paths.len(),
                primary_path: paths[0].clone(),
                primary_name: String::new(),
                is_dir: false,
                is_symlink: false,
                mode_bits: 0,
                mode_octal: "000".to_string(),
                mode_symbolic: "----------".to_string(),
                uid: 0,
                gid: 0,
                size: 0,
                modified_sec: 0,
                has_quarantine: false,
                xattrs: Vec::new(),
                error: Some(format!("Cannot stat {}: {e}", paths[0])),
            };
        }
    };

    let is_symlink = sym_meta.file_type().is_symlink();
    let meta = fs::metadata(first).unwrap_or(sym_meta);
    let is_dir = meta.is_dir();
    let mode_bits = meta.mode() & 0o7777;
    let mode_octal = format!("{:03o}", mode_bits & 0o777);
    let mode_symbolic = format_mode(mode_bits, is_dir, is_symlink);
    let modified_sec = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);

    let mut total_size = 0u64;
    let mut any_quarantine = false;
    for p_str in paths {
        let p = Path::new(p_str);
        if let Ok(m) = fs::symlink_metadata(p) {
            if !m.is_dir() {
                total_size = total_size.saturating_add(m.len());
            }
        }
        let xlist = list_xattrs(p);
        if xlist.iter().any(|x| x == "com.apple.quarantine") {
            any_quarantine = true;
        }
    }

    let xattrs = list_xattrs(first);
    if xattrs.iter().any(|x| x == "com.apple.quarantine") {
        any_quarantine = true;
    }

    let primary_name = first
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| paths[0].clone());

    FileAttributesInfo {
        ok: true,
        item_count: paths.len(),
        primary_path: paths[0].clone(),
        primary_name,
        is_dir,
        is_symlink,
        mode_bits,
        mode_octal,
        mode_symbolic,
        uid: meta.uid(),
        gid: meta.gid(),
        size: total_size,
        modified_sec,
        has_quarantine: any_quarantine,
        xattrs,
        error: None,
    }
}

pub fn apply_attributes(
    paths: &[String],
    mode_bits: u32,
    apply_mode: bool,
    modified_sec: i64,
    apply_mtime: bool,
    clear_quarantine: bool,
    recursive: bool,
) -> FileOpResult {
    if paths.is_empty() {
        return FileOpResult {
            ok: false,
            processed_count: 0,
            skipped_count: 0,
            message: "No items selected".to_string(),
        };
    }

    let mut targets: Vec<PathBuf> = Vec::new();
    if recursive {
        let mut stack: Vec<PathBuf> = paths.iter().map(PathBuf::from).collect();
        while let Some(curr) = stack.pop() {
            if targets.len() >= 200_000 {
                break;
            }
            let Ok(meta) = fs::symlink_metadata(&curr) else {
                continue;
            };
            let is_real_dir = meta.is_dir() && !meta.file_type().is_symlink();
            targets.push(curr.clone());
            if is_real_dir {
                if let Ok(rd) = fs::read_dir(&curr) {
                    for entry in rd.flatten() {
                        stack.push(entry.path());
                    }
                }
            }
        }
    } else {
        targets.extend(paths.iter().map(PathBuf::from));
    }

    let clean_mode = mode_bits & 0o7777;
    let mut updated = 0usize;

    for target in &targets {
        let Ok(sym_meta) = fs::symlink_metadata(target) else {
            continue;
        };
        let is_symlink = sym_meta.file_type().is_symlink();
        let is_dir = !is_symlink && sym_meta.is_dir();

        if apply_mode && !is_symlink {
            // When applying e.g. 0644 recursively, keep directories traversable (+X) if read bit is set
            let effective_mode = if recursive && is_dir {
                let mut dm = clean_mode;
                if dm & 0o400 != 0 {
                    dm |= 0o100;
                }
                if dm & 0o040 != 0 {
                    dm |= 0o010;
                }
                if dm & 0o004 != 0 {
                    dm |= 0o001;
                }
                dm
            } else {
                clean_mode
            };
            if let Err(e) = fs::set_permissions(target, fs::Permissions::from_mode(effective_mode))
            {
                return FileOpResult {
                    ok: false,
                    processed_count: updated,
                    skipped_count: 0,
                    message: format!("chmod failed on {}: {e}", target.display()),
                };
            }
        }

        if apply_mtime {
            set_path_mtime(target, modified_sec, is_symlink);
        }

        if clear_quarantine {
            remove_quarantine_xattr(target);
        }

        updated += 1;
    }

    FileOpResult {
        ok: true,
        processed_count: updated,
        skipped_count: 0,
        message: format!("Updated attributes on {} item(s)", updated),
    }
}

#[cfg(target_os = "macos")]
fn list_xattrs(path: &Path) -> Vec<String> {
    let Ok(c_path) = CString::new(path.to_string_lossy().as_bytes()) else {
        return Vec::new();
    };
    unsafe {
        let len = libc::listxattr(
            c_path.as_ptr(),
            std::ptr::null_mut(),
            0,
            libc::XATTR_NOFOLLOW,
        );
        if len <= 0 {
            return Vec::new();
        }
        let mut buf = vec![0u8; len as usize];
        let got = libc::listxattr(
            c_path.as_ptr(),
            buf.as_mut_ptr() as *mut libc::c_char,
            buf.len(),
            libc::XATTR_NOFOLLOW,
        );
        if got <= 0 {
            return Vec::new();
        }
        buf.truncate(got as usize);
        buf.split(|&b| b == 0)
            .filter(|s| !s.is_empty())
            .map(|s| String::from_utf8_lossy(s).into_owned())
            .collect()
    }
}

#[cfg(not(target_os = "macos"))]
fn list_xattrs(_path: &Path) -> Vec<String> {
    Vec::new()
}

#[cfg(target_os = "macos")]
fn remove_quarantine_xattr(path: &Path) {
    let (Ok(c_path), Ok(c_name)) = (
        CString::new(path.to_string_lossy().as_bytes()),
        CString::new("com.apple.quarantine"),
    ) else {
        return;
    };
    unsafe {
        let _ = libc::removexattr(c_path.as_ptr(), c_name.as_ptr(), libc::XATTR_NOFOLLOW);
    }
}

#[cfg(not(target_os = "macos"))]
fn remove_quarantine_xattr(_path: &Path) {}

#[cfg(unix)]
fn set_path_mtime(path: &Path, mtime_sec: i64, is_symlink: bool) {
    let Ok(c_path) = CString::new(path.to_string_lossy().as_bytes()) else {
        return;
    };
    let tvs = [
        libc::timeval {
            tv_sec: mtime_sec as libc::time_t,
            tv_usec: 0,
        },
        libc::timeval {
            tv_sec: mtime_sec as libc::time_t,
            tv_usec: 0,
        },
    ];
    unsafe {
        if is_symlink {
            let _ = libc::lutimes(c_path.as_ptr(), tvs.as_ptr());
        } else {
            let _ = libc::utimes(c_path.as_ptr(), tvs.as_ptr());
        }
    }
}
