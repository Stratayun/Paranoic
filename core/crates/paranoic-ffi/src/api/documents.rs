//! Documents: text files opened and saved through the core.

use super::app::app;
use super::model::{Entry, Result, Spot};
pub use paranoic_app::TextFile;

pub struct DocumentCatalog {
    pub entries: Vec<Entry>,
    pub partial: bool,
}

/// The newest ordinary documents of every connected place.
pub fn document_catalog() -> Result<DocumentCatalog> {
    let catalog = app()?.document_catalog()?;
    Ok(DocumentCatalog { entries: catalog.entries.into_iter().map(Into::into).collect(), partial: catalog.partial })
}

#[flutter_rust_bridge::frb(mirror(TextFile))]
pub struct _TextFile { pub text: String, pub version: String }

pub fn text_open(at: Spot) -> Result<TextFile> { Ok(app()?.text_open(at.into())?) }
/// Saves only if the file is still `version`; a changed file gives `Changed`, nothing written.
pub fn text_save(at: Spot, version: String, text: String) -> Result<String> { Ok(app()?.text_save(at.into(), version, text)?) }
pub fn text_save_as(parent: Spot, name: String, text: String) -> Result<String> { Ok(app()?.text_save_as(parent.into(), name, text)?) }

pub use paranoic_app::{ArchiveItem, OfficeBlock, OfficeView, PdfPage, Sheet, TextRun};

#[flutter_rust_bridge::frb(mirror(PdfPage))]
pub struct _PdfPage { pub pages: u32, pub index: u32, pub png: Vec<u8> }
#[flutter_rust_bridge::frb(mirror(ArchiveItem))]
pub struct _ArchiveItem { pub path: String, pub folder: bool, pub size: u64, pub compressed: u64, pub encrypted: bool, pub weak: bool }
#[flutter_rust_bridge::frb(mirror(TextRun))]
pub struct _TextRun { pub text: String, pub bold: bool, pub italic: bool, pub underline: bool }
#[flutter_rust_bridge::frb(mirror(OfficeBlock))]
pub struct _OfficeBlock { pub kind: u8, pub heading: Option<u8>, pub list: bool, pub runs: Vec<TextRun>, pub rows: Vec<Vec<String>>,
    pub image: Option<Vec<u8>>, pub description: Option<String> }
#[flutter_rust_bridge::frb(mirror(Sheet))]
pub struct _Sheet { pub name: String, pub rows: Vec<Vec<String>>, pub truncated: bool }
#[flutter_rust_bridge::frb(mirror(OfficeView))]
pub struct _OfficeView { pub kind: u8, pub blocks: Vec<OfficeBlock>, pub sheets: Vec<Sheet>, pub truncated: bool }

/// Pages of a PDF search: the matching pages and where to continue.
#[derive(Clone, Debug)]
pub struct PdfMatches { pub pages: Vec<u32>, pub next_page: Option<u32> }

/// A photo scaled to fit `side` pixels, PNG; decoded only in the isolated worker.
pub fn image_png(at: Spot, side: u32) -> Result<Vec<u8>> { Ok(app()?.image_png(at.into(), side)?) }
pub fn pdf_page(at: Spot, page: u32, width: u32) -> Result<PdfPage> { Ok(app()?.pdf_page(at.into(), page, width)?) }
pub fn pdf_search(at: Spot, query: String, start: u32) -> Result<PdfMatches> {
    let (pages, next_page) = app()?.pdf_search(at.into(), query, start)?;
    Ok(PdfMatches { pages, next_page })
}
pub fn pdf_close() -> Result<()> { Ok(app()?.pdf_close()?) }
/// Entries of a ZIP or 7z archive; an empty password means none.
pub fn archive_list(at: Spot, password: Vec<u8>) -> Result<Vec<ArchiveItem>> { Ok(app()?.archive_list(at.into(), password)?) }
/// Unpacks into a new folder `name` of `target_parent`; nothing is replaced.
pub fn archive_extract(at: Spot, password: Vec<u8>, target_parent: Spot, name: String) -> Result<()> {
    Ok(app()?.archive_extract(at.into(), password, target_parent.into(), name)?)
}
/// Creates a new ZIP or 7z archive. An existing name is a conflict.
/// Stops packing, unpacking, a backup or encrypting one file; what was already finished stays.
pub fn stop_long_work() -> Result<()> { app()?.stop_long_work(); Ok(()) }
pub fn archive_create(sources: Vec<Spot>, password: Vec<u8>, parent: Spot, name: String) -> Result<()> {
    Ok(app()?.archive_create(sources.into_iter().map(Into::into).collect(), password, parent.into(), name)?)
}

