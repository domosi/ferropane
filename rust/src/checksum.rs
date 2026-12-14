use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::{BufReader, Read};
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FileChecksumItem {
    pub path: String,
    pub name: String,
    pub size: u64,
    pub crc32: String,
    pub md5: String,
    pub sha1: String,
    pub sha256: String,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChecksumBatchResult {
    pub ok: bool,
    pub items: Vec<FileChecksumItem>,
    pub sha256_manifest: String,
    pub md5_manifest: String,
    pub sfv_manifest: String,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChecksumVerifyItem {
    pub file_name: String,
    pub algorithm: String,
    pub expected_hash: String,
    pub actual_hash: String,
    /// "ok", "mismatch", "missing"
    pub status: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChecksumVerifyResult {
    pub ok: bool,
    pub manifest_path: String,
    pub ok_count: usize,
    pub mismatch_count: usize,
    pub missing_count: usize,
    pub items: Vec<ChecksumVerifyItem>,
    pub error: Option<String>,
}

/// Computes CRC32, MD5, SHA-1, and SHA-256 in a single streaming 64 KB buffered pass per file.
pub fn compute_checksums(paths: &[String]) -> ChecksumBatchResult {
    if paths.is_empty() {
        return ChecksumBatchResult {
            ok: false,
            items: Vec::new(),
            sha256_manifest: String::new(),
            md5_manifest: String::new(),
            sfv_manifest: String::new(),
            error: Some("No files selected for checksum calculation".to_string()),
        };
    }

    let mut items = Vec::with_capacity(paths.len());
    let mut sha256_lines = Vec::new();
    let mut md5_lines = Vec::new();
    let mut sfv_lines = Vec::new();

    for p_str in paths {
        let p = Path::new(p_str);
        let name = p
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| p_str.clone());

        if p.is_dir() {
            items.push(FileChecksumItem {
                path: p_str.clone(),
                name,
                size: 0,
                crc32: String::new(),
                md5: String::new(),
                sha1: String::new(),
                sha256: String::new(),
                error: Some("Directory skipped (select files to hash)".to_string()),
            });
            continue;
        }

        match hash_file_single_pass(p) {
            Ok((size, crc32, md5, sha1, sha256)) => {
                sha256_lines.push(format!("{sha256}  {name}"));
                md5_lines.push(format!("{md5}  {name}"));
                sfv_lines.push(format!("{name} {}", crc32.to_uppercase()));
                items.push(FileChecksumItem {
                    path: p_str.clone(),
                    name,
                    size,
                    crc32,
                    md5,
                    sha1,
                    sha256,
                    error: None,
                });
            }
            Err(e) => {
                items.push(FileChecksumItem {
                    path: p_str.clone(),
                    name,
                    size: 0,
                    crc32: String::new(),
                    md5: String::new(),
                    sha1: String::new(),
                    sha256: String::new(),
                    error: Some(e),
                });
            }
        }
    }

    ChecksumBatchResult {
        ok: true,
        items,
        sha256_manifest: sha256_lines.join("\n") + if sha256_lines.is_empty() { "" } else { "\n" },
        md5_manifest: md5_lines.join("\n") + if md5_lines.is_empty() { "" } else { "\n" },
        sfv_manifest: sfv_lines.join("\n") + if sfv_lines.is_empty() { "" } else { "\n" },
        error: None,
    }
}

/// Verifies `.sha256`, `.sha1`, `.md5`, or `.sfv` checksum manifests (GNU coreutils, BSD, and SFV formats).
pub fn verify_checksum_file(manifest_path: &str) -> ChecksumVerifyResult {
    let mp = Path::new(manifest_path);
    let content = match fs::read_to_string(mp) {
        Ok(c) => c,
        Err(e) => {
            return ChecksumVerifyResult {
                ok: false,
                manifest_path: manifest_path.to_string(),
                ok_count: 0,
                mismatch_count: 0,
                missing_count: 0,
                items: Vec::new(),
                error: Some(format!("Cannot read checksum manifest: {e}")),
            };
        }
    };

    let base_dir = mp.parent().unwrap_or_else(|| Path::new("."));
    let is_sfv = manifest_path.to_ascii_lowercase().ends_with(".sfv");

    let mut ok_count = 0usize;
    let mut mismatch_count = 0usize;
    let mut missing_count = 0usize;
    let mut items = Vec::new();

    for raw_line in content.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with(';') || line.starts_with('#') {
            continue;
        }
        let Some((algo, expected, rel_file)) = parse_manifest_line(line, is_sfv) else {
            continue;
        };

        let target_path = base_dir.join(&rel_file);
        if !target_path.is_file() {
            missing_count += 1;
            items.push(ChecksumVerifyItem {
                file_name: rel_file,
                algorithm: algo,
                expected_hash: expected,
                actual_hash: String::new(),
                status: "missing".to_string(),
            });
            continue;
        }

        match hash_file_single_pass(&target_path) {
            Ok((_sz, crc32, md5, sha1, sha256)) => {
                let actual = match algo.as_str() {
                    "CRC32" => crc32,
                    "MD5" => md5,
                    "SHA1" => sha1,
                    _ => sha256,
                };
                if actual.eq_ignore_ascii_case(&expected) {
                    ok_count += 1;
                    items.push(ChecksumVerifyItem {
                        file_name: rel_file,
                        algorithm: algo,
                        expected_hash: expected.to_lowercase(),
                        actual_hash: actual,
                        status: "ok".to_string(),
                    });
                } else {
                    mismatch_count += 1;
                    items.push(ChecksumVerifyItem {
                        file_name: rel_file,
                        algorithm: algo,
                        expected_hash: expected.to_lowercase(),
                        actual_hash: actual,
                        status: "mismatch".to_string(),
                    });
                }
            }
            Err(_) => {
                missing_count += 1;
                items.push(ChecksumVerifyItem {
                    file_name: rel_file,
                    algorithm: algo,
                    expected_hash: expected,
                    actual_hash: String::new(),
                    status: "missing".to_string(),
                });
            }
        }
    }

    ChecksumVerifyResult {
        ok: true,
        manifest_path: manifest_path.to_string(),
        ok_count,
        mismatch_count,
        missing_count,
        items,
        error: None,
    }
}

fn parse_manifest_line(line: &str, prefer_sfv: bool) -> Option<(String, String, String)> {
    // 1. BSD tag style: SHA256 (filename.dmg) = <hex>
    if let (Some(lp), Some(eq)) = (line.find('('), line.rfind(") = ")) {
        if lp < eq {
            let tag = line[..lp].trim().to_uppercase();
            let fname = line[lp + 1..eq].trim().to_string();
            let hash = line[eq + 4..].trim().to_lowercase();
            if is_hex_hash(&hash) {
                let algo = algo_from_len_or_tag(&hash, Some(&tag))?;
                return Some((algo, hash, fname));
            }
        }
    }

    // 2. GNU style: <hex>  <filename> or <hex> *<filename>
    if let Some(space_idx) = line.find(char::is_whitespace) {
        let first_tok = line[..space_idx].trim();
        let rest = line[space_idx..].trim_start();
        let clean_rest = rest.strip_prefix('*').unwrap_or(rest).trim();
        if !prefer_sfv
            && !clean_rest.is_empty()
            && is_hex_hash(first_tok)
            && matches!(first_tok.len(), 8 | 32 | 40 | 64)
        {
            let algo = algo_from_len_or_tag(first_tok, None)?;
            return Some((algo, first_tok.to_lowercase(), clean_rest.to_string()));
        }
    }

    // 3. SFV style: <filename> <8-char-crc32>
    if let Some(last_sp) = line.rfind(char::is_whitespace) {
        let fname = line[..last_sp].trim();
        let crc = line[last_sp..].trim();
        if !fname.is_empty() && crc.len() == 8 && is_hex_hash(crc) {
            return Some(("CRC32".to_string(), crc.to_lowercase(), fname.to_string()));
        }
    }

    None
}

fn is_hex_hash(s: &str) -> bool {
    !s.is_empty() && s.chars().all(|c| c.is_ascii_hexdigit())
}

fn algo_from_len_or_tag(hash: &str, tag: Option<&str>) -> Option<String> {
    if let Some(t) = tag {
        if t.contains("256") {
            return Some("SHA256".to_string());
        }
        if t.contains("SHA1") || t == "SHA-1" {
            return Some("SHA1".to_string());
        }
        if t.contains("MD5") {
            return Some("MD5".to_string());
        }
    }
    match hash.len() {
        64 => Some("SHA256".to_string()),
        40 => Some("SHA1".to_string()),
        32 => Some("MD5".to_string()),
        8 => Some("CRC32".to_string()),
        _ => None,
    }
}

fn hash_file_single_pass(
    path: &Path,
) -> Result<(u64, String, String, String, String), String> {
    let f = File::open(path).map_err(|e| format!("Cannot open {}: {e}", path.display()))?;
    let mut reader = BufReader::with_capacity(64 * 1024, f);
    let mut buf = vec![0u8; 64 * 1024];

    let mut crc = Crc32Hasher::new();
    let mut md5 = Md5Hasher::new();
    let mut sha1 = Sha1Hasher::new();
    let mut sha256 = Sha256Hasher::new();
    let mut total_bytes = 0u64;

    loop {
        let n = reader
            .read(&mut buf)
            .map_err(|e| format!("Read error on {}: {e}", path.display()))?;
        if n == 0 {
            break;
        }
        let chunk = &buf[..n];
        total_bytes += n as u64;
        crc.update(chunk);
        md5.update(chunk);
        sha1.update(chunk);
        sha256.update(chunk);
    }

    Ok((
        total_bytes,
        crc.finalize_hex(),
        md5.finalize_hex(),
        sha1.finalize_hex(),
        sha256.finalize_hex(),
    ))
}

fn to_hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push_str(&format!("{:02x}", b));
    }
    out
}

