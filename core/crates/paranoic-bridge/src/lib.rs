//! The application facade over the core crates: sessions, files, vaults, documents, servers and transfer.
//! Plain Rust with no binding layer; the Flutter interface will reach it through a thin Dart bridge.
mod types;
mod crypto_errors;
mod features;
mod attention;
mod cryptomator;
pub use cryptomator::*;
mod archives;
pub use archives::*;
mod documents;
mod scanner;
pub use scanner::*;
mod spool;
mod archive_work;
mod stop;
mod archive_io;
mod document_workers;
mod diagnostics;
pub use diagnostics::*;
mod vault_probe;
pub use vault_probe::*;
mod integration;
pub use integration::*;
mod vault_io;
mod cryptomator_io;
mod single_file;
pub use single_file::*;
mod backup;
pub use backup::*;
mod vault_documents;

pub(crate) use vault_documents::PdfKey;
pub use vault_io::*;
pub use document_workers::*;
mod media_host;
pub use media_host::*;
pub mod saf;
pub use saf::{
    PlatformSaf, SafChild, SafListPage, SafMeta, SafReadSession, SafSpace, SAF_ALREADY_EXISTS,
    SAF_INVALID, SAF_IO, SAF_LIMIT, SAF_NEEDS_ATTENTION, SAF_NOT_FOUND, SAF_OK,
    SAF_PERMISSION_DENIED,
};
mod hash;
pub use hash::VerifiedFileDigest;
mod transfer_bridge;
pub use transfer_bridge::*;
mod self_check;
mod password_gate;
pub mod bio_handoff;
pub use documents::*;
pub use attention::*;
pub use features::*;
pub use types::*;
use std::{io::Read, path::{Path, PathBuf}, sync::{Arc, Condvar, Mutex}, time::{Duration, Instant}};
use paranoic_core::{Core, CoreConfig, EntryKind, JobId, Location, Metadata, Operation, ReadHandle, ResourcePath, Storage, StorageId, StorageRegistry};
use paranoic_local::{Access, LocalStorage};
use uuid::Uuid;

/// Bounded isolated-worker image decoding: matches the 2 worker slots on Android
/// and desktop, waiting up to 15 seconds so queued visible requests complete.
static IMAGE_BUSY: Mutex<usize> = Mutex::new(0);
static IMAGE_FREE: Condvar = Condvar::new();
const IMAGE_SLOTS: usize = 2;
pub(crate) struct ImageSlot;
impl Drop for ImageSlot {
    fn drop(&mut self) {
        if let Ok(mut busy) = IMAGE_BUSY.lock() { *busy = busy.saturating_sub(1); }
        IMAGE_FREE.notify_one();
    }
}
pub(crate) fn image_slot() -> Result<ImageSlot> {
    let deadline = Instant::now() + Duration::from_secs(15);
    let mut busy = IMAGE_BUSY.lock().map_err(lock_error)?;
    while *busy >= IMAGE_SLOTS {
        let now = Instant::now();
        if now >= deadline { return Err(BridgeError::Unavailable); }
        busy = IMAGE_FREE.wait_timeout(busy, deadline - now).map_err(lock_error)?.0;
    }
    *busy += 1;
    Ok(ImageSlot)
}

/// Separate concurrency gate for fast OS-native thumbnails (Android loadThumbnail,
/// Windows Shell) so ordinary gallery tiles never contend with isolated vault workers.
static FAST_IMAGE_BUSY: Mutex<usize> = Mutex::new(0);
static FAST_IMAGE_FREE: Condvar = Condvar::new();
const FAST_IMAGE_SLOTS: usize = 4;
struct FastImageSlot;
impl Drop for FastImageSlot {
    fn drop(&mut self) {
        if let Ok(mut busy) = FAST_IMAGE_BUSY.lock() { *busy = busy.saturating_sub(1); }
        FAST_IMAGE_FREE.notify_one();
    }
}
fn fast_image_slot() -> Result<FastImageSlot> {
    let deadline = Instant::now() + Duration::from_secs(15);
    let mut busy = FAST_IMAGE_BUSY.lock().map_err(lock_error)?;
    while *busy >= FAST_IMAGE_SLOTS {
        let now = Instant::now();
        if now >= deadline { return Err(BridgeError::Unavailable); }
        busy = FAST_IMAGE_FREE.wait_timeout(busy, deadline - now).map_err(lock_error)?.0;
    }
    *busy += 1;
    Ok(FastImageSlot)
}

const THUMB_KEY_MAGIC: &[u8] = b"PTK1";
const THUMB_MAX_ENTRIES: usize = 3000;
const THUMB_MAX_BYTES: u64 = 96 << 20;

