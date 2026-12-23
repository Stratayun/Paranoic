//! Plan 2.2 and 2.3: text documents (TXT/Markdown — view, edit, save) and
//! Office documents (DOCX, ODT, XLSX, ODS — structured view; those made here can be edited).
//! Saving never overwrites a change made elsewhere: the file is replaced by one
//! journaled Core job only if it still has the version that was opened.
use crate::*;
use features::{finish, run_wait, StageSink};
use paranoic_documents::{Block, OfficeLimits, OfficeView, TextDocument, TextEncoding};
pub use paranoic_documents::IncomingFileReport;

/// Text files larger than this are not opened for editing.
pub(crate) const TEXT_LIMIT: usize = 16 << 20;

/// Version of the file when it was opened; pass back unchanged to `text_save`.
#[derive(Clone)]
pub struct NativeFileVersion {
    pub bytes: u64, pub modified_ms: Option<u64>,
    /// Authoritative version of encoded contents; mtime is only informational.
    pub blake3: String,
}

/// `encoding`: 1 UTF-8, 2 UTF-8 with BOM, 3 UTF-16 LE, 4 UTF-16 BE (kept on save).
#[derive(Clone)]
pub struct NativeTextDocument { pub text: String, pub encoding: u8, pub version: NativeFileVersion }

#[derive(Clone)]
pub struct NativeRun { pub text: String, pub bold: bool, pub italic: bool, pub underline: bool }

/// `kind` 1 paragraph (`heading`: 1–9 heading, 0 title, null body; `list`), 2 table (`rows`), 3 embedded image.
#[derive(Clone)]
pub struct NativeOfficeBlock { pub kind: u8, pub heading: Option<u8>, pub list: bool, pub runs: Vec<NativeRun>, pub rows: Vec<Vec<String>>,
    pub image: Option<Vec<u8>>, pub description: Option<String> }

#[derive(Clone)]
pub struct NativeSheet { pub name: String, pub rows: Vec<Vec<String>>, pub truncated: bool }

/// `kind` 1 document (DOCX: `blocks`), 2 workbook (XLSX/ODS: `sheets`).
/// `truncated`: the view hit a size limit and is incomplete.
#[derive(Clone)]
pub struct NativeOfficeView { pub kind: u8, pub blocks: Vec<NativeOfficeBlock>, pub sheets: Vec<NativeSheet>, pub truncated: bool }

pub(crate) fn encoding_code(e: TextEncoding) -> u8 { match e { TextEncoding::Utf8 => 1, TextEncoding::Utf8Bom => 2, TextEncoding::Utf16Le => 3, TextEncoding::Utf16Be => 4 } }

impl NativeRuntime {
    fn publish_text(&self, document: &TextDocument, submit: impl FnOnce(&paranoic_documents::PreparedArtifact, Location)
        -> paranoic_core::Result<paranoic_core::JobRecord>) -> Result<NativeFileVersion> {
        self.publish_document(|sink| document.prepare_save(sink, || Ok(())), submit)
    }
    fn publish_document(&self, prepare: impl FnOnce(Box<StageSink>) -> paranoic_core::Result<paranoic_documents::PreparedArtifact>, submit: impl FnOnce(&paranoic_documents::PreparedArtifact, Location)
        -> paranoic_core::Result<paranoic_core::JobRecord>) -> Result<NativeFileVersion> {
        let mut spool = spool::PublicationSpool::new(self)?;
        let staged = self.app.stage(spool.path(), JobId(Uuid::new_v4()))?;
        prepare(Box::new(StageSink(Some(staged)))).map_err(BridgeError::from).and_then(|artifact| {
            let job = submit(&artifact, spool.handoff())?;
            finish(run_wait(&self.core, job.id)?, 1)?;
            spool.completed();
            // Never adopt metadata/content from a later writer as our version.
            Ok(NativeFileVersion { bytes: artifact.bytes(), modified_ms: None,
                blake3: blake3::Hash::from(*artifact.blake3()).to_hex().to_string() })
        })
    }
}