// ============================================================================
// IEEE 802.3 CRC32
// ============================================================================

struct Crc32Hasher {
    state: u32,
}

impl Crc32Hasher {
    fn new() -> Self {
        Self { state: 0xFFFF_FFFF }
    }

    fn update(&mut self, data: &[u8]) {
        for &b in data {
            let mut c = (self.state ^ (b as u32)) & 0xFF;
            for _ in 0..8 {
                c = if c & 1 != 0 {
                    0xEDB8_8320 ^ (c >> 1)
                } else {
                    c >> 1
                };
            }
            self.state = (self.state >> 8) ^ c;
        }
    }

    fn finalize_hex(self) -> String {
        format!("{:08x}", !self.state)
    }
}

// ============================================================================
// RFC 1321 MD5
// ============================================================================

struct Md5Hasher {
    state: [u32; 4],
    buf: [u8; 64],
    buf_len: usize,
    total_len: u64,
}

const MD5_S: [u32; 64] = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9,
    14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10, 15,
    21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
];

const MD5_K: [u32; 64] = [
    0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
    0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
    0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
    0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
    0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
    0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
    0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
    0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
];

impl Md5Hasher {
    fn new() -> Self {
        Self {
            state: [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476],
            buf: [0u8; 64],
            buf_len: 0,
            total_len: 0,
        }
    }

