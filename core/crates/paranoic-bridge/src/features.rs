//! UI bridge for WebDAV connections (3.5/3.7) and the Paranoic
//! encrypted-folder format (1.8). Blocking calls: invoke off the UI
//! thread. Secrets cross the boundary only as call arguments; nothing here
//! logs or persists plaintext.
use std::{path::PathBuf, sync::{Arc, atomic::Ordering}, time::Duration};
use base64::{engine::general_purpose::STANDARD, Engine};
use paranoic_core::{JobState, Location, Operation, ResourcePath, Storage, StorageId};
use paranoic_formats::{paranoic_v1::{EntryKind, KdfParams, NewFile, NewPlace}, paranoic_vault::{run_plan, EntryRef, ParanoicVault, Spool, VaultPlan, VaultSettings}};
use uuid::Uuid;
use crate::{lock_error, space, BridgeError, NativeGrant, NativeLocation, NativeRuntime, NativeSpace, Result};

/// A recovery key shown but not yet published.
/// `ask`: the groups Rust drew for the confirmation; commit accepts exactly these.
pub(crate) struct RecoveryDraft { id: String, handle: String, plan: VaultPlan, spool: ResourcePath, text: zeroize::Zeroizing<String>, ask: Vec<usize> }

pub struct NativeRecoveryDraft { pub id: String, pub text: String, pub ask: Vec<u32> }

pub(crate) struct RotationCleanup { id: String, handle: String, operation: Operation }

/// Private directory (0700 on Unix; Windows inherits the owner-only state root).
/// O_NOFOLLOW differs between architectures (0o400000 on x86, 0x8000 on arm64): taken from rustix.
#[cfg(unix)]
fn nofollow_flag() -> i32 {
    #[cfg(any(target_os = "linux", target_os = "android"))] { rustix::fs::OFlags::NOFOLLOW.bits() as i32 }
    #[cfg(not(any(target_os = "linux", target_os = "android")))] { 0x0100 } // BSD / macOS O_NOFOLLOW
}

fn private_dir(path: &PathBuf) -> Result<()> {
    #[cfg_attr(not(unix), allow(unused_mut))]
    let mut builder = std::fs::DirBuilder::new();
    #[cfg(unix)]
    { use std::os::unix::fs::DirBuilderExt; builder.mode(0o700); }
    match builder.create(path) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => Ok(()),
        Err(_) => Err(BridgeError::Unavailable),
    }
}

/// Progress and stop switch of one batch being added to an encrypted folder.
#[derive(Default)]
pub(crate) struct VaultWork {
    done: std::sync::atomic::AtomicU64,
    total: std::sync::atomic::AtomicU64,
    stop: std::sync::atomic::AtomicBool,
}

/// The batch is listed in `NativeRuntime::vault_work` while this lives.
pub(crate) struct VaultWorkGuard<'a> { runtime: &'a NativeRuntime, handle: String, work: Arc<VaultWork> }

impl VaultWorkGuard<'_> {
    pub(crate) fn advance(&self, done: u64) -> paranoic_crypto::Result<()> {
        self.work.done.store(done, Ordering::Relaxed);
        if self.stopped() { Err(paranoic_crypto::CryptoError::Cancelled) } else { Ok(()) }
    }
    pub(crate) fn stopped(&self) -> bool { self.work.stop.load(Ordering::Relaxed) }
}

impl Drop for VaultWorkGuard<'_> {
    fn drop(&mut self) {
        if let Ok(mut works) = self.runtime.vault_works.lock() {
            if works.get(&self.handle).is_some_and(|w| Arc::ptr_eq(w, &self.work)) { works.remove(&self.handle); }
        }
    }
}

impl NativeRuntime {
    /// Quick Lock: every open vault and standalone file forgets its keys, stops its streams,
    /// and any ask-every-time server disconnects so its in-RAM password is dropped.
    /// Returns true if any connected place was removed (so the UI should refresh places).
    pub fn lock_all_secrets(&self) -> bool { self.lock_secrets(&[]) }

    /// The same, but the encrypted folders in `keep` stay open: files are being written into them, and the
    /// caller locks each one as soon as its work ends. Nothing can be read out of them meanwhile: their
    /// streams are closed too.
    pub fn lock_secrets_except(&self, keep: &[String]) -> bool { self.lock_secrets(keep) }

    /// Whether a connected server keeps deleted files in its own trash; `None` if it is not connected.
    pub fn server_keeps_trash(&self, id: &str) -> Option<bool> {
        let id = StorageId(uuid::Uuid::parse_str(id).ok()?);
        self.clouds.lock().ok()?.get(&id).map(|cloud| cloud.provider().capabilities().trash)
    }

    /// Bytes encrypted and expected in the batch being added to an open encrypted folder; `None` when none is.
    pub fn vault_work(&self, handle: &str) -> Option<(u64, u64)> {
        let works = self.vault_works.lock().ok()?;
        works.get(handle).map(|w| (w.done.load(Ordering::Relaxed), w.total.load(Ordering::Relaxed)))
    }

    /// Stops the batch being added: files already added stay, the unfinished ones leave nothing behind.
    pub fn vault_work_stop(&self, handle: &str) {
        if let Ok(works) = self.vault_works.lock() {
            if let Some(work) = works.get(handle) { work.stop.store(true, Ordering::Relaxed); }
        }
    }

    pub(crate) fn begin_vault_work(&self, handle: &str, total: u64) -> Result<VaultWorkGuard<'_>> {
        let work = Arc::new(VaultWork { total: std::sync::atomic::AtomicU64::new(total), ..Default::default() });
        self.vault_works.lock().map_err(lock_error)?.insert(handle.to_owned(), Arc::clone(&work));
        Ok(VaultWorkGuard { runtime: self, handle: handle.to_owned(), work })
    }

    /// Drop decrypted state: open encrypted folders, standalone files, streams, and ephemeral servers.
    /// Ephemeral WebDAV sessions transition immediately `Active -> Revoking` (wiping in-RAM password
    /// and rejecting new requests/jobs), active jobs are cancelled, and as soon as the last active job
    /// finishes the session automatically completes `Revoking -> Closed`, unregisters, and notifies UI.
    pub(crate) fn lock_secrets(&self, keep: &[String]) -> bool {
        self.secrets_epoch.fetch_add(1, Ordering::SeqCst);
        crate::bio_handoff::clear_all_bio_keks();
        crate::vault_io::forget_all_streams();
        let _ = self.forget_v1_access(keep);
        self.forget_vault_pdf(None);
        self.forget_all_single_files();
        if let Ok(mut readers) = self.cryptomator_vaults.lock() {
            readers.retain(|handle, reader| {
                crate::vault_io::forget_streams_of(handle);
                let kept = keep.contains(handle);
                if !kept { reader.lock(); }
                kept
            });
        }
        let mut places_changed = false;
        let ephemeral: Vec<StorageId> = self.ephemeral_clouds.lock().map(|s| s.iter().copied().collect()).unwrap_or_default();
        for storage in ephemeral {
            if let Ok(clouds) = self.clouds.lock() {
                if let Some(cloud) = clouds.get(&storage) {
                    cloud.begin_revoke();
                }
            }
            match self.core.begin_storage_revocation(storage) {
                Ok(true) => {
                    // Immediate revocation already invoked `finish_revoked_cloud`.
                    places_changed = true;
                }
                Ok(false) => {
                    // Active job was cancelled; `worker_loop` will automatically invoke
                    // `finish_revoked_cloud(storage)` as soon as that job stops.
                }
                Err(_) => {
                    // Core already shutting down or faulted: wipe credentials & remove from spaces directly.
                    self.finish_revoked_cloud(storage);
                    places_changed = true;
                }
            }
        }
        places_changed
    }

    /// Completes `Revoking -> Closed` for a cloud storage after Core has unregistered it.
    pub(crate) fn finish_revoked_cloud(&self, storage: StorageId) {
        let id_str = storage.0.to_string();
        let removed_space = self
            .spaces
            .lock()
            .map(|mut spaces| {
                let before = spaces.len();
                spaces.retain(|s| s.id != id_str);
                spaces.len() != before
            })
            .unwrap_or(false);
        if let Ok(mut clouds) = self.clouds.lock() {
            if let Some(cloud) = clouds.remove(&storage) {
                cloud.close_and_wipe();
            }
        }
        if let Ok(mut ephemeral) = self.ephemeral_clouds.lock() {
            ephemeral.remove(&storage);
        }
        if removed_space {
            let hook = self.on_places_changed.lock().ok().and_then(|s| s.clone());
            if let Some(cb) = hook {
                cb();
            }
        }
    }

    fn forget_v1_access(&self, keep: &[String]) -> Result<()> {
        self.vaults.lock().map_err(lock_error)?.retain(|handle, _| {
            crate::vault_io::forget_streams_of(handle);
            keep.contains(handle)
        });
        let drafts = std::mem::take(&mut *self.recovery_drafts.lock().map_err(lock_error)?);
        for draft in drafts { self.drop_spool(&draft.spool); }
        self.rotation_cleanup.lock().map_err(lock_error)?.take();
        Ok(())
    }
}

// ---------------------------------------------------------------- WebDAV

