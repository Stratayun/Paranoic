//! Application services over the core facade (`paranoic-bridge`): one entry point for every platform.
//! Plain Rust, no binding code; `paranoic-ffi` exposes it to Dart.
//!
//! Stage 1 covers places, folder listings, file jobs, job events and settings. Further areas (vaults,
//! safe, documents, media, transfer, cloud) move here service by service.

mod app_lock;
pub use app_lock::{AppLockState, AppLockStatus, LockBinder, MIN_APP_PASSWORD};
mod attention;
mod cloud;
mod cleanup;
mod documents;
mod streams;
mod transfer;
mod error;
mod events;
mod model;
mod places;
mod private;
mod scanner;
mod search;
mod recent;
mod secret;
mod settings;
mod store;
mod trash;
mod vaults;

pub use scanner::ScanPage;
pub use streams::StreamInfo;
pub use transfer::{
    TransferFileWarning, TransferManifestItem, TransferManifestPage, TransferOffer, TransferOutcome,
    TransferStatus,
};
pub use search::{FolderUsage, OperationBudget, Overview, GALLERY};
pub use cleanup::{CleanupReport, DuplicateDeleteCandidate, DuplicateDeleteResult};
pub use attention::Attention;
pub use cloud::{OfflineServer, SavedServer, ServerCertInfo};
pub use documents::{ArchiveItem, Check, DocMetadata, DocumentCatalog, OfficeBlock, OfficeView, PdfPage, Sheet, TextFile, TextRun};
pub use error::{AppError, Result};
pub use events::{AppEvent, Subscription};
pub use model::*;
pub use trash::{
    NestedVault, TrashCatalogState, TrashEntryState, TrashFailure, TrashItem, TrashReport, TrashStats, TrashSupport, TrashTarget, TRASH_DIR,
};
pub use vaults::{CreatedVault, EncryptedFileResult, FoundVault, GeneratedKey, KdfProfile, OpenedFile, RecoveryDraft, RotatedVault, VaultCost, VaultEntry, VaultFormat, VaultInfo, VaultListing};

pub use paranoic_bridge::{AnchorTrust, VaultDeviceBinder};
use paranoic_bridge::{DocumentWorkers, HostBytes, NativeRuntime, PlatformMedia, PlatformSaf, RecordSealer};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

/// Where the app keeps its state and its own files, chosen by the platform host.
#[derive(Clone, Debug)]
pub struct StartConfig {
    /// Private state: journal, settings, saved places. Never inside a user folder.
    pub state_root: String,
    /// The app's own place ("Paranoic"), separate from the state.
    pub workspace_root: String,
    /// PDFium library and the document worker; empty until documents are packaged.
    pub pdfium_library: String,
    pub pdf_worker: String,
}

/// Keys and native services the platform host provides. Missing keys are reported honestly
/// (journal unsealed); missing media host falls back to portable Rust walks/workers.
#[derive(Default)]
pub struct PlatformKeys {
    /// Seals journal records, saved places and tokens (Keystore, DPAPI, Secret Service).
    pub sealer: Option<Arc<dyn RecordSealer>>,
    /// Hardware-backed HMAC mixer for the app lock password verifier (Android Keystore StrongBox/TEE).
    pub lock_binder: Option<Arc<dyn LockBinder>>,
    /// Dedicated hardware-backed HMAC mixer for optional device-bound Paranoic vaults (`FLAG_DEVICE_BOUND`).
    pub vault_binder: Option<Arc<dyn VaultDeviceBinder>>,
    /// Out-of-band rollback-anchor trust marker (e.g. Android Keystore alias) detecting anchor deletion.
    pub anchor_trust: Option<Arc<dyn AnchorTrust>>,
    /// Android: the isolated service that runs document decoders (PDF, images, archives, Office).
    /// Elsewhere the core starts the worker executable itself.
    pub document_workers: Option<Arc<dyn DocumentWorkers>>,
    /// Per-OS fast media index and hardware thumbnail engine (ordinary device files only).
    pub media: Option<Arc<dyn PlatformMedia>>,
    /// Android SAF backend for user-selected folders without "All files access".
    pub saf: Option<Arc<dyn PlatformSaf>>,
}

