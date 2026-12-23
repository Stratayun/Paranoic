//! Unified incoming file security filter for files arriving from other apps via «Share»
//!:
//! - Sanitizes filenames and flags BiDi spoofing (`U+202E` etc.) or path traversal attempts.
//! - Sniffs actual file content by magic bytes (images, media, PDF, archives, executables,
//!   scripts, HTML/SVG, Paranoic envelopes, UTF-8 text) and flags extension mismatches.
//! - Inspects ZIP and 7z payloads through the bounded `ZipService` / `SevenZipService`
//!   guards before import, blocking zip-bombs, archive path traversal (`..`), symlinks and
//!   corrupt directory structures.

use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;

use crate::{ArchiveLimits, CodecLimits, ErrorCode, MediaKind, SevenZipService, ZipService, sniff};

/// Hard ceiling for a single file received through Share (512 MiB).
pub const MAX_INCOMING_BYTES: u64 = 512 << 20;

/// Typed incoming-file policy verdict shared by Android Share and QR transfer.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum IncomingVerdict {
    Ok,
    Warning,
    Blocked,
    Uninspectable,
}

impl IncomingVerdict {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Ok => "ok",
            Self::Warning => "warning",
            Self::Blocked => "blocked",
            Self::Uninspectable => "uninspectable",
        }
    }

    pub fn from_str_code(value: &str) -> Self {
        match value {
            "blocked" => Self::Blocked,
            "warning" => Self::Warning,
            "uninspectable" => Self::Uninspectable,
            _ => Self::Ok,
        }
    }
}

/// Structured verdict produced by `inspect_incoming_file`.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct IncomingFileReport {
    /// Sanitized filename safe to write into any storage (never contains `/`, `\`, `..`, BiDi or control chars).
    pub safe_name: String,
    /// File length in bytes.
    pub bytes: u64,
    /// Detected real content category (`image`, `video`, `audio`, `pdf`, `zip`, `7z`, `office`,
    /// `text`, `paranoic`, `executable`, `html`, `unknown`).
    pub detected_kind: String,
    /// Detected MIME type (or `application/octet-stream` when unknown).
    pub detected_mime: String,
    /// Overall verdict: `ok`, `warning` (requires explicit owner opt-in), `uninspectable`
    /// (password-protected archive whose internals were not checked — requires explicit opt-in),
    /// or `blocked` (cannot import).
    pub verdict: String,
    /// Stable issue codes: `bidi_spoof`, `path_traversal_name`, `extension_mismatch`,
    /// `executable_payload`, `zip_bomb`, `archive_path_traversal`, `archive_corrupt`,
    /// `encrypted_archive`, `size_limit`, `empty_file`.
    pub issues: Vec<String>,
}

impl IncomingFileReport {
    pub fn verdict_kind(&self) -> IncomingVerdict {
        IncomingVerdict::from_str_code(&self.verdict)
    }
}

fn is_bidi_control(c: char) -> bool {
    matches!(
        c,
        '\u{202A}'..='\u{202E}'
            | '\u{2066}'..='\u{2069}'
            | '\u{200E}'
            | '\u{200F}'
            | '\u{061C}'
    )
}

/// Sanitizes an untrusted incoming filename and reports whether the raw name contained
/// BiDi override spoofing or path-traversal / control characters.
pub fn sanitize_incoming_name(raw_name: &str) -> (String, bool, bool) {
    let bidi = raw_name.chars().any(is_bidi_control);
    let trimmed = raw_name.trim();
    let has_traversal = trimmed.contains('/')
        || trimmed.contains('\\')
        || trimmed.contains("..")
        || trimmed.contains('\0');

    // Keep only the last path segment if a hostile sender passed a path.
    let base = trimmed
        .rsplit(['/', '\\'])
        .find(|seg| !seg.is_empty() && *seg != "." && *seg != "..")
        .unwrap_or("shared_file");

    let mut clean = String::with_capacity(base.len());
    for c in base.chars() {
        if is_bidi_control(c) || c.is_control() || matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') {
            continue;
        }
        clean.push(c);
    }

    // Collapse any accidental `..` sequences and strip leading/trailing dots or spaces.
    while clean.contains("..") {
        clean = clean.replace("..", ".");
    }
    let clean = clean.trim_matches(|c: char| c == '.' || c.is_whitespace()).to_owned();

    let mut result = if clean.is_empty() { "shared_file".to_owned() } else { clean };

    // Bound length to 180 chars while preserving the file extension if possible.
    if result.chars().count() > 180 {
        if let Some((stem, ext)) = result.rsplit_once('.') {
            if !ext.is_empty() && ext.chars().count() <= 16 {
                let keep = 180usize.saturating_sub(ext.chars().count() + 1);
                let short_stem: String = stem.chars().take(keep.max(1)).collect();
                result = format!("{short_stem}.{ext}");
            } else {
                result = result.chars().take(180).collect();
            }
        } else {
            result = result.chars().take(180).collect();
        }
    }

    (result, bidi, has_traversal)
}

