// SPDX-License-Identifier: MIT
//! Process-wide admission for every expensive password derivation:
//! Argon2id of format 1.8 and of Safe/journal keys, scrypt of Cryptomator and of
//! age passwords. One budget bounds concurrent derivations and the total memory
//! in flight, so several opens cannot exhaust a phone's memory. Waiting is
//! cancellable through the caller's checkpoint; a running derivation itself
//! is not interruptible (one KDF call).
use std::{sync::{Condvar, Mutex}, time::Duration};
use crate::{CryptoError, Result};

struct State { running: u32, memory_kib: u64, max_running: u32, max_memory_kib: u64 }
static STATE: Mutex<State> = Mutex::new(State { running: 0, memory_kib: 0,
    max_running: if cfg!(target_os = "android") { 1 } else { 2 },
    // Imported header costs are unauthenticated until after Argon2. Cap mobile
    // KDF memory at 256 MiB (Strong/Desktop ceiling) to avoid Android OOM kills
    // and match `pv1::unlock`'s upper bound.
    max_memory_kib: if cfg!(target_os = "android") { 256 * 1024 } else { 1024 * 1024 },
});
static WAKE: Condvar = Condvar::new();

/// Host policy: e.g. (1, 256 MiB) on low-memory phones, (2, 1 GiB) on desktops.
pub fn set_kdf_budget(max_running: u32, max_memory_kib: u64) -> Result<()> {
    if !(1..=16).contains(&max_running) || max_memory_kib < 64 * 1024 { return Err(CryptoError::InvalidInput); }
    let mut state = STATE.lock().map_err(|_| CryptoError::Busy)?;
    state.max_running = max_running; state.max_memory_kib = max_memory_kib;
    WAKE.notify_all();
    Ok(())
}

pub struct Permit { memory_kib: u64 }
impl Drop for Permit {
    fn drop(&mut self) {
        let mut state = match STATE.lock() { Ok(s) => s, Err(e) => e.into_inner() };
        state.running = state.running.saturating_sub(1);
        state.memory_kib = state.memory_kib.saturating_sub(self.memory_kib);
        WAKE.notify_all();
    }
}

/// Check whether a derivation could fit the current memory budget without waiting.
pub fn check_memory(memory_kib: u64) -> Result<()> {
    let state = STATE.lock().map_err(|_| CryptoError::Busy)?;
    if memory_kib > state.max_memory_kib { return Err(CryptoError::LimitExceeded); }
    Ok(())
}

/// Wait for a slot with `memory_kib` of KDF memory. The permit is held only
/// for the derivation itself.
/// A request larger than the whole budget fails instead of waiting forever.
pub fn admit(memory_kib: u64, checkpoint: &mut dyn FnMut() -> Result<()>) -> Result<Permit> {
    let mut state = STATE.lock().map_err(|_| CryptoError::Busy)?;
    loop {
        if memory_kib > state.max_memory_kib { return Err(CryptoError::LimitExceeded); }
        if state.running < state.max_running && state.memory_kib + memory_kib <= state.max_memory_kib {
            state.running += 1; state.memory_kib += memory_kib;
            return Ok(Permit { memory_kib });
        }
        drop(state);
        checkpoint()?;
        state = STATE.lock().map_err(|_| CryptoError::Busy)?;
        state = WAKE.wait_timeout(state, Duration::from_millis(100)).map_err(|_| CryptoError::Busy)?.0;
    }
}