/// The running application: the core facade plus the services built on it.
pub struct App {
    pub(crate) runtime: Arc<NativeRuntime>,
    places: places::Places,
    settings: settings::Settings,
    events: events::Hub,
    jobs_seen: Mutex<Vec<Job>>,
    streams: streams::Streams,
    /// Recent files and labels, sealed with the device key.
    private: private::Private,
    /// Dedicated fail-closed app lock storage (`state/app-lock.bin`), separate from `private.bin`.
    app_lock: app_lock::AppLockStore,
    /// Same-volume Trash v2 catalog (`state/trash.bin`), sealed with the device key.
    trash: Arc<trash::TrashCatalog>,
    /// Hardware secret mixer for the app lock password check.
    lock_binder: Arc<dyn LockBinder>,
    /// The app's own folder on disk, for «Открыть с помощью».
    workspace_root: PathBuf,
}

/// No device key on this platform yet: the journal stays unsealed until the platform host provides one.
struct NoSealer;
impl RecordSealer for NoSealer {
    fn available(&self) -> bool { false }
    fn seal(&self, _data: Vec<u8>) -> HostBytes { HostBytes { error: 2, data: Vec::new() } }
    fn open(&self, _data: Vec<u8>) -> HostBytes { HostBytes { error: 2, data: Vec::new() } }
    fn established(&self) -> bool { false }
}

/// No hardware lock secret on this host: app lock verifies with Argon2id only.
struct NoLockBinder;
impl LockBinder for NoLockBinder {
    fn available(&self) -> bool { false }
    fn mix(&self, _input: &[u8], _create: bool) -> Option<[u8; 32]> { None }
}

impl App {
    /// Quick Lock: every open vault and standalone file forgets its keys, ask-every-time servers
    /// disconnect, biometric handoff tokens are wiped, and the app lock returns to `Locked`.
    pub fn lock_all(&self) {
        self.app_lock.mark_locked();
        if self.runtime.lock_all_secrets() {
            self.events.send(AppEvent::PlacesChanged);
        }
    }

    /// Auto-lock while files are being written into encrypted folders: everything is locked except the folders
    /// `writing`, which the caller locks when their work ends. Quick Lock (`lock_all`) never waits.
    pub fn lock_all_except(&self, writing: Vec<String>) {
        self.app_lock.mark_locked();
        let keep: Vec<String> = writing.into_iter().map(vaults::native_handle).collect();
        if self.runtime.lock_secrets_except(&keep) {
            self.events.send(AppEvent::PlacesChanged);
        }
    }
}

impl App {
    /// Opens the journal and the saved places. Call once, off the UI thread.
    pub fn start(config: StartConfig) -> Result<Arc<Self>> { Self::start_with(config, PlatformKeys::default()) }

    /// Starts with the platform's keys.
    pub fn start_with(config: StartConfig, keys: PlatformKeys) -> Result<Arc<Self>> {
        let state = PathBuf::from(&config.state_root);
        std::fs::create_dir_all(&state).map_err(|_| AppError::Unavailable)?;
        let places = places::Places::open(&state)?;
        let workspace_root = PathBuf::from(&config.workspace_root);
        let sealer: Arc<dyn RecordSealer> = keys.sealer.unwrap_or_else(|| Arc::new(NoSealer));
        let lock_binder: Arc<dyn LockBinder> = keys.lock_binder.unwrap_or_else(|| Arc::new(NoLockBinder));
        let runtime = NativeRuntime::new(config.state_root, config.workspace_root, config.pdfium_library, config.pdf_worker,
            places.saved()?, Arc::clone(&sealer))?;
        runtime.set_vault_binder(keys.vault_binder);
        runtime.set_anchor_trust(keys.anchor_trust);
        runtime.document_workers_configure(keys.document_workers)?;
        runtime.media_host_configure(keys.media)?;
        runtime.saf_host_configure(keys.saf)?;
        let settings = settings::Settings::open(&state)?;
        let private = private::Private::open(&state, Arc::clone(&sealer))?;
        let app_lock = app_lock::AppLockStore::open(&state, Arc::clone(&sealer), &private)?;
        let trash = trash::TrashCatalog::open(&state, sealer)?;
        // Recent files of an earlier version lived in settings.json in plain text: move them, then remove them there.
        if private.load_error().is_none() {
            private.adopt_recent(settings.take_recent()?)?;
        }
        let app = Arc::new(Self { runtime, places, settings, private, app_lock, trash, lock_binder, events: events::Hub::default(), jobs_seen: Mutex::new(Vec::new()),
            streams: streams::Streams::default(), workspace_root });
        let weak_app = Arc::downgrade(&app);
        app.runtime.set_places_changed_hook(Arc::new(move || {
            if let Some(app) = weak_app.upgrade() {
                app.events.send(AppEvent::PlacesChanged);
            }
        }));
        events::watch_jobs(&app);
        // One-shot startup crash reconciliation for in-flight Trash v2 operations (never runs on reads).
        let _ = app.reconcile_trash_startup();
        // Network connections happen ONLY on explicit user action; never auto-connect at startup.
        Ok(app)
    }