const CLOUD_PREFIX: &str = "webdav:";
/// Private temporary files in the app workspace: ".pnc-" because ".paranoic-"
/// is reserved for adapter staging; hidden from listings, swept at start.
pub(crate) use paranoic_formats::paranoic_vault::VAULT_SPOOL_PREFIX as SPOOL_PREFIX;
/// Exactly the names `spool_path` creates (prefix + 32 hex digits, optional
/// `-m` for a manifest spool): the start sweep must never remove a user
/// object that only shares the prefix.
pub(crate) fn is_spool(name: &str) -> bool {
    let Some(rest) = name.strip_prefix(SPOOL_PREFIX) else { return false };
    let id = rest.strip_suffix("-m").unwrap_or(rest);
    id.len() == 32 && id.bytes().all(|b| b.is_ascii_hexdigit())
}
/// Remove only orphaned spools after opening/recovering the journal.
pub(crate) fn sweep_spools_at_start(app: &paranoic_local::LocalStorage, core: &paranoic_core::Core) {
    let Ok(entries) = app.list(&ResourcePath::root(), 100_000) else { return };
    let spools: Vec<_> = entries.into_iter().filter(|e| e.location.path.parent_and_name().is_ok_and(|(_, n)| is_spool(n))).collect();
    // Each journal record costs a call to the device key store: with nothing to sweep, the history is not read.
    if spools.is_empty() { return; }
    let Ok(keep) = crate::spool::referenced(core, app.id()) else { return };
    for entry in spools {
        if entry.location.path.parent_and_name().is_ok_and(|(_, n)| !keep.contains(n)) {
            remove_tree(app, &entry.location.path, entry.metadata.kind, 0);
        }
    }
}
/// Spool files and folders (archive extraction) left by a crash; bounded depth.
pub(crate) fn remove_tree(app: &paranoic_local::LocalStorage, path: &ResourcePath, kind: paranoic_core::EntryKind, depth: usize) {
    if kind != paranoic_core::EntryKind::Directory { let _ = app.delete_file(path); return; }
    if depth > 64 { return; }
    if let Ok(children) = app.list(path, 100_000) {
        for child in children { remove_tree(app, &child.location.path, child.metadata.kind, depth + 1); }
    }
    let _ = app.delete_empty_directory(path);
}
pub(crate) fn is_cloud(grant: &NativeGrant) -> bool { grant.reference.starts_with(CLOUD_PREFIX) }
/// The saved server address of a cloud grant (no token).
pub(crate) fn cloud_url(grant: &NativeGrant) -> Option<String> {
    let rest = grant.reference.strip_prefix(CLOUD_PREFIX)?;
    serde_json::from_str::<CloudReference>(rest).ok().map(|r| r.url)
}

/// Result of connecting a server: persist `grant` in the protected grant store
/// (its token is sealed with the device record key when remembered), show `space`.
#[derive(Clone)]
pub struct NativeCloudAttached { pub grant: NativeGrant, pub space: NativeSpace }

/// Result of a TLS-only probe of a server certificate (TOFU).
#[derive(Clone, Debug)]
pub struct NativeServerCertInfo {
    pub host: String,
    pub port: u16,
    pub sha256_hex: String,
    pub sha256_colon: String,
    pub trusted_by_ca: bool,
}

/// A saved own/WebDAV server, whether currently connected or not.
#[derive(Clone, Debug)]
pub struct NativeSavedServer {
    pub id: String,
    pub label: String,
    pub url: String,
    pub user: String,
    pub connected: bool,
    pub remember_password: bool,
    pub pinned_cert: Option<String>,
}

#[derive(serde::Serialize, serde::Deserialize)]
struct CloudReference {
    url: String,
    user: String,
    /// Sealed password/token (base64). Absent when "ask password every time" is selected.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    token: Option<String>,
    /// Optional pinned leaf certificate SHA-256 (64 lowercase hex) for home/self-signed servers.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    cert_sha256: Option<String>,
}

/// Saved server address, with a trailing slash. HTTPS to any host. Plain HTTP only to
/// literal `127.0.0.1` or `[::1]`. The name `localhost` is rewritten to `127.0.0.1`
/// when every answer is a loopback address; a non-loopback answer is refused.
/// `http://127.0.0.1.evil` is not loopback.
pub(crate) fn webdav_base(url: &str) -> Result<String> {
    let url = url.trim();
    // "https://http://host/" parses as host "http" — a typo, never a server.
    if url.matches("://").count() != 1 { return Err(BridgeError::Invalid); }
    let base = if url.ends_with('/') { url.to_owned() } else { format!("{url}/") };
    if base.starts_with("https://") { return Ok(base); }
    rewrite_http_loopback(&base)
}

fn rewrite_http_loopback(base: &str) -> Result<String> {
    use std::net::ToSocketAddrs;
    let rest = base.strip_prefix("http://").ok_or(BridgeError::Denied)?;
    let (authority, path) = rest.split_once('/').ok_or(BridgeError::Denied)?;
    if authority.is_empty() || authority.contains('@') { return Err(BridgeError::Denied); }
    let (host, port) = http_host_port(authority)?;
    if host == "127.0.0.1" || host == "[::1]" { return Ok(base.to_owned()); }
    if !host.eq_ignore_ascii_case("localhost") { return Err(BridgeError::Denied); }
    let query = match port { Some(port) => format!("localhost:{port}"), None => "localhost:80".to_owned() };
    let mut saw = false;
    for addr in query.to_socket_addrs().map_err(|_| BridgeError::Denied)? {
        saw = true;
        if !addr.ip().is_loopback() { return Err(BridgeError::Denied); }
    }
    if !saw { return Err(BridgeError::Denied); }
    let with_port = port.map(|p| format!(":{p}")).unwrap_or_default();
    Ok(format!("http://127.0.0.1{with_port}/{path}"))
}

fn http_host_port(authority: &str) -> Result<(&str, Option<&str>)> {
    if authority.starts_with('[') {
        let end = authority.find(']').ok_or(BridgeError::Denied)?;
        let host = &authority[..=end];
        if host != "[::1]" { return Err(BridgeError::Denied); }
        let after = &authority[end + 1..];
        if after.is_empty() { return Ok((host, None)); }
        let port = after.strip_prefix(':').filter(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit())).ok_or(BridgeError::Denied)?;
        return Ok((host, Some(port)));
    }
    if let Some((host, port)) = authority.rsplit_once(':') {
        if !host.is_empty() && !port.is_empty() && port.bytes().all(|b| b.is_ascii_digit()) { return Ok((host, Some(port))); }
    }
    Ok((authority, None))
}

impl NativeRuntime {
    fn cloud_storage(&self, id: StorageId, url: &str, user: &str, token: &str, cert_sha256: Option<&str>) -> Result<Arc<paranoic_cloud::CloudStorage>> {
        let base = webdav_base(url)?;
        let loopback = base.starts_with("http://");
        let http = if loopback {
            paranoic_cloud::Http::new_loopback_http()?
        } else if let Some(pin) = cert_sha256 {
            let digest = paranoic_cloud::parse_cert_sha256(pin)?;
            paranoic_cloud::Http::new_pinned(digest)?
        } else {
            paranoic_cloud::Http::new()?
        };
        // A URL alone does not confirm recoverable DELETE. The server is asked on
        // every connect (own server header / Nextcloud trashbin); without a
        // positive answer the interface asks to delete permanently.
        let dav = paranoic_cloud::WebDav::new(http, &base, paranoic_cloud::WebDavCredentials {
            username: user.to_owned(), password: zeroize::Zeroizing::new(token.to_owned()) }, false)?;
        let trash = dav.probe_trash();
        let dav = dav.with_server_trash(trash);
        let spool = self.state_root.join("cloud-spool");
        private_dir(&spool)?;
        let spool = spool.join(id.0.simple().to_string());
        private_dir(&spool)?;
        let storage = paranoic_cloud::CloudStorage::open(id, Arc::new(dav), paranoic_cloud::CloudId::parse("/")?, &spool)?;
        // Not registered with Core yet, so no upload of this storage is active:
        // crash leftovers can go (У-39). Best effort; failures stay counted.
        let _ = storage.purge_spool();
        Ok(Arc::new(storage))
    }
    /// Spool folders of cloud grants that are no longer saved (detached): nothing
    /// will ever connect them again, so their crash leftovers are purged here.
    fn purge_orphan_cloud_spools(&self, saved: &[NativeGrant]) {
        let root = self.state_root.join("cloud-spool");
        let Ok(folders) = std::fs::read_dir(&root) else { return };
        for folder in folders.flatten() {
            if !folder.file_type().is_ok_and(|kind| kind.is_dir()) { continue; }
            let name = folder.file_name().to_string_lossy().into_owned();
            let in_use = saved.iter().any(|g| crate::grant_id(&g.id).is_ok_and(|id| id.0.simple().to_string() == name));
            if !in_use { let _ = paranoic_cloud::purge_spool_dir(&folder.path()); }
        }
    }
    fn present_cloud(&self, grant: &NativeGrant, storage: Arc<paranoic_cloud::CloudStorage>, label: String) -> Result<NativeSpace> {
        let value = space(storage.as_ref(), label);
        self.core.register_storage(storage.clone())?;
        self.clouds.lock().map_err(lock_error)?.insert(storage.id(), storage);
        let mut spaces = self.spaces.lock().map_err(lock_error)?;
        spaces.retain(|s| s.id != grant.id);
        spaces.push(value.clone());
        Ok(value)
    }
}

fn cloud_label(url: &str) -> String {
    url.split("://").nth(1).and_then(|r| r.split('/').next()).unwrap_or("WebDAV").to_owned()
}

impl NativeRuntime {
    /// Probes an `https://` server's TLS certificate without sending any HTTP request or credentials.
    pub fn probe_server_cert(&self, url: String) -> Result<NativeServerCertInfo> {
        let base = webdav_base(&url)?;
        if base.starts_with("http://") {
            return Ok(NativeServerCertInfo {
                host: cloud_label(&base),
                port: 80,
                sha256_hex: String::new(),
                sha256_colon: String::new(),
                trusted_by_ca: true,
            });
        }
        let probed = paranoic_cloud::probe_server_cert(&base)?;
        Ok(NativeServerCertInfo {
            host: probed.host,
            port: probed.port,
            sha256_hex: probed.sha256_hex,
            sha256_colon: probed.sha256_colon,
            trusted_by_ca: probed.trusted_by_ca,
        })
    }

    /// Connect an own/WebDAV server with default options (remember password, public CA verification).
    pub fn attach_webdav(&self, url: String, user: String, token: String) -> Result<NativeCloudAttached> {
        self.attach_webdav_with_options(url, user, token, true, None)
    }

