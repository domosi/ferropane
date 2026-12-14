use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArchiveMemberInfo {
    pub path: String,
    pub is_dir: bool,
    pub size: u64,
    pub permissions: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArchiveInspectResult {
    pub ok: bool,
    pub archive_path: String,
    pub total_entries: usize,
    pub total_files: usize,
    pub total_dirs: usize,
    pub total_unpacked_bytes: u64,
    pub truncated: bool,
    pub entries: Vec<ArchiveMemberInfo>,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArchiveOpResult {
    pub ok: bool,
    pub archive_path: String,
    pub dest_path: String,
    pub message: String,
}

/// Streams archive headers via macOS `bsdtar` (`libarchive`) without extracting to `/tmp`.
/// Supports `.zip`, `.7z`, `.tar`, `.tar.gz`, `.tgz`, `.tar.bz2`, `.tbz2`, `.tar.xz`, `.txz`, `.xar`.
pub fn list_archive_entries(archive_path: &str, max_entries: usize) -> ArchiveInspectResult {
    let p = Path::new(archive_path);
    if !p.is_file() {
        return ArchiveInspectResult {
            ok: false,
            archive_path: archive_path.to_string(),
            total_entries: 0,
            total_files: 0,
            total_dirs: 0,
            total_unpacked_bytes: 0,
            truncated: false,
            entries: Vec::new(),
            error: Some(format!("Archive does not exist: {archive_path}")),
        };
    }

    let cap = if max_entries == 0 { 500 } else { max_entries };
    let output = match Command::new("/usr/bin/tar")
        .args(["-tvf", archive_path])
        .output()
    {
        Ok(o) => o,
        Err(e) => {
            return ArchiveInspectResult {
                ok: false,
                archive_path: archive_path.to_string(),
                total_entries: 0,
                total_files: 0,
                total_dirs: 0,
                total_unpacked_bytes: 0,
                truncated: false,
                entries: Vec::new(),
                error: Some(format!("Failed to invoke tar: {e}")),
            };
        }
    };

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
        return ArchiveInspectResult {
            ok: false,
            archive_path: archive_path.to_string(),
            total_entries: 0,
            total_files: 0,
            total_dirs: 0,
            total_unpacked_bytes: 0,
            truncated: false,
            entries: Vec::new(),
            error: Some(if stderr.is_empty() {
                "Unsupported or corrupted archive".to_string()
            } else {
                stderr
            }),
        };
    }

    let stdout = String::from_utf8_lossy(&output.stdout);
    let mut entries = Vec::new();
    let mut total_entries = 0usize;
    let mut total_files = 0usize;
    let mut total_dirs = 0usize;
    let mut total_unpacked_bytes = 0u64;
    let mut truncated = false;

    for line in stdout.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        if let Some(parsed) = parse_bsdtar_verbose_line(trimmed) {
            total_entries += 1;
            if parsed.is_dir {
                total_dirs += 1;
            } else {
                total_files += 1;
                total_unpacked_bytes = total_unpacked_bytes.saturating_add(parsed.size);
            }
            if entries.len() < cap {
                entries.push(parsed);
            } else {
                truncated = true;
            }
        }
    }

    ArchiveInspectResult {
        ok: true,
        archive_path: archive_path.to_string(),
        total_entries,
        total_files,
        total_dirs,
        total_unpacked_bytes,
        truncated,
        entries,
        error: None,
    }
}

fn parse_bsdtar_verbose_line(line: &str) -> Option<ArchiveMemberInfo> {
    // Example bsdtar -tvf line on macOS:
    // -rw-r--r--  0 domosi staff    2048 Dec 12 07:10 alpha_dir/nested.bin
    // drwxr-xr-x  0 domosi staff       0 Dec 12 07:10 alpha_dir/
    let mut cols = line.split_whitespace();
    let perms = cols.next()?.to_string();
    let _links = cols.next()?;
    let _owner = cols.next()?;
    let _group = cols.next()?;
    let size_tok = cols.next()?;
    let size = size_tok.parse::<u64>().unwrap_or(0);
    let _m1 = cols.next()?;
    let _m2 = cols.next()?;
    let time_or_year = cols.next()?;

    // Extract remainder after time_or_year token to preserve spaces in filenames
    let marker_idx = line.find(time_or_year)?;
    let after_time = line[marker_idx + time_or_year.len()..].trim_start();
    if after_time.is_empty() {
        return None;
    }
    let clean_path = after_time
        .split(" -> ")
        .next()
        .unwrap_or(after_time)
        .to_string();
    let is_dir = perms.starts_with('d') || clean_path.ends_with('/');

    Some(ArchiveMemberInfo {
        path: clean_path,
        is_dir,
        size,
        permissions: perms,
    })
}

