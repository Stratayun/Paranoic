//! Documents read in the core: text files are opened and saved with a version check.

use crate::{App, AppError, Result, Spot};
use paranoic_bridge::NativeFileVersion;

/// A text file opened for editing; `version` is handed back on save so a file changed meanwhile is never overwritten.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TextFile { pub text: String, pub version: String }

fn token(v: NativeFileVersion) -> String { format!("{}:{}:{}", v.bytes, v.modified_ms.map_or(String::new(), |m| m.to_string()), v.blake3) }

fn version(token: &str) -> Result<NativeFileVersion> {
    let mut parts = token.splitn(3, ':');
    let bytes = parts.next().and_then(|b| b.parse().ok()).ok_or(AppError::Invalid)?;
    let modified = parts.next().ok_or(AppError::Invalid)?;
    let blake3 = parts.next().ok_or(AppError::Invalid)?.to_owned();
    Ok(NativeFileVersion { bytes, modified_ms: if modified.is_empty() { None } else { Some(modified.parse().map_err(|_| AppError::Invalid)?) }, blake3 })
}

impl App {
    /// UTF-8 or UTF-16 text up to 16 MiB; the encoding is kept on save.
    pub fn text_open(&self, at: Spot) -> Result<TextFile> {
        let d = self.runtime.text_open(at.into())?;
        Ok(TextFile { text: d.text, version: token(d.version) })
    }

    /// Saves over the file only if it is still the opened version (`Changed` otherwise); returns the new version.
    pub fn text_save(&self, at: Spot, version_token: String, text: String) -> Result<String> {
        Ok(token(self.runtime.text_save(at.into(), version(&version_token)?, text)?))
    }

    /// Saves as a new file `name` in `parent`, never replacing one; returns its version.
    pub fn text_save_as(&self, parent: Spot, name: String, text: String) -> Result<String> {
        Ok(token(self.runtime.text_save_as(parent.into(), name, text)?))
    }

    /// The editable text of a DOCX, ODT or XLSX file made by the app; None for a file made elsewhere.
    pub fn office_text_open(&self, at: Spot) -> Result<Option<TextFile>> {
        Ok(self.runtime.office_text_open(at.into())?.map(|d| TextFile { text: d.text, version: token(d.version) }))
    }

    /// As `text_save`, for a file from `office_text_open`.
    pub fn office_text_save(&self, at: Spot, version_token: String, text: String) -> Result<String> {
        Ok(token(self.runtime.office_text_save(at.into(), version(&version_token)?, text)?))
    }

    /// As `text_save_as`; the format is the extension of `name`.
    pub fn office_text_save_as(&self, parent: Spot, name: String, text: String) -> Result<String> {
        Ok(token(self.runtime.office_text_save_as(parent.into(), name, text)?))
    }
}

// ------------------------------------------------------------------ decoded in the isolated worker

/// One page of a PDF rendered to PNG, and the page count.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PdfPage { pub pages: u32, pub index: u32, pub png: Vec<u8> }

/// An entry of a ZIP or 7z archive; `weak` marks legacy ZipCrypto encryption.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ArchiveItem { pub path: String, pub folder: bool, pub size: u64, pub compressed: u64, pub encrypted: bool, pub weak: bool }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TextRun { pub text: String, pub bold: bool, pub italic: bool, pub underline: bool }

/// A block of a document: `kind` 1 paragraph (`heading` 0 title, 1–9 heading), 2 table (`rows`), 3 image (PNG).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OfficeBlock { pub kind: u8, pub heading: Option<u8>, pub list: bool, pub runs: Vec<TextRun>, pub rows: Vec<Vec<String>>,
    pub image: Option<Vec<u8>>, pub description: Option<String> }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Sheet { pub name: String, pub rows: Vec<Vec<String>>, pub truncated: bool }

/// A read-only view of DOCX, XLSX, ODS, EPUB or FB2: `kind` 1 document (`blocks`), 2 workbook (`sheets`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OfficeView { pub kind: u8, pub blocks: Vec<OfficeBlock>, pub sheets: Vec<Sheet>, pub truncated: bool }

