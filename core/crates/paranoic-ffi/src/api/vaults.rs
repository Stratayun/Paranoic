//! Encrypted folders. An open vault is a handle string; `lock_all` forgets every handle.

use super::app::app;
use super::model::{Result, Spot};
pub use paranoic_app::{
    CreatedVault, EncryptedFileResult, GeneratedKey, KdfProfile, OpenedFile, RecoveryDraft, RotatedVault, VaultCost, VaultEntry, VaultFormat, VaultInfo, VaultListing,
};

pub fn vault_cost(root: Spot) -> Result<Option<VaultCost>> { Ok(app()?.vault_cost(root.into())?) }
pub fn vault_info(root: Spot) -> Result<VaultInfo> { Ok(app()?.vault_info(root.into())?) }
pub fn vault_device_binding_available() -> Result<bool> { Ok(app()?.vault_device_binding_available()) }
pub fn vault_open_confirmed(root: Spot, password: Vec<u8>, header_hash: String) -> Result<String> {
    Ok(app()?.vault_open_confirmed(root.into(), password, header_hash)?)
}
pub fn vault_create_with_key(
    parent: Option<Spot>,
    name: String,
    format: VaultFormat,
    password: Vec<u8>,
    key: Option<Vec<u8>>,
    kdf: Option<KdfProfile>,
    device_bind: bool,
) -> Result<CreatedVault> {
    Ok(app()?.vault_create_with_binding(parent.map(Into::into), name, format, password, key, kdf, device_bind)?)
}
pub fn vault_open_with_key(
    root: Spot,
    format: VaultFormat,
    password: Vec<u8>,
    key: Option<Vec<u8>>,
    header_hash: Option<String>,
) -> Result<String> {
    Ok(app()?.vault_open_with_key(root.into(), format, password, key, header_hash)?)
}
pub fn vault_prepare_bio_kek(
    root: Spot,
    password: Vec<u8>,
    key: Option<Vec<u8>>,
    header_hash: Option<String>,
) -> Result<String> {
    Ok(app()?.vault_prepare_bio_kek(root.into(), password, key, header_hash)?)
}
pub fn vault_open_with_bio_token(root: Spot, token: String) -> Result<String> {
    Ok(app()?.vault_open_with_bio_token(root.into(), token)?)
}
pub fn vault_discard_bio_token(token: String) -> Result<()> {
    app()?.vault_discard_bio_token(token);
    Ok(())
}
pub fn key_generate() -> Result<GeneratedKey> { Ok(app()?.key_generate()?) }
pub fn key_validate(raw: Vec<u8>) -> Result<bool> { Ok(app()?.key_validate(raw)) }
pub fn generate_secret(passphrase: bool) -> Result<String> { Ok(app()?.generate_secret(passphrase)?) }
pub fn file_info(at: Spot) -> Result<VaultInfo> { Ok(app()?.file_info(at.into())?) }
pub fn file_encrypt(
    source: Spot,
    password: Vec<u8>,
    key: Option<Vec<u8>>,
    delete_original: bool,
    kdf: Option<KdfProfile>,
    hide_name: bool,
) -> Result<EncryptedFileResult> {
    Ok(app()?.file_encrypt_with_options(source.into(), password, key, delete_original, kdf, hide_name)?)
}
pub fn file_open(at: Spot, password: Vec<u8>, key: Option<Vec<u8>>, header_hash: Option<String>) -> Result<OpenedFile> {
    Ok(app()?.file_open(at.into(), password, key, header_hash)?)
}
pub fn file_export(handle: String, target_parent: Spot, name: Option<String>) -> Result<()> {
    Ok(app()?.file_export(handle, target_parent.into(), name)?)
}
pub fn vault_recover_named(name: String, recovery: Vec<u8>, new_password: Vec<u8>) -> Result<String> {
    Ok(app()?.vault_recover_named(name, recovery, new_password)?)
}
pub fn vault_lock(handle: String) -> Result<()> { Ok(app()?.vault_lock(handle)?) }
pub fn vault_list(handle: String, path: Vec<String>) -> Result<VaultListing> { Ok(app()?.vault_list(handle, path)?) }
pub fn vault_add(handle: String, path: Vec<String>, source: Spot) -> Result<()> { Ok(app()?.vault_add(handle, path, source.into())?) }
pub fn vault_add_batch(handle: String, path: Vec<String>, sources: Vec<Spot>) -> Result<u64> {
    Ok(app()?.vault_add_batch(handle, path, sources.into_iter().map(Into::into).collect())?)
}
/// Bytes done and expected of the batch being added to an open vault; `None` when none is running.
pub fn vault_work(handle: String) -> Result<Option<(u64, u64)>> { Ok(app()?.vault_work(handle)) }
pub fn vault_work_stop(handle: String) -> Result<()> { app()?.vault_work_stop(handle); Ok(()) }
pub fn vault_export(handle: String, path: Vec<String>, name: String, target_parent: Spot) -> Result<()> {
    Ok(app()?.vault_export(handle, path, name, target_parent.into())?)
}
pub fn vault_mkdir(handle: String, path: Vec<String>, name: String) -> Result<()> { Ok(app()?.vault_mkdir(handle, path, name)?) }
pub fn vault_delete(handle: String, path: Vec<String>, name: String, folder: bool) -> Result<()> {
    Ok(app()?.vault_delete(handle, path, name, folder)?)
}
pub fn vault_rename(handle: String, path: Vec<String>, name: String, new_name: String, folder: bool) -> Result<()> {
    Ok(app()?.vault_rename(handle, path, name, new_name, folder)?)
}
pub fn vault_move(handle: String, path: Vec<String>, name: String, target: Vec<String>, folder: bool) -> Result<()> {
    Ok(app()?.vault_move(handle, path, name, target, folder)?)
}
pub fn vault_change_password(handle: String, old: Vec<u8>, new: Vec<u8>) -> Result<()> { Ok(app()?.vault_change_password(handle, old, new)?) }
pub fn vault_recovery_prepare(handle: String, password: Vec<u8>) -> Result<RecoveryDraft> { Ok(app()?.vault_recovery_prepare(handle, password)?) }
pub fn vault_recovery_commit(id: String, indices: Vec<u32>, answers: Vec<String>) -> Result<bool> {
    Ok(app()?.vault_recovery_commit(id, indices, answers)?)
}
pub fn vault_recovery_discard(id: String) -> Result<()> { app()?.vault_recovery_discard(id); Ok(()) }