/// Persistent encrypted thumbnail cache for ordinary device files when a device
/// sealer is available (key sealed once under Android Keystore / DPAPI, bounded
/// to 96 MiB / 3000 LRU entries). Falls back to ephemeral when no sealer exists.
/// Vaults and the personal safe never use this cache.
fn thumbnail_cache(state_root: &Path, sealer: &dyn RecordSealer) -> Option<paranoic_documents::ThumbnailCache> {
    let directory = state_root.join("thumbnails");
    #[cfg_attr(not(unix), allow(unused_mut))]
    let mut builder = std::fs::DirBuilder::new();
    #[cfg(unix)]
    { use std::os::unix::fs::DirBuilderExt; builder.mode(0o700); }
    match builder.create(&directory) {
        Ok(()) => {},
        Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => {},
        Err(_) => return None,
    }
    let private = paranoic_crypto::PrivateDirectory::open(&directory).ok()?;
    if sealer.available() {
        let key_path = state_root.join("thumbnails.key");
        if let Ok(raw) = std::fs::read(&key_path) {
            if let Some(body) = raw.strip_prefix(THUMB_KEY_MAGIC) {
                let opened = sealer.open(body.to_vec());
                if opened.error == 0 && opened.data.len() == 64 {
                    let mut material = zeroize::Zeroizing::new(opened.data);
                    let mut key_bytes = [0u8; 32];
                    let mut names = zeroize::Zeroizing::new([0u8; 32]);
                    key_bytes.copy_from_slice(&material[..32]);
                    names.copy_from_slice(&material[32..64]);
                    let key = paranoic_crypto::SecretKey::from_bytes(key_bytes);
                    zeroize::Zeroize::zeroize(&mut key_bytes);
                    zeroize::Zeroize::zeroize(&mut *material);
                    if let Ok(cache) = paranoic_documents::ThumbnailCache::persistent(private, key, names, THUMB_MAX_ENTRIES, THUMB_MAX_BYTES) {
                        return Some(cache);
                    }
                    return None;
                }
            }
        }
        // Key missing or unsealable: wipe any stale undecryptable objects and mint a fresh sealed key.
        let _ = private.clear_objects();
        let key = paranoic_crypto::SecretKey::generate().ok()?;
        let mut names = zeroize::Zeroizing::new([0u8; 32]);
        paranoic_crypto::random_bytes(&mut *names).ok()?;
        let mut plain = zeroize::Zeroizing::new(Vec::with_capacity(64));
        plain.extend_from_slice(&*key.to_zeroizing_bytes());
        plain.extend_from_slice(&*names);
        let sealed = sealer.seal(plain.to_vec());
        if sealed.error == 0 {
            let mut blob = Vec::with_capacity(THUMB_KEY_MAGIC.len() + sealed.data.len());
            blob.extend_from_slice(THUMB_KEY_MAGIC);
            blob.extend_from_slice(&sealed.data);
            let tmp = state_root.join("thumbnails.key.tmp");
            if write_private_file(&tmp, &blob).is_ok() {
                let _ = std::fs::rename(&tmp, &key_path);
            }
            return paranoic_documents::ThumbnailCache::persistent(private, key, names, THUMB_MAX_ENTRIES, THUMB_MAX_BYTES).ok();
        }
        return None;
    }
    paranoic_documents::ThumbnailCache::ephemeral(private).ok()
}

fn write_private_file(path: &Path, data: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    let mut opts = std::fs::OpenOptions::new();
    opts.write(true).create(true).truncate(true);
    #[cfg(unix)]
    { use std::os::unix::fs::OpenOptionsExt; opts.mode(0o600); }
    let mut file = opts.open(path)?;
    file.write_all(data)?;
    file.sync_all()
}

/// Host key bound to the device (Android Keystore AES-GCM, Windows DPAPI)
/// used to seal Core journal records. `available` false = unsealed journal.
/// Statuses: 0=ok, 1=permission, 2=unsupported, 3=IO, 4=limit, 5=not found.
/// Output must be authenticated ciphertext.
pub trait RecordSealer: Send + Sync {
    fn available(&self) -> bool;
    fn seal(&self, data: Vec<u8>) -> HostBytes;
    fn open(&self, data: Vec<u8>) -> HostBytes;
    /// The sealing key existed before this call (Android Keystore alias present).
    /// Hosts without such a key store answer false.
    fn established(&self) -> bool;
}
struct JournalKey(Arc<dyn RecordSealer>);
fn sealed_bytes(bytes: HostBytes) -> paranoic_core::Result<Vec<u8>> {
    use paranoic_core::{CoreError, ErrorCode};
    let code = match bytes.error {
        0 => return Ok(bytes.data),
        1 => ErrorCode::PermissionDenied,
        2 => ErrorCode::Unsupported,
        4 => ErrorCode::LimitExceeded,
        5 => ErrorCode::NotFound,
        _ => ErrorCode::Io,
    };
    Err(CoreError::new(code, "journal record sealer failed"))
}
impl paranoic_core::JournalSealer for JournalKey {
    fn seal(&self, plaintext: &[u8]) -> paranoic_core::Result<Vec<u8>> {
        sealed_bytes(self.0.seal(plaintext.to_vec()))
    }
    fn open(&self, sealed: &[u8]) -> paranoic_core::Result<Vec<u8>> {
        sealed_bytes(self.0.open(sealed.to_vec()))
    }
    fn established(&self) -> bool { self.0.established() }
}


/// Non-exportable hardware-backed per-vault secret mixer for optional device-bound Paranoic vaults
/// (`FLAG_DEVICE_BOUND`). On Android, backed by a dedicated StrongBox/TEE HMAC-SHA256 alias
/// independent of app-lock keys.
pub trait VaultDeviceBinder: Send + Sync {
    /// Whether creating a *new* hardware-backed device-bound vault is supported on this host
    /// (on Android: StrongBox or TEE; software-only / unknown Keystore returns `false`).
    fn available(&self) -> bool;
    /// Deterministic 32-byte hardware secret for `vault_id`.
    /// When `create` is `false`, a missing key is never created and `None` is returned.
    /// Existing vaults (`create == false`) remain openable regardless of `available()`.
    fn derive_secret(&self, vault_id: &[u8; 16], create: bool) -> Option<[u8; 32]>;
}

/// Trusted out-of-band marker recording that local rollback anchors were established on this device
/// (e.g. a dedicated Android Keystore alias). Distinguishes a genuine first launch from external
/// deletion of `state/vault-anchors.bin`.
pub trait AnchorTrust: Send + Sync {
    /// Returns `Ok(true)` if anchors were previously established, `Ok(false)` on a fresh device,
    /// or `Err(...)` when the trust store is temporarily unavailable (never silently `false`).
    fn established(&self) -> paranoic_core::Result<bool>;
    /// Records that rollback anchors have been established on this device.
    fn mark_established(&self) -> paranoic_core::Result<()>;
}

struct NoAnchorTrust;
impl AnchorTrust for NoAnchorTrust {
    fn established(&self) -> paranoic_core::Result<bool> { Ok(false) }
    fn mark_established(&self) -> paranoic_core::Result<()> { Ok(()) }
}

/// The removed personal safe kept its files in this service folder of the app's own place; an install that
/// had it still has the (encrypted) folder, which stays hidden from listings.
pub(crate) const LEGACY_SAFE_DIR: &str = ".pnc-safe";

