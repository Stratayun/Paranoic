//! The app lock: a password (and, through the host, a fingerprint) to enter the app.
//!
//! It guards the screen of the app, not the files: what is inside the app's folder is protected by
//! Android's app sandbox, and only encrypted folders are protected by encryption. The interface says so.
//!
//! Rules:
//! - Stored in its own dedicated sealed file (`state/app-lock.bin` + backup `state/app-lock.bin.prev`),
//!   completely isolated from recent files and labels (`private.bin`).
//! - Explicit fail-closed state machine (`AppLockState`: `NotConfigured`, `Locked`, `Unlocked`,
//!   `DeviceKeyUnavailable`, `Corrupt`): unreadable/corrupt records NEVER report `NotConfigured` and
//!   are NEVER silently overwritten or downgraded to plaintext.
//! - Every lock operation (`status`, `retry_open`, `verify`, `set`, `remove`, `lock`) is serialized
//!   under one dedicated `Mutex<AppLockInner>`, persists attempt counters BEFORE returning, and guards
//!   lockout timers against system clock tampering using both monotonic `Instant` and `last_clock_ms`.

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use paranoic_bridge::RecordSealer;
use serde::{Deserialize, Serialize};
use zeroize::Zeroizing;

use crate::private::{classify_sealer_failure, Private, PrivateOpenError};
use crate::{store, App, AppError, Result};

/// Shortest app password. The lock guards the screen, not encrypted data, so a PIN-length password is
/// allowed; vault passwords follow the strict rule of the crypto layer.
pub const MIN_APP_PASSWORD: usize = 6;
/// Wrong passwords before the waiting starts, and the first and the longest wait.
const FREE_ATTEMPTS: u32 = 5;
const FIRST_WAIT_MS: u64 = 30_000;
const LONGEST_WAIT_MS: u64 = 60 * 60_000;
/// Domain tag fed into the device-bound HMAC together with `salt || Argon2id(password, salt)`.
const BIND_DOMAIN: &[u8] = b"paranoic/app-lock/v2";

const SEALED_MAGIC: &[u8] = b"PAL1";
const PLAIN_MAGIC: &[u8] = b"PAJ1";

/// Device-bound secret mixer for the app lock password verifier.
///
/// On Android, the host keeps a non-exportable HMAC-SHA256 key inside Android Keystore
/// (StrongBox when available, otherwise TEE). Mixing the Argon2id digest with that hardware key
/// prevents offline brute-force against data copied off the phone.
pub trait LockBinder: Send + Sync {
    /// Whether hardware-backed binding is available on this device.
    fn available(&self) -> bool;
    /// Deterministic 32-byte MAC over `input` (never the raw password, only a derived digest).
    /// When `create` is false, a missing key is not created and `None` is returned.
    fn mix(&self, input: &[u8], create: bool) -> Option<[u8; 32]>;
    /// Best-effort removal of the device-bound key when the app password is removed.
    fn erase(&self) {}
}

/// Explicit fail-closed state of the app lock.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AppLockState {
    /// Confirmed absent: no app lock file exists and no unreadable legacy record exists.
    NotConfigured,
    /// Password is configured and the screen is locked.
    Locked,
    /// Password is configured and has been verified for the current session.
    Unlocked,
    /// Device sealing key (e.g. Android Keystore) is temporarily unavailable; UI MUST stay closed.
    DeviceKeyUnavailable,
    /// The lock record exists on disk but failed authentication or parsing; UI MUST stay closed.
    Corrupt,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AppLockStatus {
    /// Explicit fail-closed state of the lock.
    pub state: AppLockState,
    /// True whenever the lock is configured OR in an error state (false ONLY for `NotConfigured`).
    pub set: bool,
    /// Wait this long before the next attempt; 0 when allowed now.
    pub retry_after_ms: u64,
}

#[derive(Serialize, Deserialize, Default, Clone)]
struct Record {
    salt: String,
    verifier: String,
    #[serde(default)]
    bound: bool,
    failed: u32,
    until_ms: u64,
    #[serde(default)]
    last_clock_ms: u64,
}