/// Read-only view of DOCX, XLSX, ODS, EPUB or FB2.
pub fn office_open(at: Spot) -> Result<OfficeView> { Ok(app()?.office_open(at.into())?) }
/// The editable text (Markdown, or rows split by tabs) of a DOCX, ODT or XLSX file made by the app; null for a file made elsewhere.
pub fn office_text_open(at: Spot) -> Result<Option<TextFile>> { Ok(app()?.office_text_open(at.into())?) }
/// As `text_save`, for a file from `office_text_open`.
pub fn office_text_save(at: Spot, version: String, text: String) -> Result<String> { Ok(app()?.office_text_save(at.into(), version, text)?) }
pub fn office_text_save_as(parent: Spot, name: String, text: String) -> Result<String> { Ok(app()?.office_text_save_as(parent.into(), name, text)?) }

/// Inside an open vault (Paranoic or Cryptomator): decrypted in memory, decoded in the worker.
pub fn vault_image_png(handle: String, path: Vec<String>, name: String, side: u32) -> Result<Vec<u8>> {
    Ok(app()?.vault_image_png(handle, path, name, side)?)
}
pub fn vault_pdf_page(handle: String, path: Vec<String>, name: String, page: u32, width: u32) -> Result<PdfPage> {
    Ok(app()?.vault_pdf_page(handle, path, name, page, width)?)
}
pub fn vault_pdf_search(handle: String, path: Vec<String>, name: String, query: String, start: u32) -> Result<PdfMatches> {
    let (pages, next_page) = app()?.vault_pdf_search(handle, path, name, query, start)?;
    Ok(PdfMatches { pages, next_page })
}
pub fn vault_office_open(handle: String, path: Vec<String>, name: String) -> Result<OfficeView> {
    Ok(app()?.vault_office_open(handle, path, name)?)
}

pub use paranoic_app::{Check, DocMetadata};
#[flutter_rust_bridge::frb(mirror(Check))]
pub struct _Check { pub group: u8, pub id: String, pub status: u8, pub count: u64, pub subject: String }
#[flutter_rust_bridge::frb(mirror(DocMetadata))]
pub struct _DocMetadata {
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

/// Reads metadata of a PDF or Office document.
pub fn document_metadata_read(at: Spot) -> Result<DocMetadata> { Ok(app()?.document_metadata_read(at.into())?) }
/// Strips metadata from a PDF or Office document into a new sibling file (`_clean`).
pub fn document_metadata_strip(at: Spot, extended: bool) -> Result<String> {
    Ok(app()?.document_metadata_strip(at.into(), extended)?)
}
/// Replaces metadata in a PDF or Office document into a new sibling file (`_meta`).
pub fn document_metadata_write(
    at: Spot,
    author: String,
    description: String,
    date: String,
    place: String,
    extended: bool,
) -> Result<String> {
    Ok(app()?.document_metadata_write(at.into(), author, description, date, place, extended)?)
}

/// The self-check for Diagnostics; `network` adds the server checks.
pub fn self_check(network: bool) -> Result<Vec<Check>> { Ok(app()?.self_check(network)) }

