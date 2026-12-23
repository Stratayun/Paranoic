//! Persistent pause after wrong vault passwords: the in-memory limiter
//! was reset by restarting the app. Here each failure is written before it is reported, and a
//! success clears it, as the Safe already does.
//!
//! - One entry per vault, keyed by a BLAKE3 of its location: no path is stored.
//! - Delay 1, 2, 4, 8, 16, then 30 s. A pause is kept as "set at" + "length": a
//!   clock moved backwards restarts the same pause (never longer than 30 s from now) instead
//!   of refusing until the clock catches up; a clock moved forwards ends it, as for the Safe.
//! - Only `WrongPassword` counts. Damaged files, I/O errors and refusals change nothing.
//! - A damaged or unreadable state file never lifts a pause: every vault gets the
//!   longest pause once, and the file is rewritten. A failure that cannot be written is
//!   reported as an error instead of being forgotten.
use std::{collections::BTreeMap, path::PathBuf, sync::Mutex};
use crate::{BridgeError, Result};

const FILE: &str = "password-attempts-v2.json";
const MAX_WAIT_MS: u64 = 30_000;
const MAX_ENTRIES: usize = 512;
/// Applies to every vault: set when the state file was found damaged.
const ALL: &str = "*";

#[derive(Clone, Copy, Default, serde::Serialize, serde::Deserialize)]
struct Entry { level: u8, set_ms: u64, wait_ms: u64 }
impl Entry {
    /// Remaining wait at `now`, after moving a pause set "in the future" (clock went back) to now.
    fn remaining(&mut self, now: u64) -> u64 {
        if self.set_ms > now { self.set_ms = now; }
        (self.set_ms + self.wait_ms.min(MAX_WAIT_MS)).saturating_sub(now)
    }
}

pub(crate) struct PasswordGate { path: PathBuf, lock: Mutex<()> }

fn now_ms() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

impl PasswordGate {
    pub(crate) fn new(state_root: &std::path::Path) -> Self { Self { path: state_root.join(FILE), lock: Mutex::new(()) } }

    /// A key for a vault location; the location itself is not stored.
    pub(crate) fn key(kind: &str, storage: &str, path: &str) -> String {
        let mut hasher = blake3::Hasher::new_derive_key("paranoic password attempts v1");
        for part in [kind, storage, path] { hasher.update(&(part.len() as u64).to_le_bytes()); hasher.update(part.as_bytes()); }
        hasher.finalize().to_hex().to_string()
    }

    /// The stored pauses. Absent file: none. Present but unreadable or damaged: the longest pause
    /// for every vault, written back so it counts from now.
    fn load(&self) -> BTreeMap<String, Entry> {
        match std::fs::read(&self.path) {
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => BTreeMap::new(),
            read => match read.ok().and_then(|bytes| serde_json::from_slice::<BTreeMap<String, Entry>>(&bytes).ok()) {
                Some(entries) => entries,
                None => {
                    let entries = BTreeMap::from([(ALL.to_owned(), Entry { level: 6, set_ms: now_ms(), wait_ms: MAX_WAIT_MS })]);
                    let _ = self.store(&entries);
                    entries
                }
            },
        }
    }
    fn store(&self, entries: &BTreeMap<String, Entry>) -> Result<()> {
        let bytes = serde_json::to_vec(entries).map_err(|_| BridgeError::Unavailable)?;
        let temporary = self.path.with_extension("tmp");
        let write = || -> std::io::Result<()> {
            use std::io::Write;
            let mut options = std::fs::OpenOptions::new();
            options.write(true).create(true).truncate(true);
            #[cfg(unix)] { use std::os::unix::fs::OpenOptionsExt; options.mode(0o600); }
            let mut file = options.open(&temporary)?;
            file.write_all(&bytes)?;
            file.sync_all()?;
            std::fs::rename(&temporary, &self.path)
        };
        write().map_err(|_| BridgeError::Unavailable)
    }

    /// Before the key derivation: refuse while the pause of this vault (or the global one) runs.
    pub(crate) fn admit(&self, key: &str) -> Result<()> {
        let _guard = self.lock.lock().map_err(|_| BridgeError::Unavailable)?;
        let now = now_ms();
        let mut entries = self.load();
        let mut moved = false;
        let mut wait = 0;
        for name in [key, ALL] {
            if let Some(entry) = entries.get_mut(name) {
                let before = entry.set_ms;
                wait = wait.max(entry.remaining(now));
                moved |= entry.set_ms != before;
            }
        }
        // A pause restarted after the clock went back is kept that way.
        if moved { let _ = self.store(&entries); }
        if wait > 0 { Err(BridgeError::RateLimited { retry_after_ms: wait }) } else { Ok(()) }
    }

    /// After the attempt. Returns the outcome unchanged, or the write failure of a wrong one.
    pub(crate) fn settle<T>(&self, key: &str, outcome: Result<T>) -> Result<T> {
        let wrong = matches!(outcome, Err(BridgeError::WrongPassword));
        if !wrong && outcome.is_err() { return outcome; }
        let _guard = self.lock.lock().map_err(|_| BridgeError::Unavailable)?;
        let mut entries = self.load();
        if wrong {
            let level = entries.get(key).map_or(0, |e| e.level).saturating_add(1).min(6);
            let wait_ms = ((1u64 << (level - 1)).min(30) * 1000).min(MAX_WAIT_MS);
            entries.insert(key.to_owned(), Entry { level, set_ms: now_ms(), wait_ms });
            while entries.len() > MAX_ENTRIES {
                // Drop the entry whose pause ended longest ago.
                let Some(oldest) = entries.iter().filter(|(k, _)| k.as_str() != ALL)
                    .min_by_key(|(_, e)| e.set_ms.saturating_add(e.wait_ms)).map(|(k, _)| k.clone()) else { break };
                entries.remove(&oldest);
            }
            // Persisted before the failure is reported: a restart keeps the pause.
            self.store(&entries)?;
        } else if entries.remove(key).is_some() {
            let _ = self.store(&entries);
        }
        outcome
    }
}
