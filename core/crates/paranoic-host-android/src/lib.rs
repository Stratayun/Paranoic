//! Android keys for the core, reached from Rust through JNI. Kotlin (`RustKeys`) holds the Keystore code;
//! Dart never sees keys or sealed records.
//!
//! Slots: 0 the journal sealer (no user authentication), 1 the safe's device key, 2 the quick-unlock key,
//! which opens only after a biometric prompt has granted a one-use permit.

#[cfg(target_os = "android")]
mod jni_keys;
#[cfg(target_os = "android")]
mod jni_media;
#[cfg(target_os = "android")]
mod jni_saf;
#[cfg(target_os = "android")]
mod jni_workers;

use std::sync::{Arc, OnceLock};

type EmergencyLockFn = Arc<dyn Fn() -> bool + Send + Sync>;
static EMERGENCY_LOCK: OnceLock<EmergencyLockFn> = OnceLock::new();

/// Registers the running `App::lock_all()` handler so Android's Quick Lock can confirm locking
/// directly in Rust via JNI without waiting on Flutter engine readiness.
pub fn register_emergency_lock(cb: EmergencyLockFn) {
    let _ = EMERGENCY_LOCK.set(cb);
}

#[cfg(target_os = "android")]
pub(crate) fn invoke_emergency_lock() -> i32 {
    match EMERGENCY_LOCK.get() {
        Some(cb) => if cb() { 1 } else { -1 },
        None => 0,
    }
}

/// The keys and native services of this platform; empty off Android or before the library was loaded by Kotlin.
pub fn platform_keys() -> paranoic_app::PlatformKeys {
    #[cfg(target_os = "android")]
    { jni_keys::keys() }
    #[cfg(not(target_os = "android"))]
    { paranoic_app::PlatformKeys::default() }
}
