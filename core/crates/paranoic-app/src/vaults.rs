//! Encrypted folders (Paranoic format): create, open, browse, add, export, organise.
//! An open vault is a handle; Quick Lock forgets every handle.

use crate::secret::password;
use crate::{App, AppError, EntryKind, JobPhase, Result, Spot};
use paranoic_bridge::{HostBytes, IncomingStream, VAULT_KIND_CRYPTOMATOR, VAULT_KIND_PARANOIC};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

/// The folder of the app's own place where its vaults live.
const HOME: &str = "Хранилища";
/// Reading a whole file into memory (preview, export) is capped.
const READ_LIMIT: u64 = 64 * 1024 * 1024;

/// Handles of Cryptomator vaults carry this prefix; `f:` marks open standalone `.paranoic` files;
/// the rest are Paranoic vaults.
const CM: &str = "c:";
const SF: &str = "f:";

/// The runtime's own handle of an open vault, without the format mark.
pub(crate) fn native_handle(handle: String) -> String { cm(&handle).unwrap_or(handle) }
fn cm(handle: &str) -> Option<String> { handle.strip_prefix(CM).map(str::to_owned) }
fn sf(handle: &str) -> Option<String> { handle.strip_prefix(SF).map(str::to_owned) }

fn optional_key(raw: Option<Vec<u8>>) -> Result<Option<[u8; 32]>> {
    let Some(bytes) = raw else { return Ok(None); };
    let bytes = zeroize::Zeroizing::new(bytes);
    let parsed = paranoic_bridge::NativeRuntime::parse_key_bytes(&bytes)?;
    Ok(Some(*parsed))
}

/// The format of an encrypted folder found in a place.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum VaultFormat { Paranoic, Cryptomator }

/// Argon2id memory profile for new Paranoic vaults and `.paranoic` files.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum KdfProfile { Standard, Strong }

impl From<KdfProfile> for paranoic_bridge::KdfProfile {
    fn from(value: KdfProfile) -> Self {
        match value {
            KdfProfile::Standard => Self::Standard,
            KdfProfile::Strong => Self::Strong,
        }
    }
}

/// An encrypted folder found by `vault_probe`: the folder itself or one of its subfolders.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FoundVault { pub root: Spot, pub name: String, pub format: VaultFormat }

