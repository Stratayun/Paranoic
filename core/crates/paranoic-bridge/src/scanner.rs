use std::io::{Cursor, Read};

use paranoic_core::{Capabilities, CoreError, DirectoryEntry, ErrorCode, JobState, StorageDomain, StagedWrite};
use paranoic_documents::scan::{self, ScanPage, ScanPoint};
use zeroize::Zeroizing;

use crate::*;


pub struct NativeScanPoint { pub x: f32, pub y: f32 }


pub struct NativeScanPage {
    pub bytes: Vec<u8>,
    pub corners: Vec<NativeScanPoint>,
    pub rotation: u8,
    pub filter: u8,
    pub ocr_text: String,
}

struct PendingScanPage {
    bytes: Zeroizing<Vec<u8>>,
    corners: Vec<NativeScanPoint>,
    rotation: u8,
    filter: u8,
    ocr_text: Zeroizing<String>,
}

impl From<NativeScanPage> for PendingScanPage {
    fn from(page: NativeScanPage) -> Self {
        Self {
            bytes: Zeroizing::new(page.bytes),
            corners: page.corners,
            rotation: page.rotation,
            filter: page.filter,
            ocr_text: Zeroizing::new(page.ocr_text),
        }
    }
}
impl PendingScanPage {
    fn into_page(self) -> Result<ScanPage> {
        let corners: [ScanPoint; 4] = self.corners.into_iter().map(|p| ScanPoint { x: p.x, y: p.y })
            .collect::<Vec<_>>().try_into().map_err(|_| BridgeError::Invalid)?;
        Ok(ScanPage { bytes: self.bytes, corners, rotation: self.rotation, filter: self.filter, ocr_text: self.ocr_text })
    }
}

/// One memory-only source for Core's normal hash-checked publication.
struct ScanSource {
    id: StorageId,
    path: ResourcePath,
    pdf: Arc<Zeroizing<Vec<u8>>>,
}

impl ScanSource {
    fn metadata(&self) -> Metadata {
        Metadata { kind: EntryKind::File, bytes: self.pdf.len() as u64, modified_unix_ms: None }
    }
}

struct ScanReader {
    pdf: Arc<Zeroizing<Vec<u8>>>,
    offset: usize,
    metadata: Metadata,
}

impl Read for ScanReader {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let mut reader = Cursor::new(&self.pdf[self.offset..]);
        let count = reader.read(buf)?;
        self.offset += count;
        Ok(count)
    }
}

impl ReadHandle for ScanReader {
    fn metadata(&self) -> paranoic_core::Result<Metadata> { Ok(self.metadata.clone()) }
}

fn readonly<T>() -> paranoic_core::Result<T> {
    Err(CoreError::new(ErrorCode::Unsupported, "scan source is read-only"))
}

impl Storage for ScanSource {
    fn id(&self) -> StorageId { self.id }
    fn binding_key(&self) -> paranoic_core::Result<String> { Ok(format!("scan:{}", self.id.0)) }
    fn domain(&self) -> StorageDomain { StorageDomain::Files }
    fn capabilities(&self) -> Capabilities { Capabilities { read: true, ..Default::default() } }
    fn metadata(&self, path: &ResourcePath) -> paranoic_core::Result<Metadata> {
        if *path == self.path { Ok(self.metadata()) }
        else { Err(CoreError::new(ErrorCode::NotFound, "scan source not found")) }
    }
    fn list(&self, _: &ResourcePath, _: usize) -> paranoic_core::Result<Vec<DirectoryEntry>> { readonly() }
    fn open_read(&self, path: &ResourcePath) -> paranoic_core::Result<Box<dyn ReadHandle>> {
        Ok(Box::new(ScanReader { metadata: Storage::metadata(self, path)?, pdf: self.pdf.clone(), offset: 0 }))
    }
    fn stage(&self, _: &ResourcePath, _: JobId) -> paranoic_core::Result<Box<dyn StagedWrite>> { readonly() }
    fn create_directory(&self, _: &ResourcePath) -> paranoic_core::Result<()> { readonly() }
    fn move_no_replace(&self, _: &ResourcePath, _: &ResourcePath) -> paranoic_core::Result<()> { readonly() }
    fn delete_file(&self, _: &ResourcePath) -> paranoic_core::Result<()> { readonly() }
    fn delete_empty_directory(&self, _: &ResourcePath) -> paranoic_core::Result<()> { readonly() }
}