/// Total Commander `Alt+F5`: Packs selected files and folders into `.zip`, `.7z`, `.tar.gz`,
/// `.tar.xz`, `.tar.bz2`, or `.tar` with clean relative paths.
pub fn pack_archive(
    sources: &[String],
    archive_dest_path: &str,
    format_hint: &str,
    overwrite: bool,
) -> ArchiveOpResult {
    if sources.is_empty() {
        return ArchiveOpResult {
            ok: false,
            archive_path: String::new(),
            dest_path: String::new(),
            message: "No source items selected to pack".to_string(),
        };
    }

    let trimmed_dest = archive_dest_path.trim();
    if trimmed_dest.is_empty() {
        return ArchiveOpResult {
            ok: false,
            archive_path: String::new(),
            dest_path: String::new(),
            message: "Archive target path cannot be empty".to_string(),
        };
    }

    let fmt = resolve_pack_format(trimmed_dest, format_hint);
    let dest_path = ensure_archive_extension(trimmed_dest, &fmt);
    let dest_buf = PathBuf::from(&dest_path);

    if dest_buf.exists() {
        if !overwrite {
            return ArchiveOpResult {
                ok: false,
                archive_path: dest_path.clone(),
                dest_path,
                message: "Archive already exists (enable overwrite or choose a new name)".to_string(),
            };
        }
        let _ = fs::remove_file(&dest_buf);
    }

    if let Some(parent) = dest_buf.parent() {
        if let Err(e) = fs::create_dir_all(parent) {
            return ArchiveOpResult {
                ok: false,
                archive_path: dest_path.clone(),
                dest_path,
                message: format!("Cannot create destination directory: {e}"),
            };
        }
    }

    let abs_dest = if dest_buf.is_absolute() {
        dest_buf.clone()
    } else {
        std::env::current_dir()
            .unwrap_or_else(|_| PathBuf::from("/"))
            .join(&dest_buf)
    };
    let abs_dest_str = abs_dest.to_string_lossy().into_owned();

    let src_paths: Vec<PathBuf> = sources.iter().map(PathBuf::from).collect();
    let common_base = common_ancestor_dir(&src_paths);

    let cmd_res = if fmt == "zip" {
        if let Some(ref base) = common_base {
            let rels: Vec<String> = src_paths
                .iter()
                .filter_map(|p| p.strip_prefix(base).ok())
                .map(|r| r.to_string_lossy().into_owned())
                .filter(|s| !s.is_empty())
                .collect();
            Command::new("/usr/bin/zip")
                .current_dir(base)
                .arg("-r")
                .arg("-y")
                .arg("-q")
                .arg(&abs_dest_str)
                .args(&rels)
                .output()
        } else {
            let mut args = vec![
                "--format".to_string(),
                "zip".to_string(),
                "-cf".to_string(),
                abs_dest_str.clone(),
            ];
            append_tar_c_args(&src_paths, &mut args);
            Command::new("/usr/bin/tar").args(&args).output()
        }
    } else {
        let mut args: Vec<String> = match fmt.as_str() {
            "7z" => vec![
                "--format".to_string(),
                "7zip".to_string(),
                "-cf".to_string(),
                abs_dest_str.clone(),
            ],
            "tar.gz" => vec!["-czf".to_string(), abs_dest_str.clone()],
            "tar.xz" => vec!["-cJf".to_string(), abs_dest_str.clone()],
            "tar.bz2" => vec!["-cjf".to_string(), abs_dest_str.clone()],
            _ => vec!["-cf".to_string(), abs_dest_str.clone()],
        };

        if let Some(ref base) = common_base {
            args.push("-C".to_string());
            args.push(base.to_string_lossy().into_owned());
            for p in &src_paths {
                if let Ok(rel) = p.strip_prefix(base) {
                    let s = rel.to_string_lossy().into_owned();
                    if !s.is_empty() {
                        args.push(s);
                    }
                }
            }
        } else {
            append_tar_c_args(&src_paths, &mut args);
        }
        Command::new("/usr/bin/tar").args(&args).output()
    };

    match cmd_res {
        Ok(out) if out.status.success() => {
            let sz = fs::metadata(&abs_dest).map(|m| m.len()).unwrap_or(0);
            ArchiveOpResult {
                ok: true,
                archive_path: abs_dest_str.clone(),
                dest_path: abs_dest_str,
                message: format!(
                    "Packed {} item(s) → {} ({} bytes)",
                    sources.len(),
                    abs_dest
                        .file_name()
                        .map(|n| n.to_string_lossy().into_owned())
                        .unwrap_or_default(),
                    sz
                ),
            }
        }
        Ok(out) => {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            ArchiveOpResult {
                ok: false,
                archive_path: abs_dest_str.clone(),
                dest_path: abs_dest_str,
                message: format!(
                    "Pack failed: {}",
                    if err.is_empty() {
                        "archiver exited with error"
                    } else {
                        &err
                    }
                ),
            }
        }
        Err(e) => ArchiveOpResult {
            ok: false,
            archive_path: abs_dest_str.clone(),
            dest_path: abs_dest_str,
            message: format!("Failed to start archiver: {e}"),
        },
    }
}

