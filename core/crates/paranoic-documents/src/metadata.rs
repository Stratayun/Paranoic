//! Pure-Rust document metadata inspection, structural stripping, custom tag replacement,
//! and independent post-verification for PDF and Office formats (DOCX, XLSX, PPTX, ODT, ODS, ODP)
//!
//!
//! Rules:
//! * Bounded memory and ZIP/FlateDecode expansion (`#![forbid(unsafe_code)]`, zero panics).
//! * Never mutates originals — callers publish the returned bytes as a new sibling file.
//! * PDF cleaning parses the object graph structurally (including FlateDecode-compressed XMP
//!   streams and PDF 1.5+ `/ObjStm` object streams), strips `/Info`, XMP, `/PieceInfo`, `/ID`,
//!   and previous incremental revisions, rebuilds a clean single-revision PDF with fresh `xref`,
//!   and runs an independent post-verification pass before returning.
//! * Office cleaning supports two explicit modes:
//!   - `Standard`: core/app/custom properties, thumbnails, and ZIP timestamps.
//!   - `Extended`: additionally strips reviewer names/initials/dates from comments, tracked
//!     changes, people lists, and user-specific XML metadata across DOCX, XLSX, PPTX, and ODF.

use std::collections::{BTreeMap, HashSet};
use std::io::{Cursor, Read, Write};

use flate2::read::ZlibDecoder;
use quick_xml::events::Event;
use quick_xml::Reader;
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, DateTime, ZipArchive, ZipWriter};

use crate::{CoreError, ErrorCode, Result};

const MAX_DOC_BYTES: u64 = 128 << 20;
const MAX_ZIP_ENTRIES: usize = 10_000;
const MAX_ZIP_UNCOMPRESSED: u64 = 128 << 20;
/// Cap for individual XML/RELS parts parsed/rewritten during metadata stripping (
/// prevents 40+ MiB hostile XML parts from timing out mobile workers).
const MAX_OFFICE_XML_PART_BYTES: u64 = 16 << 20;
const MAX_PDF_INFLATE_BYTES: u64 = 32 << 20;
const MAX_PDF_OBJECTS: usize = 250_000;

/// Cleaning policy chosen by the owner.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum MetadataStripMode {
    /// Standard cleaning: author, dates, software, custom properties, XMP, thumbnails, incremental revisions.
    #[default]
    Standard,
    /// Extended privacy cleaning: also anonymizes comment authors, reviewer initials, tracked-change
    /// metadata, people lists, and PDF annotations/embedded attachments.
    Extended,
}

/// Metadata and privacy diagnostics extracted from a PDF or Office document.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct DocumentMetadata {
    pub format: String,
    pub author: String,
    pub title: String,
    pub description: String,
    pub date: String,
    pub place: String,
    pub software: String,
    pub has_extra: bool,
    /// Office comments / tracked changes / reviewer lists, or PDF annotations.
    pub has_comments_or_revisions: bool,
    /// Embedded files / attachments inside the document container.
    pub has_attachments: bool,
    /// Digital signature detected (modifying the document invalidates the signature).
    pub has_signatures: bool,
    /// PDF contains multiple incremental revisions (`%%EOF`) or compressed object streams.
    pub has_incremental_revisions: bool,
}

/// Owner-supplied replacement metadata (all fields optional; empty fields are omitted).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CustomMetadata {
    pub author: String,
    pub description: String,
    pub date: String,
    pub place: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum DocKind {
    Pdf,
    Ooxml(&'static str),
    Odf(&'static str),
}

fn detect_kind(name: &str) -> Option<DocKind> {
    let ext = name.rsplit('.').next()?.to_ascii_lowercase();
    match ext.as_str() {
        "pdf" => Some(DocKind::Pdf),
        "docx" => Some(DocKind::Ooxml("docx")),
        "xlsx" => Some(DocKind::Ooxml("xlsx")),
        "pptx" => Some(DocKind::Ooxml("pptx")),
        "odt" => Some(DocKind::Odf("odt")),
        "ods" => Some(DocKind::Odf("ods")),
        "odp" => Some(DocKind::Odf("odp")),
        _ => None,
    }
}

/// True when the filename extension is a PDF or Office document supported by this module.
pub fn supports_metadata(name: &str) -> bool {
    detect_kind(name).is_some()
}

pub fn read_document_metadata(name: &str, bytes: &[u8]) -> Result<DocumentMetadata> {
    if bytes.len() as u64 > MAX_DOC_BYTES {
        return Err(CoreError::new(ErrorCode::LimitExceeded, "document exceeds metadata size limit"));
    }
    match detect_kind(name).ok_or_else(|| CoreError::new(ErrorCode::Unsupported, "unsupported document format"))? {
        DocKind::Pdf => read_pdf_metadata(bytes),
        DocKind::Ooxml(ext) => read_ooxml_metadata(ext, bytes),
        DocKind::Odf(ext) => read_odf_metadata(ext, bytes),
    }
}

pub fn strip_document_metadata(name: &str, bytes: &[u8]) -> Result<Vec<u8>> {
    strip_document_metadata_with_mode(name, bytes, MetadataStripMode::Standard)
}

pub fn strip_document_metadata_with_mode(name: &str, bytes: &[u8], mode: MetadataStripMode) -> Result<Vec<u8>> {
    if bytes.len() as u64 > MAX_DOC_BYTES {
        return Err(CoreError::new(ErrorCode::LimitExceeded, "document exceeds metadata size limit"));
    }
    match detect_kind(name).ok_or_else(|| CoreError::new(ErrorCode::Unsupported, "unsupported document format"))? {
        DocKind::Pdf => rewrite_pdf_metadata(bytes, None, mode),
        DocKind::Ooxml(ext) => rewrite_ooxml_metadata(ext, bytes, None, mode),
        DocKind::Odf(ext) => rewrite_odf_metadata(ext, bytes, None, mode),
    }
}

pub fn write_document_metadata(name: &str, bytes: &[u8], custom: &CustomMetadata) -> Result<Vec<u8>> {
    write_document_metadata_with_mode(name, bytes, custom, MetadataStripMode::Standard)
}

pub fn write_document_metadata_with_mode(
    name: &str,
    bytes: &[u8],
    custom: &CustomMetadata,
    mode: MetadataStripMode,
) -> Result<Vec<u8>> {
    if bytes.len() as u64 > MAX_DOC_BYTES {
        return Err(CoreError::new(ErrorCode::LimitExceeded, "document exceeds metadata size limit"));
    }
    match detect_kind(name).ok_or_else(|| CoreError::new(ErrorCode::Unsupported, "unsupported document format"))? {
        DocKind::Pdf => rewrite_pdf_metadata(bytes, Some(custom), mode),
        DocKind::Ooxml(ext) => rewrite_ooxml_metadata(ext, bytes, Some(custom), mode),
        DocKind::Odf(ext) => rewrite_odf_metadata(ext, bytes, Some(custom), mode),
    }
}

// ========================================================================= XML helpers

fn xml_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for ch in s.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            c if c.is_control() && !matches!(c, '\t' | '\n' | '\r') => {}
            c => out.push(c),
        }
    }
    out
}

/// Normalizes common date inputs (`YYYY:MM:DD HH:MM:SS`, `YYYY-MM-DD HH:MM:SS`, `YYYY-MM-DD`) to W3CDTF (`YYYY-MM-DDTHH:MM:SSZ`).
fn normalize_iso_date(raw: &str) -> String {
    let t = raw.trim();
    if t.is_empty() { return String::new(); }
    if t.contains('T') { return t.to_owned(); }
    let bytes = t.as_bytes();
    if bytes.len() >= 10 && bytes[4] == b':' && bytes[7] == b':' {
        let date = format!("{}-{}-{}", &t[0..4], &t[5..7], &t[8..10]);
        let rest = t.get(10..).unwrap_or("").trim();
        if rest.len() >= 8 {
            return format!("{date}T{}Z", &rest[0..8]);
        }
        return format!("{date}T00:00:00Z");
    }
    if bytes.len() >= 10 && bytes[4] == b'-' && bytes[7] == b'-' {
        let date = &t[0..10];
        let rest = t.get(10..).unwrap_or("").trim();
        if rest.len() >= 8 {
            return format!("{date}T{}Z", &rest[0..8]);
        }
        return format!("{date}T00:00:00Z");
    }
    t.to_owned()
}

/// Normalizes a date string to PDF `D:YYYYMMDDHHmmSSZ` when digits match, otherwise keeps cleaned text.
fn normalize_pdf_date(raw: &str) -> String {
    let t = raw.trim();
    if t.is_empty() { return String::new(); }
    if t.starts_with("D:") { return t.to_owned(); }
    let digits: String = t.chars().filter(|c| c.is_ascii_digit()).collect();
    if digits.len() >= 14 {
        format!("D:{}Z", &digits[0..14])
    } else if digits.len() >= 8 {
        format!("D:{}000000Z", &digits[0..8])
    } else {
        t.to_owned()
    }
}

/// Pretty-formats a PDF date (`D:20261213102030Z`) into `2026-12-13 10:20:30` for display.
fn format_pdf_date_display(raw: &str) -> String {
    let s = raw.trim();
    let body = s.strip_prefix("D:").unwrap_or(s);
    if body.len() >= 8 && body[..8].bytes().all(|b| b.is_ascii_digit()) {
        let y = &body[0..4];
        let mo = &body[4..6];
        let d = &body[6..8];
        if body.len() >= 14 && body[8..14].bytes().all(|b| b.is_ascii_digit()) {
            return format!("{y}-{mo}-{d} {}:{}:{}", &body[8..10], &body[10..12], &body[12..14]);
        }
        return format!("{y}-{mo}-{d}");
    }
    s.to_owned()
}

fn read_zip_entry_bounded<R: Read + std::io::Seek>(archive: &mut ZipArchive<R>, name: &str, limit: u64) -> Result<Option<Vec<u8>>> {
    let mut entry = match archive.by_name(name) {
        Ok(e) => e,
        Err(zip::result::ZipError::FileNotFound) => return Ok(None),
        Err(_) => return Err(CoreError::new(ErrorCode::InvalidInput, "corrupt Office archive")),
    };
    let mut buf = Vec::new();
    entry.by_ref().take(limit + 1).read_to_end(&mut buf).map_err(CoreError::io)?;
    if buf.len() as u64 > limit {
        return Err(CoreError::new(ErrorCode::LimitExceeded, "Office metadata entry too large"));
    }
    Ok(Some(buf))
}

fn check_zip_bounds<R: Read + std::io::Seek>(archive: &mut ZipArchive<R>) -> Result<()> {
    if archive.len() > MAX_ZIP_ENTRIES {
        return Err(CoreError::new(ErrorCode::LimitExceeded, "too many entries in Office archive"));
    }
    let mut total: u64 = 0;
    for i in 0..archive.len() {
        let entry = archive.by_index(i).map_err(|_| CoreError::new(ErrorCode::InvalidInput, "corrupt Office archive"))?;
        total = total.saturating_add(entry.size());
        if total > MAX_ZIP_UNCOMPRESSED {
            return Err(CoreError::new(ErrorCode::LimitExceeded, "Office archive exceeds expansion limit"));
        }
    }
    Ok(())
}

