use memmap2::Mmap;
use regex::bytes::RegexBuilder;
use serde::{Deserialize, Serialize};
use std::fs::File;
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListerSlice {
    pub ok: bool,
    pub file_path: String,
    pub file_size: u64,
    pub offset: u64,
    pub length: usize,
    pub is_binary: bool,
    pub mode: String,     // "text" or "hex"
    pub encoding: String, // "utf8", "latin1", "utf16le", "utf16be"
    pub content: String,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListerSearchResult {
    pub ok: bool,
    pub found: bool,
    pub match_offset: u64,
    pub match_length: usize,
    pub error: Option<String>,
}

pub fn read_lister_slice(
    file_path: &str,
    offset: u64,
    max_bytes: usize,
    hex_mode: bool,
) -> ListerSlice {
    let mode_code = if hex_mode { 3 } else { 1 };
    read_lister_slice_ex(file_path, offset, max_bytes, mode_code, "utf8")
}

/// `mode_code`: 0 = Auto (Hex if binary, else Text), 1 = Text, 3 = Hex
pub fn read_lister_slice_ex(
    file_path: &str,
    offset: u64,
    max_bytes: usize,
    mode_code: u8,
    encoding: &str,
) -> ListerSlice {
    let enc_norm = normalize_encoding(encoding);
    let path = Path::new(file_path);
    let file = match File::open(path) {
        Ok(f) => f,
        Err(e) => {
            return ListerSlice {
                ok: false,
                file_path: file_path.to_string(),
                file_size: 0,
                offset: 0,
                length: 0,
                is_binary: false,
                mode: if mode_code == 3 { "hex" } else { "text" }.to_string(),
                encoding: enc_norm,
                content: String::new(),
                error: Some(format!("Cannot open file: {}", e)),
            };
        }
    };

    let file_size = file.metadata().map(|m| m.len()).unwrap_or(0);
    if file_size == 0 {
        return ListerSlice {
            ok: true,
            file_path: file_path.to_string(),
            file_size: 0,
            offset: 0,
            length: 0,
            is_binary: false,
            mode: if mode_code == 3 { "hex" } else { "text" }.to_string(),
            encoding: enc_norm,
            content: "(Empty file — 0 bytes)".to_string(),
            error: None,
        };
    }

    let mmap = match unsafe { Mmap::map(&file) } {
        Ok(m) => m,
        Err(e) => {
            return ListerSlice {
                ok: false,
                file_path: file_path.to_string(),
                file_size,
                offset: 0,
                length: 0,
                is_binary: false,
                mode: if mode_code == 3 { "hex" } else { "text" }.to_string(),
                encoding: enc_norm,
                content: String::new(),
                error: Some(format!("mmap failed: {}", e)),
            };
        }
    };

    let safe_offset = (offset as usize).min(mmap.len().saturating_sub(1));
    let cap = max_bytes.clamp(512, 256 * 1024);
    let end = (safe_offset + cap).min(mmap.len());
    let slice = &mmap[safe_offset..end];

    let sample_end = mmap.len().min(4096);
    let sample = &mmap[..sample_end];
    let detected_enc = detect_utf16_bom(sample);
    let effective_enc = if encoding == "auto" {
        detected_enc.unwrap_or("utf8").to_string()
    } else {
        enc_norm
    };

    let is_utf16 = effective_enc == "utf16le" || effective_enc == "utf16be";
    let is_binary = !is_utf16 && detected_enc.is_none() && sample.contains(&0);

    let use_hex = match mode_code {
        3 => true,
        1 => false,
        _ => is_binary,
    };

    let content = if use_hex {
        format_hex_dump(slice, safe_offset as u64)
    } else {
        decode_text_slice(slice, &effective_enc)
    };

    ListerSlice {
        ok: true,
        file_path: file_path.to_string(),
        file_size,
        offset: safe_offset as u64,
        length: slice.len(),
        is_binary,
        mode: if use_hex { "hex" } else { "text" }.to_string(),
        encoding: effective_enc,
        content,
        error: None,
    }
}

fn normalize_encoding(raw: &str) -> String {
    match raw.trim().to_ascii_lowercase().as_str() {
        "latin1" | "iso-8859-1" => "latin1".to_string(),
        "utf16le" | "utf-16le" => "utf16le".to_string(),
        "utf16be" | "utf-16be" => "utf16be".to_string(),
        _ => "utf8".to_string(),
    }
}

fn detect_utf16_bom(sample: &[u8]) -> Option<&'static str> {
    if sample.len() >= 2 {
        if sample[0] == 0xFF && sample[1] == 0xFE {
            return Some("utf16le");
        }
        if sample[0] == 0xFE && sample[1] == 0xFF {
            return Some("utf16be");
        }
    }
    None
}

