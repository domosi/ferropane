use crate::entry::natural_cmp;
use regex::{Regex, RegexBuilder};
use serde::{Deserialize, Serialize};
use std::cmp::Ordering;
use std::fs;
use std::io::{BufRead, BufReader, Read};
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_SCAN_ENTRIES: usize = 500_000;
const MAX_CONTENT_SCAN_BYTES: u64 = 64 * 1024 * 1024; // 64 MB streaming text grep

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchOptions {
    pub recursive: bool,
    pub show_hidden: bool,
    pub case_sensitive: bool,
    pub use_regex: bool,
    pub min_size: u64,
    pub max_size: u64,
    pub max_age_days: u32,
    pub max_results: usize,
}

impl Default for SearchOptions {
    fn default() -> Self {
        Self {
            recursive: true,
            show_hidden: false,
            case_sensitive: false,
            use_regex: false,
            min_size: 0,
            max_size: 0,
            max_age_days: 0,
            max_results: 2_000,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchHitItem {
    pub name: String,
    pub rel_path: String,
    pub full_path: String,
    pub parent_dir: String,
    pub is_dir: bool,
    pub size: u64,
    pub modified_sec: i64,
    pub is_prefix_match: bool,
    pub matched_line: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DirSearchResult {
    pub ok: bool,
    pub root_dir: String,
    pub scanned_count: usize,
    pub truncated: bool,
    pub items: Vec<SearchHitItem>,
    pub error: Option<String>,
}

pub fn search_directory(
    root_dir: &str,
    name_query: &str,
    content_query: &str,
    recursive: bool,
    show_hidden: bool,
    max_results: usize,
) -> DirSearchResult {
    search_directory_advanced(
        root_dir,
        name_query,
        content_query,
        SearchOptions {
            recursive,
            show_hidden,
            max_results: if max_results == 0 { 2_000 } else { max_results },
            ..SearchOptions::default()
        },
    )
}

pub fn search_directory_advanced(
    root_dir: &str,
    name_query: &str,
    content_query: &str,
    opts: SearchOptions,
) -> DirSearchResult {
    let root_path = Path::new(root_dir);
    if !root_path.exists() || !root_path.is_dir() {
        return DirSearchResult {
            ok: false,
            root_dir: root_dir.to_string(),
            scanned_count: 0,
            truncated: false,
            items: Vec::new(),
            error: Some(format!("Directory does not exist: {}", root_dir)),
        };
    }

    let raw_name = name_query.trim();
    let raw_content = content_query.trim();
    let q_name = if opts.case_sensitive {
        raw_name.to_string()
    } else {
        raw_name.to_lowercase()
    };
    let q_content = if opts.case_sensitive {
        raw_content.to_string()
    } else {
        raw_content.to_lowercase()
    };

    let name_regex: Option<Regex> = if opts.use_regex && !raw_name.is_empty() {
        match RegexBuilder::new(raw_name)
            .case_insensitive(!opts.case_sensitive)
            .build()
        {
            Ok(re) => Some(re),
            Err(e) => {
                return DirSearchResult {
                    ok: false,
                    root_dir: root_dir.to_string(),
                    scanned_count: 0,
                    truncated: false,
                    items: Vec::new(),
                    error: Some(format!("Invalid filename regex: {e}")),
                };
            }
        }
    } else {
        None
    };

    let content_regex: Option<Regex> = if opts.use_regex && !raw_content.is_empty() {
        match RegexBuilder::new(raw_content)
            .case_insensitive(!opts.case_sensitive)
            .build()
        {
            Ok(re) => Some(re),
            Err(e) => {
                return DirSearchResult {
                    ok: false,
                    root_dir: root_dir.to_string(),
                    scanned_count: 0,
                    truncated: false,
                    items: Vec::new(),
                    error: Some(format!("Invalid content regex: {e}")),
                };
            }
        }
    } else {
        None
    };

    let has_wildcard = !opts.use_regex && (q_name.contains('*') || q_name.contains(';'));
    let cap = if opts.max_results == 0 {
        2_000
    } else {
        opts.max_results
    };

    let min_mtime_cutoff: Option<i64> = if opts.max_age_days > 0 {
        let now_sec = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs() as i64)
            .unwrap_or(0);
        Some(now_sec.saturating_sub(opts.max_age_days as i64 * 86_400))
    } else {
        None
    };

    let mut hits: Vec<SearchHitItem> = Vec::new();
    let mut scanned = 0usize;
    let mut truncated = false;
    let mut stack = vec![root_path.to_path_buf()];

    while let Some(dir) = stack.pop() {
        if scanned >= MAX_SCAN_ENTRIES || hits.len() >= cap * 2 {
            truncated = true;
            break;
        }
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };

        for entry in rd.flatten() {
            scanned += 1;
            if scanned >= MAX_SCAN_ENTRIES {
                truncated = true;
                break;
            }
            let file_name = entry.file_name().to_string_lossy().into_owned();
            if file_name.is_empty() {
                continue;
            }
            let is_hidden = file_name.starts_with('.');
            if !opts.show_hidden && is_hidden {
                continue;
            }

            let entry_path = entry.path();
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            let is_symlink = ft.is_symlink();
            let is_dir = if is_symlink {
                false
            } else {
                ft.is_dir()
            };

            if is_dir && opts.recursive {
                if !opts.show_hidden
                    && matches!(
                        file_name.as_str(),
                        "node_modules" | "target" | "build" | "Pods" | "DerivedData"
                    )
                {
                    // Check folder name itself without recursing unless hidden is enabled
                } else {
                    stack.push(entry_path.clone());
                }
            }

            let candidate_name = if opts.case_sensitive {
                file_name.clone()
            } else {
                file_name.to_lowercase()
            };

            let (name_matched, is_prefix) = if q_name.is_empty() {
                (true, false)
            } else if let Some(ref re) = name_regex {
                let m = re.find(&file_name);
                (m.is_some(), m.map(|x| x.start() == 0).unwrap_or(false))
            } else if has_wildcard {
                let matched = q_name
                    .split(|c| c == ';' || c == ',')
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty())
                    .any(|mask| wildcard_match(mask, &candidate_name));
                (
                    matched,
                    candidate_name.starts_with(q_name.trim_start_matches('*')),
                )
            } else {
                let starts = candidate_name.starts_with(&q_name);
                let contains = starts || candidate_name.contains(&q_name);
                (contains, starts)
            };

            if !name_matched {
                continue;
            }

            let (size, modified_sec) = match fs::metadata(&entry_path) {
                Ok(m) => {
                    let sz = if is_dir { 0 } else { m.len() };
                    let mtime = m
                        .modified()
                        .ok()
                        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                        .map(|d| d.as_secs() as i64)
                        .unwrap_or(0);
                    (sz, mtime)
                }
                Err(_) => (0, 0),
            };

            if !is_dir {
                if opts.min_size > 0 && size < opts.min_size {
                    continue;
                }
                if opts.max_size > 0 && size > opts.max_size {
                    continue;
                }
            } else if opts.min_size > 0 || opts.max_size > 0 {
                continue;
            }

            if let Some(cutoff) = min_mtime_cutoff {
                if modified_sec < cutoff {
                    continue;
                }
            }

            // Full-file streaming content search
            let mut matched_line: Option<String> = None;
            if !q_content.is_empty() {
                if is_dir {
                    continue;
                }
                match find_content_snippet_streaming(
                    &entry_path,
                    &q_content,
                    opts.case_sensitive,
                    content_regex.as_ref(),
                ) {
                    Some(snippet) => matched_line = Some(snippet),
                    None => continue,
                }
            }

            let rel_path = entry_path
                .strip_prefix(root_path)
                .unwrap_or(&entry_path)
                .to_string_lossy()
                .into_owned();
            let parent_dir = entry_path
                .parent()
                .unwrap_or(root_path)
                .to_string_lossy()
                .into_owned();

            hits.push(SearchHitItem {
                name: file_name,
                rel_path,
                full_path: entry_path.to_string_lossy().into_owned(),
                parent_dir,
                is_dir,
                size,
                modified_sec,
                is_prefix_match: is_prefix,
                matched_line,
            });
        }
    }

    hits.sort_by(|a, b| {
        if a.is_prefix_match != b.is_prefix_match {
            return if a.is_prefix_match {
                Ordering::Less
            } else {
                Ordering::Greater
            };
        }
        let depth_a = a.rel_path.matches('/').count();
        let depth_b = b.rel_path.matches('/').count();
        if depth_a != depth_b {
            return depth_a.cmp(&depth_b);
        }
        if a.is_dir != b.is_dir {
            return if a.is_dir {
                Ordering::Less
            } else {
                Ordering::Greater
            };
        }
        natural_cmp(&a.name, &b.name)
    });

    if hits.len() > cap {
        truncated = true;
        hits.truncate(cap);
    }

    DirSearchResult {
        ok: true,
        root_dir: root_dir.to_string(),
        scanned_count: scanned,
        truncated,
        items: hits,
        error: None,
    }
}

fn find_content_snippet_streaming(
    path: &Path,
    query_cmp: &str,
    case_sensitive: bool,
    content_regex: Option<&Regex>,
) -> Option<String> {
    let meta = fs::metadata(path).ok()?;
    if meta.len() == 0 || meta.len() > MAX_CONTENT_SCAN_BYTES {
        return None;
    }

    // Binary probe on first 2048 bytes
    {
        let mut probe_f = fs::File::open(path).ok()?;
        let mut probe_buf = [0u8; 2048];
        let n = probe_f.read(&mut probe_buf).ok()?;
        if probe_buf[..n].contains(&0) {
            return None;
        }
    }

    let f = fs::File::open(path).ok()?;
    let mut reader = BufReader::with_capacity(64 * 1024, f);
    let mut line_buf = Vec::with_capacity(256);
    let mut line_no = 0usize;

    loop {
        line_buf.clear();
        let n = reader.read_until(b'\n', &mut line_buf).ok()?;
        if n == 0 {
            break;
        }
        line_no += 1;
        let line_cow = String::from_utf8_lossy(&line_buf);
        let matched = if let Some(re) = content_regex {
            re.is_match(&line_cow)
        } else if case_sensitive {
            line_cow.contains(query_cmp)
        } else {
            line_cow.to_lowercase().contains(query_cmp)
        };

        if matched {
            let trimmed = line_cow.trim();
            let snippet = if trimmed.chars().count() > 96 {
                let s: String = trimmed.chars().take(96).collect();
                format!("L{line_no}: {s}…")
            } else {
                format!("L{line_no}: {trimmed}")
            };
            return Some(snippet);
        }
    }
    None
}

fn wildcard_match(pattern: &str, text: &str) -> bool {
    if pattern == "*" || pattern == "*.*" {
        return true;
    }
    let parts: Vec<&str> = pattern.split('*').collect();
    if parts.len() == 1 {
        return text.contains(pattern);
    }
    let mut pos = 0usize;
    for (i, part) in parts.iter().enumerate() {
        if part.is_empty() {
            continue;
        }
        if i == 0 && !pattern.starts_with('*') {
            if !text.starts_with(part) {
                return false;
            }
            pos = part.len();
        } else if i == parts.len() - 1 && !pattern.ends_with('*') {
            return text[pos..].ends_with(part);
        } else if let Some(found) = text[pos..].find(part) {
            pos += found + part.len();
        } else {
            return false;
        }
    }
    true
}