fn extension_of(name: &str) -> String {
    match name.rsplit_once('.') {
        Some((stem, ext)) if !stem.is_empty() && !ext.is_empty() => ext.to_ascii_lowercase(),
        _ => String::new(),
    }
}

fn sniff_content(head: &[u8], ext: &str) -> (&'static str, &'static str) {
    if head.is_empty() {
        return ("unknown", "application/octet-stream");
    }
    // 1. Paranoic encrypted file envelope (`PRNFIL01`).
    if head.starts_with(b"PRNFIL01") {
        return ("paranoic", "application/x-paranoic-file");
    }
    // 2. Executables / bytecode / scripts (checked BEFORE text so scripts aren't treated as plain text).
    if head.starts_with(b"\x7fELF") {
        return ("executable", "application/x-elf");
    }
    if head.starts_with(b"dex\n") || head.starts_with(b"dey\n") {
        return ("executable", "application/vnd.android.dex");
    }
    if head.starts_with(b"MZ") && head.len() >= 64 {
        return ("executable", "application/vnd.microsoft.portable-executable");
    }
    if head.len() >= 4
        && matches!(
            &head[..4],
            [0xFE, 0xED, 0xFA, 0xCE]
                | [0xFE, 0xED, 0xFA, 0xCF]
                | [0xCE, 0xFA, 0xED, 0xFE]
                | [0xCF, 0xFA, 0xED, 0xFE]
        )
    {
        return ("executable", "application/x-mach-binary");
    }
    if head.starts_with(b"#!") {
        return ("executable", "text/x-shellscript");
    }
    // 3. PDF.
    let pdf_prefix = head.iter().position(|&b| !b.is_ascii_whitespace()).unwrap_or(0);
    if head[pdf_prefix..].starts_with(b"%PDF-") {
        return ("pdf", "application/pdf");
    }
    // 4. Media (images, audio, video) via proven media::sniff.
    if let Some(m) = sniff(head) {
        let kind = match m.kind {
            MediaKind::Image => "image",
            MediaKind::Audio => "audio",
            MediaKind::Video => "video",
        };
        return (kind, m.mime);
    }
    // 5. 7z archive.
    if head.starts_with(&[0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) {
        return ("7z", "application/x-7z-compressed");
    }
    // 6. ZIP container (including OOXML / ODF / EPUB / APK).
    if head.starts_with(&[0x50, 0x4B, 0x03, 0x04])
        || head.starts_with(&[0x50, 0x4B, 0x05, 0x06])
        || head.starts_with(&[0x50, 0x4B, 0x07, 0x08])
    {
        if matches!(ext, "docx" | "xlsx" | "pptx" | "odt" | "ods" | "odp" | "epub") {
            return ("office", "application/zip");
        }
        return ("zip", "application/zip");
    }
    // 7. HTML / SVG / active script markup.
    let text_prefix = head.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(head);
    if let Ok(s) = std::str::from_utf8(text_prefix) {
        let lower = s.trim_start().to_ascii_lowercase();
        if lower.starts_with("<!doctype html") || lower.starts_with("<html") || lower.starts_with("<script") {
            return ("html", "text/html");
        }
        if lower.starts_with("<svg") || (lower.starts_with("<?xml") && lower.contains("<svg")) {
            return ("html", "image/svg+xml");
        }
    }
    // 8. Plain UTF-8 text (no NUL bytes, at least 90% printable/whitespace characters).
    if !head.contains(&0) {
        let valid_len = match std::str::from_utf8(head) {
            Ok(s) => Some(s),
            Err(e) if e.error_len().is_none() => std::str::from_utf8(&head[..e.valid_up_to()]).ok(),
            Err(_) => None,
        };
        if let Some(s) = valid_len {
            let total = s.chars().count();
            if total > 0 {
                let good = s
                    .chars()
                    .filter(|c| !c.is_control() || matches!(c, '\n' | '\r' | '\t'))
                    .count();
                if good * 10 >= total * 9 {
                    return ("text", "text/plain");
                }
            }
        }
    }
    ("unknown", "application/octet-stream")
}

fn expected_kind_for_ext(ext: &str) -> Option<&'static str> {
    match ext {
        "jpg" | "jpeg" | "png" | "gif" | "webp" | "bmp" | "heic" | "heif" | "avif" => Some("image"),
        "mp4" | "m4v" | "mkv" | "webm" | "mov" | "avi" | "3gp" | "wmv" | "ogv" => Some("video"),
        "mp3" | "m4a" | "flac" | "ogg" | "opus" | "wav" | "aac" => Some("audio"),
        "pdf" => Some("pdf"),
        "zip" | "jar" => Some("zip"),
        "apk" | "aab" | "exe" | "dll" | "so" | "elf" | "dex" | "sh" | "bat" | "cmd" => Some("executable"),
        "7z" => Some("7z"),
        "docx" | "xlsx" | "pptx" | "odt" | "ods" | "odp" | "epub" => Some("office"),
        "paranoic" => Some("paranoic"),
        "html" | "htm" | "xhtml" | "svg" => Some("html"),
        "txt" | "md" | "markdown" | "csv" | "tsv" | "json" | "log" | "xml" | "yaml" | "yml"
        | "ini" | "conf" | "cfg" | "toml" | "fb2" | "rs" | "dart" | "kt" | "py" | "js" | "ts"
        | "css" | "c" | "h" | "cpp" | "java" | "go" | "sql" => Some("text"),
        _ => None,
    }
}

