//! Desktop device keys for the core (as in v3, formats kept so v3 data opens):
//! - Windows: DPAPI (CurrentUser), records are DPAPI blobs.
//! - Linux: a 32-byte key in the Secret Service (GNOME Keyring, KWallet) via libsecret, records are
//!   AES-256-GCM prefixed `PNSS1`; without a keyring, the key lives in `$XDG_CONFIG_HOME/paranoic/device-key-v1`
//!   (folder 0700, file 0600, own user only), records prefixed `PNKF1`.
//! - Neither: no sealer; the core reports it honestly instead of sealing with something weaker.
//!
//! The safe stays password-only on desktop, as in v3.

use aes_gcm::aead::{Aead, KeyInit, Payload};
use aes_gcm::{Aes256Gcm, Nonce};
use paranoic_bridge::{HostBytes, RecordSealer};
use rand_core::{OsRng, RngCore};
use std::sync::{Arc, OnceLock};
use zeroize::Zeroizing;

#[cfg(target_os = "linux")]
mod linux;
#[cfg(windows)]
mod windows;

const SECRET_MAGIC: &[u8] = b"PNSS1";
const FILE_MAGIC: &[u8] = b"PNKF1";

/// The keys of this platform; none where the system offers no protected store.
pub fn platform_keys() -> paranoic_app::PlatformKeys {
    paranoic_app::PlatformKeys { sealer: sealer(), ..Default::default() }
}

fn sealer() -> Option<Arc<dyn RecordSealer>> {
    #[cfg(windows)]
    { Some(Arc::new(windows::Dpapi)) }
    #[cfg(target_os = "linux")]
    { linux::key().map(|(magic, key)| Arc::new(Gcm { magic, key }) as Arc<dyn RecordSealer>) }
    // (Records sealed under the other Linux key are opened through `other_key`.)
    #[cfg(not(any(windows, target_os = "linux")))]
    { None }
}

/// AES-256-GCM records: magic ‖ 12-byte nonce ‖ ciphertext+tag, the magic as associated data.
struct Gcm { magic: &'static [u8], key: Zeroizing<[u8; 32]> }

impl Gcm {
    fn seal_bytes(&self, data: &[u8]) -> Option<Vec<u8>> {
        let cipher = Aes256Gcm::new_from_slice(self.key.as_slice()).ok()?;
        let mut nonce = [0u8; 12];
        OsRng.fill_bytes(&mut nonce);
        let sealed = cipher.encrypt(Nonce::from_slice(&nonce), Payload { msg: data, aad: self.magic }).ok()?;
        Some([self.magic, &nonce, &sealed].concat())
    }
    /// Opens a record by its magic: with this key, or — as in v3 — with the other Linux key when the record was
    /// sealed before the keyring appeared (or while it did not answer).
    fn open_bytes(&self, data: &[u8]) -> Option<Vec<u8>> {
        let magic: &'static [u8] = if data.starts_with(SECRET_MAGIC) { SECRET_MAGIC } else if data.starts_with(FILE_MAGIC) { FILE_MAGIC } else { return None };
        let m = magic.len();
        if data.len() < m + 12 + 16 { return None; }
        let other;
        let key: &[u8; 32] = if magic == self.magic { &self.key } else { other = other_key(magic)?; &other };
        let cipher = Aes256Gcm::new_from_slice(key.as_slice()).ok()?;
        cipher.decrypt(Nonce::from_slice(&data[m..m + 12]), Payload { msg: &data[m + 12..], aad: magic }).ok()
    }
}

impl RecordSealer for Gcm {
    fn available(&self) -> bool { true }
    fn seal(&self, data: Vec<u8>) -> HostBytes {
        let data = Zeroizing::new(data);
        match self.seal_bytes(&data) { Some(out) => HostBytes { error: 0, data: out }, None => HostBytes { error: 3, data: Vec::new() } }
    }
    fn open(&self, data: Vec<u8>) -> HostBytes {
        match self.open_bytes(&data) { Some(out) => HostBytes { error: 0, data: out }, None => HostBytes { error: 1, data: Vec::new() } }
    }
    /// The key exists already (it was found, not just made), so earlier sealed records can open.
    fn established(&self) -> bool { ESTABLISHED.get().copied().unwrap_or(false) }
}

/// The key for records with the other magic, if this system still has it.
fn other_key(magic: &[u8]) -> Option<Zeroizing<[u8; 32]>> {
    #[cfg(target_os = "linux")]
    { linux::key_for(magic) }
    #[cfg(not(target_os = "linux"))]
    { let _ = magic; None }
}

/// Whether the device key existed before this start.
static ESTABLISHED: OnceLock<bool> = OnceLock::new();

#[allow(dead_code)]
fn fresh_key() -> Zeroizing<[u8; 32]> {
    let mut key = Zeroizing::new([0u8; 32]);
    OsRng.fill_bytes(key.as_mut());
    key
}