impl NativeRuntime {
    /// Open a text file (UTF-8 / UTF-16 with or without BOM, ≤ 16 MiB).
    pub fn text_open(&self, location: NativeLocation) -> Result<NativeTextDocument> {
        let document = TextDocument::open_location(&self.core, &location.core()?, TEXT_LIMIT, || Ok(()))?;
        let opened = document.opened_metadata().ok_or(BridgeError::Unavailable)?;
        Ok(NativeTextDocument { text: document.text().to_owned(), encoding: encoding_code(document.encoding()),
            version: NativeFileVersion { bytes: opened.bytes, modified_ms: opened.modified_unix_ms,
                blake3: blake3::Hash::from(*document.original_blake3()).to_hex().to_string() } })
    }
    /// Save `text` over the file, keeping its encoding — only if the file still
    /// has `version` (else `Changed`, nothing written: the user decides, e.g.
    /// "save as"). Returns the new version. Blocking.
    pub fn text_save(&self, location: NativeLocation, version: NativeFileVersion, text: String) -> Result<NativeFileVersion> {
        let target = location.core()?;
        let mut document = TextDocument::open_location(&self.core, &target, TEXT_LIMIT, || Ok(()))?;
        let opened = document.opened_metadata().cloned().ok_or(BridgeError::Unavailable)?;
        if opened.bytes != version.bytes || blake3::Hash::from(*document.original_blake3()).to_hex().as_str() != version.blake3 {
            return Err(BridgeError::Changed);
        }
        let expected_hash = *document.original_blake3();
        let length = document.text().len();
        document.replace(document.revision(), 0..length, &text)?;
        self.publish_text(&document, |artifact, spool|
            artifact.submit_replace_content(&self.core, spool, target.clone(), opened.clone(), expected_hash, JobId(Uuid::new_v4())))
    }
    /// Save `text` (UTF-8) as a NEW file `target_parent/name` (never replaces). Blocking.
    pub fn text_save_as(&self, target_parent: NativeLocation, name: String, text: String) -> Result<NativeFileVersion> {
        let parent = target_parent.core()?;
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        let mut document = TextDocument::open(&b""[..], TEXT_LIMIT, || Ok(()))?;
        document.replace(document.revision(), 0..0, &text)?;
        self.publish_text(&document, |artifact, spool| artifact.submit_new(&self.core, spool, target.clone(), JobId(Uuid::new_v4())))
    }
}

/// Bridge form of PDF / Office document metadata.
#[derive(Clone, Debug)]
pub struct NativeDocumentMetadata {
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

impl NativeRuntime {
    fn read_document_bytes(&self, location: &Location) -> Result<Vec<u8>> {
        const MAX_META_DOC: u64 = 128 << 20;
        let meta = self.core.metadata(location)?;
        if meta.kind != EntryKind::File { return Err(BridgeError::Invalid); }
        if meta.bytes > MAX_META_DOC { return Err(BridgeError::Limit); }
        let handle = self.core.open_read(location)?;
        let mut buf = Vec::with_capacity(meta.bytes as usize);
        handle.take(MAX_META_DOC + 1).read_to_end(&mut buf).map_err(|_| BridgeError::Unavailable)?;
        if buf.len() as u64 > MAX_META_DOC { return Err(BridgeError::Limit); }
        Ok(buf)
    }

    fn publish_sibling_bytes(&self, source: &Location, suffix: &str, data: &[u8]) -> Result<String> {
        use std::io::Write as _;
        let (parent, orig_name) = source.path.parent_and_name()?;
        let (stem, ext) = match orig_name.rsplit_once('.') {
            Some((s, e)) if !s.is_empty() && !e.is_empty() => (s, e),
            _ => (orig_name, "bin"),
        };
        let blake = *blake3::hash(data).as_bytes();
        let bytes_len = data.len() as u64;
        for attempt in 1u32..=500 {
            let candidate_name = if attempt == 1 {
                format!("{stem}_{suffix}.{ext}")
            } else {
                format!("{stem}_{suffix}_{attempt}.{ext}")
            };
            let target = Location { storage: source.storage, path: parent.join(&candidate_name)? };
            if self.core.metadata(&target).is_ok() {
                continue;
            }
            let mut spool = spool::PublicationSpool::new(self)?;
            let mut staged = self.app.stage(spool.path(), JobId(Uuid::new_v4()))?;
            staged.write_all(data).map_err(|_| BridgeError::Unavailable)?;
            staged.publish().map_err(BridgeError::from)?;
            let job = self.core.submit_with_id(
                JobId(Uuid::new_v4()),
                Operation::CopyExpected { source: spool.handoff(), target, bytes: bytes_len, blake3: blake },
            )?;
            match finish(run_wait(&self.core, job.id)?, 1) {
                Ok(()) => {
                    spool.completed();
                    return Ok(candidate_name);
                }
                Err(BridgeError::Conflict) => continue,
                Err(e) => return Err(e),
            }
        }
        Err(BridgeError::Conflict)
    }