fn kinds_compatible(expected: &str, detected: &str, ext: &str) -> bool {
    if expected == detected {
        return true;
    }
    match (expected, detected) {
        // OOXML / ODF / EPUB are ZIP containers.
        ("office", "zip") | ("zip", "office") => true,
        // APK is a ZIP archive with executable Android code.
        ("executable", "zip") if matches!(ext, "apk" | "aab") => true,
        // Plain-text source/script files starting with `#!` (e.g. `.py`, `.sh`).
        ("text", "executable") if matches!(ext, "py" | "sh" | "js" | "ts") => true,
        // Plain-text HTML/SVG without leading tags, or XML files.
        ("html", "text") => true,
        _ => false,
    }
}

/// Checks if a ZIP central directory contains explicit traversal names (`..`, leading `/`, `\`)
/// so we can report `archive_path_traversal` separately from generic `archive_corrupt`.
fn zip_has_traversal_name(file: &mut File, length: u64) -> bool {
    if !(22..=(64 << 20)).contains(&length) {
        return false;
    }
    let tail_len = length.min(65535 + 22) as usize;
    if file.seek(SeekFrom::Start(length - tail_len as u64)).is_err() {
        return false;
    }
    let mut tail = vec![0u8; tail_len];
    if file.read_exact(&mut tail).is_err() {
        return false;
    }
    let Some(end) = (0..=tail_len - 22).rev().find(|&i| {
        tail[i..i + 4] == [0x50, 0x4B, 5, 6]
            && i + 22 + u16::from_le_bytes([tail[i + 20], tail[i + 21]]) as usize == tail_len
    }) else {
        return false;
    };
    let e = &tail[end..end + 22];
    let count = u16::from_le_bytes([e[10], e[11]]) as usize;
    let cd_size = u32::from_le_bytes([e[12], e[13], e[14], e[15]]) as u64;
    let cd_off = u32::from_le_bytes([e[16], e[17], e[18], e[19]]) as u64;
    if cd_size > (32 << 20) || cd_off.checked_add(cd_size).is_none_or(|s| s > length) {
        return false;
    }
    let mut cursor = cd_off;
    for _ in 0..count.min(8192) {
        if cursor + 46 > cd_off + cd_size {
            break;
        }
        if file.seek(SeekFrom::Start(cursor)).is_err() {
            break;
        }
        let mut hdr = [0u8; 46];
        if file.read_exact(&mut hdr).is_err() || hdr[..4] != [0x50, 0x4B, 1, 2] {
            break;
        }
        let nlen = u16::from_le_bytes([hdr[28], hdr[29]]) as usize;
        let xlen = u16::from_le_bytes([hdr[30], hdr[31]]) as u64;
        let clen = u16::from_le_bytes([hdr[32], hdr[33]]) as u64;
        if nlen > 0 && nlen <= 4096 {
            let mut nb = vec![0u8; nlen];
            if file.read_exact(&mut nb).is_ok() {
                if let Ok(name) = std::str::from_utf8(&nb) {
                    if name.starts_with('/')
                        || name.contains('\\')
                        || name.split('/').any(|seg| seg == "..")
                    {
                        return true;
                    }
                }
            }
        }
        cursor = match cursor.checked_add(46 + nlen as u64 + xlen + clen) {
            Some(next) => next,
            None => break,
        };
    }
    false
}

/// Inspects an incoming staged file before Paranoic saves it anywhere.
pub fn inspect_incoming_file(raw_name: &str, path: &Path) -> Result<IncomingFileReport, crate::CoreError> {
    inspect_incoming_file_with_limit(raw_name, path, MAX_INCOMING_BYTES)
}