    /// Plain-text diagnostics supplied by the core.
    pub fn diagnostics_report_text(&self) -> String { self.runtime.diagnostics_report_text() }

    pub fn subscribe(&self) -> Subscription { self.events.subscribe() }

    // ------------------------------------------------------------- places

    pub fn places(&self) -> Result<Vec<Place>> {
        let names = self.places.names();
        Ok(self.runtime.spaces()?.into_iter().map(|s| {
            let name = names.get(&s.id).cloned();
            let mut place = Place::from(s);
            if let Some(name) = name { place.name = name; }
            place
        }).collect())
    }

    /// Connects a folder under a given name (Android volumes: "Внутренняя память", "SD-карта").
    pub fn attach_folder_named(&self, path: String, name: String) -> Result<Place> {
        let mut place = self.attach_folder(path)?;
        self.places.set_name(&place.id, name.clone())?;
        place.name = name;
        Ok(place)
    }

    /// Connects an Android SAF folder chosen via `ACTION_OPEN_DOCUMENT_TREE`.
    pub fn attach_saf_folder(&self, tree_uri: String, label: String) -> Result<Place> {
        let grant = self.places.grant_for_saf(&tree_uri)?;
        let space = self.runtime.attach(grant)?;
        self.places.save(self.runtime.grants()?)?;
        let mut place = Place::from(space);
        if !label.trim().is_empty() {
            self.places.set_name(&place.id, label.clone())?;
            place.name = label;
        }
        self.events.send(AppEvent::PlacesChanged);
        Ok(place)
    }

    /// Returns the SAF tree URI if [place_id] is a SAF folder; `None` for ordinary folders and servers.
    pub fn place_saf_uri(&self, place_id: String) -> Result<Option<String>> {
        Ok(self.runtime.place_saf_uri(&place_id))
    }

    /// Withdraws places whose drive is gone and brings back saved ones that returned (USB, SD).
    pub fn refresh_places(&self) -> Result<bool> {
        let changed = self.runtime.refresh_local_places()?;
        if changed { self.events.send(AppEvent::PlacesChanged); }
        Ok(changed)
    }

    /// Connects a folder the owner picked. Already connected folders are returned as they are.
    pub fn attach_folder(&self, path: String) -> Result<Place> {
        let grant = self.places.grant_for(&path)?;
        let space = self.runtime.attach(grant.clone())?;
        self.places.save(self.runtime.grants()?)?;
        self.events.send(AppEvent::PlacesChanged);
        Ok(space.into())
    }

    /// Disconnects a folder; its files stay where they are.
    pub fn detach(&self, place_id: String) -> Result<()> {
        self.runtime.detach(place_id)?;
        self.places.save(self.runtime.grants()?)?;
        self.events.send(AppEvent::PlacesChanged);
        Ok(())
    }

    // -------------------------------------------------------------- files

    pub fn list(&self, at: Spot) -> Result<Listing> {
        let is_root = at.path.is_empty();
        let mut listing: Listing = self.runtime.list(at.into())?.into();
        if is_root {
            // `.pfm-trash` is hidden in place roots regardless of the "show hidden files" setting.
            listing.entries.retain(|e| e.name != TRASH_DIR);
        }
        Ok(listing)
    }