/// Extracts simple `<tag>text</tag>` values keyed by local tag name (and optional `meta:name` attr for ODF user-defined).
fn extract_xml_fields(xml: &[u8]) -> Vec<(String, Option<String>, String)> {
    let mut reader = Reader::from_reader(xml);
    reader.config_mut().trim_text(true);
    let mut out = Vec::new();
    let mut stack: Vec<(String, Option<String>)> = Vec::new();
    let mut buf = Vec::new();
    loop {
        match reader.read_event_into(&mut buf) {
            Ok(Event::Start(e)) => {
                let local = String::from_utf8_lossy(e.local_name().as_ref()).into_owned();
                let mut user_name = None;
                for attr in e.attributes().flatten() {
                    if attr.key.local_name().as_ref() == b"name" {
                        user_name = attr.normalized_value(quick_xml::XmlVersion::default()).ok().map(|v| v.into_owned());
                    }
                }
                stack.push((local, user_name));
            }
            Ok(Event::Text(e)) => {
                if let Some((tag, uname)) = stack.last() {
                    if let Ok(raw) = e.xml_content(quick_xml::XmlVersion::default()) {
                        let decoded = quick_xml::escape::unescape(&raw).map(|c| c.into_owned()).unwrap_or_else(|_| raw.into_owned());
                        let trimmed = decoded.trim();
                        if !trimmed.is_empty() {
                            out.push((tag.clone(), uname.clone(), trimmed.to_owned()));
                        }
                    }
                }
            }
            Ok(Event::End(_)) => {
                stack.pop();
            }
            Ok(Event::Eof) | Err(_) => break,
            _ => {}
        }
        buf.clear();
    }
    out
}

/// Clears the value of specified XML attributes (`attr="value"` or `attr='value'` -> `attr=""`)
/// while preserving XML validity and all other attributes/text.
fn clear_xml_attributes(xml: &str, attr_names: &[&str]) -> String {
    let mut out = xml.to_owned();
    for attr in attr_names {
        let mut rebuilt = String::with_capacity(out.len());
        let bytes = out.as_bytes();
        let needle = format!("{attr}=");
        let mut i = 0;
        while i < bytes.len() {
            if out[i..].starts_with(&needle) {
                let boundary_ok = i == 0 || matches!(bytes[i - 1], b' ' | b'\t' | b'\r' | b'\n');
                if boundary_ok {
                    let after_eq = i + needle.len();
                    if let Some(&quote) = bytes.get(after_eq) {
                        if quote == b'"' || quote == b'\'' {
                            if let Some(rel_end) = out[after_eq + 1..].find(quote as char) {
                                rebuilt.push_str(&needle);
                                rebuilt.push(quote as char);
                                rebuilt.push(quote as char);
                                i = after_eq + 1 + rel_end + 1;
                                continue;
                            }
                        }
                    }
                }
            }
            let ch = out[i..].chars().next().unwrap_or('\0');
            rebuilt.push(ch);
            i += ch.len_utf8();
        }
        out = rebuilt;
    }
    out
}

/// True when any of `attr_names` has a non-empty value (`attr="nonempty"`).
fn has_nonempty_xml_attribute(xml: &str, attr_names: &[&str]) -> bool {
    let bytes = xml.as_bytes();
    for attr in attr_names {
        let needle = format!("{attr}=");
        let mut pos = 0;
        while let Some(rel) = xml[pos..].find(&needle) {
            let idx = pos + rel;
            let boundary_ok = idx == 0 || matches!(bytes[idx - 1], b' ' | b'\t' | b'\r' | b'\n');
            let after_eq = idx + needle.len();
            if boundary_ok {
                if let Some(&quote) = bytes.get(after_eq) {
                    if quote == b'"' || quote == b'\'' {
                        if let Some(rel_end) = xml[after_eq + 1..].find(quote as char) {
                            let val = &xml[after_eq + 1..after_eq + 1 + rel_end];
                            if !val.trim().is_empty() {
                                return true;
                            }
                        }
                    }
                }
            }
            pos = after_eq;
        }
    }
    false
}

/// Clears inner text of every `<tag ...>...</tag>` occurrence to `<tag ...></tag>`.
fn clear_xml_element_text(xml: &str, tag_name: &str) -> String {
    let open = format!("<{tag_name}");
    let close = format!("</{tag_name}>");
    let mut out = String::with_capacity(xml.len());
    let mut rest = xml;
    while let Some(pos) = rest.find(&open) {
        out.push_str(&rest[..pos]);
        let after = &rest[pos..];
        let next_ch = after.as_bytes().get(open.len()).copied();
        if !matches!(next_ch, Some(b'>' | b' ' | b'\t' | b'\r' | b'\n' | b'/')) {
            out.push_str(&open);
            rest = &after[open.len()..];
            continue;
        }
        let Some(gt) = after.find('>') else {
            out.push_str(after);
            return out;
        };
        if after[..=gt].ends_with("/>") {
            out.push_str(&after[..=gt]);
            rest = &after[gt + 1..];
            continue;
        }
        let Some(cl) = after[gt + 1..].find(&close) else {
            out.push_str(&after[..=gt]);
            rest = &after[gt + 1..];
            continue;
        };
        out.push_str(&after[..=gt]);
        out.push_str(&close);
        rest = &after[gt + 1 + cl + close.len()..];
    }
    out.push_str(rest);
    out
}

/// Strips specific child tags (`<dc:creator>...</dc:creator>`, `<dc:date>...</dc:date>`) only
/// inside enclosing wrapper tags (such as `<office:annotation>...</office:annotation>`).
fn strip_child_tags_inside(xml: &str, container_tag: &str, child_tags: &[&str]) -> String {
    let open = format!("<{container_tag}");
    let close = format!("</{container_tag}>");
    let mut out = String::with_capacity(xml.len());
    let mut rest = xml;
    while let Some(pos) = rest.find(&open) {
        out.push_str(&rest[..pos]);
        let after = &rest[pos..];
        let Some(end_rel) = after.find(&close) else {
            out.push_str(after);
            return out;
        };
        let end = end_rel + close.len();
        let mut block = after[..end].to_owned();
        for child in child_tags {
            block = strip_xml_tags_matching(&block, child, &[""]);
        }
        out.push_str(&block);
        rest = &after[end..];
    }
    out.push_str(rest);
    out
}

fn strip_xml_tags_matching(xml: &str, tag_name: &str, needles: &[&str]) -> String {
    let open_prefix = format!("<{tag_name}");
    let mut out = String::with_capacity(xml.len());
    let mut rest = xml;
    while let Some(pos) = rest.find(&open_prefix) {
        out.push_str(&rest[..pos]);
        let after = &rest[pos..];
        let next_ch = after.as_bytes().get(open_prefix.len()).copied();
        if !matches!(next_ch, Some(b'>' | b' ' | b'\t' | b'\r' | b'\n' | b'/')) {
            out.push_str(&open_prefix);
            rest = &after[open_prefix.len()..];
            continue;
        }
        let Some(end_gt) = after.find('>') else {
            out.push_str(after);
            return out;
        };
        let end = if after[..=end_gt].ends_with("/>") {
            end_gt + 1
        } else {
            let close_tag = format!("</{tag_name}>");
            match after.find(&close_tag) {
                Some(c) => c + close_tag.len(),
                None => end_gt + 1,
            }
        };
        let element = &after[..end];
        let matches = needles.iter().any(|n| element.contains(n));
        if !matches {
            out.push_str(element);
        }
        rest = &after[end..];
    }
    out.push_str(rest);
    out
}

// ========================================================================= OOXML (DOCX / XLSX / PPTX)

const OOXML_PERSONAL_ATTRS: &[&str] = &["w:author", "w:initials", "w:date", "author", "initials"];

fn ooxml_part_has_review_authors(lower_name: &str, data: &[u8]) -> bool {
    let text = String::from_utf8_lossy(data);
    if lower_name.starts_with("word/") && lower_name.ends_with(".xml") {
        return has_nonempty_xml_attribute(&text, &["w:author", "w:initials"]);
    }
    if lower_name.starts_with("xl/comments") && lower_name.ends_with(".xml") {
        return extract_xml_fields(data).iter().any(|(tag, _, val)| tag == "author" && !val.is_empty());
    }
    if lower_name.starts_with("xl/threadedcomments/") && lower_name.ends_with(".xml") {
        return has_nonempty_xml_attribute(&text, &["personId", "dT"]);
    }
    if lower_name == "ppt/commentauthors.xml" {
        return has_nonempty_xml_attribute(&text, &["name", "initials"]);
    }
    false
}

fn read_ooxml_metadata(ext: &str, bytes: &[u8]) -> Result<DocumentMetadata> {
    let mut archive = ZipArchive::new(Cursor::new(bytes))
        .map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid Office archive"))?;
    check_zip_bounds(&mut archive)?;

    let mut meta = DocumentMetadata { format: ext.to_owned(), ..Default::default() };

    if let Some(core_xml) = read_zip_entry_bounded(&mut archive, "docProps/core.xml", 1 << 20)? {
        for (tag, _, val) in extract_xml_fields(&core_xml) {
            match tag.as_str() {
                "creator" => if meta.author.is_empty() { meta.author = val; },
                "lastModifiedBy" => {
                    meta.has_extra = true;
                    if meta.author.is_empty() { meta.author = val; }
                }
                "title" => meta.title = val,
                "description" => meta.description = val,
                "subject" => if meta.description.is_empty() { meta.description = val; } else { meta.has_extra = true; },
                "coverage" => meta.place = val,
                "created" => if meta.date.is_empty() { meta.date = val; },
                "modified" => if meta.date.is_empty() { meta.date = val; } else { meta.has_extra = true; },
                "keywords" | "category" | "revision" => meta.has_extra = true,
                _ => {}
            }
        }
    }

    if let Some(app_xml) = read_zip_entry_bounded(&mut archive, "docProps/app.xml", 1 << 20)? {
        for (tag, _, val) in extract_xml_fields(&app_xml) {
            match tag.as_str() {
                "Application" => meta.software = val,
                "Company" | "Manager" | "Template" | "TotalTime" | "AppVersion" => meta.has_extra = true,
                _ => {}
            }
        }
    }

    for i in 0..archive.len() {
        let Ok(mut entry) = archive.by_index(i) else { continue };
        let Ok(raw_name) = entry.name() else { continue };
        let n = raw_name.to_ascii_lowercase();
        if n == "docprops/custom.xml" || n.starts_with("docprops/thumbnail") {
            meta.has_extra = true;
        }
        if n.starts_with("_xmlsignatures/") {
            meta.has_signatures = true;
        }
        if n.contains("/embeddings/") {
            meta.has_attachments = true;
        }
        if n == "word/people.xml"
            || n.starts_with("xl/persons/")
            || n.starts_with("xl/revisions/")
        {
            meta.has_comments_or_revisions = true;
        } else if !meta.has_comments_or_revisions
            && ((n.starts_with("word/") && n.ends_with(".xml"))
                || (n.starts_with("xl/comments") && n.ends_with(".xml"))
                || (n.starts_with("xl/threadedcomments/") && n.ends_with(".xml"))
                || n == "ppt/commentauthors.xml")
        {
            let mut data = Vec::new();
            if entry.by_ref().take(4 << 20).read_to_end(&mut data).is_ok()
                && ooxml_part_has_review_authors(&n, &data)
            {
                meta.has_comments_or_revisions = true;
            }
        }
    }

    Ok(meta)
}

