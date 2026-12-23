//! The app lock: a password (and, through the host, a fingerprint) to enter the app. It guards the screen,
//! not the files; encrypted folders are what encrypts.

use super::app::app;
use super::model::Result;
pub use paranoic_app::{AppLockState, AppLockStatus};

#[flutter_rust_bridge::frb(mirror(AppLockState))]
pub enum _AppLockState {
    NotConfigured,
    Locked,
    Unlocked,
    DeviceKeyUnavailable,
    Corrupt,
}

#[flutter_rust_bridge::frb(mirror(AppLockStatus))]
pub struct _AppLockStatus {
    pub state: AppLockState,
    pub set: bool,
    pub retry_after_ms: u64,
}

/// Shortest app password, in characters.
#[flutter_rust_bridge::frb(sync)]
pub fn app_lock_min_length() -> u32 { paranoic_app::MIN_APP_PASSWORD as u32 }

pub fn app_lock_status() -> Result<AppLockStatus> { Ok(app()?.app_lock_status()?) }

/// Re-attempts opening `app-lock.bin` after a temporary Keystore outage.
pub fn app_lock_retry_open() -> Result<AppLockStatus> { Ok(app()?.app_lock_retry_open()?) }

/// Marks the app lock session unlocked after host biometric confirmation using a one-shot JNI token (only when `Locked`).
pub fn app_lock_mark_biometric_unlocked(token: String) -> Result<()> { Ok(app()?.app_lock_mark_biometric_unlocked(&token)?) }

/// `WrongPassword`, or `RateLimited` while a wait is running (see the status).
pub fn app_lock_verify(password: Vec<u8>) -> Result<()> { Ok(app()?.app_lock_verify(password)?) }

/// Sets a new app password; when one is set, `current` must match it.
pub fn app_lock_set(current: Vec<u8>, new: Vec<u8>) -> Result<()> { Ok(app()?.app_lock_set(current, new)?) }

/// Removes the app password; `current` must match it.
pub fn app_lock_remove(current: Vec<u8>) -> Result<()> { Ok(app()?.app_lock_remove(current)?) }