    /// A fresh request ID. The interface keeps it until the reply arrives, so a lost reply is
    /// looked up with `job`, never submitted twice.
    pub fn new_request_id() -> String { uuid::Uuid::new_v4().to_string() }

    pub fn create_folder(&self, parent: Spot, name: String, request_id: String) -> Result<Job> {
        self.submitted(self.runtime.create_directory(parent.into(), name, request_id)?)
    }

    /// Copies or moves `source` into `parent` as `name`. A move never replaces.
    pub fn transfer(&self, source: Spot, parent: Spot, name: String, mode: TransferMode, conflict: Conflict,
        request_id: String) -> Result<Job> {
        let mode = match mode { TransferMode::Copy => 0, TransferMode::Move => 1 };
        self.submitted(self.runtime.transfer(source.into(), parent.into(), name, mode, conflict.code(), request_id)?)
    }

    pub fn rename(&self, at: Spot, new_name: String, request_id: String) -> Result<Job> {
        self.submitted(self.runtime.rename(at.into(), new_name, request_id)?)
    }

    pub fn delete(&self, at: Spot, recursive: bool, request_id: String) -> Result<Job> {
        let job = self.submitted(self.runtime.delete(at.clone().into(), recursive, request_id)?)?;
        let _ = self.private.forget(&at, recursive);
        Ok(job)
    }

    // --------------------------------------------------------------- jobs

    pub fn jobs(&self) -> Result<Vec<Job>> {
        Ok(self.runtime.jobs()?.into_iter().map(Job::from).collect())
    }

    /// A job by its request ID; `None` means it never reached the journal.
    pub fn job(&self, id: String) -> Result<Option<Job>> {
        let job = self.runtime.job(id)?.map(Job::from);
        if let Some(ref j) = job {
            if j.phase == JobPhase::Done && !j.skipped && j.kind == JobKind::Delete {
                if let Some(target) = j.target.as_ref().or(j.source.as_ref()) {
                    let _ = self.private.forget(target, true);
                }
            }
        }
        Ok(job)
    }

    pub fn cancel(&self, id: String) -> Result<Job> {
        self.submitted(self.runtime.cancel(id)?)
    }

    fn submitted(&self, job: paranoic_bridge::NativeJob) -> Result<Job> {
        self.publish_jobs();
        Ok(job.into())
    }

    /// Sends the job list when it differs from the last one sent.
    pub(crate) fn publish_jobs(&self) -> bool {
        let Ok(jobs) = self.jobs() else { return false };
        let Ok(mut seen) = self.jobs_seen.lock() else { return false };
        if *seen == jobs { return jobs.iter().any(Job::active); }
        let active = jobs.iter().any(Job::active);
        // Labels follow a file the app renamed or moved, and vanish when a file/folder is deleted.
        for job in &jobs {
            let was_done = seen.iter().any(|j| j.id == job.id && j.phase == JobPhase::Done);
            if was_done || job.phase != JobPhase::Done || job.skipped { continue; }
            match job.kind {
                JobKind::Rename | JobKind::Move => {
                    if let (Some(from), Some(to)) = (&job.source, job.result.as_ref().or(job.target.as_ref())) {
                        let _ = self.private.moved(from, to);
                    }
                }
                JobKind::Delete => {
                    if let Some(target) = job.target.as_ref().or(job.source.as_ref()) {
                        let _ = self.private.forget(target, true);
                    }
                }
                _ => {}
            }
        }
        *seen = jobs.clone();
        drop(seen);
        self.events.send(AppEvent::Jobs(jobs));
        active
    }

    // ----------------------------------------------------------- settings

    /// All settings as one JSON object (interface preferences, no secrets).
    pub fn settings(&self) -> Result<String> { self.settings.read() }

    /// Sets one key to a JSON value and stores the settings on the device.
    pub fn set_setting(&self, key: String, json_value: String) -> Result<()> {
        self.settings.set(&key, &json_value)
    }
}

/// What a file is by its content, not by its name.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FileInfo { pub kind: ContentKind, pub mime: String, pub bytes: u64 }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ContentKind { Unknown, Pdf, Image, Audio, Video }