enum LoadedFile {
    Missing,
    Ok { record: Record, was_sealed: bool },
    DeviceKeyUnavailable,
    Corrupt,
}

struct AppLockInner {
    state: AppLockState,
    record: Option<Record>,
    was_sealed: bool,
    /// Monotonic in-process lockout deadline so jumping wall clock forward cannot bypass an active wait.
    lockout_deadline: Option<Instant>,
}

pub(crate) struct AppLockStore {
    state_dir: PathBuf,
    file: PathBuf,
    prev_file: PathBuf,
    sealer: Arc<dyn RecordSealer>,
    mu: Mutex<AppLockInner>,
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn unhex<const N: usize>(text: &str) -> Option<[u8; N]> {
    if text.len() != N * 2 {
        return None;
    }
    let mut out = [0u8; N];
    for (i, chunk) in text.as_bytes().chunks(2).enumerate() {
        out[i] = u8::from_str_radix(std::str::from_utf8(chunk).ok()?, 16).ok()?;
    }
    Some(out)
}

fn checked(password: &[u8]) -> Result<Zeroizing<Vec<u8>>> {
    let text = std::str::from_utf8(password).map_err(|_| AppError::Invalid)?;
    if text.chars().count() < MIN_APP_PASSWORD {
        return Err(AppError::WeakPassword);
    }
    Ok(Zeroizing::new(password.to_vec()))
}

fn wait_after(failed: u32) -> u64 {
    if failed < FREE_ATTEMPTS {
        return 0;
    }
    FIRST_WAIT_MS
        .saturating_mul(1u64 << (failed - FREE_ATTEMPTS).min(16))
        .min(LONGEST_WAIT_MS)
}

fn bind_input(salt: &[u8; 16], digest: &[u8; 32]) -> Zeroizing<Vec<u8>> {
    let mut buf = Zeroizing::new(Vec::with_capacity(BIND_DOMAIN.len() + salt.len() + digest.len()));
    buf.extend_from_slice(BIND_DOMAIN);
    buf.extend_from_slice(salt);
    buf.extend_from_slice(digest);
    buf
}

fn validate_record(r: &Record) -> bool {
    unhex::<16>(&r.salt).is_some() && unhex::<32>(&r.verifier).is_some()
}

/// Computes remaining lockout wait in ms, combining monotonic in-process deadline with wall-clock
/// persistence and clamping against backward/corrupted system clock jumps.
fn compute_retry_after_ms(record: &Record, lockout_deadline: Option<Instant>, now: u64) -> u64 {
    let mono_rem = lockout_deadline
        .and_then(|d| d.checked_duration_since(Instant::now()))
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);
    let wall_rem = if record.until_ms == 0 {
        0
    } else if now < record.last_clock_ms {
        // System clock moved backwards: enforce the expected wait for current failure count rather
        // than letting a 10-year backward jump lock the user out indefinitely or clear the wait.
        let expected = wait_after(record.failed);
        record.until_ms.saturating_sub(record.last_clock_ms).min(expected).min(LONGEST_WAIT_MS)
    } else {
        record.until_ms.saturating_sub(now).min(LONGEST_WAIT_MS)
    };
    mono_rem.max(wall_rem)
}

fn decode_lock_file(path: &Path, sealer: &dyn RecordSealer) -> Result<LoadedFile> {
    let Some(bytes) = store::read_bytes(path)? else {
        return Ok(LoadedFile::Missing);
    };
    if bytes.is_empty() {
        return Ok(LoadedFile::Corrupt);
    }
    let (plain, was_sealed) = if let Some(body) = bytes.strip_prefix(SEALED_MAGIC) {
        let opened = sealer.open(body.to_vec());
        if opened.error != 0 {
            return Ok(match classify_sealer_failure(sealer, opened.error) {
                PrivateOpenError::DeviceKeyUnavailable => LoadedFile::DeviceKeyUnavailable,
                PrivateOpenError::Corrupt => LoadedFile::Corrupt,
            });
        }
        (opened.data, true)
    } else if let Some(body) = bytes.strip_prefix(PLAIN_MAGIC) {
        if sealer.established() {
            return Ok(LoadedFile::Corrupt);
        }
        (body.to_vec(), false)
    } else {
        return Ok(LoadedFile::Corrupt);
    };
    match serde_json::from_slice::<Record>(&plain) {
        Ok(record) if validate_record(&record) => Ok(LoadedFile::Ok { record, was_sealed }),
        _ => Ok(LoadedFile::Corrupt),
    }
}