fn decode_text_slice(bytes: &[u8], encoding: &str) -> String {
    match encoding {
        "latin1" => bytes.iter().map(|&b| b as char).collect(),
        "utf16le" => {
            let start = if bytes.starts_with(&[0xFF, 0xFE]) { 2 } else { 0 };
            let units: Vec<u16> = bytes[start..]
                .chunks_exact(2)
                .map(|c| u16::from_le_bytes([c[0], c[1]]))
                .collect();
            String::from_utf16_lossy(&units)
        }
        "utf16be" => {
            let start = if bytes.starts_with(&[0xFE, 0xFF]) { 2 } else { 0 };
            let units: Vec<u16> = bytes[start..]
                .chunks_exact(2)
                .map(|c| u16::from_be_bytes([c[0], c[1]]))
                .collect();
            String::from_utf16_lossy(&units)
        }
        _ => String::from_utf8_lossy(bytes).into_owned(),
    }
}

/// Searches a memory-mapped file forward or backward for plain text, regex, or hex byte sequences (`F7` / `F3` in Lister).
pub fn search_lister_mmap(
    file_path: &str,
    query: &str,
    start_offset: u64,
    forward: bool,
    case_sensitive: bool,
    use_regex: bool,
    hex_search: bool,
) -> ListerSearchResult {
    let trimmed = query.trim();
    if trimmed.is_empty() {
        return ListerSearchResult {
            ok: true,
            found: false,
            match_offset: 0,
            match_length: 0,
            error: None,
        };
    }

    let file = match File::open(Path::new(file_path)) {
        Ok(f) => f,
        Err(e) => {
            return ListerSearchResult {
                ok: false,
                found: false,
                match_offset: 0,
                match_length: 0,
                error: Some(format!("Cannot open file: {e}")),
            };
        }
    };
    let len = file.metadata().map(|m| m.len()).unwrap_or(0);
    if len == 0 {
        return ListerSearchResult {
            ok: true,
            found: false,
            match_offset: 0,
            match_length: 0,
            error: None,
        };
    }

    let mmap = match unsafe { Mmap::map(&file) } {
        Ok(m) => m,
        Err(e) => {
            return ListerSearchResult {
                ok: false,
                found: false,
                match_offset: 0,
                match_length: 0,
                error: Some(format!("mmap failed: {e}")),
            };
        }
    };

    let bytes = &mmap[..];
    let clamped_start = (start_offset as usize).min(bytes.len());

    if hex_search {
        let needle = match parse_hex_query(trimmed) {
            Ok(v) if !v.is_empty() => v,
            Ok(_) => {
                return ListerSearchResult {
                    ok: false,
                    found: false,
                    match_offset: 0,
                    match_length: 0,
                    error: Some("Empty hex byte pattern".to_string()),
                };
            }
            Err(msg) => {
                return ListerSearchResult {
                    ok: false,
                    found: false,
                    match_offset: 0,
                    match_length: 0,
                    error: Some(msg),
                };
            }
        };

        let found_pos = if forward {
            find_subslice_forward(bytes, &needle, clamped_start, true)
        } else {
            find_subslice_backward(bytes, &needle, clamped_start, true)
        };
        return match found_pos {
            Some(pos) => ListerSearchResult {
                ok: true,
                found: true,
                match_offset: pos as u64,
                match_length: needle.len(),
                error: None,
            },
            None => ListerSearchResult {
                ok: true,
                found: false,
                match_offset: 0,
                match_length: 0,
                error: None,
            },
        };
    }

    if use_regex {
        let re = match RegexBuilder::new(trimmed)
            .case_insensitive(!case_sensitive)
            .unicode(false)
            .build()
        {
            Ok(r) => r,
            Err(e) => {
                return ListerSearchResult {
                    ok: false,
                    found: false,
                    match_offset: 0,
                    match_length: 0,
                    error: Some(format!("Invalid regex: {e}")),
                };
            }
        };

        if forward {
            if clamped_start < bytes.len() {
                if let Some(m) = re.find(&bytes[clamped_start..]) {
                    return ListerSearchResult {
                        ok: true,
                        found: true,
                        match_offset: (clamped_start + m.start()) as u64,
                        match_length: m.len(),
                        error: None,
                    };
                }
            }
        } else if clamped_start > 0 {
            let mut last_match: Option<(usize, usize)> = None;
            for m in re.find_iter(&bytes[..clamped_start]) {
                last_match = Some((m.start(), m.len()));
            }
            if let Some((st, ln)) = last_match {
                return ListerSearchResult {
                    ok: true,
                    found: true,
                    match_offset: st as u64,
                    match_length: ln,
                    error: None,
                };
            }
        }

        return ListerSearchResult {
            ok: true,
            found: false,
            match_offset: 0,
            match_length: 0,
            error: None,
        };
    }

    let needle = if case_sensitive {
        trimmed.as_bytes().to_vec()
    } else {
        trimmed.to_ascii_lowercase().into_bytes()
    };

    let found_pos = if forward {
        find_subslice_forward(bytes, &needle, clamped_start, case_sensitive)
    } else {
        find_subslice_backward(bytes, &needle, clamped_start, case_sensitive)
    };

    match found_pos {
        Some(pos) => ListerSearchResult {
            ok: true,
            found: true,
            match_offset: pos as u64,
            match_length: needle.len(),
            error: None,
        },
        None => ListerSearchResult {
            ok: true,
            found: false,
            match_offset: 0,
            match_length: 0,
            error: None,
        },
    }
}