fn office(v: paranoic_bridge::NativeOfficeView) -> OfficeView {
    OfficeView {
        kind: v.kind, truncated: v.truncated,
        blocks: v.blocks.into_iter().map(|b| OfficeBlock { kind: b.kind, heading: b.heading, list: b.list,
            runs: b.runs.into_iter().map(|r| TextRun { text: r.text, bold: r.bold, italic: r.italic, underline: r.underline }).collect(),
            rows: b.rows, image: b.image, description: b.description }).collect(),
        sheets: v.sheets.into_iter().map(|s| Sheet { name: s.name, rows: s.rows, truncated: s.truncated }).collect(),
    }
}

/// Discoverable formats with an existing built-in document or text viewer (shared with Home overview).
pub(crate) const DOCUMENT_EXTENSIONS: &[&str] = &["pdf", "docx", "odt", "xlsx", "ods", "epub", "fb2", "txt", "md", "markdown"];

pub struct DocumentCatalog {
    pub entries: Vec<crate::Entry>,
    pub partial: bool,
}

impl App {
    /// Walks every connected place, then retains the newest ordinary documents in a bounded catalog.
    pub fn document_catalog(&self) -> Result<DocumentCatalog> {
        const MAX_DOCUMENTS: usize = 1_000;
        let mut newest = std::collections::BTreeMap::new();
        let mut partial = false;
        for place in self.places()? {
            let walked_partially = crate::search::walk_files(self, &place.id, true, |entry| {
                let Some((_, ext)) = entry.name.rsplit_once('.') else { return };
                if !DOCUMENT_EXTENSIONS.contains(&ext.to_ascii_lowercase().as_str()) { return; }
                let key = (entry.modified_ms.unwrap_or_default(), entry.at.place_id.clone(), entry.at.path.clone());
                newest.insert(key, entry);
                if newest.len() > MAX_DOCUMENTS {
                    newest.pop_first();
                    partial = true;
                }
            });
            partial |= walked_partially;
        }
        Ok(DocumentCatalog { entries: newest.into_values().rev().collect(), partial })
    }
}

fn archive_kind(path: &str) -> Result<u8> {
    let lower = path.to_lowercase();
    if lower.ends_with(".zip") { Ok(paranoic_bridge::ARCHIVE_ZIP) }
    else if lower.ends_with(".7z") { Ok(paranoic_bridge::ARCHIVE_7Z) }
    else { Err(AppError::Unsupported) }
}

fn optional(password: Vec<u8>) -> Result<Option<String>> {
    if password.is_empty() { return Ok(None); }
    Ok(Some(crate::secret::password(password)?.to_string()))
}

impl App {
    /// A photo scaled to fit `side` pixels, as PNG (decoded in the worker; list thumbnails are cached encrypted).
    pub fn image_png(&self, at: Spot, side: u32) -> Result<Vec<u8>> { Ok(self.runtime.image_png(at.into(), side)?) }

    pub fn pdf_page(&self, at: Spot, page: u32, width: u32) -> Result<PdfPage> {
        let p = self.runtime.pdf_page(at.into(), page, width)?;
        Ok(PdfPage { pages: p.pages, index: p.index, png: p.png })
    }

    /// Pages containing `query`, from `start`; the second value is where to continue, if anywhere.
    pub fn pdf_search(&self, at: Spot, query: String, start: u32) -> Result<(Vec<u32>, Option<u32>)> {
        let m = self.runtime.pdf_search(at.into(), query, start)?;
        Ok((m.pages, m.next_page))
    }

    /// Closes the open PDF session (viewer closed).
    pub fn pdf_close(&self) -> Result<()> { Ok(self.runtime.close_pdf()?) }