fn encode_lock_record(record: &Record, sealer: &dyn RecordSealer, require_sealed: bool) -> Result<(Vec<u8>, bool)> {
    let json = serde_json::to_vec(record).map_err(|_| AppError::Unavailable)?;
    if sealer.available() || sealer.established() || require_sealed {
        if !sealer.available() {
            return Err(AppError::DeviceKey);
        }
        let sealed = sealer.seal(json);
        if sealed.error != 0 {
            return Err(AppError::DeviceKey);
        }
        Ok(([SEALED_MAGIC, &sealed.data].concat(), true))
    } else {
        Ok(([PLAIN_MAGIC, &json].concat(), false))
    }
}

impl AppLockStore {
    pub(crate) fn open(state: &Path, sealer: Arc<dyn RecordSealer>, private: &Private) -> Result<Self> {
        let file = state.join("app-lock.bin");
        let prev_file = state.join("app-lock.bin.prev");
        let store = Self {
            state_dir: state.to_path_buf(),
            file,
            prev_file,
            sealer,
            mu: Mutex::new(AppLockInner {
                state: AppLockState::NotConfigured,
                record: None,
                was_sealed: false,
                lockout_deadline: None,
            }),
        };
        store.load_or_migrate(Some(private))?;
        Ok(store)
    }