#[flutter_rust_bridge::frb(mirror(VaultEntry))]
pub struct _VaultEntry {
    pub name: String,
    pub folder: bool,
    pub size: u64,
    pub modified_ms: u64,
    pub length_unconfirmed: bool,
}
#[flutter_rust_bridge::frb(mirror(VaultListing))]
pub struct _VaultListing { pub entries: Vec<VaultEntry>, pub damaged: u64 }
#[flutter_rust_bridge::frb(mirror(VaultCost))]
pub struct _VaultCost { pub memory_kib: u32, pub iterations: u32, pub lanes: u32, pub header_hash: String }
#[flutter_rust_bridge::frb(mirror(VaultInfo))]
pub struct _VaultInfo { pub requires_key: bool, pub device_bound: bool, pub cost: Option<VaultCost> }
#[flutter_rust_bridge::frb(mirror(CreatedVault))]
pub struct _CreatedVault { pub handle: String, pub recovery_key: Option<String> }
#[flutter_rust_bridge::frb(mirror(RotatedVault))]
pub struct _RotatedVault { pub cleanup_id: Option<String>, pub recovery_key: Option<String>, pub device_bound: bool }
#[flutter_rust_bridge::frb(mirror(RecoveryDraft))]
pub struct _RecoveryDraft { pub id: String, pub text: String, pub ask: Vec<u32> }
#[flutter_rust_bridge::frb(mirror(GeneratedKey))]
pub struct _GeneratedKey { pub text: String, pub size: u32, pub modules: Vec<bool> }
#[flutter_rust_bridge::frb(mirror(EncryptedFileResult))]
pub struct _EncryptedFileResult { pub output_path: String, pub original_deleted: bool, pub bytes: u64 }
#[flutter_rust_bridge::frb(mirror(OpenedFile))]
pub struct _OpenedFile { pub handle: String, pub name: String, pub size: u64, pub modified_ms: u64 }