fn parse_hex_query(raw: &str) -> Result<Vec<u8>, String> {
    let cleaned: String = raw
        .chars()
        .filter(|c| !c.is_whitespace() && *c != ',' && *c != ':' && *c != '-')
        .collect();
    let hex_str = cleaned.strip_prefix("0x").unwrap_or(&cleaned);
    if hex_str.len() % 2 != 0 {
        return Err("Hex query must have an even number of hex digits (e.g. 48 65 6C)".to_string());
    }
    let mut out = Vec::with_capacity(hex_str.len() / 2);
    for i in (0..hex_str.len()).step_by(2) {
        let byte = u8::from_str_radix(&hex_str[i..i + 2], 16)
            .map_err(|_| format!("Invalid hex byte: {}", &hex_str[i..i + 2]))?;
        out.push(byte);
    }
    Ok(out)
}

fn find_subslice_forward(
    haystack: &[u8],
    needle: &[u8],
    start: usize,
    case_sensitive: bool,
) -> Option<usize> {
    if needle.is_empty() || start + needle.len() > haystack.len() {
        return None;
    }
    let first = needle[0];
    let max_i = haystack.len() - needle.len();
    for i in start..=max_i {
        let b = if case_sensitive {
            haystack[i]
        } else {
            haystack[i].to_ascii_lowercase()
        };
        if b == first {
            if case_sensitive {
                if &haystack[i..i + needle.len()] == needle {
                    return Some(i);
                }
            } else if haystack[i..i + needle.len()]
                .iter()
                .zip(needle.iter())
                .all(|(&h, &n)| h.to_ascii_lowercase() == n)
            {
                return Some(i);
            }
        }
    }
    None
}

fn find_subslice_backward(
    haystack: &[u8],
    needle: &[u8],
    before_offset: usize,
    case_sensitive: bool,
) -> Option<usize> {
    if needle.is_empty() || before_offset == 0 || haystack.len() < needle.len() {
        return None;
    }
    let end_limit = before_offset.min(haystack.len());
    if end_limit < needle.len() {
        return None;
    }
    let first = needle[0];
    for i in (0..=(end_limit - needle.len())).rev() {
        let b = if case_sensitive {
            haystack[i]
        } else {
            haystack[i].to_ascii_lowercase()
        };
        if b == first {
            if case_sensitive {
                if &haystack[i..i + needle.len()] == needle {
                    return Some(i);
                }
            } else if haystack[i..i + needle.len()]
                .iter()
                .zip(needle.iter())
                .all(|(&h, &n)| h.to_ascii_lowercase() == n)
            {
                return Some(i);
            }
        }
    }
    None
}

fn format_hex_dump(bytes: &[u8], base_offset: u64) -> String {
    let mut out = String::with_capacity(bytes.len() * 4);
    for (row_idx, chunk) in bytes.chunks(16).enumerate() {
        let row_addr = base_offset + (row_idx as u64 * 16);
        out.push_str(&format!("{:08X}  ", row_addr));

        for i in 0..16 {
            if i < chunk.len() {
                out.push_str(&format!("{:02X} ", chunk[i]));
            } else {
                out.push_str("   ");
            }
            if i == 7 {
                out.push(' ');
            }
        }
        out.push_str(" |");
        for &b in chunk {
            let ch = if (0x20..=0x7E).contains(&b) {
                b as char
            } else {
                '.'
            };
            out.push(ch);
        }
        out.push_str("|\n");
    }
    out
}