    fn load_or_migrate(&self, private: Option<&Private>) -> Result<()> {
        let mut inner = self.mu.lock().map_err(|_| AppError::Unavailable)?;
        let primary = decode_lock_file(&self.file, self.sealer.as_ref())?;
        match primary {
            LoadedFile::Ok { record, was_sealed } => {
                let rem = compute_retry_after_ms(&record, None, now_ms());
                inner.state = AppLockState::Locked;
                inner.record = Some(record);
                inner.was_sealed = was_sealed;
                inner.lockout_deadline = if rem > 0 { Some(Instant::now() + Duration::from_millis(rem)) } else { None };
                return Ok(());
            }
            LoadedFile::DeviceKeyUnavailable => {
                inner.state = AppLockState::DeviceKeyUnavailable;
                inner.record = None;
                inner.was_sealed = true;
                inner.lockout_deadline = None;
                return Ok(());
            }
            LoadedFile::Corrupt => {
                // Attempt recovery from previous valid snapshot before reporting Corrupt.
                if let LoadedFile::Ok { record, was_sealed } = decode_lock_file(&self.prev_file, self.sealer.as_ref())? {
                    let rem = compute_retry_after_ms(&record, None, now_ms());
                    inner.state = AppLockState::Locked;
                    inner.record = Some(record);
                    inner.was_sealed = was_sealed;
                    inner.lockout_deadline = if rem > 0 { Some(Instant::now() + Duration::from_millis(rem)) } else { None };
                    return Ok(());
                }
                inner.state = AppLockState::Corrupt;
                inner.record = None;
                inner.lockout_deadline = None;
                return Ok(());
            }
            LoadedFile::Missing => {}
        }

        // Primary missing: check backup file before checking legacy private.bin.
        match decode_lock_file(&self.prev_file, self.sealer.as_ref())? {
            LoadedFile::Ok { record, was_sealed } => {
                let rem = compute_retry_after_ms(&record, None, now_ms());
                inner.state = AppLockState::Locked;
                inner.record = Some(record);
                inner.was_sealed = was_sealed;
                inner.lockout_deadline = if rem > 0 { Some(Instant::now() + Duration::from_millis(rem)) } else { None };
                return Ok(());
            }
            LoadedFile::DeviceKeyUnavailable => {
                inner.state = AppLockState::DeviceKeyUnavailable;
                inner.record = None;
                inner.was_sealed = true;
                inner.lockout_deadline = None;
                return Ok(());
            }
            LoadedFile::Corrupt => {
                inner.state = AppLockState::Corrupt;
                inner.record = None;
                inner.lockout_deadline = None;
                return Ok(());
            }
            LoadedFile::Missing => {}
        }

        // Neither app-lock.bin nor .prev exists: migrate legacy record from private.bin if present,
        // and fail closed if private.bin itself could not be read!
        let fresh_private = if private.and_then(|p| p.load_error()).is_some() || private.is_none() {
            Some(Private::open(&self.state_dir, Arc::clone(&self.sealer))?)
        } else {
            None
        };
        let priv_ref = fresh_private.as_ref().or(private);
        if let Some(priv_store) = priv_ref {
            if let Some(err) = priv_store.load_error() {
                inner.state = match err {
                    PrivateOpenError::DeviceKeyUnavailable => AppLockState::DeviceKeyUnavailable,
                    PrivateOpenError::Corrupt => AppLockState::Corrupt,
                };
                inner.record = None;
                inner.lockout_deadline = None;
                return Ok(());
            }
            if let Some(legacy_val) = priv_store.legacy_app_lock() {
                match serde_json::from_value::<Record>(legacy_val) {
                    Ok(record) if validate_record(&record) => {
                        let (bytes, was_sealed) = encode_lock_record(&record, self.sealer.as_ref(), false)?;
                        store::write_bytes(&self.file, &bytes)?;
                        let _ = priv_store.clear_legacy_app_lock();
                        let rem = compute_retry_after_ms(&record, None, now_ms());
                        inner.state = AppLockState::Locked;
                        inner.record = Some(record);
                        inner.was_sealed = was_sealed;
                        inner.lockout_deadline = if rem > 0 { Some(Instant::now() + Duration::from_millis(rem)) } else { None };
                        return Ok(());
                    }
                    _ => {
                        inner.state = AppLockState::Corrupt;
                        inner.record = None;
                        inner.lockout_deadline = None;
                        return Ok(());
                    }
                }
            }
        }

        inner.state = AppLockState::NotConfigured;
        inner.record = None;
        inner.was_sealed = false;
        inner.lockout_deadline = None;
        Ok(())
    }

    fn persist_locked(&self, inner: &mut AppLockInner, record: Option<&Record>) -> Result<()> {
        match record {
            Some(rec) => {
                let (bytes, was_sealed) = encode_lock_record(rec, self.sealer.as_ref(), inner.was_sealed)?;
                // Preserve previous known-good snapshot before atomic replace.
                if let Ok(Some(existing)) = store::read_bytes(&self.file) {
                    if !existing.is_empty() {
                        let _ = store::write_bytes(&self.prev_file, &existing);
                    }
                }
                store::write_bytes(&self.file, &bytes)?;
                inner.was_sealed = was_sealed;
                Ok(())
            }
            None => {
                for p in [&self.file, &self.prev_file] {
                    if p.exists() {
                        std::fs::remove_file(p).map_err(|_| AppError::Unavailable)?;
                    }
                }
                inner.was_sealed = false;
                Ok(())
            }
        }
    }

    pub(crate) fn mark_locked(&self) {
        if let Ok(mut inner) = self.mu.lock() {
            if inner.state == AppLockState::Unlocked {
                inner.state = AppLockState::Locked;
            }
        }
    }
}

fn status_from_inner(inner: &AppLockInner) -> AppLockStatus {
    let retry_after_ms = inner
        .record
        .as_ref()
        .map(|r| compute_retry_after_ms(r, inner.lockout_deadline, now_ms()))
        .unwrap_or(0);
    AppLockStatus {
        state: inner.state,
        set: inner.state != AppLockState::NotConfigured,
        retry_after_ms,
    }
}