fn build_ooxml_core_xml(custom: Option<&CustomMetadata>) -> String {
    let mut body = String::new();
    if let Some(c) = custom {
        let author = c.author.trim();
        let desc = c.description.trim();
        let date = normalize_iso_date(&c.date);
        let place = c.place.trim();
        if !author.is_empty() {
            body.push_str(&format!("<dc:creator>{}</dc:creator>", xml_escape(author)));
        }
        if !desc.is_empty() {
            body.push_str(&format!("<dc:description>{}</dc:description>", xml_escape(desc)));
        }
        if !place.is_empty() {
            body.push_str(&format!("<dc:coverage>{}</dc:coverage>", xml_escape(place)));
        }
        if !date.is_empty() {
            let escaped = xml_escape(&date);
            body.push_str(&format!(
                "<dcterms:created xsi:type=\"dcterms:W3CDTF\">{escaped}</dcterms:created>\
                 <dcterms:modified xsi:type=\"dcterms:W3CDTF\">{escaped}</dcterms:modified>"
            ));
        }
    }
    format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\
         <cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" \
         xmlns:dc=\"http://purl.org/dc/elements/1.1/\" \
         xmlns:dcterms=\"http://purl.org/dc/terms/\" \
         xmlns:dcmitype=\"http://purl.org/dc/dcmitype/\" \
         xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">{body}</cp:coreProperties>"
    )
}

fn clean_ooxml_rels(xml: &[u8], extended: bool) -> Vec<u8> {
    let text = String::from_utf8_lossy(xml);
    let mut needles: Vec<&str> = vec![
        "docProps/custom.xml",
        "docProps/thumbnail",
        "docprops/custom.xml",
        "docprops/thumbnail",
    ];
    if extended {
        needles.extend_from_slice(&[
            "people.xml",
            "persons/person.xml",
            "xl/persons/",
            "xl/revisions/",
            "revisions/",
        ]);
    }
    strip_xml_tags_matching(&text, "Relationship", &needles).into_bytes()
}

fn clean_ooxml_content_types(xml: &[u8], extended: bool) -> Vec<u8> {
    let text = String::from_utf8_lossy(xml);
    let mut needles: Vec<&str> = vec![
        "/docProps/custom.xml",
        "/docProps/thumbnail",
        "/docprops/custom.xml",
        "/docprops/thumbnail",
    ];
    if extended {
        needles.extend_from_slice(&[
            "/word/people.xml",
            "/xl/persons/",
            "/xl/revisions/",
        ]);
    }
    strip_xml_tags_matching(&text, "Override", &needles).into_bytes()
}

fn sanitize_ooxml_extended_part(lower: &str, data: Vec<u8>) -> Vec<u8> {
    let text = String::from_utf8_lossy(&data);
    if lower.starts_with("word/") && lower.ends_with(".xml") {
        let cleaned = clear_xml_attributes(&text, OOXML_PERSONAL_ATTRS);
        return cleaned.into_bytes();
    }
    if lower.starts_with("xl/comments") && lower.ends_with(".xml") {
        let cleaned = clear_xml_element_text(&text, "author");
        return cleaned.into_bytes();
    }
    if lower.starts_with("xl/threadedcomments/") && lower.ends_with(".xml") {
        let cleaned = clear_xml_attributes(&text, &["personId", "dT"]);
        return cleaned.into_bytes();
    }
    if lower == "ppt/commentauthors.xml" {
        let cleaned = clear_xml_attributes(&text, &["name", "initials"]);
        return cleaned.into_bytes();
    }
    if lower.starts_with("ppt/comments/") && lower.ends_with(".xml") {
        let cleaned = clear_xml_attributes(&text, &["dt"]);
        return cleaned.into_bytes();
    }
    data
}

fn rewrite_ooxml_metadata(
    ext: &str,
    bytes: &[u8],
    custom: Option<&CustomMetadata>,
    mode: MetadataStripMode,
) -> Result<Vec<u8>> {
    let mut archive = ZipArchive::new(Cursor::new(bytes))
        .map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid Office archive"))?;
    check_zip_bounds(&mut archive)?;

    let extended = mode == MetadataStripMode::Extended;
    let mut out = Vec::with_capacity(bytes.len());
    {
        let mut writer = ZipWriter::new(Cursor::new(&mut out));
        let clean_opts = SimpleFileOptions::default()
            .compression_method(CompressionMethod::Deflated)
            .last_modified_time(DateTime::default());

        let mut wrote_core = false;
        let mut wrote_app = false;
        let mut total_written: u64 = 0;

        for i in 0..archive.len() {
            let mut entry = archive.by_index(i).map_err(|_| CoreError::new(ErrorCode::InvalidInput, "corrupt Office archive"))?;
            let name = entry.name().map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid Office entry name"))?.into_owned();
            let lower = name.to_ascii_lowercase();
            if lower == "docprops/custom.xml" || lower.starts_with("docprops/thumbnail") {
                continue;
            }
            if extended
                && (lower == "word/people.xml"
                    || lower.starts_with("xl/persons/")
                    || lower.starts_with("xl/revisions/"))
            {
                continue;
            }
            if entry.is_dir() {
                writer.add_directory(&name, clean_opts).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing Office directory"))?;
                continue;
            }
            if lower == "docprops/core.xml" {
                let core_xml = build_ooxml_core_xml(custom);
                writer.start_file(&name, clean_opts).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing core.xml"))?;
                writer.write_all(core_xml.as_bytes()).map_err(CoreError::io)?;
                wrote_core = true;
                continue;
            }
            if lower == "docprops/app.xml" {
                let app_xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\
                               <Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\"/>";
                writer.start_file(&name, clean_opts).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing app.xml"))?;
                writer.write_all(app_xml.as_bytes()).map_err(CoreError::io)?;
                wrote_app = true;
                continue;
            }

            let is_xml_part = lower.ends_with(".xml") || lower.ends_with(".rels");
            if is_xml_part && entry.size() > MAX_OFFICE_XML_PART_BYTES {
                return Err(CoreError::new(ErrorCode::LimitExceeded, "Office XML part exceeds safe metadata limit"));
            }

            let mut data = Vec::new();
            let remaining = MAX_ZIP_UNCOMPRESSED.saturating_sub(total_written);
            let cap = if is_xml_part { remaining.min(MAX_OFFICE_XML_PART_BYTES) } else { remaining };
            entry.by_ref().take(cap + 1).read_to_end(&mut data).map_err(CoreError::io)?;
            if is_xml_part && data.len() as u64 > MAX_OFFICE_XML_PART_BYTES {
                return Err(CoreError::new(ErrorCode::LimitExceeded, "Office XML part exceeds safe metadata limit"));
            }
            total_written = total_written.saturating_add(data.len() as u64);
            if total_written > MAX_ZIP_UNCOMPRESSED {
                return Err(CoreError::new(ErrorCode::LimitExceeded, "Office archive exceeds expansion limit"));
            }

            let final_data = if lower.ends_with(".rels") {
                clean_ooxml_rels(&data, extended)
            } else if lower == "[content_types].xml" {
                clean_ooxml_content_types(&data, extended)
            } else if extended {
                sanitize_ooxml_extended_part(&lower, data)
            } else {
                data
            };
            writer.start_file(&name, clean_opts).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing Office entry"))?;
            writer.write_all(&final_data).map_err(CoreError::io)?;
        }

        if !wrote_core && custom.is_some() {
            let core_xml = build_ooxml_core_xml(custom);
            writer.start_file("docProps/core.xml", clean_opts).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing core.xml"))?;
            writer.write_all(core_xml.as_bytes()).map_err(CoreError::io)?;
        }
        let _ = wrote_app;
        writer.finish().map_err(|_| CoreError::new(ErrorCode::Io, "failed finishing Office archive"))?;
    }

    verify_ooxml_sanitized(ext, &out, custom, mode)?;
    Ok(out)
}

/// Independent post-clean verification for OOXML archives.
fn verify_ooxml_sanitized(
    ext: &str,
    cleaned: &[u8],
    custom: Option<&CustomMetadata>,
    mode: MetadataStripMode,
) -> Result<()> {
    let observed = read_ooxml_metadata(ext, cleaned)?;
    if custom.is_none() {
        if !observed.author.is_empty()
            || !observed.title.is_empty()
            || !observed.description.is_empty()
            || !observed.date.is_empty()
            || !observed.place.is_empty()
            || !observed.software.is_empty()
            || observed.has_extra
        {
            return Err(CoreError::new(
                ErrorCode::Integrity,
                "independent Office metadata verification found residual properties",
            ));
        }
    } else if !observed.software.is_empty() {
        return Err(CoreError::new(
            ErrorCode::Integrity,
            "independent Office metadata verification found residual software property",
        ));
    }
    if mode == MetadataStripMode::Extended && observed.has_comments_or_revisions {
        return Err(CoreError::new(
            ErrorCode::Integrity,
            "independent Office metadata verification found residual reviewer/comment identity",
        ));
    }
    Ok(())
}

// ========================================================================= OpenDocument (ODT / ODS / ODP)

fn odf_xml_has_review_authors(xml: &[u8]) -> bool {
    let text = String::from_utf8_lossy(xml);
    for container in ["office:annotation", "text:change-info", "table:change-info"] {
        let open = format!("<{container}");
        let close = format!("</{container}>");
        let mut rest = text.as_ref();
        while let Some(pos) = rest.find(&open) {
            let after = &rest[pos..];
            let Some(end_rel) = after.find(&close) else { break };
            let block = &after[..end_rel + close.len()];
            for (tag, _, val) in extract_xml_fields(block.as_bytes()) {
                if matches!(tag.as_str(), "creator" | "creator-initials" | "date") && !val.is_empty() {
                    return true;
                }
            }
            rest = &after[end_rel + close.len()..];
        }
    }
    false
}

