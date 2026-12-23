//! Process-local one-shot handoff for 32-byte biometric slot KEKs.
//!
//! Keeps raw KEK bytes completely out of Dart/Flutter:
//! - Enable: Rust derives the 32-byte `slot_kek`, stores it here, and returns only an opaque UUID token
//!   to Dart; Kotlin `VaultBiometrics` retrieves & consumes it via JNI inside `onAuthenticationSucceeded`.
//! - Unlock: Kotlin `VaultBiometrics` unseals the 32-byte `slot_kek`, stashes it here via JNI (zeroing
//!   the JVM array immediately), and returns only an opaque UUID token to Dart; Rust consumes it in
//!   `vault_open_with_bio_token`.
//! - Every entry is `Zeroizing<[u8; 32]>`, expires after 60 s, is capped to 8 concurrent slots,
//!   and is wiped immediately by Quick Lock (`lock_all`).

use std::collections::BTreeMap;
use std::sync::{Condvar, LazyLock, Mutex, OnceLock};
use std::time::{Duration, Instant};
use uuid::Uuid;
use zeroize::Zeroizing;

const MAX_SLOTS: usize = 8;
const TTL: Duration = Duration::from_secs(60);

struct Slot {
    kek: Zeroizing<[u8; 32]>,
    expires: Instant,
}

static STATE: LazyLock<(Mutex<BTreeMap<String, Slot>>, Condvar)> =
    LazyLock::new(|| (Mutex::new(BTreeMap::new()), Condvar::new()));
static REAPER: OnceLock<()> = OnceLock::new();

fn prune_locked(map: &mut BTreeMap<String, Slot>, now: Instant) {
    map.retain(|_, s| s.expires > now);
}

/// Starts the single background reaper thread that wipes expired biometric KEK slots
/// automatically even if the user never touches biometrics again.
///
/// Uses a `Condvar` instead of periodic polling: when no secret is stashed, the thread
/// sleeps indefinitely without waking the CPU or draining battery on Android.
pub fn start_bio_cleanup() -> std::io::Result<()> {
    static START: Mutex<()> = Mutex::new(());

    let _guard = START.lock().unwrap_or_else(|e| e.into_inner());
    if REAPER.get().is_some() {
        return Ok(());
    }

    std::thread::Builder::new()
        .name("bio-cleanup".into())
        .spawn(|| {
            let (lock, cvar) = &*STATE;
            let mut map = lock.lock().unwrap_or_else(|e| e.into_inner());
            loop {
                let now = Instant::now();
                prune_locked(&mut map, now);
                let Some(next_expiry) = map.values().map(|s| s.expires).min() else {
                    map = cvar.wait(map).unwrap_or_else(|e| e.into_inner());
                    continue;
                };
                let wait = next_expiry.saturating_duration_since(now);
                if wait.is_zero() {
                    continue;
                }
                let (guard, _) = cvar
                    .wait_timeout(map, wait)
                    .unwrap_or_else(|e| e.into_inner());
                map = guard;
            }
        })?;

    let _ = REAPER.set(());
    Ok(())
}

fn stash_bio_kek_with_ttl(kek: Zeroizing<[u8; 32]>, ttl: Duration) -> Option<String> {
    if start_bio_cleanup().is_err() {
        return None;
    }
    let (lock, cvar) = &*STATE;
    let mut map = lock.lock().ok()?;
    let now = Instant::now();
    prune_locked(&mut map, now);
    while map.len() >= MAX_SLOTS {
        let Some(oldest) = map.iter().min_by_key(|(_, s)| s.expires).map(|(k, _)| k.clone()) else {
            break;
        };
        map.remove(&oldest);
    }
    let token = Uuid::new_v4().to_string();
    map.insert(token.clone(), Slot { kek, expires: now + ttl });
    cvar.notify_one();
    Some(token)
}

/// Stash a 32-byte slot KEK for one-shot consumption and return an opaque UUID token.
/// Refuses to stash if the background cleanup thread cannot be started.
pub fn stash_bio_kek(kek: Zeroizing<[u8; 32]>) -> Option<String> {
    stash_bio_kek_with_ttl(kek, TTL)
}

