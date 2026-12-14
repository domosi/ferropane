use memmap2::Mmap;
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::path::Path;

const MAX_TEXT_DIFF_BYTES: u64 = 8 * 1024 * 1024; // 8 MB text diff cap before falling back to binary hex diff
const MAX_LCS_WINDOW: usize = 2_200;
const MAX_RENDERED_DIFF_ROWS: usize = 5_000;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiffRowItem {
    /// "equal", "modified", "only_left", "only_right"
    pub kind: String,
    pub left_line_no: usize,
    pub right_line_no: usize,
    pub left_text: String,
    pub right_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FileContentDiffResult {
    pub ok: bool,
    pub left_path: String,
    pub right_path: String,
    pub left_size: u64,
    pub right_size: u64,
    pub is_binary: bool,
    pub identical: bool,
    pub diff_block_count: usize,
    pub diff_row_indices: Vec<usize>,
    pub truncated: bool,
    pub rows: Vec<DiffRowItem>,
    pub error: Option<String>,
}

pub fn compare_files_by_content(
    left_path: &str,
    right_path: &str,
    ignore_whitespace: bool,
    ignore_case: bool,
) -> FileContentDiffResult {
    let lp = Path::new(left_path);
    let rp = Path::new(right_path);

    if !lp.is_file() || !rp.is_file() {
        return FileContentDiffResult {
            ok: false,
            left_path: left_path.to_string(),
            right_path: right_path.to_string(),
            left_size: 0,
            right_size: 0,
            is_binary: false,
            identical: false,
            diff_block_count: 0,
            diff_row_indices: Vec::new(),
            truncated: false,
            rows: Vec::new(),
            error: Some("Both left and right targets must be regular files.".to_string()),
        };
    }

    let left_size = fs::metadata(lp).map(|m| m.len()).unwrap_or(0);
    let right_size = fs::metadata(rp).map(|m| m.len()).unwrap_or(0);

    let (Ok(lf), Ok(rf)) = (File::open(lp), File::open(rp)) else {
        return FileContentDiffResult {
            ok: false,
            left_path: left_path.to_string(),
            right_path: right_path.to_string(),
            left_size,
            right_size,
            is_binary: false,
            identical: false,
            diff_block_count: 0,
            diff_row_indices: Vec::new(),
            truncated: false,
            rows: Vec::new(),
            error: Some("Failed to open one or both files for comparison.".to_string()),
        };
    };

    let left_mmap = if left_size > 0 {
        unsafe { Mmap::map(&lf).ok() }
    } else {
        None
    };
    let right_mmap = if right_size > 0 {
        unsafe { Mmap::map(&rf).ok() }
    } else {
        None
    };

    let left_bytes: &[u8] = left_mmap.as_deref().unwrap_or(&[]);
    let right_bytes: &[u8] = right_mmap.as_deref().unwrap_or(&[]);

    let left_bin = left_bytes[..left_bytes.len().min(4096)].contains(&0);
    let right_bin = right_bytes[..right_bytes.len().min(4096)].contains(&0);
    let use_binary = left_bin
        || right_bin
        || left_size > MAX_TEXT_DIFF_BYTES
        || right_size > MAX_TEXT_DIFF_BYTES;

    if use_binary {
        return compare_binary_slices(
            left_path,
            right_path,
            left_size,
            right_size,
            left_bytes,
            right_bytes,
        );
    }

    let left_str = String::from_utf8_lossy(left_bytes);
    let right_str = String::from_utf8_lossy(right_bytes);
    let left_lines: Vec<&str> = left_str.lines().collect();
    let right_lines: Vec<&str> = right_str.lines().collect();

    let left_keys: Vec<String> = left_lines
        .iter()
        .map(|l| normalize_line(l, ignore_whitespace, ignore_case))
        .collect();
    let right_keys: Vec<String> = right_lines
        .iter()
        .map(|l| normalize_line(l, ignore_whitespace, ignore_case))
        .collect();

    if left_keys == right_keys {
        let mut rows = Vec::with_capacity(left_lines.len().min(MAX_RENDERED_DIFF_ROWS));
        let truncated = left_lines.len() > MAX_RENDERED_DIFF_ROWS;
        for i in 0..left_lines.len().min(MAX_RENDERED_DIFF_ROWS) {
            rows.push(DiffRowItem {
                kind: "equal".to_string(),
                left_line_no: i + 1,
                right_line_no: i + 1,
                left_text: left_lines[i].to_string(),
                right_text: right_lines.get(i).copied().unwrap_or("").to_string(),
            });
        }
        return FileContentDiffResult {
            ok: true,
            left_path: left_path.to_string(),
            right_path: right_path.to_string(),
            left_size,
            right_size,
            is_binary: false,
            identical: true,
            diff_block_count: 0,
            diff_row_indices: Vec::new(),
            truncated,
            rows,
            error: None,
        };
    }

    let raw_ops = compute_line_diff_ops(&left_keys, &right_keys);
    let (mut rows, truncated) = pair_ops_into_side_by_side_rows(&raw_ops, &left_lines, &right_lines);

    let mut diff_row_indices = Vec::new();
    let mut prev_was_diff = false;
    for (idx, r) in rows.iter().enumerate() {
        let is_diff = r.kind != "equal";
        if is_diff && !prev_was_diff {
            diff_row_indices.push(idx);
        }
        prev_was_diff = is_diff;
    }

    if rows.len() > MAX_RENDERED_DIFF_ROWS {
        rows.truncate(MAX_RENDERED_DIFF_ROWS);
    }

    FileContentDiffResult {
        ok: true,
        left_path: left_path.to_string(),
        right_path: right_path.to_string(),
        left_size,
        right_size,
        is_binary: false,
        identical: diff_row_indices.is_empty(),
        diff_block_count: diff_row_indices.len(),
        diff_row_indices,
        truncated,
        rows,
        error: None,
    }
}

fn normalize_line(line: &str, ignore_ws: bool, ignore_case: bool) -> String {
    let mut s = if ignore_ws {
        line.split_whitespace().collect::<Vec<_>>().join(" ")
    } else {
        line.trim_end_matches('\r').to_string()
    };
    if ignore_case {
        s = s.to_lowercase();
    }
    s
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum LineOp {
    Equal(usize, usize),
    LeftOnly(usize),
    RightOnly(usize),
}

fn compute_line_diff_ops(left: &[String], right: &[String]) -> Vec<LineOp> {
    let mut prefix = 0usize;
    while prefix < left.len() && prefix < right.len() && left[prefix] == right[prefix] {
        prefix += 1;
    }

    let mut left_end = left.len();
    let mut right_end = right.len();
    while left_end > prefix
        && right_end > prefix
        && left[left_end - 1] == right[right_end - 1]
    {
        left_end -= 1;
        right_end -= 1;
    }

    let mut ops = Vec::with_capacity(left.len().max(right.len()));
    for i in 0..prefix {
        ops.push(LineOp::Equal(i, i));
    }

    let mid_l = &left[prefix..left_end];
    let mid_r = &right[prefix..right_end];

    if mid_l.is_empty() {
        for j in prefix..right_end {
            ops.push(LineOp::RightOnly(j));
        }
    } else if mid_r.is_empty() {
        for i in prefix..left_end {
            ops.push(LineOp::LeftOnly(i));
        }
    } else if mid_l.len() <= MAX_LCS_WINDOW && mid_r.len() <= MAX_LCS_WINDOW {
        // Exact DP LCS on trimmed middle region
        let n = mid_l.len();
        let m = mid_r.len();
        let stride = m + 1;
        let mut dp = vec![0u32; (n + 1) * stride];
        for i in (0..n).rev() {
            for j in (0..m).rev() {
                dp[i * stride + j] = if mid_l[i] == mid_r[j] {
                    dp[(i + 1) * stride + (j + 1)] + 1
                } else {
                    dp[(i + 1) * stride + j].max(dp[i * stride + (j + 1)])
                };
            }
        }
        let mut i = 0usize;
        let mut j = 0usize;
        while i < n && j < m {
            if mid_l[i] == mid_r[j] {
                ops.push(LineOp::Equal(prefix + i, prefix + j));
                i += 1;
                j += 1;
            } else if dp[(i + 1) * stride + j] >= dp[i * stride + (j + 1)] {
                ops.push(LineOp::LeftOnly(prefix + i));
                i += 1;
            } else {
                ops.push(LineOp::RightOnly(prefix + j));
                j += 1;
            }
        }
        while i < n {
            ops.push(LineOp::LeftOnly(prefix + i));
            i += 1;
        }
        while j < m {
            ops.push(LineOp::RightOnly(prefix + j));
            j += 1;
        }
    } else {
        // Greedy lookahead anchor alignment for very large files (> 2,200 changed middle lines)
        let mut i = 0usize;
        let mut j = 0usize;
        const LOOKAHEAD: usize = 32;
        while i < mid_l.len() && j < mid_r.len() {
            if mid_l[i] == mid_r[j] {
                ops.push(LineOp::Equal(prefix + i, prefix + j));
                i += 1;
                j += 1;
                continue;
            }
            let mut found_r = None;
            for k in 1..=LOOKAHEAD.min(mid_r.len() - 1 - j) {
                if mid_l[i] == mid_r[j + k] {
                    found_r = Some(k);
                    break;
                }
            }
            let mut found_l = None;
            for k in 1..=LOOKAHEAD.min(mid_l.len() - 1 - i) {
                if mid_l[i + k] == mid_r[j] {
                    found_l = Some(k);
                    break;
                }
            }
            match (found_l, found_r) {
                (Some(kl), Some(kr)) if kl <= kr => {
                    for step in 0..kl {
                        ops.push(LineOp::LeftOnly(prefix + i + step));
                    }
                    i += kl;
                }
                (_, Some(kr)) => {
                    for step in 0..kr {
                        ops.push(LineOp::RightOnly(prefix + j + step));
                    }
                    j += kr;
                }
                (Some(kl), None) => {
                    for step in 0..kl {
                        ops.push(LineOp::LeftOnly(prefix + i + step));
                    }
                    i += kl;
                }
                (None, None) => {
                    ops.push(LineOp::LeftOnly(prefix + i));
                    ops.push(LineOp::RightOnly(prefix + j));
                    i += 1;
                    j += 1;
                }
            }
        }
        while i < mid_l.len() {
            ops.push(LineOp::LeftOnly(prefix + i));
            i += 1;
        }
        while j < mid_r.len() {
            ops.push(LineOp::RightOnly(prefix + j));
            j += 1;
        }
    }

    let suffix_len = left.len() - left_end;
    for k in 0..suffix_len {
        ops.push(LineOp::Equal(left_end + k, right_end + k));
    }

    ops
}

fn pair_ops_into_side_by_side_rows(
    ops: &[LineOp],
    left_lines: &[&str],
    right_lines: &[&str],
) -> (Vec<DiffRowItem>, bool) {
    let mut rows = Vec::new();
    let mut idx = 0usize;
    let mut truncated = false;

    while idx < ops.len() {
        if rows.len() >= MAX_RENDERED_DIFF_ROWS {
            truncated = true;
            break;
        }
        match ops[idx] {
            LineOp::Equal(li, ri) => {
                rows.push(DiffRowItem {
                    kind: "equal".to_string(),
                    left_line_no: li + 1,
                    right_line_no: ri + 1,
                    left_text: left_lines[li].to_string(),
                    right_text: right_lines[ri].to_string(),
                });
                idx += 1;
            }
            LineOp::LeftOnly(_) | LineOp::RightOnly(_) => {
                let mut left_chunk = Vec::new();
                let mut right_chunk = Vec::new();
                while idx < ops.len() {
                    match ops[idx] {
                        LineOp::LeftOnly(li) => {
                            left_chunk.push(li);
                            idx += 1;
                        }
                        LineOp::RightOnly(ri) => {
                            right_chunk.push(ri);
                            idx += 1;
                        }
                        LineOp::Equal(_, _) => break,
                    }
                }
                let max_c = left_chunk.len().max(right_chunk.len());
                for c in 0..max_c {
                    if rows.len() >= MAX_RENDERED_DIFF_ROWS {
                        truncated = true;
                        break;
                    }
                    match (left_chunk.get(c), right_chunk.get(c)) {
                        (Some(&li), Some(&ri)) => rows.push(DiffRowItem {
                            kind: "modified".to_string(),
                            left_line_no: li + 1,
                            right_line_no: ri + 1,
                            left_text: left_lines[li].to_string(),
                            right_text: right_lines[ri].to_string(),
                        }),
                        (Some(&li), None) => rows.push(DiffRowItem {
                            kind: "only_left".to_string(),
                            left_line_no: li + 1,
                            right_line_no: 0,
                            left_text: left_lines[li].to_string(),
                            right_text: String::new(),
                        }),
                        (None, Some(&ri)) => rows.push(DiffRowItem {
                            kind: "only_right".to_string(),
                            left_line_no: 0,
                            right_line_no: ri + 1,
                            left_text: String::new(),
                            right_text: right_lines[ri].to_string(),
                        }),
                        (None, None) => {}
                    }
                }
            }
        }
    }

    (rows, truncated)
}

fn compare_binary_slices(
    left_path: &str,
    right_path: &str,
    left_size: u64,
    right_size: u64,
    left_bytes: &[u8],
    right_bytes: &[u8],
) -> FileContentDiffResult {
    let identical = left_size == right_size && left_bytes == right_bytes;
    let max_len = left_bytes.len().max(right_bytes.len());
    let total_chunks = (max_len + 15) / 16;

    let mut rows = Vec::new();
    let mut diff_row_indices = Vec::new();
    let mut prev_was_diff = false;
    let mut truncated = false;

    for chunk_idx in 0..total_chunks {
        let start = chunk_idx * 16;
        let l_end = (start + 16).min(left_bytes.len());
        let r_end = (start + 16).min(right_bytes.len());
        let l_slice = if start < left_bytes.len() {
            &left_bytes[start..l_end]
        } else {
            &[]
        };
        let r_slice = if start < right_bytes.len() {
            &right_bytes[start..r_end]
        } else {
            &[]
        };

        let is_equal = l_slice == r_slice;
        // For huge binary files, show context around differences rather than millions of identical hex rows
        if is_equal && total_chunks > 512 && rows.len() >= 64 && prev_was_diff == false {
            continue;
        }
        if rows.len() >= 1_500 {
            truncated = true;
            break;
        }

        let kind = if is_equal {
            "equal"
        } else if l_slice.is_empty() {
            "only_right"
        } else if r_slice.is_empty() {
            "only_left"
        } else {
            "modified"
        };

        let row_pos = rows.len();
        if !is_equal && !prev_was_diff {
            diff_row_indices.push(row_pos);
        }
        prev_was_diff = !is_equal;

        rows.push(DiffRowItem {
            kind: kind.to_string(),
            left_line_no: if l_slice.is_empty() { 0 } else { start + 1 },
            right_line_no: if r_slice.is_empty() { 0 } else { start + 1 },
            left_text: if l_slice.is_empty() {
                String::new()
            } else {
                format_hex_16(start as u64, l_slice)
            },
            right_text: if r_slice.is_empty() {
                String::new()
            } else {
                format_hex_16(start as u64, r_slice)
            },
        });
    }

    FileContentDiffResult {
        ok: true,
        left_path: left_path.to_string(),
        right_path: right_path.to_string(),
        left_size,
        right_size,
        is_binary: true,
        identical,
        diff_block_count: diff_row_indices.len(),
        diff_row_indices,
        truncated,
        rows,
        error: None,
    }
}

fn format_hex_16(offset: u64, chunk: &[u8]) -> String {
    let mut s = format!("{:08X}: ", offset);
    for i in 0..16 {
        if i < chunk.len() {
            s.push_str(&format!("{:02X} ", chunk[i]));
        } else {
            s.push_str("   ");
        }
    }
    s.push('|');
    for &b in chunk {
        s.push(if (0x20..=0x7E).contains(&b) {
            b as char
        } else {
            '.'
        });
    }
    s.push('|');
    s
}