    /// Connect an own/WebDAV server with explicit password-persistence and optional pinned certificate SHA-256.
    /// When `remember_password` is false, no password is written to disk and the server disconnects on Quick Lock.
    pub fn attach_webdav_with_options(
        &self,
        url: String,
        user: String,
        token: String,
        remember_password: bool,
        cert_sha256: Option<String>,
    ) -> Result<NativeCloudAttached> {
        let token = zeroize::Zeroizing::new(token);
        if remember_password && !self.sealer.available() { return Err(BridgeError::DeviceKey); }
        let base = webdav_base(&url)?;
        let normalized_pin = match cert_sha256.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            Some(raw) => {
                if base.starts_with("http://") { return Err(BridgeError::Invalid); }
                let digest = paranoic_cloud::parse_cert_sha256(raw)?;
                Some(paranoic_cloud::format_cert_sha256_hex(&digest))
            }
            None => None,
        };
        let id = Uuid::new_v4();
        let storage_id = StorageId(id);
        let storage = self.cloud_storage(storage_id, &base, &user, &token, normalized_pin.as_deref())?;
        let stored_token = if remember_password {
            let sealed = self.sealer.seal(token.as_bytes().to_vec());
            if sealed.error != 0 { return Err(BridgeError::DeviceKey); }
            Some(STANDARD.encode(&sealed.data))
        } else {
            None
        };
        let reference = serde_json::to_string(&CloudReference {
            url: base.clone(),
            user,
            token: stored_token,
            cert_sha256: normalized_pin,
        }).map_err(|_| BridgeError::Invalid)?;
        let grant = NativeGrant { id: id.to_string(), reference: format!("{CLOUD_PREFIX}{reference}") };
        let mut grants = self.grants.lock().map_err(lock_error)?;
        if grants.len() >= 128 { return Err(BridgeError::Limit); }
        let label = cloud_label(&base);
        let space = self.present_cloud(&grant, storage, label)?;
        if !remember_password {
            self.ephemeral_clouds.lock().map_err(lock_error)?.insert(storage_id);
        }
        grants.push(grant.clone());
        Ok(NativeCloudAttached { grant, space })
    }

    /// Lists all saved own/WebDAV servers (both connected and not yet connected). No network, no secrets.
    pub fn saved_servers(&self) -> Result<Vec<NativeSavedServer>> {
        let spaces = self.spaces.lock().map_err(lock_error)?;
        let grants = self.grants.lock().map_err(lock_error)?;
        let mut out = Vec::new();
        for g in grants.iter().filter(|g| is_cloud(g)) {
            let connected = spaces.iter().any(|s| s.id == g.id);
            let parsed = serde_json::from_str::<CloudReference>(&g.reference[CLOUD_PREFIX.len()..]).ok();
            let (url, user, remember_password, pinned_cert) = match parsed {
                Some(r) => {
                    let pin = r.cert_sha256.as_deref()
                        .and_then(|h| paranoic_cloud::parse_cert_sha256(h).ok())
                        .map(|d| paranoic_cloud::format_cert_sha256_colon(&d));
                    (r.url, r.user, r.token.is_some(), pin)
                }
                None => (String::new(), String::new(), false, None),
            };
            let label = if url.is_empty() { "WebDAV".to_owned() } else { cloud_label(&url) };
            out.push(NativeSavedServer {
                id: g.id.clone(),
                label,
                url,
                user,
                connected,
                remember_password,
                pinned_cert,
            });
        }
        Ok(out)
    }

    /// Connects a single saved server on explicit user action (nothing connects automatically).
    /// For "ask every time" servers, `token_override` must be provided; otherwise returns `PasswordRequired`.
    /// If the server's pinned certificate changed, returns `CertMismatch` before sending any credentials.
    pub fn connect_cloud(&self, id: String, token_override: Option<String>) -> Result<NativeSpace> {
        let token_override = token_override.map(zeroize::Zeroizing::new);
        if let Some(existing) = self.spaces.lock().map_err(lock_error)?.iter().find(|s| s.id == id).cloned() {
            return Ok(existing);
        }
        let grant = self.grants.lock().map_err(lock_error)?
            .iter()
            .find(|g| g.id == id && is_cloud(g))
            .cloned()
            .ok_or(BridgeError::Invalid)?;
        let reference = serde_json::from_str::<CloudReference>(&grant.reference[CLOUD_PREFIX.len()..])
            .map_err(|_| BridgeError::Invalid)?;
        let token = match token_override {
            Some(supplied) if !supplied.is_empty() => supplied,
            _ => match reference.token.as_deref() {
                Some(encoded) => {
                    let sealed = STANDARD.decode(encoded.as_bytes()).map_err(|_| BridgeError::Damaged)?;
                    let opened = self.sealer.open(sealed);
                    if opened.error != 0 { return Err(BridgeError::DeviceKey); }
                    match String::from_utf8(opened.data) {
                        Ok(t) => zeroize::Zeroizing::new(t),
                        Err(err) => {
                            zeroize::Zeroize::zeroize(&mut err.into_bytes());
                            return Err(BridgeError::Damaged);
                        }
                    }
                }
                None => return Err(BridgeError::PasswordRequired),
            },
        };
        let storage_id = crate::grant_id(&grant.id)?;
        let storage = self.cloud_storage(storage_id, &reference.url, &reference.user, &token, reference.cert_sha256.as_deref())?;
        let space = self.present_cloud(&grant, storage, cloud_label(&reference.url))?;
        if reference.token.is_none() {
            self.ephemeral_clouds.lock().map_err(lock_error)?.insert(storage_id);
        }
        Ok(space)
    }

    /// Disconnects a connected server without forgetting it (keeps the saved grant).
    pub fn disconnect_cloud(&self, id: String) -> Result<()> {
        let storage = crate::grant_id(&id)?;
        let is_saved_cloud = self.grants.lock().map_err(lock_error)?.iter().any(|g| g.id == id && is_cloud(g));
        if !is_saved_cloud { return Err(BridgeError::Invalid); }
        match self.core.unregister_storage(storage) {
            Ok(()) => {}
            Err(error) if error.code == paranoic_core::ErrorCode::NotFound => {}
            Err(error) => return Err(error.into()),
        }
        self.spaces.lock().map_err(lock_error)?.retain(|s| s.id != id);
        if let Some(cloud) = self.clouds.lock().map_err(lock_error)?.remove(&storage) {
            cloud.close_and_wipe();
        }
        self.ephemeral_clouds.lock().map_err(lock_error)?.remove(&storage);
        Ok(())
    }

    /// Saved servers that are not connected now (unreachable, ask-every-time, or not yet opened).
    /// No network, no secrets.
    pub fn offline_servers(&self) -> Result<Vec<NativeOfflineServer>> {
        Ok(self.saved_servers()?.into_iter()
            .filter(|s| !s.connected)
            .map(|s| NativeOfflineServer { id: s.id, label: s.label })
            .collect())
    }
    /// Connect saved servers that have a remembered password (network; call only on user action).
    /// Ask-every-time servers and unreachable/mismatched servers are skipped.
    pub fn reconnect_cloud(&self) -> Result<Vec<NativeSpace>> {
        let saved: Vec<NativeGrant> = self.grants.lock().map_err(lock_error)?.iter().filter(|g| is_cloud(g)).cloned().collect();
        self.purge_orphan_cloud_spools(&saved);
        let mut connected = Vec::new();
        for grant in saved {
            if self.spaces.lock().map_err(lock_error)?.iter().any(|s| s.id == grant.id) { continue; }
            let Ok(reference) = serde_json::from_str::<CloudReference>(&grant.reference[CLOUD_PREFIX.len()..]) else { continue };
            let Some(encoded) = reference.token.as_deref() else { continue };
            let Ok(sealed) = STANDARD.decode(encoded.as_bytes()) else { continue };
            let opened = self.sealer.open(sealed);
            if opened.error != 0 { continue; }
            // A non-UTF-8 token is skipped; its bytes are erased, not kept inside the error.
            let token = match String::from_utf8(opened.data) {
                Ok(token) => zeroize::Zeroizing::new(token),
                Err(error) => { zeroize::Zeroize::zeroize(&mut error.into_bytes()); continue }
            };
            let Ok(id) = crate::grant_id(&grant.id) else { continue };
            let Ok(storage) = self.cloud_storage(id, &reference.url, &reference.user, &token, reference.cert_sha256.as_deref()) else { continue };
            if let Ok(space) = self.present_cloud(&grant, storage, cloud_label(&reference.url)) { connected.push(space); }
        }
        Ok(connected)
    }
}

// ---------------------------------------------------------------- 1.8 encrypted folders

#[derive(Clone)]
pub struct NativeOfflineServer { pub id: String, pub label: String }

#[derive(Clone)]
pub struct NativeVaultEntry { pub name: String, pub folder: bool, pub size: u64, pub modified_ms: u64 }
#[derive(Clone)]
pub struct NativeVaultListing { pub entries: Vec<NativeVaultEntry>, pub damaged: u64 }

#[derive(Clone, Debug)]
pub struct NativeVaultPasswordCost { pub memory_kib: u32, pub iterations: u32, pub lanes: u32, pub header_hash: String }

pub use paranoic_formats::paranoic_v1::KdfProfile;
const PLAN_TIMEOUT: Duration = Duration::from_secs(3600);
pub(crate) fn kdf() -> KdfParams { if cfg!(target_os = "android") { KdfParams::PHONE } else { KdfParams::DESKTOP } }
/// Highest KDF work admitted without an extra manual cost confirmation prompt (Standard 128 MiB / Strong 256 MiB).
pub(crate) fn kdf_auto_max() -> KdfParams { KdfParams::STRONG }
pub(crate) fn kdf_for(profile: Option<KdfProfile>) -> KdfParams { profile.map_or_else(kdf, KdfProfile::params) }
/// Portable cross-platform minimum KDF accepted when opening a vault created on any supported platform.
pub(crate) fn kdf_read_min() -> KdfParams { KdfParams::PHONE }
pub(crate) fn ok() -> paranoic_crypto::Result<()> { Ok(()) }