impl NativeRuntime {
    pub fn scan_detect(&self, bytes: Vec<u8>) -> Result<Vec<NativeScanPoint>> {
        let bytes = Zeroizing::new(bytes);
        let _slot = image_slot()?;
        let host = self.document_worker_host()?;
        let image = paranoic_documents::image_isolated::bounded_frame(&bytes, 1024, scan::SCAN_IMAGE_LIMITS, &self.pdf_worker, host)?;
        Ok(scan::detect_scan_frame(&image)?.into_iter().map(|p| NativeScanPoint { x: p.x, y: p.y }).collect())
    }

    pub fn scan_preview(&self, page: NativeScanPage) -> Result<Vec<u8>> {
        let _slot = image_slot()?;
        let host = self.document_worker_host()?;
        let page = PendingScanPage::from(page).into_page()?;
        Ok(scan::preview_scan_with(&page, |data| {
            paranoic_documents::image_isolated::bounded_frame(data, 1024, scan::SCAN_IMAGE_LIMITS, &self.pdf_worker, host.clone())
        })?.to_vec())
    }

    /// Publishes exactly one local file (including the app's internal memory) without replacement.
    /// The source PDF exists in RAM only.
    pub fn scan_save(&self, parent: NativeLocation, name: String, pages: Vec<NativeScanPage>, request_id: String) -> Result<()> {
        let pages: Vec<_> = pages.into_iter().map(PendingScanPage::from).collect();
        let id = JobId(Uuid::parse_str(&request_id).map_err(|_| BridgeError::Invalid)?);
        let parent = parent.core()?;
        if !name.to_ascii_lowercase().ends_with(".pdf") { return Err(BridgeError::Invalid); }
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        if self.core.storage(target.storage)?.remote_publication() {
            return Err(BridgeError::Denied);
        }
        if target.storage == self.app.id() {
            let top = target.path.as_str().split('/').next().unwrap_or("");
            if features::is_spool(top) || top == LEGACY_SAFE_DIR {
                return Err(BridgeError::Denied);
            }
        }
        match self.core.job(id) {
            Ok(_) => return Err(BridgeError::Attention),
            Err(e) if e.code == ErrorCode::NotFound => (),
            Err(e) => return Err(e.into()),
        }
        if pages.len() > scan::MAX_SCAN_PAGES || pages.iter().map(|p| p.bytes.len()).sum::<usize>() > scan::MAX_SCAN_BYTES {
            return Err(BridgeError::Limit);
        }
        let pages = pages.into_iter().map(PendingScanPage::into_page).collect::<Result<Vec<_>>>()?;
        let pdf = {
            let _slot = image_slot()?;
            let host = self.document_worker_host()?;
            scan::scan_pdf_with(&pages, |data| {
                paranoic_documents::image_isolated::bounded_frame(data, 2048, scan::SCAN_IMAGE_LIMITS, &self.pdf_worker, host.clone())
            })?
        };
        drop(pages);
        let storage = StorageId(Uuid::new_v4());
        let path = ResourcePath::root().join("scan.pdf")?;
        let bytes = pdf.len() as u64;
        let blake3 = *blake3::hash(&pdf).as_bytes();
        self.core.register_storage(Arc::new(ScanSource { id: storage, path: path.clone(), pdf: Arc::new(pdf) }))?;
        let result = self.core.submit_with_id(id, Operation::CopyExpected { source: Location { storage, path }, target, bytes, blake3 })
            .map_err(BridgeError::from)
            .and_then(|job| features::run_wait(&self.core, job.id).map_err(|_| BridgeError::Attention))
            .and_then(|records| {
                if records.iter().any(|record| record.state == JobState::NeedsAttention) { return Err(BridgeError::Attention); }
                features::finish(records, 1)
            });
        // If still queued/running, Core keeps the provider available until the job can finish.
        if matches!(self.core.unregister_storage(storage), Err(e) if e.code == ErrorCode::Busy) {
            // run_wait reached its deadline. Keep the source until the operation settles
            // or the runtime is dropped. No resubmission is performed.
            return Err(BridgeError::Attention);
        }
        result
    }
}