    /// Entries of a ZIP or 7z archive; an empty password means none.
    /// Supports ordinary places and open vaults
    /// (`place_id == "vault:<handle>"`), always decoding inside the isolated archive worker.
    pub fn archive_list(&self, at: Spot, password_bytes: Vec<u8>) -> Result<Vec<ArchiveItem>> {
        let entries = if let Some(handle) = at.place_id.strip_prefix("vault:") {
            let parts: Vec<String> = at.path.split('/').filter(|s| !s.is_empty()).map(str::to_owned).collect();
            let Some((name, dir)) = parts.split_last() else { return Err(AppError::Invalid) };
            let kind = archive_kind(name)?;
            if let Some(sf) = handle.strip_prefix("f:") {
                self.runtime.single_file_archive_list(sf.to_owned(), kind, optional(password_bytes)?)?
            } else if let Some(cm) = handle.strip_prefix("c:") {
                self.runtime.cryptomator_archive_list(cm.to_owned(), dir.to_vec(), name.clone(), kind, optional(password_bytes)?)?
            } else {
                self.runtime.vault_archive_list(handle.to_owned(), dir.to_vec(), name.clone(), kind, optional(password_bytes)?)?
            }
        } else {
            let kind = archive_kind(&at.path)?;
            self.runtime.archive_list(at.into(), kind, optional(password_bytes)?)?
        };
        Ok(entries.into_iter().map(|e| ArchiveItem {
            path: e.path, folder: e.folder, size: e.size, compressed: e.compressed, encrypted: e.encrypted, weak: e.weak }).collect())
    }

    /// Unpacks the whole archive (or newline-separated selected entries appended to `name`) into a new folder in `target_parent`; nothing is replaced.
    pub fn archive_extract(&self, at: Spot, password_bytes: Vec<u8>, target_parent: Spot, name: String) -> Result<()> {
        let kind = archive_kind(&at.path)?;
        if let Some((folder, rest)) = name.split_once('\n') {
            let selected: std::collections::BTreeSet<String> = rest.lines().filter(|s| !s.is_empty()).map(str::to_owned).collect();
            if selected.is_empty() { return Err(AppError::Invalid); }
            Ok(self.runtime.archive_extract_selected(at.into(), kind, optional(password_bytes)?, target_parent.into(), folder.to_owned(), selected)?)
        } else {
            Ok(self.runtime.archive_extract(at.into(), kind, optional(password_bytes)?, target_parent.into(), name)?)
        }
    }

    /// Creates a new archive; the name selects ZIP or 7z.
    pub fn archive_create(&self, sources: Vec<Spot>, password: Vec<u8>, parent: Spot, name: String) -> Result<()> {
        let kind = archive_kind(&name)?;
        let result = self.runtime.archive_create(sources.into_iter().map(Into::into).collect(),
            kind, optional(password)?, parent.into(), name);
        self.publish_jobs();
        Ok(result?)
    }

    /// Stops packing, unpacking, a backup or encrypting one file.
    pub fn stop_long_work(&self) { self.runtime.stop_long_work(); }

    pub fn office_open(&self, at: Spot) -> Result<OfficeView> { Ok(office(self.runtime.office_open(at.into())?)) }
}

// ------------------------------------------------------------------ inside an open vault or standalone .paranoic file

impl App {
    /// A photo inside an open vault or standalone `.paranoic` file, as PNG; decrypted in memory and decoded in the worker, never cached.
    pub fn vault_image_png(&self, handle: String, path: Vec<String>, name: String, side: u32) -> Result<Vec<u8>> {
        if let Some(h) = handle.strip_prefix("f:") {
            return Ok(self.runtime.single_file_image_png(h.to_owned(), side)?);
        }
        Ok(match handle.strip_prefix("c:") {
            Some(h) => self.runtime.cryptomator_image_png(h.to_owned(), path, name, side)?,
            None => self.runtime.vault_image_png(handle, path, name, side)?,
        })
    }