    fn compress(state: &mut [u32; 4], block: &[u8; 64]) {
        let mut m = [0u32; 16];
        for (i, chunk) in block.chunks_exact(4).enumerate() {
            m[i] = u32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]);
        }
        let [mut a, mut b, mut c, mut d] = *state;
        for i in 0..64 {
            let (f, g) = if i < 16 {
                ((b & c) | ((!b) & d), i)
            } else if i < 32 {
                ((d & b) | ((!d) & c), (5 * i + 1) % 16)
            } else if i < 48 {
                (b ^ c ^ d, (3 * i + 5) % 16)
            } else {
                (c ^ (b | (!d)), (7 * i) % 16)
            };
            let temp = d;
            d = c;
            c = b;
            let sum = a
                .wrapping_add(f)
                .wrapping_add(MD5_K[i])
                .wrapping_add(m[g]);
            b = b.wrapping_add(sum.rotate_left(MD5_S[i]));
            a = temp;
        }
        state[0] = state[0].wrapping_add(a);
        state[1] = state[1].wrapping_add(b);
        state[2] = state[2].wrapping_add(c);
        state[3] = state[3].wrapping_add(d);
    }

    fn update(&mut self, mut data: &[u8]) {
        self.total_len = self.total_len.wrapping_add(data.len() as u64);
        if self.buf_len > 0 {
            let take = (64 - self.buf_len).min(data.len());
            self.buf[self.buf_len..self.buf_len + take].copy_from_slice(&data[..take]);
            self.buf_len += take;
            data = &data[take..];
            if self.buf_len == 64 {
                Self::compress(&mut self.state, &self.buf);
                self.buf_len = 0;
            }
        }
        while data.len() >= 64 {
            let block: &[u8; 64] = data[..64].try_into().unwrap();
            Self::compress(&mut self.state, block);
            data = &data[64..];
        }
        if !data.is_empty() {
            self.buf[..data.len()].copy_from_slice(data);
            self.buf_len = data.len();
        }
    }

    fn finalize_hex(mut self) -> String {
        let bit_len = self.total_len.wrapping_mul(8);
        let saved_total = self.total_len;
        self.update(&[0x80]);
        while self.buf_len != 56 {
            self.update(&[0x00]);
        }
        let _ = saved_total;
        self.update(&bit_len.to_le_bytes());
        let mut out = [0u8; 16];
        for (i, &word) in self.state.iter().enumerate() {
            out[i * 4..i * 4 + 4].copy_from_slice(&word.to_le_bytes());
        }
        to_hex(&out)
    }
}