/// Total Commander `Alt+F9`: Extracts an archive (`.zip`, `.7z`, `.tar*`, `.xar`) into `dest_dir`.
pub fn unpack_archive(archive_path: &str, dest_dir: &str) -> ArchiveOpResult {
    let arc = Path::new(archive_path);
    if !arc.is_file() {
        return ArchiveOpResult {
            ok: false,
            archive_path: archive_path.to_string(),
            dest_path: dest_dir.to_string(),
            message: format!("Archive not found: {archive_path}"),
        };
    }

    if let Err(e) = fs::create_dir_all(dest_dir) {
        return ArchiveOpResult {
            ok: false,
            archive_path: archive_path.to_string(),
            dest_path: dest_dir.to_string(),
            message: format!("Failed to create destination {dest_dir}: {e}"),
        };
    }

    let lower = archive_path.to_ascii_lowercase();
    if lower.ends_with(".zip") {
        if let Ok(out) = Command::new("/usr/bin/ditto")
            .args(["-x", "-k", archive_path, dest_dir])
            .output()
        {
            if out.status.success() {
                return ArchiveOpResult {
                    ok: true,
                    archive_path: archive_path.to_string(),
                    dest_path: dest_dir.to_string(),
                    message: format!("Extracted {} → {}", arc.display(), dest_dir),
                };
            }
        }
    }

    match Command::new("/usr/bin/tar")
        .args(["-xf", archive_path, "-C", dest_dir])
        .output()
    {
        Ok(out) if out.status.success() => ArchiveOpResult {
            ok: true,
            archive_path: archive_path.to_string(),
            dest_path: dest_dir.to_string(),
            message: format!("Extracted {} → {}", arc.display(), dest_dir),
        },
        Ok(out) => {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            ArchiveOpResult {
                ok: false,
                archive_path: archive_path.to_string(),
                dest_path: dest_dir.to_string(),
                message: format!("Extraction failed: {err}"),
            }
        }
        Err(e) => ArchiveOpResult {
            ok: false,
            archive_path: archive_path.to_string(),
            dest_path: dest_dir.to_string(),
            message: format!("Failed to run extractor: {e}"),
        },
    }
}

fn resolve_pack_format(dest: &str, hint: &str) -> String {
    let h = hint.trim().to_ascii_lowercase();
    if matches!(
        h.as_str(),
        "zip" | "7z" | "tar.gz" | "tar.xz" | "tar.bz2" | "tar"
    ) {
        return h;
    }
    let lower = dest.to_ascii_lowercase();
    if lower.ends_with(".7z") {
        "7z".to_string()
    } else if lower.ends_with(".tar.gz") || lower.ends_with(".tgz") {
        "tar.gz".to_string()
    } else if lower.ends_with(".tar.xz") || lower.ends_with(".txz") {
        "tar.xz".to_string()
    } else if lower.ends_with(".tar.bz2") || lower.ends_with(".tbz2") {
        "tar.bz2".to_string()
    } else if lower.ends_with(".tar") {
        "tar".to_string()
    } else {
        "zip".to_string()
    }
}

fn ensure_archive_extension(dest: &str, fmt: &str) -> String {
    let lower = dest.to_ascii_lowercase();
    let expected = format!(".{fmt}");
    if lower.ends_with(&expected)
        || (fmt == "tar.gz" && lower.ends_with(".tgz"))
        || (fmt == "tar.xz" && lower.ends_with(".txz"))
        || (fmt == "tar.bz2" && lower.ends_with(".tbz2"))
    {
        return dest.to_string();
    }
    // Strip any old known archive suffix before appending the chosen format extension
    for known in [
        ".tar.gz", ".tar.xz", ".tar.bz2", ".tgz", ".txz", ".tbz2", ".zip", ".7z", ".tar",
    ] {
        if lower.ends_with(known) && dest.len() > known.len() {
            return format!("{}{}", &dest[..dest.len() - known.len()], expected);
        }
    }
    format!("{dest}{expected}")
}

fn common_ancestor_dir(paths: &[PathBuf]) -> Option<PathBuf> {
    let first_parent = paths.first()?.parent()?.to_path_buf();
    if first_parent.as_os_str().is_empty() {
        return None;
    }
    let mut candidate = first_parent;
    for p in paths.iter().skip(1) {
        let par = p.parent()?;
        while !par.starts_with(&candidate) {
            candidate = candidate.parent()?.to_path_buf();
        }
    }
    if candidate == Path::new("/") {
        None
    } else {
        Some(candidate)
    }
}

fn append_tar_c_args(paths: &[PathBuf], args: &mut Vec<String>) {
    for p in paths {
        if let (Some(parent), Some(name)) = (p.parent(), p.file_name()) {
            let par_str = if parent.as_os_str().is_empty() {
                ".".to_string()
            } else {
                parent.to_string_lossy().into_owned()
            };
            args.push("-C".to_string());
            args.push(par_str);
            args.push(name.to_string_lossy().into_owned());
        }
    }
}