/// Names of the vaults in the app's own vault folder.
pub fn vault_names() -> Result<Vec<String>> { Ok(app()?.vault_names()?) }
/// Creates or opens a vault of the app's vault folder by name; returns the handle.
pub fn vault_open_named(name: String, password: Vec<u8>, create: bool) -> Result<String> { Ok(app()?.vault_open_named(name, password, create)?) }
/// Encrypts picked bytes straight into the vault.
pub fn vault_add_bytes(handle: String, path: Vec<String>, name: String, data: Vec<u8>) -> Result<()> {
    Ok(app()?.vault_add_bytes(handle, path, name, data)?)
}
/// A whole vault file in memory (preview, export).
pub fn vault_read(handle: String, path: Vec<String>, name: String) -> Result<Vec<u8>> { Ok(app()?.vault_read(handle, path, name)?) }
/// Opens a text/Markdown file inside an open vault in memory for editing.
pub fn vault_text_open(handle: String, path: Vec<String>, name: String) -> Result<paranoic_app::TextFile> {
    Ok(app()?.vault_text_open(handle, path, name)?)
}
/// Atomically saves edited text back into an open vault only if `version` still matches; returns the new version token.
pub fn vault_text_save(handle: String, path: Vec<String>, name: String, version: String, text: String) -> Result<String> {
    Ok(app()?.vault_text_save(handle, path, name, version, text)?)
}

#[flutter_rust_bridge::frb(mirror(VaultFormat))]
pub enum _VaultFormat { Paranoic, Cryptomator }
#[flutter_rust_bridge::frb(mirror(KdfProfile))]
pub enum _KdfProfile { Standard, Strong }
/// An encrypted folder found in a place.
#[derive(Clone, Debug)]
pub struct FoundVault { pub root: Spot, pub name: String, pub format: VaultFormat }

/// Encrypted folders (Paranoic, Cryptomator) at `folder` or among its subfolders.
pub fn vault_probe(folder: Spot) -> Result<Vec<FoundVault>> { 
    Ok(app()?.vault_probe(folder.into())?.into_iter().map(|v| FoundVault { root: v.root.into(), name: v.name, format: v.format }).collect())
}
/// Opens an encrypted folder anywhere in the places.
pub fn vault_open_at(root: Spot, format: VaultFormat, password: Vec<u8>) -> Result<String> { Ok(app()?.vault_open_at(root.into(), format, password)?) }
/// Creates an encrypted folder in any folder of the places.
pub fn vault_create_at(parent: Spot, name: String, format: VaultFormat, password: Vec<u8>) -> Result<String> {
    Ok(app()?.vault_create_at(parent.into(), name, format, password)?)
}
/// Opens a Paranoic vault anywhere with its recovery key and sets a new password.
pub fn vault_recover_at(root: Spot, recovery: Vec<u8>, new_password: Vec<u8>) -> Result<String> {
    Ok(app()?.vault_recover_at(root.into(), recovery, new_password)?)
}

/// Quick Lock: every open vault forgets its keys.
pub fn lock_all() -> Result<()> { app()?.lock_all(); Ok(()) }
/// Locks everything except the open vaults `writing`, into which files are being added.
pub fn lock_all_except(writing: Vec<String>) -> Result<()> { app()?.lock_all_except(writing); Ok(()) }

/// Streams an entry from an open vault straight into a standalone `.paranoic` file in `target_parent`.
#[allow(clippy::too_many_arguments)]
pub fn vault_export_encrypted(
    handle: String,
    path: Vec<String>,
    name: String,
    target_parent: Spot,
    password: Vec<u8>,
    key: Option<Vec<u8>>,
    kdf: Option<KdfProfile>,
    hide_name: bool,
) -> Result<EncryptedFileResult> {
    Ok(app()?.vault_export_encrypted_with_options(handle, path, name, target_parent.into(), password, key, kdf, hide_name)?)
}

/// Full master-key rotation (Re-key) of an open Paranoic vault into a new folder, preserving device-binding by default.
#[allow(clippy::too_many_arguments)]
pub fn vault_rotate(
    handle: String,
    parent: Option<Spot>,
    name: String,
    new_password: Vec<u8>,
    new_key: Option<Vec<u8>>,
    kdf: Option<KdfProfile>,
    device_bind: Option<bool>,
    allow_downgrade: bool,
) -> Result<RotatedVault> {
    Ok(app()?.vault_rotate_with_binding(handle, parent.map(Into::into), name, new_password, new_key, kdf, device_bind, allow_downgrade)?)
}

/// Deletes the old source vault folder after a verified `vault_rotate` and locks its handle.
pub fn vault_delete_rotated_source(handle: String, cleanup_id: String) -> Result<()> {
    Ok(app()?.vault_delete_rotated_source(handle, cleanup_id)?)
}