fn read_odf_metadata(ext: &str, bytes: &[u8]) -> Result<DocumentMetadata> {
    let mut archive = ZipArchive::new(Cursor::new(bytes))
        .map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid OpenDocument archive"))?;
    check_zip_bounds(&mut archive)?;

    let mut meta = DocumentMetadata { format: ext.to_owned(), ..Default::default() };

    if let Some(meta_xml) = read_zip_entry_bounded(&mut archive, "meta.xml", 1 << 20)? {
        for (tag, uname, val) in extract_xml_fields(&meta_xml) {
            match tag.as_str() {
                "creator" | "initial-creator" => if meta.author.is_empty() { meta.author = val; } else { meta.has_extra = true; },
                "title" => meta.title = val,
                "description" => meta.description = val,
                "subject" => if meta.description.is_empty() { meta.description = val; } else { meta.has_extra = true; },
                "date" | "creation-date" => if meta.date.is_empty() { meta.date = val; } else { meta.has_extra = true; },
                "generator" => meta.software = val,
                "user-defined" => {
                    if uname.as_deref().is_some_and(|u| u.eq_ignore_ascii_case("location") || u.eq_ignore_ascii_case("place")) {
                        meta.place = val;
                    } else {
                        meta.has_extra = true;
                    }
                }
                "editing-cycles" | "editing-duration" | "keyword" => meta.has_extra = true,
                _ => {}
            }
        }
    }

    for i in 0..archive.len() {
        let Ok(mut entry) = archive.by_index(i) else { continue };
        let Ok(raw_name) = entry.name() else { continue };
        let lower = raw_name.to_ascii_lowercase();
        if lower.starts_with("thumbnails/") {
            meta.has_extra = true;
        }
        if lower == "meta-inf/documentsignatures.xml" {
            meta.has_signatures = true;
        }
        if lower.starts_with("object ") || lower.starts_with("objectreplacements/") {
            meta.has_attachments = true;
        }
        if !meta.has_comments_or_revisions && (lower == "content.xml" || lower == "styles.xml") {
            let mut data = Vec::new();
            if entry.by_ref().take(4 << 20).read_to_end(&mut data).is_ok()
                && odf_xml_has_review_authors(&data)
            {
                meta.has_comments_or_revisions = true;
            }
        }
    }

    Ok(meta)
}

fn build_odf_meta_xml(custom: Option<&CustomMetadata>) -> String {
    let mut body = String::new();
    if let Some(c) = custom {
        let author = c.author.trim();
        let desc = c.description.trim();
        let date = normalize_iso_date(&c.date);
        let place = c.place.trim();
        if !author.is_empty() {
            let e = xml_escape(author);
            body.push_str(&format!("<meta:initial-creator>{e}</meta:initial-creator><dc:creator>{e}</dc:creator>"));
        }
        if !desc.is_empty() {
            body.push_str(&format!("<dc:description>{}</dc:description>", xml_escape(desc)));
        }
        if !date.is_empty() {
            let e = xml_escape(&date);
            body.push_str(&format!("<meta:creation-date>{e}</meta:creation-date><dc:date>{e}</dc:date>"));
        }
        if !place.is_empty() {
            body.push_str(&format!("<meta:user-defined meta:name=\"Location\">{}</meta:user-defined>", xml_escape(place)));
        }
    }
    format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
         <office:document-meta xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" \
         xmlns:dc=\"http://purl.org/dc/elements/1.1/\" \
         xmlns:meta=\"urn:oasis:names:tc:opendocument:xmlns:meta:1.0\" \
         office:version=\"1.2\"><office:meta>{body}</office:meta></office:document-meta>"
    )
}

fn sanitize_odf_extended_xml(lower: &str, data: Vec<u8>) -> Vec<u8> {
    let text = String::from_utf8_lossy(&data);
    if lower == "content.xml" || lower == "styles.xml" {
        let mut cleaned = text.into_owned();
        for container in ["office:annotation", "text:change-info", "table:change-info"] {
            cleaned = strip_child_tags_inside(
                &cleaned,
                container,
                &["dc:creator", "meta:creator-initials", "dc:date"],
            );
        }
        return cleaned.into_bytes();
    }
    if lower == "settings.xml" {
        let cleaned = strip_xml_tags_matching(
            &text,
            "config:config-item",
            &["PrinterName", "PrinterSetup", "CurrentDatabaseDataSource"],
        );
        return cleaned.into_bytes();
    }
    data
}

fn rewrite_odf_metadata(
    ext: &str,
    bytes: &[u8],
    custom: Option<&CustomMetadata>,
    mode: MetadataStripMode,
) -> Result<Vec<u8>> {
    let mut archive = ZipArchive::new(Cursor::new(bytes))
        .map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid OpenDocument archive"))?;
    check_zip_bounds(&mut archive)?;

    let extended = mode == MetadataStripMode::Extended;
    let mut out = Vec::with_capacity(bytes.len());
    {
        let mut writer = ZipWriter::new(Cursor::new(&mut out));
        let deflated = SimpleFileOptions::default()
            .compression_method(CompressionMethod::Deflated)
            .last_modified_time(DateTime::default());
        let stored = SimpleFileOptions::default()
            .compression_method(CompressionMethod::Stored)
            .last_modified_time(DateTime::default());

        let mut total_written: u64 = 0;

        // ODF requires `mimetype` as the very first uncompressed entry when present.
        if let Some(mime) = read_zip_entry_bounded(&mut archive, "mimetype", 4096)? {
            writer.start_file("mimetype", stored).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing mimetype"))?;
            writer.write_all(&mime).map_err(CoreError::io)?;
        }

        let mut wrote_meta = false;
        for i in 0..archive.len() {
            let mut entry = archive.by_index(i).map_err(|_| CoreError::new(ErrorCode::InvalidInput, "corrupt OpenDocument archive"))?;
            let name = entry.name().map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid OpenDocument entry name"))?.into_owned();
            let lower = name.to_ascii_lowercase();
            if lower == "mimetype" || lower.starts_with("thumbnails/") {
                continue;
            }
            if entry.is_dir() {
                writer.add_directory(&name, deflated).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing ODF directory"))?;
                continue;
            }
            if lower == "meta.xml" {
                let meta_xml = build_odf_meta_xml(custom);
                writer.start_file(&name, deflated).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing meta.xml"))?;
                writer.write_all(meta_xml.as_bytes()).map_err(CoreError::io)?;
                wrote_meta = true;
                continue;
            }

            let is_xml_part = lower.ends_with(".xml");
            if is_xml_part && entry.size() > MAX_OFFICE_XML_PART_BYTES {
                return Err(CoreError::new(ErrorCode::LimitExceeded, "OpenDocument XML part exceeds safe metadata limit"));
            }

            let mut data = Vec::new();
            let remaining = MAX_ZIP_UNCOMPRESSED.saturating_sub(total_written);
            let cap = if is_xml_part { remaining.min(MAX_OFFICE_XML_PART_BYTES) } else { remaining };
            entry.by_ref().take(cap + 1).read_to_end(&mut data).map_err(CoreError::io)?;
            if is_xml_part && data.len() as u64 > MAX_OFFICE_XML_PART_BYTES {
                return Err(CoreError::new(ErrorCode::LimitExceeded, "OpenDocument XML part exceeds safe metadata limit"));
            }
            total_written = total_written.saturating_add(data.len() as u64);
            if total_written > MAX_ZIP_UNCOMPRESSED {
                return Err(CoreError::new(ErrorCode::LimitExceeded, "OpenDocument archive exceeds expansion limit"));
            }

            let final_data = if lower == "meta-inf/manifest.xml" {
                let text = String::from_utf8_lossy(&data);
                strip_xml_tags_matching(&text, "manifest:file-entry", &["Thumbnails/", "thumbnails/"]).into_bytes()
            } else if extended {
                sanitize_odf_extended_xml(&lower, data)
            } else {
                data
            };
            writer.start_file(&name, deflated).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing ODF entry"))?;
            writer.write_all(&final_data).map_err(CoreError::io)?;
        }

        if !wrote_meta {
            let meta_xml = build_odf_meta_xml(custom);
            writer.start_file("meta.xml", deflated).map_err(|_| CoreError::new(ErrorCode::Io, "failed writing meta.xml"))?;
            writer.write_all(meta_xml.as_bytes()).map_err(CoreError::io)?;
        }

        writer.finish().map_err(|_| CoreError::new(ErrorCode::Io, "failed finishing OpenDocument archive"))?;
    }

    verify_odf_sanitized(ext, &out, custom, mode)?;
    Ok(out)
}

fn verify_odf_sanitized(
    ext: &str,
    cleaned: &[u8],
    custom: Option<&CustomMetadata>,
    mode: MetadataStripMode,
) -> Result<()> {
    let observed = read_odf_metadata(ext, cleaned)?;
    if custom.is_none() {
        if !observed.author.is_empty()
            || !observed.title.is_empty()
            || !observed.description.is_empty()
            || !observed.date.is_empty()
            || !observed.place.is_empty()
            || !observed.software.is_empty()
            || observed.has_extra
        {
            return Err(CoreError::new(
                ErrorCode::Integrity,
                "independent OpenDocument metadata verification found residual properties",
            ));
        }
    } else if !observed.software.is_empty() {
        return Err(CoreError::new(
            ErrorCode::Integrity,
            "independent OpenDocument metadata verification found residual generator property",
        ));
    }
    if mode == MetadataStripMode::Extended && observed.has_comments_or_revisions {
        return Err(CoreError::new(
            ErrorCode::Integrity,
            "independent OpenDocument metadata verification found residual annotation/change author",
        ));
    }
    Ok(())
}

// ========================================================================= Structural PDF Parser & Rebuilder

fn find_bytes(haystack: &[u8], needle: &[u8], start: usize) -> Option<usize> {
    if needle.is_empty() || start + needle.len() > haystack.len() { return None; }
    haystack[start..].windows(needle.len()).position(|w| w == needle).map(|i| start + i)
}

fn is_pdf_ws(b: u8) -> bool {
    matches!(b, b' ' | b'\t' | b'\r' | b'\n' | 0x0c | 0x00)
}

fn is_pdf_delim(b: u8) -> bool {
    is_pdf_ws(b) || matches!(b, b'(' | b')' | b'<' | b'>' | b'[' | b']' | b'{' | b'}' | b'/' | b'%')
}

fn skip_pdf_ws_and_comments(bytes: &[u8], mut pos: usize) -> usize {
    while pos < bytes.len() {
        if is_pdf_ws(bytes[pos]) {
            pos += 1;
        } else if bytes[pos] == b'%' {
            while pos < bytes.len() && bytes[pos] != b'\n' && bytes[pos] != b'\r' {
                pos += 1;
            }
        } else {
            break;
        }
    }
    pos
}

fn parse_uint(bytes: &[u8], mut pos: usize) -> Option<(u64, usize)> {
    pos = skip_pdf_ws_and_comments(bytes, pos);
    let start = pos;
    while pos < bytes.len() && bytes[pos].is_ascii_digit() {
        pos += 1;
    }
    if pos == start { return None; }
    if bytes.get(pos).is_some_and(|b| !is_pdf_delim(*b)) { return None; }
    let val = std::str::from_utf8(&bytes[start..pos]).ok()?.parse::<u64>().ok()?;
    Some((val, pos))
}

fn parse_indirect_ref(bytes: &[u8], pos: usize) -> Option<(u32, u16)> {
    let (obj_num, p1) = parse_uint(bytes, pos)?;
    let (gen_num, p2) = parse_uint(bytes, p1)?;
    let p3 = skip_pdf_ws_and_comments(bytes, p2);
    if bytes.get(p3) == Some(&b'R') && bytes.get(p3 + 1).is_none_or(|b| is_pdf_delim(*b)) {
        Some((u32::try_from(obj_num).ok()?, u16::try_from(gen_num).ok()?))
    } else {
        None
    }
}