// ============================================================================
// FIPS 180-4 SHA-1
// ============================================================================

struct Sha1Hasher {
    state: [u32; 5],
    buf: [u8; 64],
    buf_len: usize,
    total_len: u64,
}

impl Sha1Hasher {
    fn new() -> Self {
        Self {
            state: [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0],
            buf: [0u8; 64],
            buf_len: 0,
            total_len: 0,
        }
    }

    fn compress(state: &mut [u32; 5], block: &[u8; 64]) {
        let mut w = [0u32; 80];
        for i in 0..16 {
            let j = i * 4;
            w[i] = u32::from_be_bytes([block[j], block[j + 1], block[j + 2], block[j + 3]]);
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }
        let [mut a, mut b, mut c, mut d, mut e] = *state;
        for i in 0..80 {
            let (f, k) = if i < 20 {
                ((b & c) | ((!b) & d), 0x5A827999u32)
            } else if i < 40 {
                (b ^ c ^ d, 0x6ED9EBA1u32)
            } else if i < 60 {
                ((b & c) | (b & d) | (c & d), 0x8F1BBCDCu32)
            } else {
                (b ^ c ^ d, 0xCA62C1D6u32)
            };
            let temp = a
                .rotate_left(5)
                .wrapping_add(f)
                .wrapping_add(e)
                .wrapping_add(k)
                .wrapping_add(w[i]);
            e = d;
            d = c;
            c = b.rotate_left(30);
            b = a;
            a = temp;
        }
        state[0] = state[0].wrapping_add(a);
        state[1] = state[1].wrapping_add(b);
        state[2] = state[2].wrapping_add(c);
        state[3] = state[3].wrapping_add(d);
        state[4] = state[4].wrapping_add(e);
    }

    fn update(&mut self, mut data: &[u8]) {
        self.total_len = self.total_len.wrapping_add(data.len() as u64);
        if self.buf_len > 0 {
            let take = (64 - self.buf_len).min(data.len());
            self.buf[self.buf_len..self.buf_len + take].copy_from_slice(&data[..take]);
            self.buf_len += take;
            data = &data[take..];
            if self.buf_len == 64 {
                Self::compress(&mut self.state, &self.buf);
                self.buf_len = 0;
            }
        }
        while data.len() >= 64 {
            let block: &[u8; 64] = data[..64].try_into().unwrap();
            Self::compress(&mut self.state, block);
            data = &data[64..];
        }
        if !data.is_empty() {
            self.buf[..data.len()].copy_from_slice(data);
            self.buf_len = data.len();
        }
    }