impl App {
    fn bind_digest(&self, salt: &[u8; 16], digest: &[u8; 32], create: bool) -> Result<Zeroizing<[u8; 32]>> {
        if !self.lock_binder.available() {
            return Err(AppError::DeviceKey);
        }
        let input = bind_input(salt, digest);
        let tag = self.lock_binder.mix(&input, create).ok_or(AppError::DeviceKey)?;
        Ok(Zeroizing::new(tag))
    }

    pub fn app_lock_status(&self) -> Result<AppLockStatus> {
        let inner = self.app_lock.mu.lock().map_err(|_| AppError::Unavailable)?;
        Ok(status_from_inner(&inner))
    }

    /// Re-attempts opening `state/app-lock.bin` after a temporary `DeviceKeyUnavailable` state.
    pub fn app_lock_retry_open(&self) -> Result<AppLockStatus> {
        self.app_lock.load_or_migrate(Some(&self.private))?;
        self.app_lock_status()
    }

    /// Marks the current session unlocked after host biometric confirmation, ONLY when the lock
    /// is legitimately in `Locked` state AND `token` matches a valid one-shot biometric token
    /// stashed directly into Rust via JNI (`bioStashAppLockToken`).
    /// Never bypasses `DeviceKeyUnavailable` or `Corrupt`.
    pub fn app_lock_mark_biometric_unlocked(&self, token: &str) -> Result<()> {
        let mut inner = self.app_lock.mu.lock().map_err(|_| AppError::Unavailable)?;
        match inner.state {
            AppLockState::Locked | AppLockState::Unlocked => {
                if !paranoic_bridge::bio_handoff::take_app_lock_token(token) {
                    return Err(AppError::Denied);
                }
                inner.state = AppLockState::Unlocked;
                Ok(())
            }
            AppLockState::NotConfigured => Err(AppError::NotSetUp),
            AppLockState::DeviceKeyUnavailable => Err(AppError::DeviceKey),
            AppLockState::Corrupt => Err(AppError::Damaged),
        }
    }

    /// Serialized verification helper executed while holding `self.app_lock.mu`.
    fn verify_locked(&self, inner: &mut AppLockInner, password: &[u8]) -> Result<()> {
        match inner.state {
            AppLockState::NotConfigured => return Err(AppError::NotSetUp),
            AppLockState::DeviceKeyUnavailable => return Err(AppError::DeviceKey),
            AppLockState::Corrupt => return Err(AppError::Damaged),
            AppLockState::Locked | AppLockState::Unlocked => {}
        }
        let Some(mut record) = inner.record.clone() else {
            inner.state = AppLockState::Corrupt;
            return Err(AppError::Damaged);
        };
        let now = now_ms();
        if compute_retry_after_ms(&record, inner.lockout_deadline, now) > 0 {
            return Err(AppError::RateLimited);
        }
        let salt = unhex::<16>(&record.salt).ok_or(AppError::Damaged)?;
        let expected = unhex::<32>(&record.verifier).ok_or(AppError::Damaged)?;
        let digest = paranoic_crypto::password_verifier(password, &salt).map_err(|_| AppError::Invalid)?;
        let actual = if record.bound {
            self.bind_digest(&salt, &digest, false)?
        } else {
            Zeroizing::new(*digest)
        };
        if paranoic_crypto::constant_time_eq(&actual[..], &expected) {
            let mut changed = record.failed != 0 || record.until_ms != 0;
            record.failed = 0;
            record.until_ms = 0;
            if now > record.last_clock_ms {
                record.last_clock_ms = now;
                changed = true;
            }
            // Seamlessly upgrade an older unbound record once a hardware binder is present.
            if !record.bound && self.lock_binder.available() {
                if let Ok(bound_tag) = self.bind_digest(&salt, &digest, true) {
                    record.verifier = hex(&bound_tag[..]);
                    record.bound = true;
                    changed = true;
                }
            }
            if changed {
                self.app_lock.persist_locked(inner, Some(&record))?;
            }
            inner.record = Some(record);
            inner.lockout_deadline = None;
            inner.state = AppLockState::Unlocked;
            return Ok(());
        }
        record.failed = record.failed.saturating_add(1);
        let wait = wait_after(record.failed);
        let post_now = now_ms();
        record.last_clock_ms = post_now.max(record.last_clock_ms);
        record.until_ms = if wait == 0 { 0 } else { post_now.saturating_add(wait) };
        // Persist updated failure count & lockout BEFORE returning error to UI.
        self.app_lock.persist_locked(inner, Some(&record))?;
        inner.record = Some(record);
        inner.lockout_deadline = if wait > 0 { Some(Instant::now() + Duration::from_millis(wait)) } else { None };
        Err(AppError::WrongPassword)
    }