fn find_dict_key_value_start(dict: &[u8], key: &[u8]) -> Option<usize> {
    if dict.len() < 4 || !dict.starts_with(b"<<") || !dict.ends_with(b">>") {
        return None;
    }
    let inner = &dict[2..dict.len() - 2];
    let mut i = 0usize;
    let mut depth = 0i32;
    while i < inner.len() {
        let b = inner[i];
        if b == b'(' {
            i = skip_pdf_literal_string(inner, i);
        } else if b == b'<' && inner.get(i + 1) == Some(&b'<') {
            depth += 1;
            i += 2;
        } else if b == b'>' && inner.get(i + 1) == Some(&b'>') {
            depth -= 1;
            i += 2;
        } else if b == b'<' {
            i = skip_pdf_hex_string(inner, i);
        } else if b == b'%' {
            while i < inner.len() && inner[i] != b'\n' && inner[i] != b'\r' { i += 1; }
        } else if depth == 0 && b == b'/' {
            let name_start = i;
            i += 1;
            while i < inner.len() && !is_pdf_delim(inner[i]) { i += 1; }
            if &inner[name_start..i] == key {
                return Some(2 + skip_pdf_ws_and_comments(inner, i));
            }
        } else {
            i += 1;
        }
    }
    None
}

fn skip_pdf_literal_string(bytes: &[u8], start: usize) -> usize {
    if bytes.get(start) != Some(&b'(') { return start; }
    let mut i = start + 1;
    let mut depth = 1usize;
    while i < bytes.len() && depth > 0 {
        match bytes[i] {
            b'\\' => i = (i + 2).min(bytes.len()),
            b'(' => { depth += 1; i += 1; }
            b')' => { depth -= 1; i += 1; }
            _ => i += 1,
        }
    }
    i
}

fn skip_pdf_hex_string(bytes: &[u8], start: usize) -> usize {
    if bytes.get(start) != Some(&b'<') || bytes.get(start + 1) == Some(&b'<') { return start; }
    let mut i = start + 1;
    while i < bytes.len() && bytes[i] != b'>' { i += 1; }
    if bytes.get(i) == Some(&b'>') { i + 1 } else { i }
}

/// Skips one PDF value token (dict, array, string, hex string, name, indirect ref, or number/bool/null).
fn skip_pdf_value(bytes: &[u8], start: usize) -> usize {
    let p = skip_pdf_ws_and_comments(bytes, start);
    if p >= bytes.len() { return p; }
    match bytes[p] {
        b'(' => skip_pdf_literal_string(bytes, p),
        b'<' if bytes.get(p + 1) == Some(&b'<') => {
            find_top_level_dict(bytes, p, bytes.len()).map(|(_, end)| end).unwrap_or(bytes.len())
        }
        b'<' => skip_pdf_hex_string(bytes, p),
        b'[' => {
            let mut i = p + 1;
            let mut depth = 1usize;
            while i < bytes.len() && depth > 0 {
                match bytes[i] {
                    b'(' => i = skip_pdf_literal_string(bytes, i),
                    b'<' if bytes.get(i + 1) != Some(&b'<') => i = skip_pdf_hex_string(bytes, i),
                    b'[' => { depth += 1; i += 1; }
                    b']' => { depth -= 1; i += 1; }
                    b'%' => { while i < bytes.len() && bytes[i] != b'\n' && bytes[i] != b'\r' { i += 1; } }
                    _ => i += 1,
                }
            }
            i
        }
        b'/' => {
            let mut i = p + 1;
            while i < bytes.len() && !is_pdf_delim(bytes[i]) { i += 1; }
            i
        }
        _ => {
            // Check for indirect reference `N G R` first.
            if let Some((_, p1)) = parse_uint(bytes, p) {
                if let Some((_, p2)) = parse_uint(bytes, p1) {
                    let p3 = skip_pdf_ws_and_comments(bytes, p2);
                    if bytes.get(p3) == Some(&b'R') && bytes.get(p3 + 1).is_none_or(|b| is_pdf_delim(*b)) {
                        return p3 + 1;
                    }
                }
            }
            let mut i = p;
            while i < bytes.len() && !is_pdf_delim(bytes[i]) { i += 1; }
            i
        }
    }
}

/// Removes top-level keys from a PDF dictionary `<< ... >>`, preserving all other entries verbatim.
fn remove_pdf_dict_keys(dict: &[u8], remove_keys: &[&[u8]]) -> Vec<u8> {
    if dict.len() < 4 || !dict.starts_with(b"<<") || !dict.ends_with(b">>") {
        return dict.to_vec();
    }
    let inner = &dict[2..dict.len() - 2];
    let mut out = Vec::with_capacity(dict.len());
    out.extend_from_slice(b"<<");
    let mut i = 0usize;
    let mut last_kept = 0usize;
    while i < inner.len() {
        let p = skip_pdf_ws_and_comments(inner, i);
        if p >= inner.len() { break; }
        if inner[p] != b'/' {
            // Unexpected token; preserve the rest untouched.
            break;
        }
        let key_start = p;
        let mut key_end = p + 1;
        while key_end < inner.len() && !is_pdf_delim(inner[key_end]) { key_end += 1; }
        let key = &inner[key_start..key_end];
        let val_end = skip_pdf_value(inner, key_end);
        if remove_keys.contains(&key) {
            out.extend_from_slice(&inner[last_kept..key_start]);
            last_kept = val_end;
        }
        i = val_end;
    }
    out.extend_from_slice(&inner[last_kept..]);
    out.extend_from_slice(b">>");
    out
}

fn find_top_level_dict(bytes: &[u8], start: usize, limit: usize) -> Option<(usize, usize)> {
    let mut i = start;
    while i + 1 < limit {
        if bytes[i] == b'%' {
            while i < limit && bytes[i] != b'\n' && bytes[i] != b'\r' { i += 1; }
            continue;
        }
        if bytes[i] == b'(' {
            i = skip_pdf_literal_string(&bytes[..limit], i);
            continue;
        }
        if bytes[i] == b'<' && bytes[i + 1] == b'<' {
            let dict_start = i;
            let mut depth: i32 = 0;
            while i + 1 < limit {
                let b = bytes[i];
                if b == b'(' {
                    i = skip_pdf_literal_string(&bytes[..limit], i);
                } else if b == b'%' {
                    while i < limit && bytes[i] != b'\n' && bytes[i] != b'\r' { i += 1; }
                } else if b == b'<' && bytes.get(i + 1) == Some(&b'<') {
                    depth += 1;
                    i += 2;
                } else if b == b'>' && bytes.get(i + 1) == Some(&b'>') {
                    depth -= 1;
                    i += 2;
                    if depth == 0 {
                        return Some((dict_start, i));
                    }
                } else {
                    i += 1;
                }
            }
            return None;
        }
        i += 1;
    }
    None
}

fn pdf_dict_name(dict: &[u8], key: &[u8]) -> Option<String> {
    let val = find_dict_key_value_start(dict, key)?;
    if dict.get(val) != Some(&b'/') { return None; }
    let mut end = val + 1;
    while end < dict.len() && !is_pdf_delim(dict[end]) { end += 1; }
    std::str::from_utf8(&dict[val + 1..end]).ok().map(str::to_owned)
}

fn pdf_dict_uint(dict: &[u8], key: &[u8]) -> Option<u64> {
    let val = find_dict_key_value_start(dict, key)?;
    // Must be a direct integer, NOT an indirect reference `N G R`.
    if parse_indirect_ref(dict, val).is_some() {
        return None;
    }
    parse_uint(dict, val).map(|(v, _)| v)
}

fn pdf_dict_ref(dict: &[u8], key: &[u8]) -> Option<(u32, u16)> {
    let val = find_dict_key_value_start(dict, key)?;
    parse_indirect_ref(dict, val)
}

fn pdf_dict_filters(dict: &[u8]) -> Vec<String> {
    let Some(val) = find_dict_key_value_start(dict, b"/Filter") else { return Vec::new() };
    let mut out = Vec::new();
    if dict.get(val) == Some(&b'/') {
        let mut end = val + 1;
        while end < dict.len() && !is_pdf_delim(dict[end]) { end += 1; }
        if let Ok(name) = std::str::from_utf8(&dict[val + 1..end]) {
            out.push(name.to_owned());
        }
    } else if dict.get(val) == Some(&b'[') {
        let end = skip_pdf_value(dict, val);
        let mut i = val + 1;
        while i < end {
            if dict[i] == b'/' {
                let mut e = i + 1;
                while e < end && !is_pdf_delim(dict[e]) { e += 1; }
                if let Ok(name) = std::str::from_utf8(&dict[i + 1..e]) {
                    out.push(name.to_owned());
                }
                i = e;
            } else {
                i += 1;
            }
        }
    }
    out
}

fn inflate_pdf_stream(raw: &[u8], dict: &[u8]) -> Result<Option<Vec<u8>>> {
    let filters = pdf_dict_filters(dict);
    if filters.is_empty() {
        return Ok(Some(raw.to_vec()));
    }
    if filters.len() == 1 && (filters[0] == "FlateDecode" || filters[0] == "Fl") {
        let mut decoder = ZlibDecoder::new(Cursor::new(raw));
        let mut out = Vec::new();
        decoder
            .by_ref()
            .take(MAX_PDF_INFLATE_BYTES + 1)
            .read_to_end(&mut out)
            .map_err(|_| CoreError::new(ErrorCode::InvalidInput, "corrupt FlateDecode PDF stream"))?;
        if out.len() as u64 > MAX_PDF_INFLATE_BYTES {
            return Err(CoreError::new(ErrorCode::LimitExceeded, "PDF stream exceeds safe expansion limit"));
        }
        // Apply PNG predictor if /DecodeParms specifies /Predictor >= 10.
        if let Some(dp_start) = find_dict_key_value_start(dict, b"/DecodeParms") {
            if let Some((ds, de)) = find_top_level_dict(dict, dp_start, dict.len()) {
                let dp = &dict[ds..de];
                let predictor = pdf_dict_uint(dp, b"/Predictor").unwrap_or(1);
                if (10..=15).contains(&predictor) {
                    let cols = pdf_dict_uint(dp, b"/Columns").unwrap_or(1) as usize;
                    out = unapply_png_predictor(&out, cols)?;
                } else if predictor != 1 {
                    return Ok(None);
                }
            }
        }
        return Ok(Some(out));
    }
    Ok(None)
}

fn unapply_png_predictor(data: &[u8], columns: usize) -> Result<Vec<u8>> {
    if columns == 0 || columns > (1 << 20) {
        return Err(CoreError::new(ErrorCode::InvalidInput, "invalid PDF PNG predictor columns"));
    }
    let stride = columns + 1;
    if !data.len().is_multiple_of(stride) {
        return Err(CoreError::new(ErrorCode::InvalidInput, "misaligned PDF PNG predictor stream"));
    }
    let rows = data.len() / stride;
    let mut out = Vec::with_capacity(rows * columns);
    let mut prev = vec![0u8; columns];
    for row in 0..rows {
        let filter = data[row * stride];
        let src = &data[row * stride + 1..(row + 1) * stride];
        let mut cur = vec![0u8; columns];
        for i in 0..columns {
            let left = if i > 0 { cur[i - 1] } else { 0 };
            let up = prev[i];
            let up_left = if i > 0 { prev[i - 1] } else { 0 };
            cur[i] = match filter {
                0 => src[i],
                1 => src[i].wrapping_add(left),
                2 => src[i].wrapping_add(up),
                3 => src[i].wrapping_add(((u16::from(left) + u16::from(up)) / 2) as u8),
                4 => {
                    let p = i32::from(left) + i32::from(up) - i32::from(up_left);
                    let pa = (p - i32::from(left)).abs();
                    let pb = (p - i32::from(up)).abs();
                    let pc = (p - i32::from(up_left)).abs();
                    let pred = if pa <= pb && pa <= pc { left } else if pb <= pc { up } else { up_left };
                    src[i].wrapping_add(pred)
                }
                _ => return Err(CoreError::new(ErrorCode::Unsupported, "unsupported PDF PNG predictor filter")),
            };
        }
        out.extend_from_slice(&cur);
        prev = cur;
    }
    Ok(out)
}