/// Inspects an incoming staged file with a caller-supplied maximum byte ceiling
/// (used by QR transfer to reuse the Share security filter while keeping its session budget).
pub fn inspect_incoming_file_with_limit(
    raw_name: &str,
    path: &Path,
    max_bytes: u64,
) -> Result<IncomingFileReport, crate::CoreError> {
    let (safe_name, bidi, traversal_name) = sanitize_incoming_name(raw_name);
    let ext = extension_of(&safe_name);

    let mut file = File::open(path).map_err(crate::CoreError::io)?;
    let bytes = file.metadata().map_err(crate::CoreError::io)?.len();

    let mut issues: Vec<String> = Vec::new();
    let mut blocked = false;
    let mut warning = false;
    let mut uninspectable = false;

    if bidi {
        issues.push("bidi_spoof".to_owned());
        warning = true;
    }
    if traversal_name {
        issues.push("path_traversal_name".to_owned());
        warning = true;
    }
    if bytes > max_bytes {
        issues.push("size_limit".to_owned());
        blocked = true;
    }
    if bytes == 0 {
        issues.push("empty_file".to_owned());
        warning = true;
    }

    let mut head = vec![0u8; bytes.min(4096) as usize];
    if !head.is_empty() {
        file.read_exact(&mut head).map_err(crate::CoreError::io)?;
    }

    let (mut detected_kind, mut detected_mime) = sniff_content(&head, &ext);

    // Check archive internals when payload is ZIP/7z or claims to be an archive.
    if !blocked && bytes > 0 {
        if detected_kind == "zip" || detected_kind == "office" || ext == "zip" {
            let _ = file.seek(SeekFrom::Start(0));
            match ZipService::open(&mut file, ArchiveLimits::default(), || Ok(())) {
                Ok(svc) => {
                    // Detect disguised Android APKs (ZIP containing AndroidManifest.xml + classes.dex).
                    let looks_apk = svc.entries().iter().any(|e| e.path.as_str() == "AndroidManifest.xml")
                        && svc.entries().iter().any(|e| e.path.as_str() == "classes.dex");
                    if looks_apk && !matches!(ext.as_str(), "apk" | "aab") {
                        detected_kind = "executable";
                        detected_mime = "application/vnd.android.package-archive";
                    }
                    // Password-protected ZIP entries cannot be inspected inside; mark honestly as Uninspectable.
                    if crate::any_encrypted(svc.entries()) {
                        issues.push("encrypted_archive".to_owned());
                        uninspectable = true;
                    }
                }
                Err(err) => {
                    if err.code == ErrorCode::LimitExceeded {
                        issues.push("zip_bomb".to_owned());
                        blocked = true;
                    } else if zip_has_traversal_name(&mut file, bytes) {
                        issues.push("archive_path_traversal".to_owned());
                        blocked = true;
                    } else if detected_kind == "zip" || detected_kind == "office" {
                        issues.push("archive_corrupt".to_owned());
                        blocked = true;
                    }
                }
            }
        } else if detected_kind == "7z" || ext == "7z" {
            let _ = file.seek(SeekFrom::Start(0));
            match SevenZipService::open(&mut file, CodecLimits::default(), None, || Ok(())) {
                Ok(svc) => {
                    if crate::any_encrypted(svc.entries()) {
                        issues.push("encrypted_archive".to_owned());
                        uninspectable = true;
                    }
                }
                Err(err) => match err.code {
                    // Encrypted 7z headers cannot be inspected without the owner's password;
                    // report honestly as `uninspectable` so the user confirms before import.
                    ErrorCode::PermissionDenied => {
                        issues.push("encrypted_archive".to_owned());
                        uninspectable = true;
                    }
                    ErrorCode::LimitExceeded => {
                        issues.push("zip_bomb".to_owned());
                        blocked = true;
                    }
                    _ if detected_kind == "7z" => {
                        issues.push("archive_corrupt".to_owned());
                        blocked = true;
                    }
                    _ => {}
                },
            }
        }
    }

    if (detected_kind == "executable" || matches!(ext.as_str(), "apk" | "exe" | "dll" | "so" | "elf" | "dex" | "sh" | "bat"))
        && !issues.iter().any(|i| i == "executable_payload")
    {
        issues.push("executable_payload".to_owned());
        warning = true;
    }

    if bytes > 0
        && expected_kind_for_ext(&ext).is_some_and(|expected| !kinds_compatible(expected, detected_kind, &ext))
    {
        issues.push("extension_mismatch".to_owned());
        warning = true;
    }

    let verdict = if blocked {
        IncomingVerdict::Blocked
    } else if warning {
        IncomingVerdict::Warning
    } else if uninspectable {
        IncomingVerdict::Uninspectable
    } else {
        IncomingVerdict::Ok
    };

    Ok(IncomingFileReport {
        safe_name,
        bytes,
        detected_kind: detected_kind.to_owned(),
        detected_mime: detected_mime.to_owned(),
        verdict: verdict.as_str().to_owned(),
        issues,
    })
}