    fn use_isolated_metadata_worker(&self) -> bool {
        cfg!(target_os = "android") || (self.pdf_worker.is_absolute() && self.pdf_worker.is_file())
    }

    /// Reads metadata of a PDF or Office (DOCX, XLSX, PPTX, ODT, ODS, ODP) document.
    pub fn document_metadata_read(&self, location: NativeLocation) -> Result<NativeDocumentMetadata> {
        let loc = location.core()?;
        let (_, name) = loc.path.parent_and_name()?;
        if !paranoic_documents::supports_metadata(name) {
            return Err(BridgeError::Unsupported);
        }
        let bytes = self.read_document_bytes(&loc)?;
        let m = if self.use_isolated_metadata_worker() {
            paranoic_documents::metadata_isolated::inspect_isolated(
                name,
                &bytes,
                &self.pdf_worker,
                self.document_worker_host()?,
            )?
        } else {
            let _lease = paranoic_documents::budget::DocumentResourceBudget::global().acquire(
                paranoic_documents::budget::DocumentOpKind::Metadata,
                (bytes.len() as u64).saturating_mul(4).max(8 << 20),
            )?;
            paranoic_documents::read_document_metadata(name, &bytes)?
        };
        Ok(NativeDocumentMetadata {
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

    /// Strips metadata from a PDF or Office document and writes a clean sibling copy (`<stem>_clean.<ext>`).
    /// When `extended` is true, also strips reviewer names/initials/dates in Office comments & revisions.
    pub fn document_metadata_strip(&self, location: NativeLocation, extended: bool) -> Result<String> {
        let loc = location.core()?;
        let (_, name) = loc.path.parent_and_name()?;
        if !paranoic_documents::supports_metadata(name) {
            return Err(BridgeError::Unsupported);
        }
        let mode = if extended {
            paranoic_documents::MetadataStripMode::Extended
        } else {
            paranoic_documents::MetadataStripMode::Standard
        };
        let bytes = self.read_document_bytes(&loc)?;
        let cleaned = if self.use_isolated_metadata_worker() {
            paranoic_documents::metadata_isolated::strip_isolated(
                name,
                &bytes,
                mode,
                &self.pdf_worker,
                self.document_worker_host()?,
            )?
        } else {
            let _lease = paranoic_documents::budget::DocumentResourceBudget::global().acquire(
                paranoic_documents::budget::DocumentOpKind::Metadata,
                (bytes.len() as u64).saturating_mul(4).max(8 << 20),
            )?;
            paranoic_documents::strip_document_metadata_with_mode(name, &bytes, mode)?
        };
        self.publish_sibling_bytes(&loc, "clean", &cleaned)
    }

    /// Strips original metadata and writes a new sibling copy (`<stem>_meta.<ext>`) with custom values.
    pub fn document_metadata_write(
        &self,
        location: NativeLocation,
        author: String,
        description: String,
        date: String,
        place: String,
        extended: bool,
    ) -> Result<String> {
        let loc = location.core()?;
        let (_, name) = loc.path.parent_and_name()?;
        if !paranoic_documents::supports_metadata(name) {
            return Err(BridgeError::Unsupported);
        }
        let mode = if extended {
            paranoic_documents::MetadataStripMode::Extended
        } else {
            paranoic_documents::MetadataStripMode::Standard
        };
        let bytes = self.read_document_bytes(&loc)?;
        let custom = paranoic_documents::CustomMetadata { author, description, date, place };
        let rewritten = if self.use_isolated_metadata_worker() {
            paranoic_documents::metadata_isolated::replace_isolated(
                name,
                &bytes,
                &custom,
                mode,
                &self.pdf_worker,
                self.document_worker_host()?,
            )?
        } else {
            let _lease = paranoic_documents::budget::DocumentResourceBudget::global().acquire(
                paranoic_documents::budget::DocumentOpKind::Metadata,
                (bytes.len() as u64).saturating_mul(4).max(8 << 20),
            )?;
            paranoic_documents::write_document_metadata_with_mode(name, &bytes, &custom, mode)?
        };
        self.publish_sibling_bytes(&loc, "meta", &rewritten)
    }

    /// Read-only structured view of a DOCX, XLSX, ODS, EPUB or FB2 file (no macros, no
    /// external content; bounded). Blocking.
    pub fn office_open(&self, location: NativeLocation) -> Result<NativeOfficeView> {
        let limits = if cfg!(target_os = "android") { OfficeLimits::phone() } else { OfficeLimits::default() };
        // Parsed in the confined worker, like PDF and 7z; none, no parsing.
        let bytes = paranoic_documents::read_office_location(&self.core, &location.core()?, limits, || Ok(()))?;
        let view = paranoic_documents::open_office_isolated(&bytes, limits, &self.pdf_worker, self.document_worker_host()?)?;
        Ok(office_view(&view))
    }

    /// The text of a DOCX, ODT or XLSX file made by this app, for editing; None for any other
    /// file: it is only shown, so its formatting is never lost. Blocking.
    pub fn office_text_open(&self, location: NativeLocation) -> Result<Option<NativeTextDocument>> {
        let at = location.core()?;
        let Some(kind) = paranoic_documents::writable_office_kind(at.path.as_str()) else { return Ok(None); };
        let limits = OfficeLimits::phone();
        if self.core.metadata(&at)?.bytes > limits.file_bytes { return Ok(None); }
        let bytes = paranoic_documents::read_office_location(&self.core, &at, limits, || Ok(()))?;
        if !paranoic_documents::may_be_own_office(kind, &bytes) { return Ok(None); }
        let view = paranoic_documents::open_office_isolated(&bytes, limits, &self.pdf_worker, self.document_worker_host()?)?;
        Ok(paranoic_documents::office_text(kind, &bytes, &view)?.map(|text| NativeTextDocument { text: text.to_string(),
            encoding: 1, version: NativeFileVersion { bytes: bytes.len() as u64, modified_ms: None, blake3: blake3::hash(&bytes).to_hex().to_string() } }))
    }
    /// Save the edited text over a file opened with `office_text_open`, only if it still has
    /// `version` (else `Changed`, nothing written). Blocking.
    pub fn office_text_save(&self, location: NativeLocation, version: NativeFileVersion, text: String) -> Result<NativeFileVersion> {
        let text = zeroize::Zeroizing::new(text);
        let target = location.core()?;
        let kind = paranoic_documents::writable_office_kind(target.path.as_str()).ok_or(BridgeError::Invalid)?;
        let opened = self.core.metadata(&target)?;
        if opened.bytes != version.bytes { return Err(BridgeError::Changed); }
        let current = blake3::hash(&paranoic_documents::read_office_location(&self.core, &target, OfficeLimits::phone(), || Ok(()))?);
        if current.to_hex().as_str() != version.blake3 { return Err(BridgeError::Changed); }
        let bytes = paranoic_documents::write_office(kind, &text)?;
        self.publish_document(|sink| paranoic_documents::prepare_bytes(&bytes, sink), |artifact, spool|
            artifact.submit_replace_content(&self.core, spool, target.clone(), opened.clone(), *current.as_bytes(), JobId(Uuid::new_v4())))
    }
    /// A NEW DOCX, ODT or XLSX file `target_parent/name` with `text` (never replaces). Blocking.
    pub fn office_text_save_as(&self, target_parent: NativeLocation, name: String, text: String) -> Result<NativeFileVersion> {
        let text = zeroize::Zeroizing::new(text);
        let kind = paranoic_documents::writable_office_kind(&name).ok_or(BridgeError::Invalid)?;
        let parent = target_parent.core()?;
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        let bytes = paranoic_documents::write_office(kind, &text)?;
        self.publish_document(|sink| paranoic_documents::prepare_bytes(&bytes, sink),
            |artifact, spool| artifact.submit_new(&self.core, spool, target.clone(), JobId(Uuid::new_v4())))
    }

    /// Inspects a staged file shared from another app before saving.
    pub fn inspect_incoming_file(
        &self,
        staged_path: &std::path::Path,
        raw_name: &str,
    ) -> Result<paranoic_documents::IncomingFileReport> {
        let meta = std::fs::symlink_metadata(staged_path).map_err(|_| BridgeError::Invalid)?;
        if !meta.is_file() {
            return Err(BridgeError::Invalid);
        }
        Ok(paranoic_documents::inspect_incoming_file(raw_name, staged_path)?)
    }

    /// Streams a verified incoming staged file into `target_parent` without overwriting any
    /// existing file, refusing `blocked` verdicts at the core layer as well as the UI.
    pub fn import_incoming_file(
        &self,
        staged_path: &std::path::Path,
        target_parent: NativeLocation,
        raw_name: &str,
    ) -> Result<String> {
        use std::io::Write as _;
        let report = self.inspect_incoming_file(staged_path, raw_name)?;
        if report.verdict == "blocked" {
            return Err(BridgeError::Invalid);
        }
        let parent = target_parent.core()?;
        let safe_name = report.safe_name;
        let (stem, ext) = match safe_name.rsplit_once('.') {
            Some((s, e)) if !s.is_empty() && !e.is_empty() => (s.to_owned(), Some(e.to_owned())),
            _ => (safe_name.clone(), None),
        };

        for attempt in 1u32..=500 {
            let candidate = if attempt == 1 {
                safe_name.clone()
            } else if let Some(ref e) = ext {
                format!("{stem} ({attempt}).{e}")
            } else {
                format!("{stem} ({attempt})")
            };
            let target = Location { storage: parent.storage, path: parent.path.join(&candidate)? };
            if self.core.metadata(&target).is_ok() {
                continue;
            }
            let mut src = std::fs::File::open(staged_path).map_err(|_| BridgeError::Unavailable)?;
            let mut spool = spool::PublicationSpool::new(self)?;
            let mut staged = self.app.stage(spool.path(), JobId(Uuid::new_v4()))?;
            let mut hasher = blake3::Hasher::new();
            let mut buf = [0u8; 64 * 1024];
            let mut total = 0u64;
            loop {
                let n = src.read(&mut buf).map_err(|_| BridgeError::Unavailable)?;
                if n == 0 {
                    break;
                }
                total = total.checked_add(n as u64).ok_or(BridgeError::Limit)?;
                if total > paranoic_documents::MAX_INCOMING_BYTES {
                    return Err(BridgeError::Limit);
                }
                hasher.update(&buf[..n]);
                staged.write_all(&buf[..n]).map_err(|_| BridgeError::Unavailable)?;
            }
            staged.publish().map_err(BridgeError::from)?;
            let blake = *hasher.finalize().as_bytes();
            let job = self.core.submit_with_id(
                JobId(Uuid::new_v4()),
                Operation::CopyExpected { source: spool.handoff(), target, bytes: total, blake3: blake },
            )?;
            match finish(run_wait(&self.core, job.id)?, 1) {
                Ok(()) => {
                    spool.completed();
                    let _ = std::fs::remove_file(staged_path);
                    return Ok(candidate);
                }
                Err(BridgeError::Conflict) => continue,
                Err(e) => return Err(e),
            }
        }
        Err(BridgeError::Conflict)
    }
}

/// Bridge form of a parsed Office document.
pub(crate) fn office_view(view: &OfficeView) -> NativeOfficeView {
        match view {
            OfficeView::Word(word) => NativeOfficeView { kind: 1, sheets: vec![], truncated: word.truncated,
                blocks: word.blocks.iter().map(|b| match b {
                    Block::Paragraph { heading, list, runs, .. } => NativeOfficeBlock { kind: 1, heading: *heading, list: *list, rows: vec![], image: None, description: None,
                        runs: runs.iter().map(|r| NativeRun { text: r.text.clone(), bold: r.bold, italic: r.italic, underline: r.underline }).collect() },
                    Block::Table { rows } => NativeOfficeBlock { kind: 2, heading: None, list: false, runs: vec![], rows: rows.clone(),
                        image: None, description: None },
                    Block::Image { png, description } => NativeOfficeBlock { kind: 3, heading: None, list: false, runs: vec![], rows: vec![],
                        image: Some(png.to_vec()), description: Some(description.clone()) },
                }).collect() },
            OfficeView::Workbook(book) => NativeOfficeView { kind: 2, blocks: vec![], truncated: book.truncated,
                sheets: book.sheets.iter().map(|s| NativeSheet { name: s.name.clone(), rows: s.rows.clone(), truncated: s.truncated }).collect() },
        }
}