/// Per-device anchors of encrypted folders (format §9): the highest
/// manifest sequence and BLAKE3 digest seen per vault, in the app's private state, never synced or
/// exported. When the host `RecordSealer` (Android Keystore AES-GCM / Windows DPAPI) is available,
/// stored authenticated and encrypted in `vault-anchors.bin` with magic prefix `PVA1` (legacy
/// plaintext `vault-anchors` is migrated once on read and removed), and paired with an out-of-band
/// `AnchorTrust` marker (Android Keystore alias) so deleting `vault-anchors.bin` cannot silently
/// reset the device to a first-launch state. Replaced atomically.
struct FileAnchor {
    sealed_path: PathBuf,
    legacy_path: PathBuf,
    sealer: Arc<dyn crate::RecordSealer>,
    trust: Arc<dyn crate::AnchorTrust>,
}
const ANCHOR_SEALED_MAGIC: &[u8] = b"PVA1";
static ANCHORS: std::sync::Mutex<()> = std::sync::Mutex::new(());
const ANCHOR_LIMIT: usize = 100_000;
/// One line is at most 32 hex + space + 20 digits + space + 64 hex + newline.
const ANCHOR_BYTES: u64 = ANCHOR_LIMIT as u64 * 120;
#[derive(Clone, PartialEq, Eq)]
struct AnchorEntry { sequence: u64, digest: Option<String> }
impl FileAnchor {
    fn for_runtime(runtime: &NativeRuntime) -> Self {
        Self {
            sealed_path: runtime.state_root.join("vault-anchors.bin"),
            legacy_path: runtime.state_root.join("vault-anchors"),
            sealer: Arc::clone(&runtime.sealer),
            trust: runtime.anchor_trust(),
        }
    }
    fn parse_lines(raw: Vec<u8>) -> paranoic_core::Result<std::collections::BTreeMap<String, AnchorEntry>> {
        let damaged = || paranoic_core::CoreError::new(paranoic_core::ErrorCode::Integrity, "rollback anchors damaged");
        let text = String::from_utf8(raw).map_err(|_| damaged())?;
        if !text.is_empty() && !text.ends_with('\n') { return Err(damaged()); }
        let mut out = std::collections::BTreeMap::new();
        for line in text.lines() {
            let mut parts = line.split(' ');
            let id = parts.next().ok_or_else(damaged)?;
            let sequence = parts.next().ok_or_else(damaged)?;
            let digest = parts.next();
            if parts.next().is_some() { return Err(damaged()); }
            if id.len() != 32 || !id.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')) { return Err(damaged()); }
            if sequence.is_empty() || !sequence.bytes().all(|b| b.is_ascii_digit()) { return Err(damaged()); }
            let sequence: u64 = sequence.parse().map_err(|_| damaged())?;
            if let Some(d) = digest {
                if d.len() != 64 || !d.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')) { return Err(damaged()); }
            }
            let entry = AnchorEntry { sequence, digest: digest.map(str::to_owned) };
            if out.insert(id.to_owned(), entry).is_some() || out.len() > ANCHOR_LIMIT { return Err(damaged()); }
        }
        Ok(out)
    }
    fn read_bounded(path: &PathBuf) -> paranoic_core::Result<Option<Vec<u8>>> {
        use std::io::Read;
        let damaged = || paranoic_core::CoreError::new(paranoic_core::ErrorCode::Integrity, "rollback anchors damaged");
        let file = match std::fs::File::open(path) {
            Ok(file) => file,
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
            Err(error) => return Err(paranoic_core::CoreError::io(error)),
        };
        let mut raw = Vec::new();
        file.take(ANCHOR_BYTES + 128).read_to_end(&mut raw).map_err(paranoic_core::CoreError::io)?;
        if raw.len() as u64 > ANCHOR_BYTES + 64 { return Err(damaged()); }
        Ok(Some(raw))
    }
    fn read(&self) -> paranoic_core::Result<std::collections::BTreeMap<String, AnchorEntry>> {
        // Bounded and validated as a whole: a damaged, tampered, or
        // externally deleted (while previously established) anchor file is an
        // integrity error, never silently a fresh state that would hide a rollback.
        let damaged = || paranoic_core::CoreError::new(paranoic_core::ErrorCode::Integrity, "rollback anchors damaged");
        if let Some(sealed_raw) = Self::read_bounded(&self.sealed_path)? {
            if !self.sealer.available() || !sealed_raw.starts_with(ANCHOR_SEALED_MAGIC) {
                return Err(damaged());
            }
            let opened = self.sealer.open(sealed_raw[ANCHOR_SEALED_MAGIC.len()..].to_vec());
            if opened.error != 0 {
                return Err(damaged());
            }
            let map = Self::parse_lines(opened.data)?;
            // Complete trust marker registration if a prior write was interrupted
            // between `write_atomic` and `mark_established`.
            if !self.trust.established()? {
                self.trust.mark_established()?;
            }
            return Ok(map);
        }
        // Sealed anchor file is absent: if this device previously established
        // rollback anchors, refuse rather than silently reverting to first-launch state.
        // Keystore errors propagate directly (never converted into `false`).
        if self.trust.established()? {
            return Err(paranoic_core::CoreError::new(
                paranoic_core::ErrorCode::Integrity,
                "previously established rollback state is missing",
            ));
        }
        let Some(legacy_raw) = Self::read_bounded(&self.legacy_path)? else {
            return Ok(Default::default());
        };
        let map = Self::parse_lines(legacy_raw)?;
        // One-time upgrade from legacy plaintext file to sealed `vault-anchors.bin` when sealer is available.
        if self.sealer.available() && !map.is_empty() && self.write_all(&map).is_ok() {
            let _ = std::fs::remove_file(&self.legacy_path);
        }
        Ok(map)
    }
    fn write_atomic(target: &PathBuf, bytes: &[u8]) -> paranoic_core::Result<()> {
        let temporary = target.with_extension("tmp");
        let write = || -> std::io::Result<()> {
            use std::io::Write;
            let mut options = std::fs::OpenOptions::new();
            options.write(true).create(true).truncate(true);
            #[cfg(unix)] { use std::os::unix::fs::OpenOptionsExt; options.mode(0o600); }
            let mut file = options.open(&temporary)?;
            file.write_all(bytes)?;
            file.sync_all()?;
            #[cfg(windows)]
            paranoic_windows::replace_durable(&temporary, target)?;
            #[cfg(not(windows))]
            std::fs::rename(&temporary, target)?;
            // The rename is durable only once the parent directory is synced; without
            // it a power loss can bring back the older anchor and hide a rollback.
            #[cfg(unix)]
            if let Some(parent) = target.parent() { std::fs::File::open(parent)?.sync_all()?; }
            Ok(())
        };
        write().map_err(paranoic_core::CoreError::io)
    }
    fn write_all(&self, all: &std::collections::BTreeMap<String, AnchorEntry>) -> paranoic_core::Result<()> {
        let mut text = String::new();
        for (id, entry) in all {
            match &entry.digest {
                Some(d) => { text.push_str(&format!("{id} {} {d}\n", entry.sequence)); }
                None => { text.push_str(&format!("{id} {}\n", entry.sequence)); }
            }
        }
        if self.sealer.available() {
            let sealed = self.sealer.seal(text.into_bytes());
            if sealed.error != 0 {
                return Err(paranoic_core::CoreError::new(paranoic_core::ErrorCode::Integrity, "failed to seal rollback anchors"));
            }
            let mut payload = Vec::with_capacity(ANCHOR_SEALED_MAGIC.len() + sealed.data.len());
            payload.extend_from_slice(ANCHOR_SEALED_MAGIC);
            payload.extend_from_slice(&sealed.data);
            Self::write_atomic(&self.sealed_path, &payload)?;
            self.trust.mark_established()?;
            let _ = std::fs::remove_file(&self.legacy_path);
            Ok(())
        } else {
            Self::write_atomic(&self.legacy_path, text.as_bytes())
        }
    }
}
impl NativeRuntime {
    /// The per-device rollback anchors cannot be read (damaged or deleted while established).
    /// Format 1.8 folders refuse to open until the owner decides.
    pub fn vault_anchors_damaged(&self) -> bool {
        let anchor = FileAnchor::for_runtime(self);
        let _guard = ANCHORS.lock();
        matches!(anchor.read(), Err(e) if e.code == paranoic_core::ErrorCode::Integrity)
    }
    /// The owner trusts the folders' current state: any damaged anchor file is set aside
    /// (renamed, kept as evidence, never deleted) and a fresh sealed empty baseline is written
    /// when a sealer is available so the out-of-band `AnchorTrust` marker stays active for future
    /// deletion detection. Only allowed while the anchors are in an integrity-error state.
    pub fn vault_anchors_reset(&self) -> Result<()> {
        let anchor = FileAnchor::for_runtime(self);
        let _guard = ANCHORS.lock().map_err(crate::lock_error)?;
        if !matches!(anchor.read(), Err(e) if e.code == paranoic_core::ErrorCode::Integrity) { return Err(BridgeError::Invalid); }
        let ts = now_ms();
        for (path, label) in [(&anchor.sealed_path, "vault-anchors.bin"), (&anchor.legacy_path, "vault-anchors")] {
            if path.exists() {
                let aside = self.state_root.join(format!("{label}.damaged-{ts}"));
                if aside.exists() { return Err(BridgeError::Conflict); }
                std::fs::rename(path, &aside).map_err(paranoic_core::CoreError::io)?;
            }
        }
        if anchor.sealer.available() {
            anchor.write_all(&Default::default())?;
        }
        #[cfg(unix)]
        std::fs::File::open(&self.state_root).and_then(|d| d.sync_all()).map_err(paranoic_core::CoreError::io)?;
        Ok(())
    }
}
fn anchor_id(vault_id: &[u8; 16]) -> String { vault_id.iter().map(|b| format!("{b:02x}")).collect() }
fn anchor_digest(digest: &[u8; 32]) -> String { digest.iter().map(|b| format!("{b:02x}")).collect() }
impl paranoic_formats::paranoic_vault::ManifestAnchor for FileAnchor {
    fn get(&self, vault_id: &[u8; 16]) -> paranoic_core::Result<Option<u64>> {
        let _guard = ANCHORS.lock().map_err(|_| paranoic_core::CoreError::new(paranoic_core::ErrorCode::Internal, "anchor lock"))?;
        Ok(self.read()?.get(&anchor_id(vault_id)).map(|e| e.sequence))
    }
    fn raise(&self, vault_id: &[u8; 16], sequence: u64) -> paranoic_core::Result<()> {
        let _guard = ANCHORS.lock().map_err(|_| paranoic_core::CoreError::new(paranoic_core::ErrorCode::Internal, "anchor lock"))?;
        let mut all = self.read()?;
        let id = anchor_id(vault_id);
        if all.get(&id).is_some_and(|seen| seen.sequence >= sequence) { return Ok(()); }
        if !all.contains_key(&id) && all.len() >= ANCHOR_LIMIT {
            return Err(paranoic_core::CoreError::new(paranoic_core::ErrorCode::LimitExceeded, "too many rollback anchors"));
        }
        all.insert(id, AnchorEntry { sequence, digest: None });
        self.write_all(&all)
    }
    fn verify_and_advance(&self, vault_id: &[u8; 16], sequence: u64, digest: &[u8; 32]) -> paranoic_core::Result<()> {
        let _guard = ANCHORS.lock().map_err(|_| paranoic_core::CoreError::new(paranoic_core::ErrorCode::Internal, "anchor lock"))?;
        let mut all = self.read()?;
        let id = anchor_id(vault_id);
        let hex_digest = anchor_digest(digest);
        if let Some(seen) = all.get(&id) {
            if sequence < seen.sequence {
                return Err(paranoic_core::CoreError::new(paranoic_core::ErrorCode::Integrity,
                    "vault was returned to an older state (manifest older than this device has seen)"));
            }
            if sequence == seen.sequence {
                if let Some(prev_digest) = &seen.digest {
                    if prev_digest != &hex_digest {
                        return Err(paranoic_core::CoreError::new(paranoic_core::ErrorCode::Integrity,
                            "vault manifest diverges from the version previously seen at this sequence"));
                    }
                    return Ok(());
                }
            }
        } else if all.len() >= ANCHOR_LIMIT {
            return Err(paranoic_core::CoreError::new(paranoic_core::ErrorCode::LimitExceeded, "too many rollback anchors"));
        }
        all.insert(id, AnchorEntry { sequence, digest: Some(hex_digest) });
        self.write_all(&all)
    }
}
pub(crate) fn now_ms() -> u64 { std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0) }
pub(crate) fn finish(records: Vec<paranoic_core::JobRecord>, steps: usize) -> Result<()> {
    finish_ref(&records, steps)
}
pub(crate) fn finish_ref(records: &[paranoic_core::JobRecord], steps: usize) -> Result<()> {
    match records.last() {
        Some(last) if records.len() == steps && last.state == JobState::Succeeded => Ok(()),
        Some(last) => Err(last.error.clone().map(BridgeError::from).unwrap_or(BridgeError::Attention)),
        None => Err(BridgeError::Unavailable),
    }
}