#[derive(Clone)]
struct PdfObj {
    obj_num: u32,
    gen_num: u16,
    body: Vec<u8>,
    dict_span: Option<(usize, usize)>,
    stream_span: Option<(usize, usize)>,
}

struct ParsedPdf {
    header_line: Vec<u8>,
    objects: BTreeMap<u32, PdfObj>,
    root_ref: Option<(u32, u16)>,
    info_refs: Vec<(u32, u16)>,
    eof_count: usize,
    has_objstm: bool,
    unsupported_objstm: bool,
    has_signatures: bool,
    has_attachments: bool,
    has_annotations: bool,
}

fn find_stream_keyword(bytes: &[u8], start: usize, limit: usize) -> Option<usize> {
    let p = skip_pdf_ws_and_comments(bytes, start);
    if p + 6 <= limit && &bytes[p..p + 6] == b"stream" {
        if bytes.get(p + 6) == Some(&b'\r') && bytes.get(p + 7) == Some(&b'\n') {
            return Some(p + 8);
        }
        if bytes.get(p + 6) == Some(&b'\n') {
            return Some(p + 7);
        }
    }
    None
}

fn find_endstream_after(bytes: &[u8], stream_start: usize, direct_len: Option<u64>) -> Option<(usize, usize)> {
    if let Some(len) = direct_len {
        let len_usize = usize::try_from(len).ok()?;
        let stream_end = stream_start.checked_add(len_usize)?;
        if stream_end <= bytes.len() {
            let mut p = stream_end;
            if bytes.get(p) == Some(&b'\r') { p += 1; }
            if bytes.get(p) == Some(&b'\n') { p += 1; }
            if bytes.get(p..p + 9) == Some(b"endstream") {
                return Some((stream_end, p + 9));
            }
            // Some writers miscount by 1–2 newline bytes; probe a tiny local window.
            let win_end = (stream_end + 16).min(bytes.len());
            if let Some(idx) = find_bytes(bytes, b"endstream", stream_end) {
                if idx < win_end {
                    let mut actual_end = idx;
                    if actual_end > stream_start && bytes[actual_end - 1] == b'\n' { actual_end -= 1; }
                    if actual_end > stream_start && bytes[actual_end - 1] == b'\r' { actual_end -= 1; }
                    return Some((actual_end, idx + 9));
                }
            }
        }
    }
    // Indirect /Length: locate `endstream` followed by whitespace + `endobj`.
    let mut pos = stream_start;
    while let Some(idx) = find_bytes(bytes, b"endstream", pos) {
        let after = skip_pdf_ws_and_comments(bytes, idx + 9);
        if bytes.get(after..after + 6) == Some(b"endobj") {
            let mut actual_end = idx;
            if actual_end > stream_start && bytes[actual_end - 1] == b'\n' { actual_end -= 1; }
            if actual_end > stream_start && bytes[actual_end - 1] == b'\r' { actual_end -= 1; }
            return Some((actual_end, idx + 9));
        }
        pos = idx + 9;
    }
    None
}

fn parse_pdf_document(bytes: &[u8]) -> Result<ParsedPdf> {
    validate_pdf(bytes)?;
    let header_end = bytes.iter().position(|&b| b == b'\n' || b == b'\r').unwrap_or(8).min(16);
    let header_line = bytes[..header_end].to_vec();

    // Count `%%EOF` markers cleanly.
    let mut eof_count = 0usize;
    let mut epos = 0usize;
    while let Some(idx) = find_bytes(bytes, b"%%EOF", epos) {
        eof_count += 1;
        epos = idx + 5;
    }

    let mut objects: BTreeMap<u32, PdfObj> = BTreeMap::new();
    let mut root_ref: Option<(u32, u16)> = None;
    let mut info_refs: Vec<(u32, u16)> = Vec::new();
    let mut info_seen: HashSet<(u32, u16)> = HashSet::new();

    let mut pos = header_end;
    while pos < bytes.len() {
        pos = skip_pdf_ws_and_comments(bytes, pos);
        if pos >= bytes.len() { break; }

        // Check `trailer << ... >>`
        if bytes[pos..].starts_with(b"trailer") && bytes.get(pos + 7).is_none_or(|b| is_pdf_delim(*b)) {
            if let Some((ds, de)) = find_top_level_dict(bytes, pos + 7, bytes.len()) {
                let tr = &bytes[ds..de];
                if find_dict_key_value_start(tr, b"/Encrypt").is_some() {
                    return Err(CoreError::new(ErrorCode::Unsupported, "encrypted PDF metadata cannot be rewritten"));
                }
                if let Some(r) = pdf_dict_ref(tr, b"/Root") { root_ref = Some(r); }
                if let Some(i) = pdf_dict_ref(tr, b"/Info") {
                    if info_seen.insert(i) { info_refs.push(i); }
                }
                pos = de;
                continue;
            }
        }

        // Check `N G obj`
        if bytes[pos].is_ascii_digit() {
            if let Some((obj_num_u64, p1)) = parse_uint(bytes, pos) {
                if let Some((gen_num_u64, p2)) = parse_uint(bytes, p1) {
                    let p3 = skip_pdf_ws_and_comments(bytes, p2);
                    if bytes[p3..].starts_with(b"obj") && bytes.get(p3 + 3).is_none_or(|b| is_pdf_delim(*b)) {
                        let body_start = skip_pdf_ws_and_comments(bytes, p3 + 3);
                        let obj_num = u32::try_from(obj_num_u64)
                            .ok()
                            .filter(|&n| n > 0)
                            .ok_or_else(|| CoreError::new(ErrorCode::InvalidInput, "invalid PDF object number"))?;
                        let gen_num = u16::try_from(gen_num_u64).unwrap_or(0);

                        // Parse body: either starts with a dict (possibly followed by stream) or another value.
                        let (body_end, next_pos, dict_span, stream_span) = if bytes.get(body_start..body_start + 2) == Some(b"<<") {
                            let (ds, de) = find_top_level_dict(bytes, body_start, bytes.len())
                                .ok_or_else(|| CoreError::new(ErrorCode::InvalidInput, "unterminated PDF dictionary"))?;
                            let dict = &bytes[ds..de];
                            if let Some(st_start) = find_stream_keyword(bytes, de, bytes.len()) {
                                let direct_len = pdf_dict_uint(dict, b"/Length");
                                let (st_end, after_endstream) = find_endstream_after(bytes, st_start, direct_len)
                                    .ok_or_else(|| CoreError::new(ErrorCode::InvalidInput, "unterminated PDF stream"))?;
                                let eo = skip_pdf_ws_and_comments(bytes, after_endstream);
                                let after_endobj = if bytes.get(eo..eo + 6) == Some(b"endobj") { eo + 6 } else { eo };
                                (
                                    after_endstream,
                                    after_endobj,
                                    Some((ds - body_start, de - body_start)),
                                    Some((st_start - body_start, st_end - body_start)),
                                )
                            } else {
                                let eo = skip_pdf_ws_and_comments(bytes, de);
                                let after_endobj = if bytes.get(eo..eo + 6) == Some(b"endobj") { eo + 6 } else { eo };
                                (de, after_endobj, Some((ds - body_start, de - body_start)), None)
                            }
                        } else {
                            let val_end = skip_pdf_value(bytes, body_start);
                            let eo = find_bytes(bytes, b"endobj", val_end).unwrap_or(bytes.len());
                            (eo, (eo + 6).min(bytes.len()), None, None)
                        };

                        let obj = PdfObj {
                            obj_num,
                            gen_num,
                            body: bytes[body_start..body_end].to_vec(),
                            dict_span,
                            stream_span,
                        };
                        if let Some((ds, de)) = obj.dict_span {
                            let dict = &obj.body[ds..de];
                            if pdf_dict_name(dict, b"/Type").as_deref() == Some("XRef") {
                                if find_dict_key_value_start(dict, b"/Encrypt").is_some() {
                                    return Err(CoreError::new(ErrorCode::Unsupported, "encrypted PDF metadata cannot be rewritten"));
                                }
                                if let Some(r) = pdf_dict_ref(dict, b"/Root") { root_ref = Some(r); }
                                if let Some(i) = pdf_dict_ref(dict, b"/Info") {
                                    if info_seen.insert(i) { info_refs.push(i); }
                                }
                            }
                        }
                        if objects.len() >= MAX_PDF_OBJECTS && !objects.contains_key(&obj_num) {
                            return Err(CoreError::new(ErrorCode::LimitExceeded, "PDF object count exceeds safe limit"));
                        }
                        objects.insert(obj_num, obj);
                        pos = next_pos;
                        continue;
                    }
                }
            }
        }

        // Advance past non-object line/token (`xref`, `startxref`, etc.)
        while pos < bytes.len() && bytes[pos] != b'\n' && bytes[pos] != b'\r' {
            pos += 1;
        }
    }

    // Unpack any active PDF 1.5+ `/Type /ObjStm` compressed object streams into top-level objects.
    let mut has_objstm = false;
    let mut unsupported_objstm = false;
    let objstm_ids: Vec<u32> = objects
        .values()
        .filter(|o| {
            o.dict_span
                .is_some_and(|(ds, de)| pdf_dict_name(&o.body[ds..de], b"/Type").as_deref() == Some("ObjStm"))
        })
        .map(|o| o.obj_num)
        .collect();
    if !objstm_ids.is_empty() {
        has_objstm = true;
    }
    for stm_id in objstm_ids {
        let Some(stm_obj) = objects.get(&stm_id).cloned() else { continue };
        let (Some((ds, de)), Some((ss, se))) = (stm_obj.dict_span, stm_obj.stream_span) else { continue };
        let dict = &stm_obj.body[ds..de];
        let Some(count) = pdf_dict_uint(dict, b"/N").and_then(|n| usize::try_from(n).ok()) else {
            unsupported_objstm = true;
            continue;
        };
        let Some(first) = pdf_dict_uint(dict, b"/First").and_then(|n| usize::try_from(n).ok()) else {
            unsupported_objstm = true;
            continue;
        };
        let inflated = match inflate_pdf_stream(&stm_obj.body[ss..se], dict)? {
            Some(buf) => buf,
            None => {
                unsupported_objstm = true;
                continue;
            }
        };
        if first > inflated.len() || count > 100_000 {
            unsupported_objstm = true;
            continue;
        }
        let mut pairs: Vec<(u32, usize)> = Vec::with_capacity(count);
        let mut cur = 0usize;
        for _ in 0..count {
            let Some((onum, p1)) = parse_uint(&inflated[..first], cur) else { break };
            let Some((rel, p2)) = parse_uint(&inflated[..first], p1) else { break };
            if let (Ok(o32), Ok(rel_u)) = (u32::try_from(onum), usize::try_from(rel)) {
                pairs.push((o32, rel_u));
            }
            cur = p2;
        }
        for (idx, &(embedded_num, rel_off)) in pairs.iter().enumerate() {
            let start = first.saturating_add(rel_off);
            let end = pairs
                .get(idx + 1)
                .map(|&(_, next_rel)| first.saturating_add(next_rel))
                .unwrap_or(inflated.len())
                .min(inflated.len());
            if start >= end || end > inflated.len() { continue; }
            let slice = inflated[start..end].to_vec();
            let dspan = find_top_level_dict(&slice, 0, slice.len());
            // Keep any later direct object override if already present.
            objects.entry(embedded_num).or_insert(PdfObj {
                obj_num: embedded_num,
                gen_num: 0,
                body: slice,
                dict_span: dspan,
                stream_span: None,
            });
        }
    }

    // Scan structural privacy categories across active objects.
    let mut has_signatures = false;
    let mut has_attachments = false;
    let mut has_annotations = false;
    for obj in objects.values() {
        if let Some((ds, de)) = obj.dict_span {
            let dict = &obj.body[ds..de];
            let typ = pdf_dict_name(dict, b"/Type");
            if typ.as_deref() == Some("Sig") || find_dict_key_value_start(dict, b"/ByteRange").is_some() {
                has_signatures = true;
            }
            if typ.as_deref() == Some("Filespec")
                || find_dict_key_value_start(dict, b"/EmbeddedFiles").is_some()
            {
                has_attachments = true;
            }
            if typ.as_deref() == Some("Annot")
                || find_dict_key_value_start(dict, b"/Annots").is_some()
            {
                has_annotations = true;
            }
        }
    }

    Ok(ParsedPdf {
        header_line,
        objects,
        root_ref,
        info_refs,
        eof_count,
        has_objstm,
        unsupported_objstm,
        has_signatures,
        has_attachments,
        has_annotations,
    })
}