/// Bytes handed over from the interface (a picked file), read once and wiped.
struct Bytes(Mutex<(zeroize::Zeroizing<Vec<u8>>, usize)>);
impl IncomingStream for Bytes {
    fn read(&self, max: u32) -> HostBytes {
        let Ok(mut state) = self.0.lock() else { return HostBytes { error: 3, data: Vec::new() } };
        let (data, at) = &mut *state;
        let end = (*at + max as usize).min(data.len());
        let chunk = data[*at..end].to_vec();
        *at = end;
        HostBytes { error: 0, data: chunk }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VaultEntry {
    pub name: String,
    pub folder: bool,
    pub size: u64,
    pub modified_ms: u64,
    /// True for Cryptomator files whose ciphertext ends on a 32 KiB chunk boundary (or is empty),
    /// where the format cannot prove whole trailing chunks were not removed.
    pub length_unconfirmed: bool,
}

/// `damaged` counts entries that failed their integrity check and are not shown.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VaultListing { pub entries: Vec<VaultEntry>, pub damaged: u64 }

/// A vault whose key derivation is unusually expensive: shown before spending memory and time on it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VaultCost { pub memory_kib: u32, pub iterations: u32, pub lanes: u32, pub header_hash: String }

/// A new recovery key, shown once; the owner confirms the groups named in `ask` before it is kept.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RecoveryDraft { pub id: String, pub text: String, pub ask: Vec<u32> }

/// A freshly generated 256-bit key card (`PRNKEY1:...`) with its QR module matrix (`size` × `size`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GeneratedKey { pub text: String, pub size: u32, pub modules: Vec<bool> }

/// Header inspection before spending KDF work (vaults and `.paranoic` standalone files).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VaultInfo { pub requires_key: bool, pub device_bound: bool, pub cost: Option<VaultCost> }

/// Result of creating a new vault: open handle + mandatory recovery key text when device-bound.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CreatedVault { pub handle: String, pub recovery_key: Option<String> }

/// Result of full master-key rotation (Re-key): verified cleanup id, mandatory recovery key when device-bound,
/// and resulting hardware device-binding state.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RotatedVault { pub cleanup_id: Option<String>, pub recovery_key: Option<String>, pub device_bound: bool }

/// Result of encrypting a standalone file into `<name>.paranoic`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct EncryptedFileResult { pub output_path: String, pub original_deleted: bool, pub bytes: u64 }

/// Handle (`f:<id>`) and decrypted metadata of an opened `.paranoic` file.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OpenedFile { pub handle: String, pub name: String, pub size: u64, pub modified_ms: u64 }

impl App {
    /// The app's own place and its vault folder, created on first use.
    fn vault_home(&self) -> Result<Spot> {
        let own = self.runtime.spaces()?.into_iter().find(|s| !s.detachable).ok_or(AppError::Unavailable)?;
        let root = Spot { place_id: own.id.clone(), path: String::new() };
        let exists = self.list(root.clone())?.entries.iter().any(|e| e.name == HOME && e.kind == EntryKind::Folder);
        if !exists {
            let job = self.create_folder(root, HOME.into(), App::new_request_id())?;
            self.wait(&job.id)?;
        }
        Ok(Spot { place_id: own.id, path: HOME.into() })
    }

    /// Waits up to ten seconds for a short job (a folder) to finish.
    fn wait(&self, id: &str) -> Result<()> {
        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            match self.job(id.to_owned())?.map(|j| j.phase) {
                Some(JobPhase::Done) => return Ok(()),
                Some(JobPhase::Queued | JobPhase::Running) | None if Instant::now() < deadline => std::thread::sleep(Duration::from_millis(30)),
                _ => return Err(AppError::Unavailable),
            }
        }
    }

    /// Names of the vaults in the app's own vault folder.
    pub fn vault_names(&self) -> Result<Vec<String>> {
        let home = self.vault_home()?;
        Ok(self.list(home)?.entries.into_iter().filter(|e| e.kind == EntryKind::Folder).map(|e| e.name).collect())
    }

    /// Creates (`create`) or opens a vault of the app's vault folder by name; returns the handle.
    pub fn vault_open_named(&self, name: String, password_bytes: Vec<u8>, create: bool) -> Result<String> {
        let home = self.vault_home()?;
        if create { return self.vault_create(home, name, password_bytes); }
        let root = Spot { place_id: home.place_id, path: format!("{}/{}", home.path, name) };
        // A Cryptomator vault copied into the catalog opens as well.
        let format = self.vault_probe(root.clone()).ok().and_then(|found| found.into_iter().find(|v| v.root == root)).map(|v| v.format)
            .unwrap_or(VaultFormat::Paranoic);
        self.vault_open_at(root, format, password_bytes)
    }

    /// Opens a vault of the app's vault folder with its recovery key and sets a new password at once.
    pub fn vault_recover_named(&self, name: String, recovery_bytes: Vec<u8>, new_password: Vec<u8>) -> Result<String> {
        let home = self.vault_home()?;
        self.vault_recover_at(Spot { place_id: home.place_id, path: format!("{}/{}", home.path, name) }, recovery_bytes, new_password)
    }

    /// Opens a Paranoic vault anywhere with its recovery key and sets a new password at once.
    pub fn vault_recover_at(&self, root: Spot, recovery_bytes: Vec<u8>, new_password: Vec<u8>) -> Result<String> {
        let recovery = password(recovery_bytes)?;
        let fresh = password(new_password)?;
        let handle = self.runtime.vault_open_recovery(root.into(), recovery.to_string())?;
        if let Err(e) = self.runtime.vault_reset_password(handle.clone(), recovery.to_string(), fresh.to_string()) {
            let _ = self.runtime.vault_lock(handle);
            return Err(e.into());
        }
        Ok(handle)
    }

    /// Encrypted folders at `folder` or among its subfolders (Paranoic and Cryptomator).
    pub fn vault_probe(&self, folder: Spot) -> Result<Vec<FoundVault>> {
        Ok(self.runtime.vault_probe(folder.into())?.vaults.into_iter().filter_map(|v| {
            let format = match v.kind { VAULT_KIND_PARANOIC => VaultFormat::Paranoic, VAULT_KIND_CRYPTOMATOR => VaultFormat::Cryptomator, _ => return None };
            let root: Spot = v.location.into();
            let name = if v.name.is_empty() { root.path.rsplit('/').next().unwrap_or_default().to_owned() } else { v.name };
            Some(FoundVault { root, name, format })
        }).collect())
    }

    /// Opens an encrypted folder anywhere in the places; Cryptomator handles are told apart by their prefix.
    pub fn vault_open_at(&self, root: Spot, format: VaultFormat, password_bytes: Vec<u8>) -> Result<String> {
        match format {
            VaultFormat::Paranoic => self.vault_open(root, password_bytes),
            VaultFormat::Cryptomator => Ok(format!("{CM}{}", self.runtime.cryptomator_open(root.into(), password(password_bytes)?.to_string())?)),
        }
    }

    /// Creates an encrypted folder `name` in any folder of the places.
    pub fn vault_create_at(&self, parent: Spot, name: String, format: VaultFormat, password_bytes: Vec<u8>) -> Result<String> {
        match format {
            VaultFormat::Paranoic => self.vault_create(parent, name, password_bytes),
            VaultFormat::Cryptomator =>
                Ok(format!("{CM}{}", self.runtime.cryptomator_create(parent.into(), name, password(password_bytes)?.to_string())?)),
        }
    }

    /// Encrypts bytes the owner picked straight into the vault; only ciphertext is ever written.
    pub fn vault_add_bytes(&self, handle: String, path: Vec<String>, name: String, data: Vec<u8>) -> Result<()> {
        if let Some(h) = cm(&handle) { return Ok(self.runtime.cryptomator_add_bytes(h, path, name, zeroize::Zeroizing::new(data))?); }
        let size = data.len() as u64;
        let stream = Arc::new(Bytes(Mutex::new((zeroize::Zeroizing::new(data), 0))));
        self.runtime.vault_add_stream(handle, path, name, size, None, stream)?;
        Ok(())
    }

    /// A whole file of the vault (or open `.paranoic` file) in memory (preview, export); larger files are refused.
    /// Assembles in a `Zeroizing` buffer so errors wipe partial plaintext, and rejects
    /// short reads (`out.len() != stream.size`) as `AppError::Damaged` instead of silent truncation.
    pub fn vault_read(&self, handle: String, path: Vec<String>, name: String) -> Result<Vec<u8>> {
        let stream = if let Some(h) = sf(&handle) {
            self.runtime.single_file_stream_open(h)?
        } else if let Some(h) = cm(&handle) {
            self.runtime.cryptomator_stream_open(h, path, name)?
        } else {
            self.runtime.vault_stream_open(handle, path, name)?
        };
        let result = (|| {
            if stream.size > READ_LIMIT { return Err(AppError::Limit); }
            let mut out = zeroize::Zeroizing::new(Vec::with_capacity(stream.size as usize));
            while (out.len() as u64) < stream.size {
                let chunk = zeroize::Zeroizing::new(
                    self.runtime.vault_stream_read(stream.id.clone(), out.len() as u64, 1 << 20)?,
                );
                if chunk.is_empty() {
                    return Err(AppError::Damaged);
                }
                if (out.len() as u64).saturating_add(chunk.len() as u64) > stream.size {
                    return Err(AppError::Damaged);
                }
                out.extend_from_slice(&chunk);
            }
            if out.len() as u64 != stream.size {
                return Err(AppError::Damaged);
            }
            Ok(std::mem::take(&mut *out))
        })();
        self.runtime.vault_stream_close(stream.id);
        result
    }

    /// Opens a text/Markdown file directly inside an open Paranoic or Cryptomator vault in memory
    /// (≤ 16 MiB) with an optimistic ciphertext version token for safe in-vault editing.
    pub fn vault_text_open(&self, handle: String, path: Vec<String>, name: String) -> Result<crate::TextFile> {
        let doc = if let Some(h) = cm(&handle) {
            self.runtime.cryptomator_text_open(h, path, name)?
        } else {
            self.runtime.vault_text_open(handle, path, name)?
        };
        Ok(crate::TextFile { text: doc.text, version: doc.version_token })
    }

    /// Saves edited text directly over the exact encrypted object identified by `version_token`
    /// inside an open Paranoic or Cryptomator vault (never writes plaintext outside the vault).
    /// Returns the new version token for subsequent saves.
    pub fn vault_text_save(&self, handle: String, path: Vec<String>, name: String, version_token: String, text: String) -> Result<String> {
        if let Some(h) = cm(&handle) {
            Ok(self.runtime.cryptomator_text_save(h, path, name, version_token, text)?)
        } else {
            Ok(self.runtime.vault_text_save(handle, path, name, version_token, text)?)
        }
    }

    /// Creates a vault folder `name` in `parent` and returns the open handle.
    pub fn vault_create(&self, parent: Spot, name: String, password_bytes: Vec<u8>) -> Result<String> {
        Ok(self.runtime.vault_create(parent.into(), name, password(password_bytes)?.to_string())?)
    }

    /// Inspects header mode (`requires_key`, `device_bound`) and high KDF cost without running Argon2id.
    pub fn vault_info(&self, root: Spot) -> Result<VaultInfo> {
        let info = self.runtime.vault_info(root.into())?;
        Ok(VaultInfo {
            requires_key: info.requires_key,
            device_bound: info.device_bound,
            cost: info.cost.map(|c| VaultCost { memory_kib: c.memory_kib, iterations: c.iterations, lanes: c.lanes, header_hash: c.header_hash }),
        })
    }

    /// Whether this device provides hardware-backed vault device-binding (Android Keystore StrongBox/TEE).
    pub fn vault_device_binding_available(&self) -> bool {
        self.runtime.vault_device_binding_available()
    }

    /// Asks before opening a vault with unusually expensive parameters; `None` opens normally.
    pub fn vault_cost(&self, root: Spot) -> Result<Option<VaultCost>> {
        Ok(self.vault_info(root)?.cost)
    }

    pub fn vault_open(&self, root: Spot, password_bytes: Vec<u8>) -> Result<String> {
        Ok(self.runtime.vault_open(root.into(), password(password_bytes)?.to_string())?)
    }

    /// Opens after the owner confirmed the expensive parameters shown by `vault_cost`.
    pub fn vault_open_confirmed(&self, root: Spot, password_bytes: Vec<u8>, header_hash: String) -> Result<String> {
        Ok(self.runtime.vault_open_confirmed(root.into(), password(password_bytes)?.to_string(), header_hash)?)
    }

    /// Creates a Paranoic (v1 password-only or v2 key+password) or Cryptomator vault in `parent`
    /// (or the app's own «Хранилища» folder when `parent` is `None`).
    pub fn vault_create_with_key(
        &self,
        parent: Option<Spot>,
        name: String,
        format: VaultFormat,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
    ) -> Result<String> {
        Ok(self.vault_create_with_binding(parent, name, format, password_bytes, key_bytes, None, false)?.handle)
    }

    /// Creates a Paranoic or Cryptomator vault with an explicit Argon2id profile.
    pub fn vault_create_with_profile(
        &self,
        parent: Option<Spot>,
        name: String,
        format: VaultFormat,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        kdf_profile: Option<KdfProfile>,
    ) -> Result<String> {
        Ok(self.vault_create_with_binding(parent, name, format, password_bytes, key_bytes, kdf_profile, false)?.handle)
    }

    /// Creates a Paranoic or Cryptomator vault with explicit Argon2id profile and optional hardware device-binding.
    /// When `device_bind` is true, returns the mandatory recovery key to show and save immediately.
    #[allow(clippy::too_many_arguments)]
    pub fn vault_create_with_binding(
        &self,
        parent: Option<Spot>,
        name: String,
        format: VaultFormat,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        kdf_profile: Option<KdfProfile>,
        device_bind: bool,
    ) -> Result<CreatedVault> {
        let parent = match parent {
            Some(spot) => spot,
            None => self.vault_home()?,
        };
        let key = optional_key(key_bytes)?;
        match format {
            VaultFormat::Paranoic => {
                let created = self.runtime.vault_create_with_binding(
                    parent.into(),
                    name,
                    password(password_bytes)?.to_string(),
                    key,
                    kdf_profile.map(Into::into),
                    device_bind,
                )?;
                Ok(CreatedVault {
                    handle: created.handle,
                    recovery_key: created.recovery_key,
                })
            }
            VaultFormat::Cryptomator => {
                if key.is_some() || device_bind { return Err(AppError::Unsupported); }
                let handle = format!("{CM}{}", self.runtime.cryptomator_create(parent.into(), name, password(password_bytes)?.to_string())?);
                Ok(CreatedVault { handle, recovery_key: None })
            }
        }
    }

    /// Opens a Paranoic (v1 or v2 key+password) or Cryptomator vault with optional key and confirmed header hash.
    pub fn vault_open_with_key(
        &self,
        root: Spot,
        format: VaultFormat,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        header_hash: Option<String>,
    ) -> Result<String> {
        let key = optional_key(key_bytes)?;
        match format {
            VaultFormat::Paranoic => Ok(self.runtime.vault_open_with_key(
                root.into(),
                password(password_bytes)?.to_string(),
                key,
                header_hash,
            )?),
            VaultFormat::Cryptomator => {
                if key.is_some() { return Err(AppError::Unsupported); }
                Ok(format!("{CM}{}", self.runtime.cryptomator_open(root.into(), password(password_bytes)?.to_string())?))
            }
        }
    }

    /// Verifies credentials for a Paranoic vault and stashes its 32-byte slot KEK inside Rust's
    /// process-local handoff map. Returns only an opaque one-shot token;
    /// Dart never sees raw KEK bytes.
    pub fn vault_prepare_bio_kek(
        &self,
        root: Spot,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        header_hash: Option<String>,
    ) -> Result<String> {
        let key = optional_key(key_bytes)?;
        Ok(self.runtime.vault_prepare_bio_kek(
            root.into(),
            password(password_bytes)?.to_string(),
            key,
            header_hash,
        )?)
    }

    /// Opens a Paranoic vault instantaneously using the one-shot token stashed via JNI by Kotlin.
    pub fn vault_open_with_bio_token(&self, root: Spot, token: String) -> Result<String> {
        Ok(self.runtime.vault_open_with_bio_token(root.into(), token)?)
    }

    /// Discards an unused biometric handoff token.
    pub fn vault_discard_bio_token(&self, token: String) {
        self.runtime.vault_discard_bio_token(token);
    }

    /// Generates a fresh 256-bit key card (`PRNKEY1:...`) and its QR module matrix.
    pub fn key_generate(&self) -> Result<GeneratedKey> {
        let k = self.runtime.key_generate()?;
        Ok(GeneratedKey { text: k.text, size: k.qr_size, modules: k.qr.into_iter().map(|m| m != 0).collect() })
    }

    /// Validates whether `raw` (UTF-8 `PRNKEY1:...` from a `.key` file or QR card) is a valid key.
    pub fn key_validate(&self, raw: Vec<u8>) -> bool {
        let raw = zeroize::Zeroizing::new(raw);
        paranoic_bridge::NativeRuntime::parse_key_bytes(&raw).is_ok()
    }

    /// Generates a high-entropy secret from OS CSPRNG (7-word Diceware passphrase or 20-char mixed password).
    pub fn generate_secret(&self, passphrase: bool) -> Result<String> {
        Ok(self.runtime.generate_secret(passphrase)?)
    }

    /// Inspects a standalone `.paranoic` file header (mode + high KDF cost) without running Argon2id.
    pub fn file_info(&self, at: Spot) -> Result<VaultInfo> {
        let info = self.runtime.single_file_info(at.into())?;
        Ok(VaultInfo {
            requires_key: info.requires_key,
            device_bound: info.device_bound,
            cost: info.cost.map(|c| VaultCost { memory_kib: c.memory_kib, iterations: c.iterations, lanes: c.lanes, header_hash: c.header_hash }),
        })
    }

    /// Encrypts a standalone file into `<name>.paranoic`, verifies the published copy, and removes the
    /// original only if `delete_original` is true and full verification passed.
    pub fn file_encrypt(
        &self,
        source: Spot,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        delete_original: bool,
    ) -> Result<EncryptedFileResult> {
        self.file_encrypt_with_profile(source, password_bytes, key_bytes, delete_original, None)
    }

    /// Encrypts a standalone file into `.paranoic` with an explicit Argon2id profile
    /// (hides the external filename as `pnc-<16hex>.paranoic` by default).
    pub fn file_encrypt_with_profile(
        &self,
        source: Spot,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        delete_original: bool,
        kdf_profile: Option<KdfProfile>,
    ) -> Result<EncryptedFileResult> {
        self.file_encrypt_with_options(source, password_bytes, key_bytes, delete_original, kdf_profile, true)
    }

    /// Encrypts a standalone file into `.paranoic` with explicit Argon2id profile and optional external filename hiding.
    pub fn file_encrypt_with_options(
        &self,
        source: Spot,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        delete_original: bool,
        kdf_profile: Option<KdfProfile>,
        hide_name: bool,
    ) -> Result<EncryptedFileResult> {
        let key = optional_key(key_bytes)?;
        let res = self.runtime.single_file_encrypt_with_options(
            source.into(),
            password(password_bytes)?.to_string(),
            key,
            delete_original,
            App::new_request_id(),
            kdf_profile.map(Into::into),
            hide_name,
        )?;
        self.publish_jobs();
        Ok(EncryptedFileResult {
            output_path: res.output_path,
            original_deleted: res.original_deleted,
            bytes: res.bytes,
        })
    }

    /// Opens a standalone `.paranoic` file in memory; returned handle carries the `f:` prefix so
    /// `vault_read`, `vault_stream_open_for`, `vault_image_png`, `vault_pdf_*`, `vault_office_open`,
    /// `archive_list` and `vault_lock` work identically without touching disk.
    pub fn file_open(
        &self,
        at: Spot,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        header_hash: Option<String>,
    ) -> Result<OpenedFile> {
        let key = optional_key(key_bytes)?;
        let opened = self.runtime.single_file_open(
            at.into(),
            password(password_bytes)?.to_string(),
            key,
            header_hash,
        )?;
        Ok(OpenedFile {
            handle: format!("{SF}{}", opened.handle),
            name: opened.name,
            size: opened.size,
            modified_ms: opened.modified_ms,
        })
    }

    /// Exports an unlocked `.paranoic` file (`f:<id>`) as a decrypted copy into `target_parent`.
    pub fn file_export(&self, handle: String, target_parent: Spot, name: Option<String>) -> Result<()> {
        let Some(h) = sf(&handle) else { return Err(AppError::Invalid); };
        Ok(self.runtime.single_file_export(h, target_parent.into(), name)?)
    }

    pub fn vault_lock(&self, handle: String) -> Result<()> {
        if let Some(h) = sf(&handle) {
            self.runtime.single_file_lock(h);
            return Ok(());
        }
        match cm(&handle) { Some(h) => Ok(self.runtime.cryptomator_lock(h)?), None => Ok(self.runtime.vault_lock(handle)?) }
    }

    pub fn vault_list(&self, handle: String, path: Vec<String>) -> Result<VaultListing> {
        if let Some(h) = cm(&handle) {
            let l = self.runtime.cryptomator_list(h, path)?;
            return Ok(VaultListing {
                entries: l.entries.into_iter().map(|e| VaultEntry {
                    name: e.name,
                    folder: e.folder,
                    size: e.size,
                    modified_ms: 0,
                    length_unconfirmed: e.length_unconfirmed,
                }).collect(),
                damaged: l.ignored,
            });
        }
        let l = self.runtime.vault_list(handle, path)?;
        Ok(VaultListing {
            entries: l.entries.into_iter().map(|e| VaultEntry {
                name: e.name,
                folder: e.folder,
                size: e.size,
                modified_ms: e.modified_ms,
                length_unconfirmed: false,
            }).collect(),
            damaged: l.damaged,
        })
    }

    /// Encrypts a file from a place into the vault folder `path`.
    pub fn vault_add(&self, handle: String, path: Vec<String>, source: Spot) -> Result<()> {
        match cm(&handle) {
            Some(h) => Ok(self.runtime.cryptomator_add(h, path, source.into())?),
            None => Ok(self.runtime.vault_add(handle, path, source.into())?),
        }
    }

    /// Streams multiple files from connected places into an open vault in bounded batches
    /// One manifest intent + settle per batch for Paranoic; streaming for Cryptomator).
    pub fn vault_add_batch(&self, handle: String, path: Vec<String>, sources: Vec<Spot>) -> Result<u64> {
        if sf(&handle).is_some() { return Err(AppError::Unsupported); }
        if let Some(h) = cm(&handle) {
            let mut added = 0u64;
            for source in sources {
                self.runtime.cryptomator_add(h.clone(), path.clone(), source.into())?;
                added += 1;
            }
            return Ok(added);
        }
        let native = sources.into_iter().map(Into::into).collect();
        Ok(self.runtime.vault_add_batch(handle, path, native)?)
    }

    /// Bytes done and expected of the batch being added to an open vault; `None` when none is running.
    pub fn vault_work(&self, handle: String) -> Option<(u64, u64)> {
        self.runtime.vault_work(&native_handle(handle))
    }

    /// Stops that batch: files already added stay, an unfinished one leaves nothing.
    pub fn vault_work_stop(&self, handle: String) { self.runtime.vault_work_stop(&native_handle(handle)); }

    /// Decrypts a file out of the vault into a place: an explicit action, never automatic.
    pub fn vault_export(&self, handle: String, path: Vec<String>, name: String, target_parent: Spot) -> Result<()> {
        match cm(&handle) {
            Some(h) => Ok(self.runtime.cryptomator_export(h, path, name, target_parent.into())?),
            None => Ok(self.runtime.vault_export(handle, path, name, target_parent.into())?),
        }
    }

    /// Streams a file from an open vault straight into a standalone `.paranoic` file in `target_parent`
    /// without writing plaintext to disk.
    pub fn vault_export_encrypted(
        &self,
        handle: String,
        path: Vec<String>,
        name: String,
        target_parent: Spot,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
    ) -> Result<EncryptedFileResult> {
        self.vault_export_encrypted_with_profile(handle, path, name, target_parent, password_bytes, key_bytes, None)
    }

    /// Streams a file from an open vault straight into `.paranoic` with an explicit Argon2id profile.
    #[allow(clippy::too_many_arguments)]
    pub fn vault_export_encrypted_with_profile(
        &self,
        handle: String,
        path: Vec<String>,
        name: String,
        target_parent: Spot,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        kdf_profile: Option<KdfProfile>,
    ) -> Result<EncryptedFileResult> {
        self.vault_export_encrypted_with_options(handle, path, name, target_parent, password_bytes, key_bytes, kdf_profile, false)
    }

    /// Streams a file from an open vault straight into `.paranoic` with explicit Argon2id profile and optional filename hiding.
    #[allow(clippy::too_many_arguments)]
    pub fn vault_export_encrypted_with_options(
        &self,
        handle: String,
        path: Vec<String>,
        name: String,
        target_parent: Spot,
        password_bytes: Vec<u8>,
        key_bytes: Option<Vec<u8>>,
        kdf_profile: Option<KdfProfile>,
        hide_name: bool,
    ) -> Result<EncryptedFileResult> {
        let pwd = password(password_bytes)?;
        let parsed_key = match key_bytes {
            Some(raw) if !raw.is_empty() => {
                let raw = zeroize::Zeroizing::new(raw);
                Some(*paranoic_bridge::NativeRuntime::parse_key_bytes(&raw)?)
            }
            _ => None,
        };
        let (inner_handle, is_cm) = match cm(&handle) {
            Some(h) => (h, true),
            None => (handle, false),
        };
        let res = self.runtime.vault_export_encrypted_with_options(
            inner_handle,
            is_cm,
            path,
            name,
            target_parent.into(),
            pwd.to_string(),
            parsed_key,
            kdf_profile.map(Into::into),
            hide_name,
        )?;
        Ok(EncryptedFileResult {
            output_path: res.output_path,
            original_deleted: res.original_deleted,
            bytes: res.bytes,
        })
    }

    pub fn vault_mkdir(&self, handle: String, path: Vec<String>, name: String) -> Result<()> {
        match cm(&handle) {
            Some(h) => Ok(self.runtime.cryptomator_mkdir(h, path, name)?),
            None => Ok(self.runtime.vault_mkdir(handle, path, name)?),
        }
    }

    pub fn vault_delete(&self, handle: String, path: Vec<String>, name: String, folder: bool) -> Result<()> {
        match cm(&handle) {
            Some(h) => Ok(self.runtime.cryptomator_delete(h, path, name)?),
            None => Ok(self.runtime.vault_delete(handle, path, name, folder)?),
        }
    }

    pub fn vault_rename(&self, handle: String, path: Vec<String>, name: String, new_name: String, folder: bool) -> Result<()> {
        match cm(&handle) {
            Some(h) => Ok(self.runtime.cryptomator_rename(h, path, name, new_name)?),
            None => Ok(self.runtime.vault_rename(handle, path, name, new_name, folder)?),
        }
    }

    /// Moves an entry into another folder of the same open vault, under its own name.
    pub fn vault_move(&self, handle: String, path: Vec<String>, name: String, target: Vec<String>, folder: bool) -> Result<()> {
        if sf(&handle).is_some() || path == target { return Err(AppError::Unsupported); }
        match cm(&handle) {
            Some(h) => Ok(self.runtime.cryptomator_move(h, path, name.clone(), target, name)?),
            None => Ok(self.runtime.vault_move(handle, path, name.clone(), target, name, folder)?),
        }
    }

    pub fn vault_change_password(&self, handle: String, old: Vec<u8>, new: Vec<u8>) -> Result<()> {
        let (old, new) = (password(old)?, password(new)?);
        match cm(&handle) {
            Some(h) => Ok(self.runtime.cryptomator_change_password(h, old.to_string(), new.to_string())?),
            None => Ok(self.runtime.vault_change_password(handle, old.to_string(), new.to_string())?),
        }
    }

    pub fn vault_recovery_prepare(&self, handle: String, password_bytes: Vec<u8>) -> Result<RecoveryDraft> {
        if cm(&handle).is_some() { return Err(AppError::Unsupported); }
        let d = self.runtime.vault_recovery_prepare(handle, password(password_bytes)?.to_string())?;
        Ok(RecoveryDraft { id: d.id, text: d.text, ask: d.ask })
    }

    /// Keeps the recovery key once the asked groups match; `false` means they did not match.
    pub fn vault_recovery_commit(&self, id: String, indices: Vec<u32>, answers: Vec<String>) -> Result<bool> {
        Ok(self.runtime.vault_recovery_commit(id, indices, answers)?)
    }

    pub fn vault_recovery_discard(&self, id: String) { self.runtime.vault_recovery_discard(id); }

    /// Full master-key rotation (Re-key): re-encrypts every file of an open Paranoic vault into
    /// a new folder with fresh master key, per-file keys, credentials, and Argon2id profile.
    /// Preserves hardware device-binding by default; returns an optional `cleanup_id`.
    pub fn vault_rotate(
        &self,
        handle: String,
        parent: Option<Spot>,
        name: String,
        new_password_bytes: Vec<u8>,
        new_key_bytes: Option<Vec<u8>>,
        kdf_profile: Option<KdfProfile>,
    ) -> Result<Option<String>> {
        Ok(self.vault_rotate_with_binding(handle, parent, name, new_password_bytes, new_key_bytes, kdf_profile, None, false)?.cleanup_id)
    }

    /// Full master-key rotation (Re-key) preserving or explicitly setting hardware device-binding.
    /// When `device_bind` is `None`, inherits the source vault's `device_bound` flag; when bound, issues a fresh
    /// mandatory recovery key and refuses immediately if hardware Keystore is unavailable.
    /// Dropping keyfile or hardware device-binding requires `allow_downgrade == true`.
    #[allow(clippy::too_many_arguments)]
    pub fn vault_rotate_with_binding(
        &self,
        handle: String,
        parent: Option<Spot>,
        name: String,
        new_password_bytes: Vec<u8>,
        new_key_bytes: Option<Vec<u8>>,
        kdf_profile: Option<KdfProfile>,
        device_bind: Option<bool>,
        allow_downgrade: bool,
    ) -> Result<RotatedVault> {
        if cm(&handle).is_some() || sf(&handle).is_some() {
            return Err(AppError::Unsupported);
        }
        let parent = match parent {
            Some(spot) => spot,
            None => self.vault_home()?,
        };
        let key = optional_key(new_key_bytes)?;
        let pwd = password(new_password_bytes)?;
        let rotated = self.runtime.vault_rotate_with_binding(
            handle,
            parent.into(),
            name,
            pwd.to_string(),
            key,
            kdf_profile.map(Into::into),
            device_bind,
            allow_downgrade,
        )?;
        Ok(RotatedVault {
            cleanup_id: rotated.cleanup_id,
            recovery_key: rotated.recovery_key,
            device_bound: rotated.device_bound,
        })
    }

    /// Explicitly deletes the old source folder after a verified `vault_rotate` and locks its handle.
    pub fn vault_delete_rotated_source(&self, handle: String, cleanup_id: String) -> Result<()> {
        if cm(&handle).is_some() || sf(&handle).is_some() {
            return Err(AppError::Unsupported);
        }
        Ok(self.runtime.vault_delete_rotated_source(handle, cleanup_id)?)
    }

    /// True when the local rollback anchors file is damaged or missing after previously being established.
    pub fn vault_anchors_damaged(&self) -> bool {
        self.runtime.vault_anchors_damaged()
    }

    /// Explicit owner acknowledgement to re-establish local rollback anchor trust after damage/loss.
    pub fn vault_anchors_reset(&self) -> Result<()> {
        Ok(self.runtime.vault_anchors_reset()?)
    }
}