/// Take and remove a previously stashed 32-byte slot KEK (one-shot; returns `None` if missing or expired).
pub fn take_bio_kek(token: &str) -> Option<Zeroizing<[u8; 32]>> {
    if token.is_empty() {
        return None;
    }
    let (lock, cvar) = &*STATE;
    let mut map = lock.lock().ok()?;
    let now = Instant::now();
    prune_locked(&mut map, now);
    let out = map.remove(token).filter(|s| s.expires > now).map(|s| s.kek);
    if out.is_some() {
        cvar.notify_one();
    }
    out
}

/// Explicitly discard an unused token (e.g. when the user cancels BiometricPrompt).
pub fn discard_bio_kek(token: &str) {
    if token.is_empty() {
        return;
    }
    let (lock, cvar) = &*STATE;
    if let Ok(mut map) = lock.lock() {
        if map.remove(token).is_some() {
            cvar.notify_one();
        }
    }
}

/// Wipe all pending biometric KEK and app-lock unlock tokens immediately (called on Quick Lock / `lock_all`).
pub fn clear_all_bio_keks() {
    let (lock, cvar) = &*STATE;
    if let Ok(mut map) = lock.lock() {
        map.clear();
        cvar.notify_one();
    }
    clear_app_lock_tokens();
}

const APP_LOCK_TTL: Duration = Duration::from_secs(30);

static APP_LOCK_TOKENS: LazyLock<Mutex<BTreeMap<String, Instant>>> =
    LazyLock::new(|| Mutex::new(BTreeMap::new()));

/// Stashes a one-shot biometric confirmation token after the host (`QuickUnlockPrompt` + `CryptoObject`)
/// verifies the user's fingerprint. Rust's `app_lock_mark_biometric_unlocked` requires this
/// token so Dart cannot flip `AppLockState::Unlocked` without native biometric verification.
pub fn stash_app_lock_token() -> Option<String> {
    let mut map = APP_LOCK_TOKENS.lock().ok()?;
    let now = Instant::now();
    map.retain(|_, exp| *exp > now);
    while map.len() >= MAX_SLOTS {
        let Some(oldest) = map.iter().min_by_key(|(_, exp)| **exp).map(|(k, _)| k.clone()) else {
            break;
        };
        map.remove(&oldest);
    }
    let token = Uuid::new_v4().to_string();
    map.insert(token.clone(), now + APP_LOCK_TTL);
    Some(token)
}

/// Consumes a previously stashed one-shot app-lock biometric token. Returns `true` ONLY once within TTL.
pub fn take_app_lock_token(token: &str) -> bool {
    if token.is_empty() {
        return false;
    }
    let Ok(mut map) = APP_LOCK_TOKENS.lock() else {
        return false;
    };
    let now = Instant::now();
    map.retain(|_, exp| *exp > now);
    map.remove(token).is_some_and(|exp| exp > now)
}

/// Wipes all pending app-lock biometric tokens immediately.
pub fn clear_app_lock_tokens() {
    if let Ok(mut map) = APP_LOCK_TOKENS.lock() {
        map.clear();
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    #[test]
    fn reaper_wipes_expired_slot_without_subsequent_calls() {
        clear_all_bio_keks();
        let token = stash_bio_kek_with_ttl(Zeroizing::new([0x5A; 32]), Duration::from_millis(40))
            .expect("stash with short ttl");
        // Wait past TTL without calling take/stash/discard; the background reaper must evict it.
        std::thread::sleep(Duration::from_millis(120));
        let (lock, _) = &*STATE;
        let remaining = lock.lock().unwrap().contains_key(&token);
        assert!(!remaining, "background reaper must remove expired KEK automatically");
        assert!(take_bio_kek(&token).is_none());
    }

    #[test]
    fn app_lock_token_is_single_use_and_wiped_on_clear() {
        clear_all_bio_keks();
        let tok = stash_app_lock_token().expect("stash app lock token");
        assert!(!take_app_lock_token(""));
        assert!(!take_app_lock_token("not-a-real-token"));
        assert!(take_app_lock_token(&tok));
        assert!(!take_app_lock_token(&tok), "token must be single-use");

        let tok2 = stash_app_lock_token().expect("stash second token");
        clear_all_bio_keks();
        assert!(!take_app_lock_token(&tok2), "Quick Lock must wipe pending app-lock tokens");
    }
}