fn bytes_contain_xmp(data: &[u8]) -> bool {
    find_bytes(data, b"<x:xmpmeta", 0).is_some()
        || find_bytes(data, b"ns.adobe.com/xap", 0).is_some()
        || find_bytes(data, b"<rdf:RDF", 0).is_some()
}

/// Checks if a PDF object is a metadata / XMP stream (uncompressed OR FlateDecode-compressed).
/// Returns `Ok(Some(Some(xmp_bytes)))` if metadata with decoded XML, `Ok(Some(None))` if metadata
/// using an unsupported compression filter, or `Ok(None)` if not a metadata stream.
fn inspect_pdf_metadata_stream(obj: &PdfObj) -> Result<Option<Option<Vec<u8>>>> {
    let (Some((ds, de)), Some((ss, se))) = (obj.dict_span, obj.stream_span) else {
        return Ok(None);
    };
    let dict = &obj.body[ds..de];
    let raw = &obj.body[ss..se];
    let is_declared_meta = pdf_dict_name(dict, b"/Type").as_deref() == Some("Metadata")
        || pdf_dict_name(dict, b"/Subtype").as_deref() == Some("XML");

    if bytes_contain_xmp(raw) {
        return Ok(Some(Some(raw.to_vec())));
    }
    let filters = pdf_dict_filters(dict);
    if filters.is_empty() {
        return Ok(is_declared_meta.then_some(Some(raw.to_vec())));
    }
    if filters.len() == 1 && (filters[0] == "FlateDecode" || filters[0] == "Fl") {
        // Decompress FlateDecode streams to catch BOTH declared compressed `/Type /Metadata`
        // AND undeclared compressed XMP payloads.
        if let Ok(Some(inflated)) = inflate_pdf_stream(raw, dict) {
            if is_declared_meta || bytes_contain_xmp(&inflated) {
                return Ok(Some(Some(inflated)));
            }
        } else if is_declared_meta {
            return Ok(Some(None));
        }
        return Ok(None);
    }
    if is_declared_meta {
        return Ok(Some(None));
    }
    Ok(None)
}

fn decode_pdf_string(raw: &[u8]) -> String {
    if raw.len() >= 2 && raw[0] == 0xFE && raw[1] == 0xFF {
        let units: Vec<u16> = raw[2..]
            .as_chunks::<2>()
            .0
            .iter()
            .map(|c| u16::from_be_bytes([c[0], c[1]]))
            .collect();
        return String::from_utf16_lossy(&units);
    }
    if let Ok(s) = std::str::from_utf8(raw) {
        return s.to_owned();
    }
    raw.iter().map(|&b| b as char).collect()
}

fn parse_pdf_literal_string(bytes: &[u8], start: usize) -> Option<(String, usize)> {
    if bytes.get(start) != Some(&b'(') { return None; }
    let mut i = start + 1;
    let mut depth = 1usize;
    let mut out = Vec::new();
    while i < bytes.len() && depth > 0 {
        let b = bytes[i];
        if b == b'\\' {
            i += 1;
            let esc = *bytes.get(i)?;
            match esc {
                b'n' => { out.push(b'\n'); i += 1; }
                b'r' => { out.push(b'\r'); i += 1; }
                b't' => { out.push(b'\t'); i += 1; }
                b'b' => { out.push(0x08); i += 1; }
                b'f' => { out.push(0x0c); i += 1; }
                b'(' | b')' | b'\\' => { out.push(esc); i += 1; }
                b'\r' => {
                    i += 1;
                    if bytes.get(i) == Some(&b'\n') { i += 1; }
                }
                b'\n' => { i += 1; }
                b'0'..=b'7' => {
                    let mut val = (esc - b'0') as u32;
                    i += 1;
                    for _ in 0..2 {
                        if let Some(&d) = bytes.get(i) {
                            if (b'0'..=b'7').contains(&d) {
                                val = val * 8 + (d - b'0') as u32;
                                i += 1;
                                continue;
                            }
                        }
                        break;
                    }
                    out.push((val & 0xFF) as u8);
                }
                other => { out.push(other); i += 1; }
            }
        } else if b == b'(' {
            depth += 1;
            out.push(b);
            i += 1;
        } else if b == b')' {
            depth -= 1;
            if depth > 0 { out.push(b); }
            i += 1;
        } else {
            out.push(b);
            i += 1;
        }
    }
    Some((decode_pdf_string(&out), i))
}

fn parse_pdf_hex_string(bytes: &[u8], start: usize) -> Option<(String, usize)> {
    if bytes.get(start) != Some(&b'<') || bytes.get(start + 1) == Some(&b'<') { return None; }
    let mut i = start + 1;
    let mut hex = Vec::new();
    while i < bytes.len() && bytes[i] != b'>' {
        if !is_pdf_ws(bytes[i]) { hex.push(bytes[i]); }
        i += 1;
    }
    if bytes.get(i) != Some(&b'>') { return None; }
    if hex.len() % 2 == 1 { hex.push(b'0'); }
    let mut decoded = Vec::with_capacity(hex.len() / 2);
    for pair in hex.as_chunks::<2>().0 {
        let s = std::str::from_utf8(pair).ok()?;
        let byte = u8::from_str_radix(s, 16).ok()?;
        decoded.push(byte);
    }
    Some((decode_pdf_string(&decoded), i + 1))
}

fn read_pdf_dict_string(dict: &[u8], key: &[u8]) -> Option<String> {
    let v = find_dict_key_value_start(dict, key)?;
    if let Some((s, _)) = parse_pdf_literal_string(dict, v) {
        return Some(s);
    }
    if let Some((s, _)) = parse_pdf_hex_string(dict, v) {
        return Some(s);
    }
    None
}

/// Encodes any string safely for a PDF dictionary: pure printable ASCII as literal `(...)`,
/// Unicode (e.g. Cyrillic) as UTF-16BE BOM hex `<FEFF...>`.
fn encode_pdf_string(value: &str) -> String {
    if value.bytes().all(|b| (0x20..=0x7E).contains(&b)) {
        let mut out = String::with_capacity(value.len() + 2);
        out.push('(');
        for ch in value.chars() {
            if matches!(ch, '(' | ')' | '\\') { out.push('\\'); }
            out.push(ch);
        }
        out.push(')');
        out
    } else {
        let mut out = String::with_capacity(value.len() * 4 + 6);
        out.push_str("<FEFF");
        for unit in value.encode_utf16() {
            use std::fmt::Write as _;
            let _ = write!(&mut out, "{unit:04X}");
        }
        out.push('>');
        out
    }
}

fn validate_pdf(bytes: &[u8]) -> Result<()> {
    let head = bytes.get(..1024).unwrap_or(bytes);
    if find_bytes(head, b"%PDF-", 0).is_none() {
        return Err(CoreError::new(ErrorCode::InvalidInput, "not a valid PDF file"));
    }
    let tail_start = bytes.len().saturating_sub(8192);
    if let Some(enc) = find_bytes(bytes, b"/Encrypt", tail_start) {
        let after = enc + 8;
        if bytes.get(after).is_some_and(|b| is_pdf_delim(*b)) {
            return Err(CoreError::new(ErrorCode::Unsupported, "encrypted PDF metadata cannot be edited"));
        }
    }
    Ok(())
}