pub struct NativeRuntime {
    core: Core,
    /// Wrong vault passwords: pause kept across restarts.
    password_gate: password_gate::PasswordGate,
    state_root: PathBuf,
    workspace_root: PathBuf,
    pdfium: PathBuf,
    thumbnails: Option<paranoic_documents::ThumbnailCache>,
    pdf_worker: PathBuf,
    /// One live out-of-process PDF session (document parsed once per view).
    pdf: Mutex<Option<(PdfKey, paranoic_documents::pdf_client::PdfSession)>>,
    /// Plain PDF only: content digest of the open session and when it was last
    /// confirmed (size and time alone do not identify the version).
    pdf_digest: Mutex<Option<([u8; 32], Instant)>>,
    document_workers: Mutex<Option<Arc<dyn paranoic_documents::worker_process::WorkerHost>>>,
    media_host: Mutex<Option<Arc<dyn PlatformMedia>>>,
    saf_host: Mutex<Option<Arc<dyn PlatformSaf>>>,
    vault_binder: Mutex<Option<Arc<dyn VaultDeviceBinder>>>,
    anchor_trust: Mutex<Arc<dyn AnchorTrust>>,
    grants: Mutex<Vec<NativeGrant>>,
    spaces: Mutex<Vec<NativeSpace>>,
    /// Host record key (journal, sealed cloud credentials).
    sealer: Arc<dyn RecordSealer>,
    /// The app's own workspace (also the private spool for vault/cloud work).
    app: Arc<LocalStorage>,
    /// Revokes authentication work that began before Quick Lock.
    secrets_epoch: std::sync::atomic::AtomicU64,
    vaults: Mutex<std::collections::HashMap<String, Arc<paranoic_formats::paranoic_vault::ParanoicVault>>>,
    recovery_drafts: Mutex<Vec<features::RecoveryDraft>>,
    /// Batches being added to open encrypted folders, by vault handle.
    vault_works: Mutex<std::collections::HashMap<String, Arc<features::VaultWork>>>,
    rotation_cleanup: Mutex<Option<features::RotationCleanup>>,
    /// Open Cryptomator vaults; forgotten on Quick Lock.
    cryptomator_vaults: Mutex<std::collections::HashMap<String, Arc<paranoic_formats::CryptomatorReader>>>,
    /// Open standalone `.paranoic` files; forgotten on Quick Lock.
    single_files: Mutex<std::collections::HashMap<String, Arc<single_file::OpenSingleFile>>>,
    archive_work: archive_work::ArchiveWork,
    stops: stop::StopSwitches,
    /// Connected clouds by storage ID (revocation needs the adapter itself).
    clouds: Mutex<std::collections::HashMap<StorageId, Arc<paranoic_cloud::CloudStorage>>>,
    /// Connected clouds whose password was NOT saved on disk; disconnected on Quick Lock.
    ephemeral_clouds: Mutex<std::collections::HashSet<StorageId>>,
    /// Notifies upper layers (e.g. `paranoic-app`) when a background storage revocation completes.
    on_places_changed: Mutex<Option<Arc<dyn Fn() + Send + Sync>>>,
}
fn lock_error<T>(_: std::sync::PoisonError<T>) -> BridgeError { BridgeError::Unavailable }
fn root_path(value: String) -> Result<PathBuf> {
    let path = PathBuf::from(value);
    if !path.is_absolute() { return Err(BridgeError::Invalid); }
    std::fs::create_dir_all(&path).map_err(|_| BridgeError::Unavailable)?;
    let path = std::fs::canonicalize(path).map_err(|_| BridgeError::Unavailable)?;
    // Windows: app state and workspace are owner-only (user, SYSTEM,
    // Administrators); everything created inside inherits it (register У-1).
    #[cfg(windows)]
    {
        paranoic_windows::ensure_owner_only(&path).map_err(|_| BridgeError::Denied)?;
        if !matches!(paranoic_windows::is_owner_only(&path), Ok(true)) { return Err(BridgeError::Denied); }
    }
    Ok(path)
}
fn grant_id(id: &str) -> Result<StorageId> { Ok(StorageId(Uuid::parse_str(id).map_err(|_| BridgeError::Invalid)?)) }
fn provider(grant: &NativeGrant, state: &Path, workspace: &Path, saf: Option<&Arc<dyn PlatformSaf>>) -> Result<Arc<dyn Storage>> {
    let id = grant_id(&grant.id)?;
    if let Some(uri) = saf::saf_tree_uri(grant) {
        let host = saf.ok_or(BridgeError::Unsupported)?;
        return Ok(Arc::new(saf::SafStorage::open(id, uri.to_owned(), Arc::clone(host))?));
    }
    let path = Path::new(&grant.reference);
    if !path.is_absolute() { return Err(BridgeError::Invalid); }
    let path = std::fs::canonicalize(path).map_err(|_| BridgeError::Denied)?;
    if path.starts_with(state) || state.starts_with(&path) || path.starts_with(workspace) || workspace.starts_with(&path) {
        return Err(BridgeError::Denied);
    }
    // Android shared storage uses the owner's direct "All files access" grant.
    if cfg!(target_os = "android") {
        return Ok(Arc::new(LocalStorage::open_shared(id, path, Access::ReadWrite)?));
    }
    // Linux stages in 0700 folders, Windows in owner-only ACL folders.
    Ok(Arc::new(LocalStorage::open(id, path, Access::ReadWrite)?))
}
fn space(provider: &dyn Storage, label: String) -> NativeSpace {
    let id = provider.id().0.to_string();
    NativeSpace { id: id.clone(), name: label, root: NativeLocation { storage_id: id, path: String::new() },
        writable: provider.capabilities().write, detachable: true }
}
impl NativeRuntime {
    pub fn new(state_root: String, workspace_root: String, pdfium_library: String, pdf_worker: String,
        saved_grants: Vec<NativeGrant>, sealer: Arc<dyn RecordSealer>) -> Result<Arc<Self>> {
        if saved_grants.len() > 128 { return Err(BridgeError::Limit); }
        harden_process();
        let state_root = root_path(state_root)?;
        let workspace_root = root_path(workspace_root)?;
        if state_root.starts_with(&workspace_root) || workspace_root.starts_with(&state_root) { return Err(BridgeError::Denied); }
        // Folder sync was removed: its sealed state (pairs and file names) does not stay behind.
        let _ = std::fs::remove_file(state_root.join("sync-state"));
        let mut registry = StorageRegistry::new();
        let app_id = StorageId(Uuid::from_u128(0x706172616e6f69630000000000000001));
        let app = Arc::new(LocalStorage::open_private(app_id, &workspace_root)?);
        let mut spaces = vec![NativeSpace { detachable: false, ..space(app.as_ref(), "Paranoic".into()) }];
        registry.register(app.clone())?;
        for grant in &saved_grants {
            // Cloud grants connect on user action; SAF grants mount once `saf_host_configure` runs.
            if features::is_cloud(grant) || saf::is_saf(grant) { continue; }
            // Unavailable folders retain their UUID for re-attachment.
            match provider(grant, &state_root, &workspace_root, None) {
                Ok(p) => { spaces.push(space(p.as_ref(), label(grant))); registry.register(p)?; }
                Err(BridgeError::Denied | BridgeError::Unavailable) => {},
                Err(e) => return Err(e),
            }
        }
        let journal_key: Option<Arc<dyn paranoic_core::JournalSealer>> =
            if sealer.available() { Some(Arc::new(JournalKey(Arc::clone(&sealer)))) } else { None };
        let core = Core::open_sealed(&state_root, CoreConfig::default(), registry, journal_key)?;
        // A place whose root changed while unfinished jobs still refer to it is
        // left out (not shown) instead of stopping the whole start.
        let unbound: Vec<String> = core.unbound_storages().iter().map(|id| id.0.to_string()).collect();
        spaces.retain(|space| !unbound.contains(&space.id));
        features::sweep_spools_at_start(app.as_ref(), &core);
        let thumbnails = thumbnail_cache(&state_root, sealer.as_ref());
        let runtime = Arc::new(Self { core, thumbnails, password_gate: password_gate::PasswordGate::new(&state_root), state_root, workspace_root, pdfium: PathBuf::from(pdfium_library),
            pdf_worker: PathBuf::from(pdf_worker), pdf: Mutex::new(None), pdf_digest: Mutex::new(None), document_workers: Mutex::new(None),
            media_host: Mutex::new(None), saf_host: Mutex::new(None), vault_binder: Mutex::new(None), anchor_trust: Mutex::new(Arc::new(NoAnchorTrust)),
            grants: Mutex::new(saved_grants), spaces: Mutex::new(spaces), sealer, app,
            secrets_epoch: std::sync::atomic::AtomicU64::new(0),
            vaults: Mutex::new(Default::default()), recovery_drafts: Mutex::new(Vec::new()), vault_works: Mutex::new(Default::default()),
            rotation_cleanup: Mutex::new(None),
            cryptomator_vaults: Mutex::new(Default::default()), single_files: Mutex::new(Default::default()), archive_work: archive_work::ArchiveWork::default(), stops: Default::default(),
            clouds: Mutex::new(Default::default()), ephemeral_clouds: Mutex::new(Default::default()),
            on_places_changed: Mutex::new(None) });
        let weak = Arc::downgrade(&runtime);
        runtime.core.set_storage_revoked_hook(Arc::new(move |storage| {
            if let Some(rt) = weak.upgrade() {
                rt.finish_revoked_cloud(storage);
            }
        }));
        Ok(runtime)
    }
    /// Installs a callback notified when a background storage revocation removes a connected place.
    pub fn set_places_changed_hook(&self, hook: Arc<dyn Fn() + Send + Sync>) {
        if let Ok(mut slot) = self.on_places_changed.lock() {
            *slot = Some(hook);
        }
    }
    /// Installs the platform hardware device-binder for optional device-bound Paranoic vaults.
    pub fn set_vault_binder(&self, binder: Option<Arc<dyn VaultDeviceBinder>>) {
        if let Ok(mut slot) = self.vault_binder.lock() {
            *slot = binder;
        }
    }
    /// Installs the out-of-band rollback-anchor trust marker (e.g. Android Keystore alias).
    pub fn set_anchor_trust(&self, trust: Option<Arc<dyn AnchorTrust>>) {
        if let Ok(mut slot) = self.anchor_trust.lock() {
            *slot = trust.unwrap_or_else(|| Arc::new(NoAnchorTrust));
        }
    }
    pub(crate) fn anchor_trust(&self) -> Arc<dyn AnchorTrust> {
        self.anchor_trust.lock().map(|s| Arc::clone(&*s)).unwrap_or_else(|_| Arc::new(NoAnchorTrust))
    }
    /// Whether this device provides hardware-backed vault device-binding (Android Keystore StrongBox/TEE)
    /// for creating new device-bound vaults.
    pub fn vault_device_binding_available(&self) -> bool {
        self.vault_binder.lock().ok().and_then(|s| s.clone()).is_some_and(|b| b.available())
    }
    pub(crate) fn derive_vault_device_secret(&self, vault_id: &[u8; 16], create: bool) -> Option<[u8; 32]> {
        let binder = self.vault_binder.lock().ok()?.clone()?;
        // Enforce hardware-backing policy only when creating/binding a new vault; existing vaults
        // (`create == false`) must remain openable even if policy changes.
        if create && !binder.available() { return None; }
        binder.derive_secret(vault_id, create)
    }
    /// Installs the Android SAF backend and mounts any previously saved SAF folder grants that remain accessible.
    pub fn saf_host_configure(&self, host: Option<Arc<dyn PlatformSaf>>) -> Result<()> {
        *self.saf_host.lock().map_err(lock_error)? = host.clone();
        let Some(saf) = host else { return Ok(()); };
        let saved: Vec<NativeGrant> = self.grants.lock().map_err(lock_error)?.iter()
            .filter(|g| saf::is_saf(g)).cloned().collect();
        for grant in saved {
            if self.spaces.lock().map_err(lock_error)?.iter().any(|s| s.id == grant.id) { continue; }
            if let Ok(p) = provider(&grant, &self.state_root, &self.workspace_root, Some(&saf)) {
                let value = space(p.as_ref(), label(&grant));
                if self.core.register_storage(p).is_ok() {
                    self.spaces.lock().map_err(lock_error)?.push(value);
                }
            }
        }
        Ok(())
    }
    pub fn saf_space(&self, place_id: &str) -> Option<(u64, u64)> {
        let saf = self.saf_host.lock().ok()?.clone()?;
        let uri = self.place_saf_uri(place_id)?;
        let sp = saf.space(&uri)?;
        Some((sp.total, sp.free))
    }
    pub fn place_saf_uri(&self, place_id: &str) -> Option<String> {
        let grants = self.grants.lock().ok()?;
        grants.iter().find(|g| g.id == place_id).and_then(|g| saf::saf_tree_uri(g).map(str::to_owned))
    }
    pub fn spaces(&self) -> Result<Vec<NativeSpace>> { Ok(self.spaces.lock().map_err(lock_error)?.clone()) }
    pub fn grants(&self) -> Result<Vec<NativeGrant>> { Ok(self.grants.lock().map_err(lock_error)?.clone()) }
    /// Diagnostics: does this place's filesystem honour RENAME_NOREPLACE?
    /// 0 supported, 1 rejected (fallback in use), 2 IGNORED (replaces!), 3 probe failed,
    /// 4 cloud, SAF, or unknown place.
    pub fn rename_probe(&self, storage_id: String) -> Result<u8> {
        let grant = self.grants.lock().map_err(lock_error)?.iter().find(|g| g.id == storage_id).cloned();
        let Some(grant) = grant else { return Ok(4) };
        if features::is_cloud(&grant) || saf::is_saf(&grant) { return Ok(4); }
        #[cfg(any(target_os = "linux", target_os = "android"))]
        {
            use paranoic_local::NoReplaceProbe as P;
            // The probe opens the root once and works relative to that descriptor.
            return Ok(match paranoic_local::probe_noreplace(std::path::Path::new(&grant.reference)) { P::Supported => 0, P::Unsupported => 1, P::Ignored => 2, P::Failed => 3 });
        }
        #[allow(unreachable_code)]
        Ok(4)
    }
    pub fn attach(&self, grant: NativeGrant) -> Result<NativeSpace> {
        let mut grants = self.grants.lock().map_err(lock_error)?;
        // An already connected folder is returned before the limit applies.
        if let Some(existing) = grants.iter().find(|g| g.id == grant.id || g.reference == grant.reference) {
            if let Some(space) = self.spaces.lock().map_err(lock_error)?.iter().find(|s| s.id == existing.id) { return Ok(space.clone()); }
            if existing.id != grant.id { return Err(BridgeError::Conflict); }
        }
        if grants.len() >= 128 && !grants.iter().any(|g| g.id == grant.id) { return Err(BridgeError::Limit); }
        let saf = self.saf_host.lock().map_err(lock_error)?.clone();
        let p = provider(&grant, &self.state_root, &self.workspace_root, saf.as_ref())?;
        let value = space(p.as_ref(), label(&grant));
        self.core.register_storage(p)?;
        grants.retain(|g| g.id != grant.id);
        grants.push(grant);
        self.spaces.lock().map_err(lock_error)?.push(value.clone());
        Ok(value)
    }
    /// Android volumes (USB drives, SD cards) and SAF folders come and go while the app runs
    ///. Withdraws places whose root is gone and connects saved ones whose root
    /// is back, under the same grant ID. A place still used by an unfinished job or by the
    /// trash stays registered. Returns whether the list of places changed. Call off the UI thread.
    pub fn refresh_local_places(&self) -> Result<bool> {
        let saved: Vec<NativeGrant> = self.grants.lock().map_err(lock_error)?.iter()
            .filter(|g| !features::is_cloud(g)).cloned().collect();
        let saf = self.saf_host.lock().map_err(lock_error)?.clone();
        let mut changed = false;
        for grant in saved {
            let shown = self.spaces.lock().map_err(lock_error)?.iter().any(|s| s.id == grant.id);
            let present = if let Some(uri) = saf::saf_tree_uri(&grant) {
                saf.as_ref().is_some_and(|h| matches!(h.stat(uri, ""), Ok(m) if m.kind == 1))
            } else {
                Path::new(&grant.reference).is_dir()
            };
            if shown && !present {
                match self.core.unregister_storage(grant_id(&grant.id)?) {
                    Ok(()) => {},
                    Err(error) if error.code == paranoic_core::ErrorCode::NotFound => {},
                    Err(_) => continue,
                }
                self.spaces.lock().map_err(lock_error)?.retain(|s| s.id != grant.id);
                changed = true;
            } else if !shown && present {
                let Ok(p) = provider(&grant, &self.state_root, &self.workspace_root, saf.as_ref()) else { continue };
                let value = space(p.as_ref(), label(&grant));
                if self.core.register_storage(p).is_err() { continue; }
                self.spaces.lock().map_err(lock_error)?.push(value);
                changed = true;
            }
        }
        Ok(changed)
    }
    /// Disconnect a folder: Core refuses while a queued or running job uses
    /// it. The journal binding stays, so unresolved jobs resume only if the
    /// same folder is connected again under the same ID. Returns the removed
    /// grant so the host can update its store.
    pub fn detach(&self, id: String) -> Result<NativeGrant> {
        let storage = grant_id(&id)?;
        let mut grants = self.grants.lock().map_err(lock_error)?;
        let index = grants.iter().position(|g| g.id == id).ok_or(BridgeError::Invalid)?;
        match self.core.unregister_storage(storage) {
            Ok(()) => {},
            // Revoked at startup: never registered, nothing to withdraw.
            Err(error) if error.code == paranoic_core::ErrorCode::NotFound => {},
            Err(error) => return Err(error.into()),
        }
        self.spaces.lock().map_err(lock_error)?.retain(|s| s.id != id);
        if let Some(cloud) = self.clouds.lock().map_err(lock_error)?.remove(&storage) {
            cloud.close_and_wipe();
        }
        self.ephemeral_clouds.lock().map_err(lock_error)?.remove(&storage);
        Ok(grants.remove(index))
    }
    /// Journal lookup for a request whose submission reply was lost. `None`
    /// means the request never reached the journal (safe to submit again with
    /// the same request ID; resubmission with the same ID never repeats a job).
    pub fn job(&self, id: String) -> Result<Option<NativeJob>> {
        match self.core.job(JobId(grant_id(&id)?.0)) {
            Ok(job) => Ok(Some(job.into())),
            Err(error) if error.code == paranoic_core::ErrorCode::NotFound => Ok(None),
            Err(error) => Err(error.into()),
        }
    }
    /// Display listing: entries that cannot be represented (non-portable or
    /// duplicate names) are omitted and counted in `skipped`, never fatal.
    pub fn list(&self, location: NativeLocation) -> Result<NativeListing> {
        let listing = self.core.list_for_display(&location.core()?)?;
        let app = self.app.id();
        let entries = listing.entries.into_iter().map(|e| {
            let name = e.location.path.parent_and_name()?.1.to_owned();
            // Service objects of the app's own folder: spools and the personal folder (plan 5.1).
            if e.location.storage == app && (features::is_spool(&name) || e.location.path.as_str() == LEGACY_SAFE_DIR) { return Ok(None); }
            Ok(Some(NativeEntry { location: e.location.into(), name, kind: types::kind(e.metadata.kind), bytes: e.metadata.bytes,
                modified_ms: e.metadata.modified_unix_ms }))
        }).collect::<Result<Vec<_>>>()?.into_iter().flatten().collect();
        Ok(NativeListing { entries, skipped: listing.skipped })
    }
    pub fn create_directory(&self, parent: NativeLocation, name: String, request_id: String) -> Result<NativeJob> {
        let parent = parent.core()?;
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        Ok(self.core.submit_with_id(JobId(grant_id(&request_id)?.0), Operation::CreateDirectory { target })?.into())
    }
    pub fn copy(&self, source: NativeLocation, parent: NativeLocation, name: String, request_id: String) -> Result<NativeJob> {
        let source = source.core()?;
        let parent = parent.core()?;
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        let operation = match self.core.metadata(&source)?.kind {
            EntryKind::File => Operation::CopyFile { source, target, conflict: paranoic_core::ConflictPolicy::Fail },
            EntryKind::Directory => Operation::CopyDirectory { source, target, conflict: paranoic_core::ConflictPolicy::Fail },
            _ => return Err(BridgeError::Unsupported),
        };
        Ok(self.core.submit_with_id(JobId(grant_id(&request_id)?.0), operation)?.into())
    }
    /// Copy (`mode` 0) or move (`mode` 1) a file or folder into `parent` as `name`.
    /// `conflict` (copy only): 0 refuse, 1 skip, 2 keep both ("name (N).ext"),
    /// 3 replace — file over file only, the old file is kept until the new one
    /// is published. A move never replaces: only 0 is accepted. Same storage:
    /// atomic rename without replace; across storages: copy, verify, then remove
    /// the source (folders: unchanged entries only, leftovers reported).
    pub fn transfer(&self, source: NativeLocation, parent: NativeLocation, name: String, mode: u8, conflict: u8,
        request_id: String) -> Result<NativeJob> {
        let source = source.core()?;
        let parent = parent.core()?;
        if source.path.is_root() { return Err(BridgeError::Invalid); }
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        let policy = match conflict {
            0 => paranoic_core::ConflictPolicy::Fail, 1 => paranoic_core::ConflictPolicy::Skip,
            2 => paranoic_core::ConflictPolicy::KeepBoth, 3 => paranoic_core::ConflictPolicy::Replace,
            _ => return Err(BridgeError::Invalid),
        };
        let kind = self.core.metadata(&source)?.kind;
        let operation = match (mode, kind) {
            (0, EntryKind::File) => Operation::CopyFile { source, target, conflict: policy },
            (0, EntryKind::Directory) => Operation::CopyDirectory { source, target, conflict: policy },
            (1, EntryKind::File | EntryKind::Directory) if conflict != 0 => return Err(BridgeError::Invalid),
            (1, _) if target.path.as_str().starts_with(&format!("{}/", source.path.as_str())) && source.storage == target.storage =>
                return Err(BridgeError::Invalid), // into itself
            (1, EntryKind::File | EntryKind::Directory) if source.storage == target.storage => Operation::Move { source, target },
            (1, EntryKind::File) => Operation::MoveFileAcross { source, target },
            (1, EntryKind::Directory) => Operation::MoveDirectoryAcross { source, target },
            (0 | 1, _) => return Err(BridgeError::Unsupported),
            _ => return Err(BridgeError::Invalid),
        };
        Ok(self.core.submit_with_id(JobId(grant_id(&request_id)?.0), operation)?.into())
    }
    /// Rename in place (atomic, never replaces an existing name).
    pub fn rename(&self, location: NativeLocation, new_name: String, request_id: String) -> Result<NativeJob> {
        let source = location.core()?;
        let (parent, _) = source.path.parent_and_name()?;
        let target = Location { storage: source.storage, path: parent.join(&new_name)? };
        if target.path == source.path { return Err(BridgeError::Invalid); }
        Ok(self.core.submit_with_id(JobId(grant_id(&request_id)?.0), Operation::Move { source, target })?.into())
    }
    /// Delete a file, an empty folder, or (`recursive`) a folder with content.
    /// Cloud storages move to the provider trash; local storages delete. The
    /// root of a space is never deleted. Deletion requires the storage capability.
    pub fn delete(&self, location: NativeLocation, recursive: bool, request_id: String) -> Result<NativeJob> {
        let target = location.core()?;
        if target.path.is_root() { return Err(BridgeError::Invalid); }
        let operation = match self.core.metadata(&target)?.kind {
            EntryKind::File => Operation::DeleteFile { target },
            EntryKind::Directory if recursive => Operation::DeleteDirectory { target },
            EntryKind::Directory => Operation::DeleteEmptyDirectory { target },
            _ => return Err(BridgeError::Unsupported),
        };
        Ok(self.core.submit_with_id(JobId(grant_id(&request_id)?.0), operation)?.into())
    }
    pub fn jobs(&self) -> Result<Vec<NativeJob>> { Ok(self.core.recent_jobs(128)?.into_iter().map(Into::into).collect()) }
    pub fn cancel(&self, id: String) -> Result<NativeJob> { Ok(self.core.cancel(JobId(grant_id(&id)?.0))?.into()) }
    pub fn open_stream(&self, location: NativeLocation) -> Result<Arc<NativeReader>> {
        let reader = self.core.open_read(&location.core()?)?;
        let metadata = reader.metadata()?;
        if metadata.kind != EntryKind::File { return Err(BridgeError::Unsupported); }
        Ok(Arc::new(NativeReader { info: metadata, state: Mutex::new(Some((reader, 0))) }))
    }
    pub fn inspect(&self, location: NativeLocation) -> Result<NativePreview> {
        let reader = self.open_stream(location)?;
        let header = reader.read_at(0, 64)?;
        let (kind, mime) = if header.starts_with(b"%PDF-") { (1, "application/pdf") }
            else if let Some(media) = paranoic_documents::sniff(&header) {
                (match media.kind { paranoic_documents::MediaKind::Image => 2, paranoic_documents::MediaKind::Audio => 3, paranoic_documents::MediaKind::Video => 4 }, media.mime)
            } else { (0, "application/octet-stream") };
        Ok(NativePreview { kind, mime: mime.into(), length: reader.info.bytes })
    }
    /// Resolves an ordinary local file path for the platform thumbnail host (never cloud, never app safe/spool).
    fn local_ordinary_file(&self, location: &NativeLocation) -> Option<String> {
        if location.path.is_empty() || location.path.starts_with('/') || location.path.contains('\\')
            || location.path.split('/').any(|p| p == ".." || p == ".")
        {
            return None;
        }
        let app_id = self.app.id().0.to_string();
        let root = if location.storage_id == app_id {
            if location.path == LEGACY_SAFE_DIR || location.path.starts_with(&format!("{}/", LEGACY_SAFE_DIR)) {
                return None;
            }
            self.workspace_root.clone()
        } else {
            let grants = self.grants.lock().ok()?;
            let grant = grants.iter().find(|g| g.id == location.storage_id)?;
            if features::is_cloud(grant) || saf::is_saf(grant) { return None; }
            PathBuf::from(&grant.reference)
        };
        let full = root.join(&location.path);
        if !full.is_file() { return None; }
        Some(full.display().to_string())
    }