    pub fn vault_pdf_page(&self, handle: String, path: Vec<String>, name: String, page: u32, width: u32) -> Result<PdfPage> {
        let p = if let Some(h) = handle.strip_prefix("f:") {
            self.runtime.single_file_pdf_page(h.to_owned(), page, width)?
        } else if let Some(h) = handle.strip_prefix("c:") {
            self.runtime.cryptomator_pdf_page(h.to_owned(), path, name, page, width)?
        } else {
            self.runtime.vault_pdf_page(handle, path, name, page, width)?
        };
        Ok(PdfPage { pages: p.pages, index: p.index, png: p.png })
    }

    pub fn vault_pdf_search(&self, handle: String, path: Vec<String>, name: String, query: String, start: u32) -> Result<(Vec<u32>, Option<u32>)> {
        let m = if let Some(h) = handle.strip_prefix("f:") {
            self.runtime.single_file_pdf_search(h.to_owned(), query, start)?
        } else if let Some(h) = handle.strip_prefix("c:") {
            self.runtime.cryptomator_pdf_search(h.to_owned(), path, name, query, start)?
        } else {
            self.runtime.vault_pdf_search(handle, path, name, query, start)?
        };
        Ok((m.pages, m.next_page))
    }

    pub fn vault_office_open(&self, handle: String, path: Vec<String>, name: String) -> Result<OfficeView> {
        let v = if let Some(h) = handle.strip_prefix("f:") {
            self.runtime.single_file_office_open(h.to_owned())?
        } else if let Some(h) = handle.strip_prefix("c:") {
            self.runtime.cryptomator_office_open(h.to_owned(), path, name)?
        } else {
            self.runtime.vault_office_open(handle, path, name)?
        };
        Ok(office(v))
    }
}

// ------------------------------------------------------------------ self-check

/// One self-check result: `group` 1 cryptography, 2 device key, 3 journal, 4 places, 5 process, 6 documents,
/// 7 server; `status` 0 ok, 1 warning, 2 failure, 3 information; `subject` a place id or empty. No names or paths.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Check { pub group: u8, pub id: String, pub status: u8, pub count: u64, pub subject: String }

/// Metadata of a PDF or Office document.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DocMetadata {
    pub format: String,
    pub author: String,
    pub title: String,
    pub description: String,
    pub date: String,
    pub place: String,
    pub software: String,
    pub has_extra: bool,
    pub has_comments_or_revisions: bool,
    pub has_attachments: bool,
    pub has_signatures: bool,
    pub has_incremental_revisions: bool,
}

impl App {
    /// Reads metadata of a PDF or Office document (DOCX, XLSX, PPTX, ODT, ODS, ODP).
    pub fn document_metadata_read(&self, at: Spot) -> Result<DocMetadata> {
        let m = self.runtime.document_metadata_read(at.into())?;
        Ok(DocMetadata {
            format: m.format,
            author: m.author,
            title: m.title,
            description: m.description,
            date: m.date,
            place: m.place,
            software: m.software,
            has_extra: m.has_extra,
            has_comments_or_revisions: m.has_comments_or_revisions,
            has_attachments: m.has_attachments,
            has_signatures: m.has_signatures,
            has_incremental_revisions: m.has_incremental_revisions,
        })
    }

    /// Strips metadata from a PDF or Office document into a new sibling file (`_clean`).
    pub fn document_metadata_strip(&self, at: Spot, extended: bool) -> Result<String> {
        Ok(self.runtime.document_metadata_strip(at.into(), extended)?)
    }

    /// Strips original metadata and writes a new sibling file (`_meta`) with the owner's custom tags.
    pub fn document_metadata_write(
        &self,
        at: Spot,
        author: String,
        description: String,
        date: String,
        place: String,
        extended: bool,
    ) -> Result<String> {
        Ok(self.runtime.document_metadata_write(at.into(), author, description, date, place, extended)?)
    }

    /// Every local check; `network` adds the server checks. Blocking (seconds).
    pub fn self_check(&self, network: bool) -> Vec<Check> {
        self.runtime.self_check(network).into_iter()
            .map(|c| Check { group: c.group, id: c.id, status: c.status, count: c.count, subject: c.subject }).collect()
    }
}