/// 1.8 header unlock: a wrong password or recovery key is reported as such.
pub(crate) fn vault_error(error: paranoic_core::CoreError) -> BridgeError {
    if paranoic_formats::paranoic_vault::is_wrong_key(&error) {
        crate::diagnostics::record(&error);
        BridgeError::WrongPassword
    } else if paranoic_formats::paranoic_vault::is_device_key_required(&error) {
        BridgeError::DeviceKey
    } else if paranoic_formats::paranoic_vault::is_weak_password_kdf(&error) {
        BridgeError::WeakPasswordKdf
    } else { error.into() }
}

impl NativeRuntime {
    pub(crate) fn vault(&self, handle: &str) -> Result<Arc<ParanoicVault>> {
        self.vaults.lock().map_err(lock_error)?.get(handle).cloned().ok_or(BridgeError::Locked)
    }
    /// Quick Lock (or lock) removes the vault from the open table; an
    /// operation that started before still holds the keys. Checked before it
    /// publishes anything, so nothing is written after the lock.
    pub(crate) fn still_open(&self, handle: &str, vault: &ParanoicVault) -> Result<()> {
        match self.vaults.lock().map_err(lock_error)?.get(handle) {
            Some(open) if std::ptr::eq(Arc::as_ptr(open), vault) => Ok(()),
            _ => Err(BridgeError::Locked),
        }
    }
    pub(crate) fn run(&self, plan: &VaultPlan) -> Result<()> { finish(run_plan(&self.core, plan, PLAN_TIMEOUT)?, plan.steps.len()) }
    /// Run a write plan of an encrypted folder through its version manifest
    /// (format §9): the manifest is prepared next to `spool` and removed after.
    pub(crate) fn run_vault(&self, handle: &str, vault: &ParanoicVault, plan: VaultPlan, spool: &ResourcePath) -> Result<()> {
        let manifest_spool = paranoic_formats::paranoic_vault::manifest_spool_path(spool)?;
        let result = vault.with_manifest(&self.core, plan, Spool { storage: self.app.as_ref(), path: spool })
            .map_err(BridgeError::from).and_then(|prepared| {
                self.still_open(handle, vault)?;
                let records = run_plan(&self.core, &prepared, PLAN_TIMEOUT)?;
                finish_ref(&records, prepared.steps.len())?;
                vault.confirm(&prepared)?;
                Ok(records)
            })
            // Settle at once: an older version stops being acceptable (§9);
            // each published manifest is pinned in the anchor before success.
            // Passing the just-finished records keeps normal settle O(1).
            .and_then(|records| match vault.plan_settle_with_records(&self.core, Spool { storage: self.app.as_ref(), path: spool }, &records)? {
                Some(settle) => { self.run(&settle)?; Ok(vault.confirm(&settle)?) }
                None => Ok(()),
            });
        self.drop_spool(&manifest_spool);
        result
    }
    pub(crate) fn spool_path() -> Result<ResourcePath> { Ok(ResourcePath::parse(format!("{SPOOL_PREFIX}{}", Uuid::new_v4().simple()))?) }
    /// Remove a block-1 spool file (decrypted export, re-encrypted import, 1.8
    /// object). Its data is always derivable from a source that still exists,
    /// so removing it even after an unknown job outcome loses nothing; unlike
    /// `PublicationSpool`, where the spool is the only copy.
    /// Decrypted bytes must not linger (У-45): a few retries for transient
    /// locks (Windows: another open handle), then cut the contents so nothing
    /// readable stays; an empty leftover is removed by the start sweep.
    pub(crate) fn drop_spool(&self, path: &ResourcePath) {
        for attempt in 0..3u32 {
            match self.app.delete_file(path) {
                Ok(()) => return,
                Err(error) if error.code == paranoic_core::ErrorCode::NotFound => return,
                Err(_) if attempt < 2 => std::thread::sleep(Duration::from_millis(50 << attempt)),
                Err(_) => {}
            }
        }
        let file = self.workspace_root.join(path.as_str());
        // Private 0700/owner-only folder and a random name; never follow a link (
        // the check and the open were two steps, so a link swapped in between was followed).
        // The open itself refuses a link, and the opened object must be a regular file.
        let mut options = std::fs::OpenOptions::new();
        options.write(true);
        #[cfg(unix)] { use std::os::unix::fs::OpenOptionsExt; options.custom_flags(nofollow_flag()); }
        // FILE_FLAG_OPEN_REPARSE_POINT: open a link itself, not its target (then refused below).
        #[cfg(windows)] { use std::os::windows::fs::OpenOptionsExt; options.custom_flags(0x0020_0000); }
        if let Ok(handle) = options.open(&file) {
            if handle.metadata().is_ok_and(|m| m.file_type().is_file()) {
                let _ = handle.set_len(0);
                let _ = handle.sync_all();
            }
        }
        let _ = self.app.delete_file(path);
    }
    fn register(&self, vault: ParanoicVault, epoch: u64) -> Result<String> {
        // Whole-vault rollback is detected against what this device has seen (§9).
        let vault = vault.with_anchor(Arc::new(FileAnchor::for_runtime(self)));
        let handle = Uuid::new_v4().to_string();
        let mut vaults = self.vaults.lock().map_err(lock_error)?;
        if self.secrets_epoch.load(Ordering::SeqCst) != epoch { return Err(BridgeError::Locked); }
        vaults.insert(handle.clone(), Arc::new(vault));
        Ok(handle)
    }
    fn vault_open_password(&self, root: NativeLocation, password: zeroize::Zeroizing<String>, key: Option<[u8; 32]>, header_hash: Option<&[u8; 32]>) -> Result<String> {
        let key = key.map(zeroize::Zeroizing::new);
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let root = root.core()?;
        let gate = crate::password_gate::PasswordGate::key("paranoic", &root.storage.0.to_string(), root.path.as_str());
        self.password_gate.admit(&gate)?;
        let mut device_secret = |vid: &[u8; 16]| self.derive_vault_device_secret(vid, false);
        let opened = ParanoicVault::open_with_kdf_policy_key_and_device(
            &self.core,
            root,
            password.as_bytes(),
            key.as_deref(),
            &mut device_secret,
            Some(kdf_read_min()),
            kdf_auto_max(),
            header_hash,
            &mut ok,
        )
        .map_err(vault_error);
        let vault = self.password_gate.settle(&gate, opened)?;
        self.register(vault, epoch)
    }
}