    pub fn image_png(&self, location: NativeLocation, side: u32) -> Result<Vec<u8>> {
        // Fast path for ordinary local images (<= 2048 px): platform-native hardware decoder
        // (Android ImageDecoder / loadThumbnail, Windows Shell). List thumbnails (<= 512 px) also
        // use the metadata-keyed persistent encrypted LRU cache. Vaults and safe never call this method.
        if side <= 2048 {
            if let Some(media) = self.media_host() {
                if let Ok(core_loc) = location.core() {
                    if let Ok(meta) = self.core.metadata(&core_loc) {
                        if meta.kind == EntryKind::File && meta.bytes <= (64 << 20) {
                            let use_cache = side <= 512;
                            let key = if use_cache {
                                Some(paranoic_documents::ThumbnailKey::from_metadata(core_loc, &meta, side))
                            } else {
                                None
                            };
                            if let (Some(cache), Some(k)) = (self.thumbnails.as_ref(), key.as_ref()) {
                                if let Ok(Some(hit)) = cache.get(k) {
                                    return Ok(hit.to_vec());
                                }
                            }
                            if let Some(local_path) = self.local_ordinary_file(&location) {
                                let _fast = fast_image_slot()?;
                                // Re-check cache after waiting for a slot in case a parallel tile just populated it.
                                if let (Some(cache), Some(k)) = (self.thumbnails.as_ref(), key.as_ref()) {
                                    if let Ok(Some(hit)) = cache.get(k) {
                                        return Ok(hit.to_vec());
                                    }
                                }
                                if let Some(bytes) = media.thumbnail(&local_path, side) {
                                    if !bytes.is_empty() {
                                        if let (Some(cache), Some(k)) = (self.thumbnails.as_ref(), key.as_ref()) {
                                            let _ = cache.put(k, &bytes);
                                        }
                                        return Ok(bytes);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        let _slot = image_slot()?;
        // 256 MiB of decoded RGBA ≈ 64 MP: full-size photos of 50 MP phone cameras (64 MiB stopped at ~16 MP).
        let limits = paranoic_documents::ImageLimits { input_bytes: 32 << 20, max_width: 16384, max_height: 16384, max_alloc: 256 << 20 };
        let host = self.document_worker_host()?;
        // Cache key includes length AND modification time: a replaced file of
        // the same size gets a new thumbnail.
        // Only list thumbnails use the encrypted cache. Full-screen previews (PNGs often over its
        // 4 MiB entry bound) are decoded directly.
        if let Some(cache) = self.thumbnails.as_ref().filter(|_| side <= 512) {
            return Ok(paranoic_documents::cached_thumbnail_with(&self.core, cache, &location.core()?, side, limits, || Ok(()),
                |data| paranoic_documents::image_isolated::thumbnail(data, side, limits, &self.pdf_worker, host))?.to_vec());
        }
        let reader = self.open_stream(location)?;
        if reader.info.bytes > 32 << 20 { return Err(BridgeError::Limit); }
        let mut data = zeroize::Zeroizing::new(Vec::new());
        while (data.len() as u64) < reader.info.bytes {
            let remaining = reader.info.bytes - data.len() as u64;
            let part = reader.read_at(data.len() as u64, remaining.min(1 << 20) as u32)?;
            if part.is_empty() { return Err(BridgeError::Changed); }
            data.extend_from_slice(&part);
        }
        Ok(paranoic_documents::image_isolated::thumbnail(data, side, limits, &self.pdf_worker, host)?.to_vec())
    }

    pub fn pdf_page(&self, location: NativeLocation, page: u32, width: u32) -> Result<NativePdfPage> {
        self.with_pdf(location, |session| {
            let png = session.render(page, width)?;
            Ok(NativePdfPage { pages: session.pages(), index: page, png })
        })
    }
    pub fn pdf_search(&self, location: NativeLocation, query: String, start: u32) -> Result<NativePdfMatches> {
        self.with_pdf(location, |session| {
            let (pages, next_page) = session.search(&query, start)?;
            Ok(NativePdfMatches { pages, next_page })
        })
    }
    /// Close the current PDF session (viewer closed, Quick Lock).
    pub fn close_pdf(&self) -> Result<()> { self.pdf.lock().map_err(lock_error)?.take(); Ok(()) }
    pub fn shutdown(&self) -> Result<()> {
        self.archive_work.cancel_all();
        if let Ok(mut pdf) = self.pdf.lock() { pdf.take(); }
        if let Some(cache) = &self.thumbnails { let _ = cache.lock(); }
        self.lock_secrets(&[]);
        self.core.request_shutdown()?; Ok(())
    }
}
impl NativeRuntime {
    /// Reuse the worker only for the same, unchanged file; otherwise restart it.
    fn with_pdf<T>(&self, location: NativeLocation, f: impl FnOnce(&mut paranoic_documents::pdf_client::PdfSession)
        -> paranoic_core::Result<T>) -> Result<T> {
        let location = location.core()?;
        let current = self.core.metadata(&location)?;
        let mut slot = self.pdf.lock().map_err(lock_error)?;
        let key = PdfKey::Plain(location.clone());
        let mut digest = self.pdf_digest.lock().map_err(lock_error)?;
        let mut reusable = slot.as_ref().is_some_and(|(k, s)| *k == key && s.is_alive() && *s.source() == current);
        // Within a scroll burst the session is reused as is; after a pause the
        // content is hashed again, so a same-size, same-time replacement reopens.
        if reusable && !digest.as_ref().is_some_and(|(_, at)| at.elapsed() < PDF_RECHECK) {
            let now = self.content_digest(&location, &current)?;
            reusable = digest.as_ref().is_some_and(|(d, _)| *d == now);
            if reusable { *digest = Some((now, Instant::now())); }
        }
        if !reusable {
            slot.take();
            let before = self.content_digest(&location, &current)?;
            let session = paranoic_documents::pdf_client::PdfSession::open_with_host(&self.core, &location,
                &self.pdf_worker, &self.pdfium, self.document_worker_host()?)?;
            if *session.source() != current { return Err(BridgeError::Changed); }
            *digest = Some((before, Instant::now()));
            *slot = Some((key, session));
        }
        let (_, session) = slot.as_mut().ok_or(BridgeError::Unavailable)?;
        Ok(f(session)?)
    }
}
const PDF_RECHECK: Duration = Duration::from_secs(3);
impl NativeRuntime {
    /// BLAKE3 of a file's bytes, bound to the metadata seen before and after.
    pub(crate) fn content_digest(&self, location: &paranoic_core::Location, expected: &Metadata) -> Result<[u8; 32]> {
        use std::io::Read;
        let mut input = self.core.open_read(location)?;
        if input.metadata()? != *expected { return Err(BridgeError::Changed); }
        let mut hash = blake3::Hasher::new();
        let mut buffer = vec![0u8; 256 * 1024];
        let mut total = 0u64;
        loop {
            let n = input.read(&mut buffer).map_err(paranoic_core::CoreError::io)?;
            if n == 0 { break; }
            total += n as u64;
            if total > expected.bytes { return Err(BridgeError::Changed); }
            hash.update(&buffer[..n]);
        }
        if total != expected.bytes || input.metadata()? != *expected { return Err(BridgeError::Changed); }
        Ok(*hash.finalize().as_bytes())
    }
}
fn label(grant: &NativeGrant) -> String {
    Path::new(&grant.reference).file_name().map(|p| p.to_string_lossy().into_owned()).unwrap_or_else(|| "Files".into())
}
type ReaderState = Option<(Box<dyn ReadHandle>, u64)>;

pub struct NativeReader { info: Metadata, state: Mutex<ReaderState> }
impl NativeReader {
    pub fn length(&self) -> u64 { self.info.bytes }
    pub fn read_at(&self, offset: u64, size: u32) -> Result<Vec<u8>> {
        if size > 1024 * 1024 { return Err(BridgeError::Limit); }
        let mut state = self.state.lock().map_err(lock_error)?;
        let (reader, position) = state.as_mut().ok_or(BridgeError::Denied)?;
        if reader.metadata()? != self.info { return Err(BridgeError::Changed); }
        if offset >= self.info.bytes || size == 0 { return Ok(Vec::new()); }
        if *position != offset { reader.seek_to(offset)?; *position = offset; }
        let wanted = (self.info.bytes - offset).min(size as u64) as usize;
        let mut data = vec![0; wanted];
        let mut filled = 0;
        while filled < wanted {
            let n = reader.read(&mut data[filled..]).map_err(paranoic_core::CoreError::io)?;
            if n == 0 { return Err(BridgeError::Changed); }
            filled += n;
            *position += n as u64;
        }
        if reader.metadata()? != self.info { return Err(BridgeError::Changed); }
        Ok(data)
    }
    /// Ends the stream and drops its handle.
    pub fn release_stream(&self) { self.close(); }
}
impl NativeReader {
    pub fn close(&self) { if let Ok(mut state) = self.state.lock() { state.take(); } }
}



/// Keys of open vaults, the Safe and the journal live in this process (known limitation: they
/// can reach swap or a crash dump). Linux/Android: no core dumps at all, and the process is not
/// dumpable — other processes of the same user can no longer attach a debugger or read its
/// memory through /proc (as ssh-agent and gpg-agent do). Best effort: a refusal changes nothing
/// else. Swap is a host setting; Android swaps to compressed RAM (zram), not to storage.
fn harden_process() {
    #[cfg(any(target_os = "linux", target_os = "android"))]
    {
        use rustix::process::{set_dumpable_behavior, setrlimit, DumpableBehavior, Resource, Rlimit};
        let _ = setrlimit(Resource::Core, Rlimit { current: Some(0), maximum: Some(0) });
        let _ = set_dumpable_behavior(DumpableBehavior::NotDumpable);
    }
}