    fn finalize_hex(mut self) -> String {
        let bit_len = self.total_len.wrapping_mul(8);
        self.update(&[0x80]);
        while self.buf_len != 56 {
            self.update(&[0x00]);
        }
        self.update(&bit_len.to_be_bytes());
        let mut out = [0u8; 20];
        for (i, &word) in self.state.iter().enumerate() {
            out[i * 4..i * 4 + 4].copy_from_slice(&word.to_be_bytes());
        }
        to_hex(&out)
    }
}

// ============================================================================
// FIPS 180-4 SHA-256
// ============================================================================

struct Sha256Hasher {
    state: [u32; 8],
    buf: [u8; 64],
    buf_len: usize,
    total_len: u64,
}

const SHA256_K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

impl Sha256Hasher {
    fn new() -> Self {
        Self {
            state: [
                0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
            ],
            buf: [0u8; 64],
            buf_len: 0,
            total_len: 0,
        }
    }

    fn compress(state: &mut [u32; 8], block: &[u8; 64]) {
        let mut w = [0u32; 64];
        for i in 0..16 {
            let j = i * 4;
            w[i] = u32::from_be_bytes([block[j], block[j + 1], block[j + 2], block[j + 3]]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }

        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut h] = *state;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let temp1 = h
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(SHA256_K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(maj);

            h = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }

        state[0] = state[0].wrapping_add(a);
        state[1] = state[1].wrapping_add(b);
        state[2] = state[2].wrapping_add(c);
        state[3] = state[3].wrapping_add(d);
        state[4] = state[4].wrapping_add(e);
        state[5] = state[5].wrapping_add(f);
        state[6] = state[6].wrapping_add(g);
        state[7] = state[7].wrapping_add(h);
    }

    fn update(&mut self, mut data: &[u8]) {
        self.total_len = self.total_len.wrapping_add(data.len() as u64);
        if self.buf_len > 0 {
            let take = (64 - self.buf_len).min(data.len());
            self.buf[self.buf_len..self.buf_len + take].copy_from_slice(&data[..take]);
            self.buf_len += take;
            data = &data[take..];
            if self.buf_len == 64 {
                Self::compress(&mut self.state, &self.buf);
                self.buf_len = 0;
            }
        }
        while data.len() >= 64 {
            let block: &[u8; 64] = data[..64].try_into().unwrap();
            Self::compress(&mut self.state, block);
            data = &data[64..];
        }
        if !data.is_empty() {
            self.buf[..data.len()].copy_from_slice(data);
            self.buf_len = data.len();
        }
    }

    fn finalize_hex(mut self) -> String {
        let bit_len = self.total_len.wrapping_mul(8);
        self.update(&[0x80]);
        while self.buf_len != 56 {
            self.update(&[0x00]);
        }
        self.update(&bit_len.to_be_bytes());
        let mut out = [0u8; 32];
        for (i, &word) in self.state.iter().enumerate() {
            out[i * 4..i * 4 + 4].copy_from_slice(&word.to_be_bytes());
        }
        to_hex(&out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rfc_and_nist_hash_test_vectors() {
        // Empty input ""
        let crc_empty = Crc32Hasher::new().finalize_hex();
        let md5_empty = Md5Hasher::new().finalize_hex();
        let sha1_empty = Sha1Hasher::new().finalize_hex();
        let sha256_empty = Sha256Hasher::new().finalize_hex();

        assert_eq!(crc_empty, "00000000");
        assert_eq!(md5_empty, "d41d8cd98f00b204e9800998ecf8427e");
        assert_eq!(sha1_empty, "da39a3ee5e6b4b0d3255bfef95601890afd80709");
        assert_eq!(
            sha256_empty,
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );

        // "abc"
        let mut crc = Crc32Hasher::new();
        let mut md5 = Md5Hasher::new();
        let mut sha1 = Sha1Hasher::new();
        let mut sha256 = Sha256Hasher::new();
        crc.update(b"abc");
        md5.update(b"abc");
        sha1.update(b"abc");
        sha256.update(b"abc");

        assert_eq!(crc.finalize_hex(), "352441c2");
        assert_eq!(md5.finalize_hex(), "900150983cd24fb0d6963f7d28e17f72");
        assert_eq!(
            sha1.finalize_hex(),
            "a9993e364706816aba3e25717850c26c9cd0d89d"
        );
        assert_eq!(
            sha256.finalize_hex(),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }
}