/// Outcome of creating a Paranoic vault: open handle + mandatory recovery key text when device-bound.
#[derive(Clone, Debug)]
pub struct NativeCreatedVault {
    pub handle: String,
    pub recovery_key: Option<String>,
}

/// Outcome of full master-key rotation (Re-key): optional verified source cleanup id,
/// mandatory recovery key when rotated vault is device-bound, and resulting device_bound state.
#[derive(Clone, Debug)]
pub struct NativeRotatedVault {
    pub cleanup_id: Option<String>,
    pub recovery_key: Option<String>,
    pub device_bound: bool,
}

impl NativeRuntime {
    /// Create a new encrypted folder `name` in `parent` and open it; returns a handle.
    pub fn vault_create(&self, parent: NativeLocation, name: String, password: String) -> Result<String> {
        self.vault_create_with_options(parent, name, password, None, None)
    }
    /// Create a new encrypted folder (v1 password-only when `key` is None, v2 key+password when `Some`).
    pub fn vault_create_with_key(&self, parent: NativeLocation, name: String, password: String, key: Option<[u8; 32]>) -> Result<String> {
        self.vault_create_with_options(parent, name, password, key, None)
    }
    /// Create a new encrypted folder with explicit key and Argon2id profile.
    pub fn vault_create_with_options(
        &self,
        parent: NativeLocation,
        name: String,
        password: String,
        key: Option<[u8; 32]>,
        kdf_profile: Option<KdfProfile>,
    ) -> Result<String> {
        Ok(self.vault_create_with_binding(parent, name, password, key, kdf_profile, false)?.handle)
    }
    /// Create a new encrypted folder with explicit key, Argon2id profile, and optional hardware device-binding.
    /// When `device_bind` is true, requires a hardware `VaultDeviceBinder` and returns the mandatory recovery key.
    pub fn vault_create_with_binding(
        &self,
        parent: NativeLocation,
        name: String,
        password: String,
        key: Option<[u8; 32]>,
        kdf_profile: Option<KdfProfile>,
        device_bind: bool,
    ) -> Result<NativeCreatedVault> {
        let password = zeroize::Zeroizing::new(password);
        let key = key.map(zeroize::Zeroizing::new);
        crate::types::require_new_password(&password)?;
        if device_bind && !self.vault_device_binding_available() {
            return Err(BridgeError::DeviceKey);
        }
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let parent = parent.core()?;
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        let mut device_fn = |vid: &[u8; 16]| {
            self.derive_vault_device_secret(vid, true)
                .ok_or(paranoic_crypto::CryptoError::KeyStore)
        };
        let (plan, vault, recovery) = ParanoicVault::plan_create_with_device(
            target,
            password.as_bytes(),
            key.as_deref(),
            if device_bind { Some(&mut device_fn) } else { None },
            kdf_for(kdf_profile),
            true,
            &mut ok,
        )
        .map_err(vault_error)?;
        self.run(&plan)?;
        let handle = self.register(vault, epoch)?;
        Ok(NativeCreatedVault {
            handle,
            recovery_key: recovery.map(|r| r.to_string()),
        })
    }
    pub fn vault_open(&self, root: NativeLocation, password: String) -> Result<String> {
        self.vault_open_password(root, zeroize::Zeroizing::new(password), None, None)
    }
    /// Inspect header mode (`requires_key`, `device_bound`) and high KDF cost without running Argon2id.
    pub fn vault_info(&self, root: NativeLocation) -> Result<crate::NativeVaultInfo> {
        let info = ParanoicVault::inspect_header_info(&self.core, &root.core()?, Some(kdf_read_min()), kdf_auto_max()).map_err(vault_error)?;
        Ok(crate::NativeVaultInfo {
            requires_key: info.requires_key,
            device_bound: info.device_bound,
            cost: info.cost.map(|cost| NativeVaultPasswordCost {
                memory_kib: cost.params.memory_kib, iterations: cost.params.iterations, lanes: cost.params.lanes,
                header_hash: blake3::Hash::from(cost.header_hash).to_hex().to_string(),
            }),
        })
    }
    /// The caller must display the exact cost and obtain manual approval for this header.
    pub fn vault_open_confirmed(&self, root: NativeLocation, password: String, header_hash: String) -> Result<String> {
        self.vault_open_with_key(root, password, None, Some(header_hash))
    }
    /// Open v1 (password-only) or v2 (key+password) vault with optional confirmed header hash.
    pub fn vault_open_with_key(&self, root: NativeLocation, password: String, key: Option<[u8; 32]>, header_hash: Option<String>) -> Result<String> {
        let password = zeroize::Zeroizing::new(password);
        let approved = match header_hash {
            Some(hex_str) => Some(blake3::Hash::from_hex(&hex_str).map_err(|_| BridgeError::Invalid)?),
            None => None,
        };
        self.vault_open_password(root, password, key, approved.as_ref().map(|h| h.as_bytes()))
    }
    /// Verify credentials and stash the 32-byte slot KEK inside process-local `bio_handoff`
    ///. Returns only an opaque one-shot UUID token to Dart; Kotlin
    /// retrieves and consumes the KEK directly via JNI inside `BiometricPrompt`.
    pub fn vault_prepare_bio_kek(
        &self,
        root: NativeLocation,
        password: String,
        key: Option<[u8; 32]>,
        header_hash: Option<String>,
    ) -> Result<String> {
        let password = zeroize::Zeroizing::new(password);
        let key = key.map(zeroize::Zeroizing::new);
        let approved = match header_hash {
            Some(hex_str) => Some(blake3::Hash::from_hex(&hex_str).map_err(|_| BridgeError::Invalid)?),
            None => None,
        };
        let root = root.core()?;
        let gate = crate::password_gate::PasswordGate::key("paranoic", &root.storage.0.to_string(), root.path.as_str());
        self.password_gate.admit(&gate)?;
        let mut device_secret = |vid: &[u8; 16]| self.derive_vault_device_secret(vid, false);
        let derived = ParanoicVault::derive_slot_kek_with_kdf_policy_key_and_device(
            &self.core,
            &root,
            password.as_bytes(),
            key.as_deref(),
            &mut device_secret,
            Some(kdf_read_min()),
            kdf_auto_max(),
            approved.as_ref().map(|h| h.as_bytes()),
            &mut ok,
        )
        .map_err(vault_error);
        let kek = self.password_gate.settle(&gate, derived)?;
        crate::bio_handoff::stash_bio_kek(kek).ok_or(BridgeError::Unavailable)
    }
    /// Open a Paranoic vault instantaneously using the one-shot token stashed via JNI by Kotlin
    /// `VaultBiometrics`. Raw KEK bytes never pass through Dart.
    pub fn vault_open_with_bio_token(&self, root: NativeLocation, token: String) -> Result<String> {
        let kek = crate::bio_handoff::take_bio_kek(&token).ok_or(BridgeError::Invalid)?;
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let root = root.core()?;
        let gate = crate::password_gate::PasswordGate::key("paranoic", &root.storage.0.to_string(), root.path.as_str());
        self.password_gate.admit(&gate)?;
        let opened = ParanoicVault::open_with_slot_kek(&self.core, root, &kek).map_err(vault_error);
        let vault = self.password_gate.settle(&gate, opened)?;
        self.register(vault, epoch)
    }
    /// Discard an unused biometric handoff token (e.g. when the prompt is cancelled).
    pub fn vault_discard_bio_token(&self, token: String) {
        crate::bio_handoff::discard_bio_kek(&token);
    }
    /// Open with the recovery key text shown when it was created (B11).
    pub fn vault_open_recovery(&self, root: NativeLocation, recovery: String) -> Result<String> {
        let recovery = zeroize::Zeroizing::new(recovery);
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let key = paranoic_formats::paranoic_v1::parse_recovery_text(&recovery).map_err(|_| BridgeError::Invalid)?;
        let root = root.core()?;
        // The same pause as the password: a recovery key is guessed no faster.
        let gate = crate::password_gate::PasswordGate::key("paranoic", &root.storage.0.to_string(), root.path.as_str());
        self.password_gate.admit(&gate)?;
        let opened = ParanoicVault::open_recovery(&self.core, root, &key).map_err(vault_error);
        let vault = self.password_gate.settle(&gate, opened)?;
        self.register(vault, epoch)
    }
    /// New password for an open encrypted folder (B11). `old_password` is
    /// checked against the stored header first. Two key derivations: call off
    /// the UI thread. Copies of the old header in cloud versions or backups
    /// still open with the old password.
    pub fn vault_change_password(&self, handle: String, old_password: String, new_password: String) -> Result<()> {
        let (old, new) = (zeroize::Zeroizing::new(old_password), zeroize::Zeroizing::new(new_password));
        crate::types::require_new_password(&new)?;
        let vault = self.vault(&handle)?;
        let device_secret = if vault.keys().device_bound {
            Some(zeroize::Zeroizing::new(
                self.derive_vault_device_secret(&vault.keys().vault_id, false)
                    .ok_or(BridgeError::DeviceKey)?,
            ))
        } else {
            None
        };
        let spool = Self::spool_path()?;
        let result = vault.plan_change_password_with_key_and_device(
            &self.core,
            old.as_bytes(),
            None,
            new.as_bytes(),
            None,
            device_secret.as_deref(),
            Some(kdf()),
            Spool { storage: self.app.as_ref(), path: &spool },
            &mut ok,
        )
        .map_err(vault_error)
        .and_then(|plan| self.run(&plan));
        self.drop_spool(&spool);
        result
    }
    /// Re-encrypt an unlocked Paranoic vault into a new folder. The source remains available
    /// under its current password. A completed destination can be opened as a separate vault.
    pub fn vault_rotate(&self, handle: String, parent: NativeLocation, name: String, new_password: String) -> Result<Option<String>> {
        self.vault_rotate_with_options(handle, parent, name, new_password, None, None)
    }
    /// Full master-key rotation (Re-key) with optional v2 32-byte key and Argon2id profile.
    /// Preserves hardware device-binding by default when the source vault is device-bound.
    pub fn vault_rotate_with_options(
        &self,
        handle: String,
        parent: NativeLocation,
        name: String,
        new_password: String,
        new_key: Option<[u8; 32]>,
        kdf_profile: Option<KdfProfile>,
    ) -> Result<Option<String>> {
        Ok(self.vault_rotate_with_binding(handle, parent, name, new_password, new_key, kdf_profile, None, false)?.cleanup_id)
    }
    /// Full master-key rotation (Re-key) preserving or explicitly setting hardware device-binding.
    /// When `device_bind` is `None`, inherits `source_vault.keys().device_bound`.
    /// Dropping either the 256-bit keyfile factor (`requires_key`) or hardware device-binding (`device_bound`)
    /// requires `allow_downgrade == true`; otherwise returns `BridgeError::Denied`.
    /// When target binding is `true`, fails immediately with `BridgeError::DeviceKey` if Keystore is unavailable,
    /// and returns the fresh mandatory recovery key for the rotated vault.
    #[allow(clippy::too_many_arguments)]
    pub fn vault_rotate_with_binding(
        &self,
        handle: String,
        parent: NativeLocation,
        name: String,
        new_password: String,
        new_key: Option<[u8; 32]>,
        kdf_profile: Option<KdfProfile>,
        device_bind: Option<bool>,
        allow_downgrade: bool,
    ) -> Result<NativeRotatedVault> {
        let password = zeroize::Zeroizing::new(new_password);
        let key = new_key.map(zeroize::Zeroizing::new);
        crate::types::require_new_password(&password)?;
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let vault = self.vault(&handle)?;
        let target_bind = device_bind.unwrap_or(vault.keys().device_bound);
        let removes_key = vault.keys().requires_key && key.is_none();
        let removes_binding = vault.keys().device_bound && !target_bind;
        if (removes_key || removes_binding) && !allow_downgrade {
            return Err(BridgeError::Denied);
        }
        if target_bind && !self.vault_device_binding_available() {
            return Err(BridgeError::DeviceKey);
        }
        let source_device_secret = if vault.keys().device_bound {
            self.derive_vault_device_secret(&vault.keys().vault_id, false).map(zeroize::Zeroizing::new)
        } else {
            None
        };
        let parent = parent.core()?;
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        let mut checkpoint = || {
            if self.secrets_epoch.load(Ordering::SeqCst) != epoch || self.still_open(&handle, &vault).is_err() {
                Err(paranoic_crypto::CryptoError::Cancelled)
            } else { Ok(()) }
        };
        let mut new_device_fn = |vid: &[u8; 16]| {
            self.derive_vault_device_secret(vid, true)
                .ok_or(paranoic_crypto::CryptoError::KeyStore)
        };
        let (fresh, operation, recovery) = vault.rotate_into_with_device_and_cleanup(
            &self.core,
            target,
            VaultSettings { password: password.as_bytes(), kdf: kdf_for(kdf_profile), padding: true },
            key.as_deref(),
            target_bind,
            source_device_secret.as_deref(),
            if target_bind { Some(&mut new_device_fn) } else { None },
            self.app.as_ref(),
            PLAN_TIMEOUT,
            &mut checkpoint,
        ).map_err(|error| {
            if paranoic_formats::paranoic_vault::is_rotation_password_reused(&error) { BridgeError::ReusedPassword }
            else if paranoic_formats::paranoic_vault::is_device_key_required(&error) { BridgeError::DeviceKey }
            else if error.code == paranoic_core::ErrorCode::Cancelled && checkpoint().is_err() { BridgeError::Locked }
            else { error.into() }
        })?;
        let bound = fresh.keys().device_bound;
        let recovery_key = recovery.map(|r| r.to_string());
        let Some(operation) = operation else {
            return Ok(NativeRotatedVault { cleanup_id: None, recovery_key, device_bound: bound });
        };
        let Ok(mut cleanup) = self.rotation_cleanup.lock() else {
            return Ok(NativeRotatedVault { cleanup_id: None, recovery_key, device_bound: bound });
        };
        if checkpoint().is_err() {
            return Ok(NativeRotatedVault { cleanup_id: None, recovery_key, device_bound: bound });
        }
        let id = Uuid::new_v4().to_string();
        *cleanup = Some(RotationCleanup { id: id.clone(), handle, operation });
        Ok(NativeRotatedVault { cleanup_id: Some(id), recovery_key, device_bound: bound })
    }
    pub fn vault_delete_rotated_source(&self, handle: String, cleanup_id: String) -> Result<()> {
        self.vault(&handle)?;
        let mut slot = self.rotation_cleanup.lock().map_err(lock_error)?;
        if !slot.as_ref().is_some_and(|cleanup| cleanup.handle == handle && cleanup.id == cleanup_id) {
            return Err(BridgeError::Changed);
        }
        let cleanup = slot.take().ok_or(BridgeError::Changed)?;
        drop(slot);
        let job = self.core.submit(cleanup.operation)?;
        finish(run_wait(&self.core, job.id)?, 1)?;
        self.vault_lock(handle)
    }
    /// Step 1: a new recovery key is prepared and shown, nothing is published. The
    /// current key keeps working until `vault_recovery_commit` succeeds.
    pub fn vault_recovery_prepare(&self, handle: String, password: String) -> Result<NativeRecoveryDraft> {
        let password = zeroize::Zeroizing::new(password);
        let vault = self.vault(&handle)?;
        let device_secret = if vault.keys().device_bound {
            Some(zeroize::Zeroizing::new(
                self.derive_vault_device_secret(&vault.keys().vault_id, false)
                    .ok_or(BridgeError::DeviceKey)?,
            ))
        } else {
            None
        };
        let spool = Self::spool_path()?;
        let prepared = vault.plan_set_recovery_with_key_and_device(
            &self.core,
            password.as_bytes(),
            None,
            device_secret.as_deref(),
            Spool { storage: self.app.as_ref(), path: &spool },
            &mut ok,
        )
        .map_err(vault_error);
        let (plan, text) = match prepared { Ok(value) => value, Err(error) => { self.drop_spool(&spool); return Err(error); } };
        let id = Uuid::new_v4().to_string();
        let shown = text.to_string();
        let ask = match paranoic_formats::paranoic_v1::recovery_challenge(3, &mut paranoic_formats::paranoic_v1::OsRandom) {
            Ok(ask) => ask,
            Err(_) => { self.drop_spool(&spool); return Err(BridgeError::Unavailable); }
        };
        let mut drafts = self.recovery_drafts.lock().map_err(lock_error)?;
        // One pending key per vault: a newer draft replaces an older one.
        let stale: Vec<RecoveryDraft> = { let (old, keep): (Vec<_>, Vec<_>) = std::mem::take(&mut *drafts).into_iter().partition(|d| d.handle == handle); *drafts = keep; old };
        let asked = ask.iter().map(|&i| i as u32).collect();
        drafts.push(RecoveryDraft { id: id.clone(), handle, plan, spool, text: zeroize::Zeroizing::new(shown.clone()), ask });
        drop(drafts);
        for draft in stale { self.drop_spool(&draft.spool); }
        Ok(NativeRecoveryDraft { id, text: shown, ask: asked })
    }
    /// Step 2: publish the prepared key only after the owner typed the requested groups
    /// back. `false`: the groups did not match, nothing changed, the draft stays.
    pub fn vault_recovery_commit(&self, id: String, indices: Vec<u32>, answers: Vec<String>) -> Result<bool> {
        let mut drafts = self.recovery_drafts.lock().map_err(lock_error)?;
        let position = drafts.iter().position(|d| d.id == id).ok_or(BridgeError::Locked)?;
        let indices: Vec<usize> = indices.into_iter().map(|i| i as usize).collect();
        // Only the groups drawn at prepare count, each once: a caller cannot pick its own.
        let (mut sent, mut asked) = (indices.clone(), drafts[position].ask.clone());
        sent.sort_unstable(); asked.sort_unstable();
        if sent != asked { return Ok(false); }
        let typed: Vec<&str> = answers.iter().map(String::as_str).collect();
        if !paranoic_formats::paranoic_v1::recovery_check(&drafts[position].text, &indices, &typed) { return Ok(false); }
        let draft = drafts.remove(position);
        drop(drafts);
        // The vault must still be open in this session.
        self.vault(&draft.handle)?;
        let result = self.run(&draft.plan);
        self.drop_spool(&draft.spool);
        result.map(|_| true)
    }
    /// Drop a prepared key that was never confirmed (the current key stays).
    pub fn vault_recovery_discard(&self, id: String) {
        let removed = self.recovery_drafts.lock().ok().and_then(|mut d| d.iter().position(|x| x.id == id).map(|p| d.remove(p)));
        if let Some(draft) = removed { self.drop_spool(&draft.spool); }
    }
    pub fn vault_lock(&self, handle: String) -> Result<()> {
        let stale: Vec<RecoveryDraft> = self.recovery_drafts.lock().map(|mut d| { let (old, keep): (Vec<_>, Vec<_>) = std::mem::take(&mut *d).into_iter().partition(|x| x.handle == handle); *d = keep; old }).unwrap_or_default();
        for draft in stale { self.drop_spool(&draft.spool); }
        if let Ok(mut cleanup) = self.rotation_cleanup.lock() {
            if cleanup.as_ref().is_some_and(|pending| pending.handle == handle) { cleanup.take(); }
        }
        crate::vault_io::forget_streams_of(&handle); self.forget_vault_pdf(Some(&handle)); self.vaults.lock().map_err(lock_error)?.remove(&handle); Ok(()) }
    pub fn vault_list(&self, handle: String, path: Vec<String>) -> Result<NativeVaultListing> {
        let vault = self.vault(&handle)?;
        let folder = vault.resolve(&self.core, &path)?;
        let listing = vault.list(&self.core, &folder)?;
        Ok(NativeVaultListing { damaged: listing.damaged as u64, entries: listing.entries.into_iter()
            .map(|e| NativeVaultEntry { name: e.name, folder: e.folder, size: e.size, modified_ms: e.modified_ms }).collect() })
    }
    /// Encrypt a file from any connected space into the folder at `path`.
    pub fn vault_add(&self, handle: String, path: Vec<String>, source: NativeLocation) -> Result<()> {
        let vault = self.vault(&handle)?;
        let folder = vault.resolve(&self.core, &path)?;
        let source = source.core()?;
        let mut input = self.core.open_read(&source)?;
        let meta = input.metadata()?;
        if meta.kind != paranoic_core::EntryKind::File { return Err(BridgeError::Unsupported); }
        let name = source.path.parent_and_name()?.1.to_owned();
        let spool = Self::spool_path()?;
        let prepared = vault.prepare_file(&folder, NewFile { name: &name, modified_ms: meta.modified_unix_ms.unwrap_or_else(now_ms), size: meta.bytes },
            &mut input, Spool { storage: self.app.as_ref(), path: &spool }, &mut |_| Ok(()));
        let result = prepared.map_err(BridgeError::from).and_then(|p| {
            if input.metadata()? != meta || self.core.metadata(&source)? != meta { return Err(BridgeError::Changed); }
            self.run_vault(&handle, &vault, vault.plan_add(&p), &spool)
        });
        self.drop_spool(&spool);
        result
    }
    /// Encrypt multiple files from connected spaces into `path` in bounded batches,
    /// streaming from disk under one manifest intent + settle per batch.
    pub fn vault_add_batch(&self, handle: String, path: Vec<String>, sources: Vec<NativeLocation>) -> Result<u64> {
        const BATCH_LIMIT: usize = 32;
        let vault = self.vault(&handle)?;
        let folder = vault.resolve(&self.core, &path)?;
        if sources.is_empty() { return Ok(0); }
        let mut total = 0u64;
        for src in &sources { total += self.core.metadata(&src.clone().core()?)?.bytes; }
        let work = self.begin_vault_work(&handle, total)?;
        let mut finished = 0u64;
        let mut added = 0u64;
        for chunk in sources.chunks(BATCH_LIMIT) {
            self.still_open(&handle, &vault)?;
            let mut spools: Vec<ResourcePath> = Vec::with_capacity(chunk.len());
            let mut prepared = Vec::with_capacity(chunk.len());
            let mut seen_names = std::collections::HashSet::with_capacity(chunk.len());
            let batch_result: Result<u64> = (|| {
                for src in chunk {
                    self.still_open(&handle, &vault)?;
                    let source = src.clone().core()?;
                    let mut input = self.core.open_read(&source)?;
                    let meta = input.metadata()?;
                    if meta.kind != paranoic_core::EntryKind::File { return Err(BridgeError::Unsupported); }
                    let name = source.path.parent_and_name()?.1.to_owned();
                    if !seen_names.insert(name.clone()) { return Err(BridgeError::Conflict); }
                    match vault.stat(&self.core, &folder, &name, EntryKind::File) {
                        Ok(_) => return Err(BridgeError::Conflict),
                        Err(e) if e.code == paranoic_core::ErrorCode::NotFound => {}
                        Err(e) => return Err(e.into()),
                    }
                    let spool = Self::spool_path()?;
                    spools.push(spool.clone());
                    let item = vault.prepare_file(
                        &folder,
                        NewFile { name: &name, modified_ms: meta.modified_unix_ms.unwrap_or_else(now_ms), size: meta.bytes },
                        &mut input,
                        Spool { storage: self.app.as_ref(), path: &spool },
                        &mut |bytes| {
                            work.advance(finished + bytes)?;
                            self.still_open(&handle, &vault).map_err(|_| paranoic_crypto::CryptoError::Cancelled)
                        },
                    ).map_err(|e| if e.code != paranoic_core::ErrorCode::Cancelled { BridgeError::from(e) }
                        else if work.stopped() { BridgeError::Cancelled } else { BridgeError::Locked })?;
                    finished += meta.bytes;
                    if input.metadata()? != meta || self.core.metadata(&source)? != meta {
                        return Err(BridgeError::Changed);
                    }
                    prepared.push(item);
                }
                let manifest_spool = Self::spool_path()?;
                self.run_vault(&handle, &vault, vault.plan_add_many(&prepared), &manifest_spool)?;
                Ok(prepared.len() as u64)
            })();
            for spool in &spools {
                self.drop_spool(spool);
            }
            added += batch_result?;
        }
        Ok(added)
    }
    /// Decrypt `name` (after full verification) into `target_parent` as a new file.
    /// Never writes plaintext to app staging, and cancels mid-stream on Quick Lock.
    pub fn vault_export(&self, handle: String, path: Vec<String>, name: String, target_parent: NativeLocation) -> Result<()> {
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let vault = self.vault(&handle)?;
        let folder = vault.resolve(&self.core, &path)?;
        let parent = target_parent.core()?;
        let target = Location { storage: parent.storage, path: parent.path.join(&name)? };
        let buffer = crate::spool::EphemeralPlaintextBuffer::new(Arc::clone(&self.app))?;
        let still_valid = || -> Result<()> {
            if self.secrets_epoch.load(Ordering::SeqCst) != epoch { return Err(BridgeError::Locked); }
            self.still_open(&handle, &vault)
        };
        vault.read_file(&self.core, &folder, &name, buffer.sink(), u64::MAX, &mut |_| {
            if self.secrets_epoch.load(Ordering::SeqCst) != epoch || self.still_open(&handle, &vault).is_err() {
                return Err(paranoic_crypto::CryptoError::Cancelled);
            }
            Ok(())
        }).map_err(|e| if e.code == paranoic_core::ErrorCode::Cancelled { BridgeError::Locked } else { BridgeError::from(e) })?;
        buffer.publish_to(&self.core, &target, still_valid)
    }
    pub fn vault_mkdir(&self, handle: String, path: Vec<String>, name: String) -> Result<()> {
        let vault = self.vault(&handle)?;
        let parent = vault.resolve(&self.core, &path)?;
        let spool = Self::spool_path()?;
        let result = vault.prepare_folder(&self.core, &parent, &name, now_ms(), Spool { storage: self.app.as_ref(), path: &spool })
            .map_err(BridgeError::from).and_then(|(_, plan)| self.run_vault(&handle, &vault, plan, &spool));
        self.drop_spool(&spool);
        result
    }
    /// Delete a file, or an empty folder.
    pub fn vault_delete(&self, handle: String, path: Vec<String>, name: String, folder: bool) -> Result<()> {
        let vault = self.vault(&handle)?;
        let parent = vault.resolve(&self.core, &path)?;
        let plan = if folder { vault.plan_delete_folder(&self.core, &parent, &name)? } else { vault.plan_delete_file(&self.core, &parent, &name)? };
        let spool = Self::spool_path()?;
        self.run_vault(&handle, &vault, plan, &spool)
    }
    pub fn vault_rename(&self, handle: String, path: Vec<String>, name: String, new_name: String, folder: bool) -> Result<()> {
        self.vault_move(handle, path.clone(), name, path, new_name, folder)
    }
    /// Move and/or rename within one open vault (never replaces). Contents are not decrypted.
    pub fn vault_move(&self, handle: String, path: Vec<String>, name: String, target: Vec<String>, new_name: String, folder: bool) -> Result<()> {
        let vault = self.vault(&handle)?;
        let parent = vault.resolve(&self.core, &path)?;
        let target = vault.resolve(&self.core, &target)?;
        let spool = Self::spool_path()?;
        let kind = if folder { EntryKind::Folder } else { EntryKind::File };
        let result = vault.prepare_rename(&self.core, EntryRef { folder: &parent, name: &name, kind },
            NewPlace { folder: &target, name: &new_name, modified_ms: now_ms() }, Spool { storage: self.app.as_ref(), path: &spool }, &mut |_| Ok(()))
            .map_err(BridgeError::from).and_then(|plan| self.run_vault(&handle, &vault, plan, &spool));
        self.drop_spool(&spool);
        result
    }
}

