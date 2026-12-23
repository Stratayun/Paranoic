//! Plan 2.3 (bridge part): what is in a chosen folder, before any password.
//! The phone showed "wrong password" when the chosen folder held vaults one
//! level down; the UI now asks first and says "no vault here" or offers the
//! vaults found. Only marker files are checked: nothing is decrypted.
use crate::*;
use paranoic_core::ErrorCode;

pub const VAULT_KIND_PARANOIC: u8 = 1;
pub const VAULT_KIND_CRYPTOMATOR: u8 = 2;
/// Subfolders inspected at most (each costs a few provider calls).
const CHILD_LIMIT: usize = 64;

/// `location` is the vault root to pass to `vault_open` / `cryptomator_open`.
#[derive(Clone)]
pub struct NativeFoundVault { pub location: NativeLocation, pub name: String, pub kind: u8 }
/// `vaults`: the folder itself (one entry, empty name) or vaults in its
/// subfolders. `unchecked`: subfolders over the limit that were not checked.
#[derive(Clone)]
pub struct NativeVaultProbe { pub vaults: Vec<NativeFoundVault>, pub unchecked: u64 }

/// Marker files: 1.8 `paranoic.vault`; Cryptomator `vault.cryptomator`
/// (format 8) or only `masterkey.cryptomator` (format 7).
fn kinds(core: &Core, folder: &Location) -> Result<Vec<u8>> {
    let file = |name: &str| -> Result<bool> {
        let at = Location { storage: folder.storage, path: folder.path.join(name)? };
        match core.metadata(&at) {
            Ok(meta) => Ok(meta.kind == EntryKind::File),
            Err(error) if error.code == ErrorCode::NotFound => Ok(false),
            Err(error) => Err(error.into()),
        }
    };
    let mut found = Vec::new();
    if file(paranoic_formats::paranoic_v1::VAULT_FILE)? { found.push(VAULT_KIND_PARANOIC); }
    if file("vault.cryptomator")? || file("masterkey.cryptomator")? { found.push(VAULT_KIND_CRYPTOMATOR); }
    Ok(found)
}

impl NativeRuntime {
    /// Vaults in `folder` itself, otherwise in its direct subfolders.
    pub fn vault_probe(&self, folder: NativeLocation) -> Result<NativeVaultProbe> {
        let folder = folder.core()?;
        if self.core.metadata(&folder)?.kind != EntryKind::Directory { return Err(BridgeError::Invalid); }
        let own = kinds(&self.core, &folder)?;
        if !own.is_empty() {
            return Ok(NativeVaultProbe { unchecked: 0, vaults: own.into_iter()
                .map(|kind| NativeFoundVault { location: folder.clone().into(), name: String::new(), kind }).collect() });
        }
        let listing = self.core.list_for_display(&folder)?;
        let mut folders: Vec<_> = listing.entries.into_iter().filter(|e| e.metadata.kind == EntryKind::Directory).collect();
        folders.sort_by(|a, b| a.location.path.as_str().cmp(b.location.path.as_str()));
        let unchecked = folders.len().saturating_sub(CHILD_LIMIT) as u64;
        let mut vaults = Vec::new();
        for entry in folders.into_iter().take(CHILD_LIMIT) {
            let name = entry.location.path.parent_and_name()?.1.to_owned();
            // A subfolder the provider cannot describe is skipped, not fatal.
            let Ok(found) = kinds(&self.core, &entry.location) else { continue };
            for kind in found {
                vaults.push(NativeFoundVault { location: entry.location.clone().into(), name: name.clone(), kind });
            }
        }
        Ok(NativeVaultProbe { vaults, unchecked })
    }
}