fn read_pdf_metadata(bytes: &[u8]) -> Result<DocumentMetadata> {
    let parsed = parse_pdf_document(bytes)?;
    let mut meta = DocumentMetadata {
        format: "pdf".into(),
        has_comments_or_revisions: parsed.has_annotations,
        has_attachments: parsed.has_attachments,
        has_signatures: parsed.has_signatures,
        has_incremental_revisions: parsed.eof_count > 1 || parsed.has_objstm,
        ..Default::default()
    };

    // Read active `/Info` dictionary (newest reference first).
    for &(obj_num, _) in parsed.info_refs.iter().rev() {
        if let Some(obj) = parsed.objects.get(&obj_num) {
            if let Some((ds, de)) = obj.dict_span {
                let dict = &obj.body[ds..de];
                if meta.author.is_empty() {
                    if let Some(v) = read_pdf_dict_string(dict, b"/Author") { meta.author = v; }
                }
                if meta.title.is_empty() {
                    if let Some(v) = read_pdf_dict_string(dict, b"/Title") { meta.title = v; }
                }
                if meta.description.is_empty() {
                    if let Some(v) = read_pdf_dict_string(dict, b"/Subject") { meta.description = v; }
                }
                if meta.place.is_empty() {
                    if let Some(v) = read_pdf_dict_string(dict, b"/Location") { meta.place = v; }
                }
                if meta.date.is_empty() {
                    if let Some(v) = read_pdf_dict_string(dict, b"/CreationDate")
                        .or_else(|| read_pdf_dict_string(dict, b"/ModDate"))
                    {
                        meta.date = format_pdf_date_display(&v);
                    }
                }
                let creator = read_pdf_dict_string(dict, b"/Creator").unwrap_or_default();
                let producer = read_pdf_dict_string(dict, b"/Producer").unwrap_or_default();
                if meta.software.is_empty() {
                    meta.software = match (creator.is_empty(), producer.is_empty()) {
                        (false, false) if creator != producer => format!("{creator} / {producer}"),
                        (false, _) => creator,
                        (_, false) => producer,
                        _ => String::new(),
                    };
                }
                if read_pdf_dict_string(dict, b"/Keywords").is_some()
                    || read_pdf_dict_string(dict, b"/Trapped").is_some()
                {
                    meta.has_extra = true;
                }
            }
        }
    }

    // Inspect BOTH uncompressed AND FlateDecode-compressed XMP metadata streams!
    for obj in parsed.objects.values() {
        if let Some(maybe_xml) = inspect_pdf_metadata_stream(obj)? {
            meta.has_extra = true;
            if let Some(xml) = maybe_xml {
                let mut prev_tag = String::new();
                for (tag, _, val) in extract_xml_fields(&xml) {
                    match tag.as_str() {
                        "creator" if meta.author.is_empty() => meta.author = val,
                        "li" if prev_tag == "creator" && meta.author.is_empty() => meta.author = val,
                        "li" if prev_tag == "title" && meta.title.is_empty() => meta.title = val,
                        "li" if prev_tag == "description" && meta.description.is_empty() => meta.description = val,
                        "CreatorTool" | "Producer" if meta.software.is_empty() => meta.software = val,
                        "CreateDate" | "ModifyDate" if meta.date.is_empty() => meta.date = val,
                        _ => {}
                    }
                    if tag != "li" && tag != "Seq" && tag != "Alt" && tag != "Bag" {
                        prev_tag = tag;
                    }
                }
            }
        }
        if let Some((ds, de)) = obj.dict_span {
            if find_dict_key_value_start(&obj.body[ds..de], b"/PieceInfo").is_some() {
                meta.has_extra = true;
            }
        }
    }

    Ok(meta)
}

fn build_pdf_info_dict(custom: &CustomMetadata) -> String {
    let mut parts = Vec::new();
    if !custom.author.trim().is_empty() {
        parts.push(format!("/Author {}", encode_pdf_string(custom.author.trim())));
    }
    if !custom.description.trim().is_empty() {
        parts.push(format!("/Subject {}", encode_pdf_string(custom.description.trim())));
    }
    if !custom.place.trim().is_empty() {
        parts.push(format!("/Location {}", encode_pdf_string(custom.place.trim())));
    }
    let pdf_date = normalize_pdf_date(&custom.date);
    if !pdf_date.is_empty() {
        let enc = encode_pdf_string(&pdf_date);
        parts.push(format!("/CreationDate {enc}"));
        parts.push(format!("/ModDate {enc}"));
    }
    if parts.is_empty() {
        "<< >>".to_owned()
    } else {
        format!("<< {} >>", parts.join(" "))
    }
}

/// Structurally cleans and rebuilds a PDF into a fresh single-revision document:
/// - Strips `/Info`, uncompressed & FlateDecode-compressed XMP streams, `/PieceInfo`, `/ID`, and
///   all previous incremental revisions (`%%EOF`).
/// - Unpacks `/ObjStm` object streams so no hidden metadata survives inside compressed objects.
/// - Fails closed with `Unsupported` if any metadata stream or `/ObjStm` uses an unsupported filter
///   that cannot be verified clean.
/// - Runs an independent post-verification pass before returning the rebuilt bytes.
fn rewrite_pdf_metadata(
    bytes: &[u8],
    custom: Option<&CustomMetadata>,
    mode: MetadataStripMode,
) -> Result<Vec<u8>> {
    let parsed = parse_pdf_document(bytes)?;
    if parsed.unsupported_objstm {
        return Err(CoreError::new(
            ErrorCode::Unsupported,
            "PDF contains an object stream with an unsupported filter that cannot be verified clean",
        ));
    }
    let root_ref = parsed
        .root_ref
        .ok_or_else(|| CoreError::new(ErrorCode::InvalidInput, "PDF has no /Root catalog"))?;

    let mut drop_objs: HashSet<u32> = HashSet::new();
    for &(info_num, _) in &parsed.info_refs {
        drop_objs.insert(info_num);
    }

    for obj in parsed.objects.values() {
        if let Some((ds, de)) = obj.dict_span {
            let dict = &obj.body[ds..de];
            let typ = pdf_dict_name(dict, b"/Type");
            if matches!(typ.as_deref(), Some("XRef" | "ObjStm")) {
                drop_objs.insert(obj.obj_num);
                continue;
            }
            if mode == MetadataStripMode::Extended
                && matches!(typ.as_deref(), Some("Annot" | "Filespec"))
            {
                drop_objs.insert(obj.obj_num);
                continue;
            }
        }
        match inspect_pdf_metadata_stream(obj)? {
            Some(Some(_)) => {
                drop_objs.insert(obj.obj_num);
            }
            Some(None) => {
                return Err(CoreError::new(
                    ErrorCode::Unsupported,
                    "PDF contains compressed metadata using an unsupported filter",
                ));
            }
            None => {}
        }
    }

    let strip_keys: Vec<&[u8]> = if mode == MetadataStripMode::Extended {
        vec![b"/Metadata", b"/PieceInfo", b"/Annots", b"/EmbeddedFiles"]
    } else {
        vec![b"/Metadata", b"/PieceInfo"]
    };

    let mut clean_objs: BTreeMap<u32, (u16, Vec<u8>)> = BTreeMap::new();
    let mut max_obj_num: u32 = root_ref.0;

    for (&obj_num, obj) in &parsed.objects {
        if drop_objs.contains(&obj_num) {
            continue;
        }
        max_obj_num = max_obj_num.max(obj_num);
        let body = if let Some((ds, de)) = obj.dict_span {
            let orig_dict = &obj.body[ds..de];
            let cleaned_dict = remove_pdf_dict_keys(orig_dict, &strip_keys);
            if cleaned_dict.len() == orig_dict.len() && cleaned_dict.as_slice() == orig_dict {
                obj.body.clone()
            } else {
                let mut rebuilt = Vec::with_capacity(obj.body.len());
                rebuilt.extend_from_slice(&obj.body[..ds]);
                rebuilt.extend_from_slice(&cleaned_dict);
                rebuilt.extend_from_slice(&obj.body[de..]);
                rebuilt
            }
        } else {
            obj.body.clone()
        };
        clean_objs.insert(obj_num, (obj.gen_num, body));
    }

    if !clean_objs.contains_key(&root_ref.0) {
        return Err(CoreError::new(ErrorCode::InvalidInput, "PDF /Root catalog object missing"));
    }

    let mut new_info_ref: Option<(u32, u16)> = None;
    if let Some(c) = custom {
        let info_dict = build_pdf_info_dict(c);
        if info_dict != "<< >>" {
            let info_num = max_obj_num.checked_add(1).ok_or_else(|| CoreError::new(ErrorCode::LimitExceeded, "PDF object ID overflow"))?;
            max_obj_num = info_num;
            clean_objs.insert(info_num, (0, info_dict.into_bytes()));
            new_info_ref = Some((info_num, 0));
        }
    }

    // Emit fresh single-revision PDF preserving the original %PDF-x.y header version.
    let mut out = Vec::with_capacity(bytes.len());
    out.extend_from_slice(&parsed.header_line);
    out.extend_from_slice(b"\n%\xE2\xE3\xCF\xD3\n");

    let table_size = max_obj_num.checked_add(1).ok_or_else(|| CoreError::new(ErrorCode::LimitExceeded, "PDF xref overflow"))?;
    let mut offsets: Vec<(u32, usize, u16)> = Vec::with_capacity(clean_objs.len());

    for (&obj_num, (gen_num, body)) in &clean_objs {
        offsets.push((obj_num, out.len(), *gen_num));
        let header = format!("{obj_num} {gen_num} obj\n");
        out.extend_from_slice(header.as_bytes());
        out.extend_from_slice(body);
        if !body.ends_with(b"\n") {
            out.push(b'\n');
        }
        out.extend_from_slice(b"endobj\n");
    }

    let xref_offset = out.len();
    out.extend_from_slice(b"xref\n0 1\n0000000000 65535 f \n");
    // Emit standard PDF 1.7 §7.5.4 sparse xref subsections so arbitrarily high object IDs
    // never require allocating or emitting a dense 0..=max_obj_num table.
    let mut idx = 0usize;
    while idx < offsets.len() {
        let start_num = offsets[idx].0;
        let mut end = idx + 1;
        while end < offsets.len() && offsets[end].0 == offsets[end - 1].0.saturating_add(1) {
            end += 1;
        }
        let count = end - idx;
        out.extend_from_slice(format!("{start_num} {count}\n").as_bytes());
        for &(_, off, gen_num) in &offsets[idx..end] {
            out.extend_from_slice(format!("{off:010} {gen_num:05} n \n").as_bytes());
        }
        idx = end;
    }

    let info_entry = match new_info_ref {
        Some((n, g)) => format!(" /Info {n} {g} R"),
        None => String::new(),
    };
    let trailer = format!(
        "trailer\n<< /Size {table_size} /Root {} {} R{info_entry} >>\nstartxref\n{xref_offset}\n%%EOF\n",
        root_ref.0, root_ref.1
    );
    out.extend_from_slice(trailer.as_bytes());

    verify_pdf_sanitized(&out, custom, mode)?;
    Ok(out)
}

/// Independent post-verification pass on the rebuilt PDF:
/// re-parses from scratch, decompresses all FlateDecode streams, and guarantees zero residual
/// `/Info` (when stripping), zero XMP (compressed or uncompressed), and single revision (`%%EOF`).
fn verify_pdf_sanitized(
    cleaned: &[u8],
    custom: Option<&CustomMetadata>,
    mode: MetadataStripMode,
) -> Result<()> {
    let parsed = parse_pdf_document(cleaned)?;
    if parsed.eof_count != 1 {
        return Err(CoreError::new(
            ErrorCode::Integrity,
            "independent PDF verification detected multiple revisions after rebuild",
        ));
    }
    for obj in parsed.objects.values() {
        if inspect_pdf_metadata_stream(obj)?.is_some() {
            return Err(CoreError::new(
                ErrorCode::Integrity,
                "independent PDF verification found residual XMP/metadata stream",
            ));
        }
    }
    let meta = read_pdf_metadata(cleaned)?;
    if custom.is_none() {
        if !meta.author.is_empty()
            || !meta.title.is_empty()
            || !meta.description.is_empty()
            || !meta.date.is_empty()
            || !meta.place.is_empty()
            || !meta.software.is_empty()
            || meta.has_extra
        {
            return Err(CoreError::new(
                ErrorCode::Integrity,
                "independent PDF verification found residual /Info or extra metadata",
            ));
        }
    } else if !meta.software.is_empty() || meta.has_extra {
        return Err(CoreError::new(
            ErrorCode::Integrity,
            "independent PDF verification found unexpected residual metadata",
        ));
    }
    if mode == MetadataStripMode::Extended && (meta.has_comments_or_revisions || meta.has_attachments) {
        return Err(CoreError::new(
            ErrorCode::Integrity,
            "independent PDF verification found residual annotations or attachments in extended mode",
        ));
    }
    Ok(())
}