pub(crate) fn run_wait(core: &paranoic_core::Core, id: paranoic_core::JobId) -> Result<Vec<paranoic_core::JobRecord>> {
    // The time limit is for a job that stands still, not for a long one: a large file goes to a server for hours.
    let mut until = std::time::Instant::now() + PLAN_TIMEOUT;
    let mut seen = 0u64;
    let mut pause_ms = 1u64;
    loop {
        let job = core.job(id)?;
        if !matches!(job.state, JobState::Queued | JobState::Running) { return Ok(vec![job]); }
        if job.bytes_done != seen { seen = job.bytes_done; until = std::time::Instant::now() + PLAN_TIMEOUT; }
        if std::time::Instant::now() > until { return Err(BridgeError::Attention); }
        std::thread::sleep(Duration::from_millis(pause_ms));
        pause_ms = (pause_ms * 2).min(10);
    }
}

/// Plaintext goes only to a staged object in the app's private workspace and
/// is published there only after the vault verified the whole file.
pub(crate) struct StageSink(pub(crate) Option<Box<dyn paranoic_core::StagedWrite>>);
impl std::io::Write for StageSink {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> { self.0.as_mut().ok_or_else(|| std::io::Error::other("closed"))?.write(data) }
    fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
}
impl paranoic_crypto::StreamSink for StageSink {
    fn commit(mut self: Box<Self>) -> paranoic_crypto::Result<()> {
        self.0.take().ok_or(paranoic_crypto::CryptoError::Io)?.publish().map_err(|_| paranoic_crypto::CryptoError::Io)
    }
    /// A failed abort is reported, not hidden: the caller must not assume the
    /// staged plaintext is gone.
    fn abort(mut self: Box<Self>) -> paranoic_crypto::Result<()> {
        match self.0.take() {
            Some(stage) => stage.abort().map_err(|_| paranoic_crypto::CryptoError::CleanupFailed),
            None => Ok(()),
        }
    }
}


