use crate::entry::natural_cmp;
use crate::pane::wildcard_match;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{BufReader, Read};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

const MAX_COMPARE_ENTRIES_PER_SIDE: usize = 250_000;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct CompareEntry {
    pub rel_path: String,
    pub is_dir: bool,
    /// "only_left", "only_right", "different", "identical"
    pub status: String,
    /// "left", "right", "same"
    pub newer_side: String,
    pub left_size: u64,
    pub right_size: u64,
    pub left_modified: i64,
    pub right_modified: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DirCompareResult {
    pub ok: bool,
    pub left_root: String,
    pub right_root: String,
    pub compare_content: bool,
    pub truncated: bool,
    pub only_left_count: usize,
    pub only_right_count: usize,
    pub different_count: usize,
    pub identical_count: usize,
    pub items: Vec<CompareEntry>,
    pub error: Option<String>,
}

struct FileStatInfo {
    full_path: PathBuf,
    is_dir: bool,
    is_symlink: bool,
    link_target: Option<PathBuf>,
    size: u64,
    modified_sec: i64,
}

pub fn compare_directories(
    left_dir: &str,
    right_dir: &str,
    compare_content: bool,
    show_hidden: bool,
) -> DirCompareResult {
    compare_directories_ex(left_dir, right_dir, compare_content, show_hidden, "")
}

pub fn compare_directories_ex(
    left_dir: &str,
    right_dir: &str,
    compare_content: bool,
    show_hidden: bool,
    file_mask: &str,
) -> DirCompareResult {
    let left_root = PathBuf::from(left_dir);
    let right_root = PathBuf::from(right_dir);

    if !left_root.is_dir() || !right_root.is_dir() {
        return DirCompareResult {
            ok: false,
            left_root: left_dir.to_string(),
            right_root: right_dir.to_string(),
            compare_content,
            truncated: false,
            only_left_count: 0,
            only_right_count: 0,
            different_count: 0,
            identical_count: 0,
            items: Vec::new(),
            error: Some("Both panes must point to valid directories.".to_string()),
        };
    }

    let mut left_map: BTreeMap<String, FileStatInfo> = BTreeMap::new();
    let mut right_map: BTreeMap<String, FileStatInfo> = BTreeMap::new();
    let mut truncated = false;

    collect_tree(
        &left_root,
        &left_root,
        show_hidden,
        file_mask,
        &mut left_map,
        MAX_COMPARE_ENTRIES_PER_SIDE,
        &mut truncated,
    );
    collect_tree(
        &right_root,
        &right_root,
        show_hidden,
        file_mask,
        &mut right_map,
        MAX_COMPARE_ENTRIES_PER_SIDE,
        &mut truncated,
    );

    let mut all_keys: Vec<String> = left_map
        .keys()
        .chain(right_map.keys())
        .cloned()
        .collect();
    all_keys.sort_by(|a, b| natural_cmp(a, b));
    all_keys.dedup();

    let mut only_left_count = 0usize;
    let mut only_right_count = 0usize;
    let mut different_count = 0usize;
    let mut identical_count = 0usize;
    let mut items = Vec::with_capacity(all_keys.len());

    for rel in all_keys {
        match (left_map.get(&rel), right_map.get(&rel)) {
            (Some(l), None) => {
                only_left_count += 1;
                items.push(CompareEntry {
                    rel_path: rel,
                    is_dir: l.is_dir,
                    status: "only_left".to_string(),
                    newer_side: "left".to_string(),
                    left_size: l.size,
                    right_size: 0,
                    left_modified: l.modified_sec,
                    right_modified: 0,
                });
            }
            (None, Some(r)) => {
                only_right_count += 1;
                items.push(CompareEntry {
                    rel_path: rel,
                    is_dir: r.is_dir,
                    status: "only_right".to_string(),
                    newer_side: "right".to_string(),
                    left_size: 0,
                    right_size: r.size,
                    left_modified: 0,
                    right_modified: r.modified_sec,
                });
            }
            (Some(l), Some(r)) => {
                if l.is_dir && r.is_dir {
                    identical_count += 1;
                    items.push(CompareEntry {
                        rel_path: rel,
                        is_dir: true,
                        status: "identical".to_string(),
                        newer_side: "same".to_string(),
                        left_size: 0,
                        right_size: 0,
                        left_modified: l.modified_sec,
                        right_modified: r.modified_sec,
                    });
                    continue;
                }

                let newer_side = if l.modified_sec > r.modified_sec {
                    "left"
                } else if r.modified_sec > l.modified_sec {
                    "right"
                } else {
                    "same"
                };

                let is_same = if l.is_symlink || r.is_symlink {
                    l.is_symlink && r.is_symlink && l.link_target == r.link_target
                } else if l.is_dir != r.is_dir || l.size != r.size {
                    false
                } else if compare_content {
                    files_have_identical_bytes(&l.full_path, &r.full_path)
                } else {
                    (l.modified_sec - r.modified_sec).abs() <= 1
                };

                if is_same {
                    identical_count += 1;
                    items.push(CompareEntry {
                        rel_path: rel,
                        is_dir: l.is_dir,
                        status: "identical".to_string(),
                        newer_side: "same".to_string(),
                        left_size: l.size,
                        right_size: r.size,
                        left_modified: l.modified_sec,
                        right_modified: r.modified_sec,
                    });
                } else {
                    different_count += 1;
                    items.push(CompareEntry {
                        rel_path: rel,
                        is_dir: l.is_dir,
                        status: "different".to_string(),
                        newer_side: newer_side.to_string(),
                        left_size: l.size,
                        right_size: r.size,
                        left_modified: l.modified_sec,
                        right_modified: r.modified_sec,
                    });
                }
            }
            (None, None) => {}
        }
    }

    DirCompareResult {
        ok: true,
        left_root: left_dir.to_string(),
        right_root: right_dir.to_string(),
        compare_content,
        truncated,
        only_left_count,
        only_right_count,
        different_count,
        identical_count,
        items,
        error: None,
    }
}

fn matches_compare_mask(file_name: &str, raw_mask: &str) -> bool {
    let trimmed = raw_mask.trim().to_lowercase();
    if trimmed.is_empty() || trimmed == "*" || trimmed == "*.*" {
        return true;
    }
    let lower = file_name.to_lowercase();
    let mut includes: Vec<&str> = Vec::new();
    let mut excludes: Vec<&str> = Vec::new();

    for token in trimmed
        .split(|c| c == ';' || c == ',')
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
    {
        if let Some(ex) = token.strip_prefix('-').or_else(|| token.strip_prefix('!')) {
            let ex = ex.trim();
            if !ex.is_empty() {
                excludes.push(ex);
            }
        } else {
            includes.push(token);
        }
    }

    if excludes.iter().any(|m| wildcard_match(m, &lower)) {
        return false;
    }
    if includes.is_empty() {
        return true;
    }
    includes.iter().any(|m| wildcard_match(m, &lower))
}

fn collect_tree(
    root: &Path,
    current: &Path,
    show_hidden: bool,
    file_mask: &str,
    out: &mut BTreeMap<String, FileStatInfo>,
    max_entries: usize,
    truncated: &mut bool,
) {
    if out.len() >= max_entries {
        *truncated = true;
        return;
    }
    let Ok(rd) = fs::read_dir(current) else {
        return;
    };
    for entry in rd.flatten() {
        if out.len() >= max_entries {
            *truncated = true;
            break;
        }
        let name = entry.file_name().to_string_lossy().into_owned();
        if name == ".DS_Store" || (!show_hidden && name.starts_with('.')) {
            continue;
        }
        let path = entry.path();
        let Ok(rel) = path.strip_prefix(root) else {
            continue;
        };
        let rel_str = rel.to_string_lossy().into_owned();
        let Ok(ft) = entry.file_type() else {
            continue;
        };
        let is_symlink = ft.is_symlink();
        let meta = fs::symlink_metadata(&path);
        let (is_dir, size, modified_sec) = match meta {
            Ok(m) => {
                let d = !is_symlink && m.is_dir();
                let sz = if d { 0 } else { m.len() };
                let mtime = m
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|dur| dur.as_secs() as i64)
                    .unwrap_or(0);
                (d, sz, mtime)
            }
            Err(_) => continue,
        };

        if !is_dir && !matches_compare_mask(&name, file_mask) {
            continue;
        }

        // When a filter mask is active, do not clutter results with empty directory rows
        let has_mask = !file_mask.trim().is_empty()
            && file_mask.trim() != "*"
            && file_mask.trim() != "*.*";

        if !is_dir || !has_mask {
            out.insert(
                rel_str,
                FileStatInfo {
                    full_path: path.clone(),
                    is_dir,
                    is_symlink,
                    link_target: if is_symlink {
                        fs::read_link(&path).ok()
                    } else {
                        None
                    },
                    size,
                    modified_sec,
                },
            );
        }

        if is_dir {
            collect_tree(
                root,
                &path,
                show_hidden,
                file_mask,
                out,
                max_entries,
                truncated,
            );
        }
    }
}

fn files_have_identical_bytes(a: &Path, b: &Path) -> bool {
    let (Ok(fa), Ok(fb)) = (File::open(a), File::open(b)) else {
        return false;
    };
    let mut ra = BufReader::with_capacity(64 * 1024, fa);
    let mut rb = BufReader::with_capacity(64 * 1024, fb);
    let mut buf_a = [0u8; 16384];
    let mut buf_b = [0u8; 16384];

    loop {
        let Ok(na) = ra.read(&mut buf_a) else {
            return false;
        };
        let Ok(nb) = rb.read(&mut buf_b) else {
            return false;
        };
        if na != nb {
            return false;
        }
        if na == 0 {
            return true;
        }
        if buf_a[..na] != buf_b[..nb] {
            return false;
        }
    }
}