impl App {
    /// Reads the first bytes to tell the real type; the extension is never trusted.
    pub fn inspect(&self, at: Spot) -> Result<FileInfo> {
        let p = self.runtime.inspect(at.into())?;
        let kind = match p.kind { 1 => ContentKind::Pdf, 2 => ContentKind::Image, 3 => ContentKind::Audio, 4 => ContentKind::Video, _ => ContentKind::Unknown };
        Ok(FileInfo { kind, mime: p.mime, bytes: p.length })
    }

    /// Where a file of a place lies on this device, for handing it to another app on the owner's explicit request.
    /// Only plain places have such a path (never vault content); `..` and absolute parts are refused.
    pub fn local_path(&self, at: Spot) -> Result<String> {
        if at.path.split('/').any(|p| p == ".." || p == "." ) || at.path.starts_with('/') || at.path.contains('\\') {
            return Err(AppError::Invalid);
        }
        let own = self.runtime.spaces()?.into_iter().find(|s| !s.detachable).map(|s| s.id);
        let root = if own.as_deref() == Some(at.place_id.as_str()) { self.workspace_root.clone() } else {
            let grant = self.runtime.grants()?.into_iter().find(|g| g.id == at.place_id).ok_or(AppError::Invalid)?;
            if paranoic_bridge::saf::is_saf(&grant) { return Err(AppError::Invalid); }
            PathBuf::from(grant.reference)
        };
        let full = if at.path.is_empty() { root.clone() } else { root.join(&at.path) };
        // Another program follows links: hand out only a path whose real location stays inside the place
        // The core's own reads are confined the same way.
        let real_root = root.canonicalize().map_err(|_| AppError::Invalid)?;
        let real = full.canonicalize().map_err(|_| AppError::Invalid)?;
        if !real.starts_with(&real_root) { return Err(AppError::Invalid); }
        Ok(full.display().to_string())
    }

    /// SHA-256 of a file's content, hex; reads the whole file.
    /// SHA-256 for file properties and verification against a published checksum.
    pub fn file_hash(&self, at: Spot) -> Result<String> { Ok(self.runtime.file_sha256(at.into())?) }

    /// Inspects a staged file shared from another app before saving.
    pub fn inspect_incoming_file(&self, staged_path: String, raw_name: String) -> Result<paranoic_bridge::IncomingFileReport> {
        Ok(self.runtime.inspect_incoming_file(std::path::Path::new(&staged_path), &raw_name)?)
    }

    /// Streams a verified incoming staged file into `parent` without overwriting any existing file.
    pub fn import_incoming_file(&self, staged_path: String, parent: Spot, raw_name: String) -> Result<String> {
        Ok(self.runtime.import_incoming_file(std::path::Path::new(&staged_path), parent.into(), &raw_name)?)
    }

    /// Creates a single password-encrypted `.paranoic` backup of internal memory («В приложении»)
    /// into `target_parent` (phone storage, USB/SD, SAF folder, or WebDAV server) without overwriting.
    pub fn create_internal_backup(&self, target_parent: Spot, file_name: String, password: Vec<u8>) -> Result<BackupResult> {
        let password = secret::password(password)?;
        let res = self.runtime.create_internal_backup(target_parent.into(), file_name, (*password).clone())?;
        Ok(BackupResult {
            output_name: res.output_name,
            files_count: res.files_count,
            dirs_count: res.dirs_count,
            bytes: res.bytes,
        })
    }

    /// Decrypts a `.paranoic` internal-memory backup and restores its contents without overwriting existing files.
    pub fn restore_internal_backup(&self, source: Spot, password: Vec<u8>) -> Result<RestoreResult> {
        let password = secret::password(password)?;
        let res = self.runtime.restore_internal_backup(source.into(), (*password).clone())?;
        Ok(RestoreResult {
            restored_files: res.restored_files,
            restored_dirs: res.restored_dirs,
            skipped_existing: res.skipped_existing,
        })
    }
}

/// Outcome of creating an encrypted internal-memory backup.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BackupResult {
    pub output_name: String,
    pub files_count: u64,
    pub dirs_count: u64,
    pub bytes: u64,
}

/// Outcome of restoring an encrypted internal-memory backup.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RestoreResult {
    pub restored_files: u64,
    pub restored_dirs: u64,
    pub skipped_existing: u64,
}