    /// Checks the app password. Serialized under `app_lock.mu` so concurrent attempts cannot race
    /// or overwrite the failure counter.
    pub fn app_lock_verify(&self, password: Vec<u8>) -> Result<()> {
        let password = Zeroizing::new(password);
        let mut inner = self.app_lock.mu.lock().map_err(|_| AppError::Unavailable)?;
        self.verify_locked(&mut inner, &password)
    }

    /// Sets a new app password; when one is set already, `current` must match it.
    /// Refuses while in `DeviceKeyUnavailable` or `Corrupt` (never silently overwrites an unreadable lock).
    pub fn app_lock_set(&self, current: Vec<u8>, new: Vec<u8>) -> Result<()> {
        let current = Zeroizing::new(current);
        let new = Zeroizing::new(new);
        let mut inner = self.app_lock.mu.lock().map_err(|_| AppError::Unavailable)?;
        match inner.state {
            AppLockState::DeviceKeyUnavailable => return Err(AppError::DeviceKey),
            AppLockState::Corrupt => return Err(AppError::Damaged),
            AppLockState::Locked | AppLockState::Unlocked => {
                self.verify_locked(&mut inner, &current)?;
            }
            AppLockState::NotConfigured => {}
        }
        let new_pw = checked(&new)?;
        let mut salt = [0u8; 16];
        paranoic_crypto::random_bytes(&mut salt).map_err(|_| AppError::Unavailable)?;
        let digest = paranoic_crypto::password_verifier(&new_pw, &salt).map_err(|_| AppError::Invalid)?;
        let bound = self.lock_binder.available();
        let verifier = if bound { self.bind_digest(&salt, &digest, true)? } else { digest };
        let record = Record {
            salt: hex(&salt),
            verifier: hex(&verifier[..]),
            bound,
            failed: 0,
            until_ms: 0,
            last_clock_ms: now_ms(),
        };
        self.app_lock.persist_locked(&mut inner, Some(&record))?;
        inner.record = Some(record);
        inner.lockout_deadline = None;
        inner.state = AppLockState::Unlocked;
        Ok(())
    }

    /// Removes the app password; `current` must match it. Erases the hardware binding key afterwards.
    /// Refuses while in `DeviceKeyUnavailable` or `Corrupt`.
    pub fn app_lock_remove(&self, current: Vec<u8>) -> Result<()> {
        let current = Zeroizing::new(current);
        let mut inner = self.app_lock.mu.lock().map_err(|_| AppError::Unavailable)?;
        match inner.state {
            AppLockState::NotConfigured => {
                self.lock_binder.erase();
                return Ok(());
            }
            AppLockState::DeviceKeyUnavailable => return Err(AppError::DeviceKey),
            AppLockState::Corrupt => return Err(AppError::Damaged),
            AppLockState::Locked | AppLockState::Unlocked => {
                self.verify_locked(&mut inner, &current)?;
            }
        }
        self.app_lock.persist_locked(&mut inner, None)?;
        inner.record = None;
        inner.lockout_deadline = None;
        inner.state = AppLockState::NotConfigured;
        self.lock_binder.erase();
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::wait_after;

    #[test]
    fn waits_grow_and_stay_bounded() {
        assert_eq!(wait_after(4), 0);
        assert_eq!(wait_after(5), 30_000);
        assert_eq!(wait_after(6), 60_000);
        assert_eq!(wait_after(40), 60 * 60_000);
    }
}
