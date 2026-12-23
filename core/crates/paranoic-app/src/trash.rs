//! Same-volume Trash v2:
//! - Hidden `.pfm-trash` directory in the root of each writable local place (app memory, phone storage,
//!   SD card, USB drive) with `.nomedia` (gallery isolation) and `.volume-id` (stable volume binding).
//! - Same-volume journaled `Move` (`Conflict::Refuse`) under a random `<uuid>` name — O(1) rename,
//!   same inode, zero copying regardless of file size.
//! - Encrypted vaults (`paranoic.vault` / Cryptomator) are never accepted into `.pfm-trash` — they delete
//!   directly and permanently with explicit confirmation.
//! - Versioned sealed catalog (`state/trash.bin` + `trash.bin.prev` + atomic `trash.bin.tmp` with
//!   readback verification and directory fsync). Never downgrades a previously sealed catalog to
//!   plaintext, never silently turns Keystore errors or corruption into an empty catalog.
//! - Pure read-only `trash_count()`, `trash_stats()`, `trash_list()`, `trash_list_page()` (O(1) stats,
//!   indexed by UUID, pre-sorted) completely decoupled from a single serialized mutation queue.
//! - Auto-purge uses strictly confirmed `deleted_ms` (never `mtime`), skips offline/mismatched volumes,
//!   skips non-`Ready` / `Orphaned` entries, and pauses on large forward system-clock jumps.
//! - Non-blocking folder move: folders rename immediately (`size_pending = true`) and compute sizes in
//!   a cancellable low-priority background thread.

use crate::{App, AppError, Conflict, JobPhase, Result, Spot};
use paranoic_bridge::RecordSealer;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::io::{ErrorKind, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, RwLock, Weak};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// Hidden folder name in the root of each supported place (never starts with `.paranoic`).
pub const TRASH_DIR: &str = ".pfm-trash";
const NOMEDIA_FILE: &str = ".nomedia";
const VOLUME_ID_FILE: &str = ".volume-id";

const SEALED_V1: &[u8] = b"PTS1";
const PLAIN_V1: &[u8] = b"PTJ1";
const SEALED_V2: &[u8] = b"PTS2";
const PLAIN_V2: &[u8] = b"PTJ2";
const CATALOG_VERSION: u32 = 2;

const CATALOG_LIMIT: usize = 20_000;
const FOLDER_WALK_LIMIT: usize = 5_000;
const FOLDER_WALK_DEPTH: usize = 64;
const LOCAL_PARALLELISM: usize = 4;
const REMOVABLE_PARALLELISM: usize = 2;
const JOB_TIMEOUT: Duration = Duration::from_secs(300);
/// Grace period added to the user's retention window before treating a forward clock delta as
/// an anomalous system clock jump (prevents false pauses after normal multi-day absences).
const CLOCK_JUMP_GRACE_MS: u64 = 7 * 86_400_000;
/// Minimum forward jump threshold for `trash_move` (matches minimum 7d retention + 7d grace).
const MIN_CLOCK_JUMP_THRESHOLD_MS: u64 = 14 * 86_400_000;
/// Bounds of the check for an encrypted folder inside a deleted one; past them the answer is `Unknown`.
const VAULT_SCAN_DIRS: usize = 100_000;
const VAULT_SCAN_TIME: Duration = Duration::from_secs(4);
/// The same for places that are listed through a provider (SAF folders, servers).
const VAULT_SCAN_REMOTE_DIRS: usize = 300;

/// Explicit support level for a place before offering delete vs trash.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrashSupport {
    /// Local writable volume supporting `.pfm-trash` rename.
    Supported,
    /// SAF, WebDAV server, read-only, or encrypted vault: requires explicit permanent delete.
    Unsupported,
    /// Temporary error, offline volume, or locked/corrupt trash catalog: MUST stop, never fall back to permanent delete.
    Unavailable,
}

/// Explicit lifecycle state of `state/trash.bin`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrashCatalogState {
    Ready,
    Missing,
    Locked,
    Corrupt,
    Recovering,
}

/// Lifecycle state of an individual trash entry.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum TrashEntryState {
    #[serde(alias = "Pending")]
    Moving,
    Ready,
    Restoring,
    Purging,
    NeedsAttention,
    Orphaned,
}

/// Classification of filesystem metadata probe results.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum PayloadStatus {
    Present,
    Missing,
    PermissionDenied,
    VolumeOffline,
    IoError,
}

/// O(1) summary stats for the Files hub & Trash screen header.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TrashStats {
    pub ready_count: u32,
    pub total_bytes: u64,
    pub unavailable_count: u32,
    pub pending_count: u32,
    pub orphaned_count: u32,
    pub catalog_state: TrashCatalogState,
    pub clock_jump_paused: bool,
}

/// One item requested to be moved into trash.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TrashTarget {
    pub at: Spot,
    pub folder: bool,
}

/// Strong local filesystem identity pinned across content verification and Trash/Delete.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct ExpectedLocalIdentity {
    pub dev: u64,
    pub ino: u64,
    pub size: u64,
    pub mtime_ns: i128,
}

impl ExpectedLocalIdentity {
    pub fn capture(path: &Path) -> Option<Self> {
        let meta = std::fs::symlink_metadata(path).ok()?;
        if !meta.file_type().is_file() {
            return None;
        }
        Self::from_metadata(&meta)
    }

    pub fn from_metadata(meta: &std::fs::Metadata) -> Option<Self> {
        if !meta.file_type().is_file() {
            return None;
        }
        let mtime_ns = meta
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_nanos() as i128)
            .unwrap_or(0);
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt;
            Some(Self {
                dev: meta.dev(),
                ino: meta.ino(),
                size: meta.len(),
                mtime_ns,
            })
        }
        #[cfg(not(unix))]
        {
            Some(Self {
                dev: 0,
                ino: 0,
                size: meta.len(),
                mtime_ns,
            })
        }
    }

    pub fn matches(&self, meta: &std::fs::Metadata) -> bool {
        Self::from_metadata(meta).is_some_and(|now| now == *self)
    }

    pub fn same_inode(&self, other: &Self) -> bool {
        self.ino != 0 && self.dev == other.dev && self.ino == other.ino
    }
}

/// One item currently stored in the trash catalog.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TrashItem {
    pub id: String,
    pub place_id: String,
    pub path: String,
    pub name: String,
    pub folder: bool,
    pub bytes: u64,
    /// True when a folder exceeded the 5 000-entry size walk limit (UI displays `≥`).
    pub approx: bool,
    /// True while background folder size calculation is still running.
    pub size_pending: bool,
    pub deleted_ms: u64,
    /// First discovery timestamp for `Orphaned` payloads.
    pub discovered_ms: u64,
    /// Best-effort detected content type for `Orphaned` files (e.g. `image/jpeg`, `application/pdf`, `folder`).
    pub detected_kind: Option<String>,
    pub state: TrashEntryState,
    /// True when the item's volume/place is currently mounted and its volume identity matches.
    pub available: bool,
}

/// A single item failure inside a batch trash operation.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TrashFailure {
    pub at: Spot,
    pub error: AppError,
}

/// Batch outcome for `trash_move`, `trash_restore`, and `trash_purge`.
#[derive(Clone, Debug, PartialEq, Eq, Default)]
pub struct TrashReport {
    pub items: Vec<Spot>,
    /// UUIDs of catalog entries that succeeded (for exact UI matching when duplicate names exist).
    pub succeeded_ids: Vec<String>,
    pub failed: Vec<TrashFailure>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct CatalogEntry {
    id: String,
    place_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    volume_id: Option<String>,
    path: String,
    folder: bool,
    bytes: u64,
    #[serde(default)]
    approx: bool,
    #[serde(default)]
    size_pending: bool,
    deleted_ms: u64,
    #[serde(default)]
    discovered_ms: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    detected_kind: Option<String>,
    state: TrashEntryState,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    op_job_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    op_started_ms: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    op_target_path: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct CatalogDoc {
    version: u32,
    generation: u64,
    #[serde(default)]
    last_clock_ms: u64,
    /// Persisted clock-jump guard: once set, auto-purge stays blocked across restarts and new moves
    /// until the user explicitly confirms or the system clock returns within the trusted range.
    #[serde(default)]
    clock_jump_paused: bool,
    #[serde(default)]
    volumes: HashMap<String, String>,
    entries: Vec<CatalogEntry>,
}

impl Default for CatalogDoc {
    fn default() -> Self {
        Self {
            version: CATALOG_VERSION,
            generation: 0,
            last_clock_ms: 0,
            clock_jump_paused: false,
            volumes: HashMap::new(),
            entries: Vec::new(),
        }
    }
}

struct CatalogInner {
    state: TrashCatalogState,
    /// True once a sealed (`PTS1`/`PTS2`) catalog has been seen or written; forbids silent plaintext downgrade.
    was_sealed: bool,
    doc: CatalogDoc,
    by_id: HashMap<String, usize>,
    /// Pre-sorted entry indices (newest first) for fast reads without re-sorting unchanged catalog.
    sorted_indices: Vec<usize>,
    /// Aggregated `Ready` counts per `(place_id, volume_id)` so `trash_stats` is O(volumes) = O(1).
    ready_by_volume: HashMap<(String, Option<String>), u32>,
    ready_count: u32,
    total_bytes: u64,
    pending_count: u32,
    orphaned_count: u32,
}

impl CatalogInner {
    fn new(state: TrashCatalogState, was_sealed: bool, doc: CatalogDoc) -> Self {
        let mut inner = Self {
            state,
            was_sealed,
            doc,
            by_id: HashMap::new(),
            sorted_indices: Vec::new(),
            ready_by_volume: HashMap::new(),
            ready_count: 0,
            total_bytes: 0,
            pending_count: 0,
            orphaned_count: 0,
        };
        inner.rebuild_index();
        inner
    }

    fn rebuild_index(&mut self) {
        self.by_id.clear();
        self.by_id.reserve(self.doc.entries.len());
        self.sorted_indices.clear();
        self.sorted_indices.reserve(self.doc.entries.len());
        self.ready_by_volume.clear();
        let mut ready_count = 0u32;
        let mut total_bytes = 0u64;
        let mut pending_count = 0u32;
        let mut orphaned_count = 0u32;
        for (idx, e) in self.doc.entries.iter().enumerate() {
            self.by_id.insert(e.id.clone(), idx);
            match e.state {
                TrashEntryState::Ready => {
                    ready_count = ready_count.saturating_add(1);
                    total_bytes = total_bytes.saturating_add(e.bytes);
                    let vol_key = (e.place_id.clone(), e.volume_id.clone());
                    let count = self.ready_by_volume.entry(vol_key).or_insert(0);
                    *count = count.saturating_add(1);
                    self.sorted_indices.push(idx);
                }
                TrashEntryState::Orphaned => {
                    orphaned_count = orphaned_count.saturating_add(1);
                    total_bytes = total_bytes.saturating_add(e.bytes);
                    self.sorted_indices.push(idx);
                }
                TrashEntryState::NeedsAttention => {
                    self.sorted_indices.push(idx);
                }
                TrashEntryState::Moving | TrashEntryState::Restoring | TrashEntryState::Purging => {
                    pending_count = pending_count.saturating_add(1);
                }
            }
        }
        let entries = &self.doc.entries;
        self.sorted_indices.sort_by(|&a, &b| {
            let ea = &entries[a];
            let eb = &entries[b];
            let ta = if ea.deleted_ms > 0 { ea.deleted_ms } else { ea.discovered_ms };
            let tb = if eb.deleted_ms > 0 { eb.deleted_ms } else { eb.discovered_ms };
            tb.cmp(&ta).then_with(|| ea.path.cmp(&eb.path)).then_with(|| ea.id.cmp(&eb.id))
        });
        self.ready_count = ready_count;
        self.total_bytes = total_bytes;
        self.pending_count = pending_count;
        self.orphaned_count = orphaned_count;
    }
}

struct SizeTask {
    id: String,
    payload_path: PathBuf,
}

struct SizeWorkerState {
    queue: Vec<SizeTask>,
    shutdown: bool,
}

pub(crate) struct TrashCatalog {
    file: PathBuf,
    prev_file: PathBuf,
    sealer: Arc<dyn RecordSealer>,
    /// Single serialized mutation queue: prevents concurrent mutations from racing or dropping entries.
    mutation_lock: Mutex<()>,
    inner: RwLock<CatalogInner>,
    writes: AtomicU64,
    size_queue: Mutex<SizeWorkerState>,
    size_cv: Condvar,
    size_worker_started: AtomicBool,
}

impl Drop for TrashCatalog {
    fn drop(&mut self) {
        if let Ok(mut q) = self.size_queue.lock() {
            q.shutdown = true;
            q.queue.clear();
            self.size_cv.notify_all();
        }
    }
}

enum DecodeOutcome {
    Ok(CatalogDoc, bool),
    Locked,
    Corrupt,
}

fn decode_catalog_bytes(bytes: &[u8], sealer: &dyn RecordSealer) -> DecodeOutcome {
    if let Some(body) = bytes.strip_prefix(SEALED_V2) {
        if !sealer.available() {
            return DecodeOutcome::Locked;
        }
        let opened = sealer.open(body.to_vec());
        if opened.error != 0 {
            return classify_sealer_open_failure(opened.error, sealer);
        }
        return match serde_json::from_slice::<CatalogDoc>(&opened.data) {
            Ok(doc) => DecodeOutcome::Ok(doc, true),
            Err(_) => DecodeOutcome::Corrupt,
        };
    }
    if let Some(body) = bytes.strip_prefix(SEALED_V1) {
        if !sealer.available() {
            return DecodeOutcome::Locked;
        }
        let opened = sealer.open(body.to_vec());
        if opened.error != 0 {
            return classify_sealer_open_failure(opened.error, sealer);
        }
        return match serde_json::from_slice::<Vec<CatalogEntry>>(&opened.data) {
            Ok(entries) => DecodeOutcome::Ok(
                CatalogDoc {
                    version: CATALOG_VERSION,
                    generation: 1,
                    last_clock_ms: 0,
                    clock_jump_paused: false,
                    volumes: HashMap::new(),
                    entries,
                },
                true,
            ),
            Err(_) => DecodeOutcome::Corrupt,
        };
    }
    if let Some(body) = bytes.strip_prefix(PLAIN_V2) {
        if sealer.established() {
            return DecodeOutcome::Corrupt;
        }
        return match serde_json::from_slice::<CatalogDoc>(body) {
            Ok(doc) => DecodeOutcome::Ok(doc, false),
            Err(_) => DecodeOutcome::Corrupt,
        };
    }
    if let Some(body) = bytes.strip_prefix(PLAIN_V1) {
        if sealer.established() {
            return DecodeOutcome::Corrupt;
        }
        return match serde_json::from_slice::<Vec<CatalogEntry>>(body) {
            Ok(entries) => DecodeOutcome::Ok(
                CatalogDoc {
                    version: CATALOG_VERSION,
                    generation: 1,
                    last_clock_ms: 0,
                    clock_jump_paused: false,
                    volumes: HashMap::new(),
                    entries,
                },
                false,
            ),
            Err(_) => DecodeOutcome::Corrupt,
        };
    }
    DecodeOutcome::Corrupt
}

/// Distinguishes a temporarily unavailable/locked Keystore from genuine ciphertext corruption.
/// Note: Android `RustKeys.open()` returns `error == 1` both when Keystore is locked and when GCM
/// authentication fails on corrupted bytes, so we always probe whether the sealer itself is healthy.
fn classify_sealer_open_failure(error: u32, sealer: &dyn RecordSealer) -> DecodeOutcome {
    if error == 2 || !sealer.available() {
        return DecodeOutcome::Locked;
    }
    // Probe whether the sealer itself is currently functional on a dummy record.
    let probe = sealer.seal(b"pfm-probe".to_vec());
    if probe.error != 0 {
        return DecodeOutcome::Locked;
    }
    let opened = sealer.open(probe.data);
    if opened.error != 0 || opened.data != b"pfm-probe" {
        DecodeOutcome::Locked
    } else {
        DecodeOutcome::Corrupt
    }
}

fn read_file_optional(path: &Path) -> std::io::Result<Option<Vec<u8>>> {
    match std::fs::read(path) {
        Ok(b) => Ok(Some(b)),
        Err(e) if e.kind() == ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e),
    }
}

fn write_atomic_verified(target: &Path, prev_target: Option<&Path>, bytes: &[u8], expected_prefix: &[u8]) -> Result<()> {
    let tmp = target.with_extension("tmp");
    let write_and_verify = || -> std::io::Result<()> {
        let mut opts = std::fs::OpenOptions::new();
        opts.write(true).create(true).truncate(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            opts.mode(0o600);
        }
        let mut f = opts.open(&tmp)?;
        f.write_all(bytes)?;
        f.sync_all()?;
        drop(f);

        // Pre-publish integrity verification: read back prefix and byte length.
        let mut verify = std::fs::File::open(&tmp)?;
        let len = verify.metadata()?.len();
        if len != bytes.len() as u64 {
            return Err(std::io::Error::other("catalog length mismatch"));
        }
        let mut head = vec![0u8; expected_prefix.len()];
        verify.read_exact(&mut head)?;
        if head != expected_prefix {
            return Err(std::io::Error::other("catalog prefix mismatch"));
        }
        drop(verify);

        // Preserve previous valid encrypted catalog as `trash.bin.prev` before replacing.
        if let Some(prev) = prev_target {
            if let Ok(existing) = std::fs::read(target) {
                if existing.starts_with(SEALED_V2)
                    || existing.starts_with(PLAIN_V2)
                    || existing.starts_with(SEALED_V1)
                    || existing.starts_with(PLAIN_V1)
                {
                    let prev_tmp = prev.with_extension("prev.tmp");
                    let mut popts = std::fs::OpenOptions::new();
                    popts.write(true).create(true).truncate(true);
                    #[cfg(unix)]
                    {
                        use std::os::unix::fs::OpenOptionsExt;
                        popts.mode(0o600);
                    }
                    if let Ok(mut pf) = popts.open(&prev_tmp) {
                        if pf.write_all(&existing).is_ok() && pf.sync_all().is_ok() {
                            drop(pf);
                            let _ = std::fs::rename(&prev_tmp, prev);
                        }
                    }
                }
            }
        }

        std::fs::rename(&tmp, target)?;
        #[cfg(unix)]
        if let Some(parent) = target.parent() {
            if let Ok(dir) = std::fs::File::open(parent) {
                let _ = dir.sync_all();
            }
        }
        Ok(())
    };
    write_and_verify().map_err(|_| AppError::Unavailable)
}

impl TrashCatalog {
    pub(crate) fn open(state: &Path, sealer: Arc<dyn RecordSealer>) -> Result<Arc<Self>> {
        let file = state.join("trash.bin");
        let prev_file = state.join("trash.bin.prev");
        let (catalog_state, was_sealed, doc) = Self::load_state(&file, &prev_file, sealer.as_ref());
        Ok(Arc::new(Self {
            file,
            prev_file,
            sealer,
            mutation_lock: Mutex::new(()),
            inner: RwLock::new(CatalogInner::new(catalog_state, was_sealed, doc)),
            writes: AtomicU64::new(0),
            size_queue: Mutex::new(SizeWorkerState {
                queue: Vec::new(),
                shutdown: false,
            }),
            size_cv: Condvar::new(),
            size_worker_started: AtomicBool::new(false),
        }))
    }

    fn load_state(file: &Path, prev_file: &Path, sealer: &dyn RecordSealer) -> (TrashCatalogState, bool, CatalogDoc) {
        let main_bytes = match read_file_optional(file) {
            Ok(b) => b,
            Err(_) => return (TrashCatalogState::Corrupt, sealer.available(), CatalogDoc::default()),
        };
        if let Some(bytes) = main_bytes {
            let main_sealed = bytes.starts_with(SEALED_V2) || bytes.starts_with(SEALED_V1);
            match decode_catalog_bytes(&bytes, sealer) {
                DecodeOutcome::Ok(doc, sealed) => return (TrashCatalogState::Ready, sealed, doc),
                DecodeOutcome::Locked => return (TrashCatalogState::Locked, true, CatalogDoc::default()),
                DecodeOutcome::Corrupt => {
                    // Attempt fallback recovery from `trash.bin.prev`.
                    if let Ok(Some(prev_bytes)) = read_file_optional(prev_file) {
                        if let DecodeOutcome::Ok(doc, sealed) = decode_catalog_bytes(&prev_bytes, sealer) {
                            return (TrashCatalogState::Recovering, sealed || main_sealed, doc);
                        }
                    }
                    return (TrashCatalogState::Corrupt, main_sealed, CatalogDoc::default());
                }
            }
        }
        // Main file missing: check `trash.bin.prev` before treating as fresh.
        if let Ok(Some(prev_bytes)) = read_file_optional(prev_file) {
            let prev_sealed = prev_bytes.starts_with(SEALED_V2) || prev_bytes.starts_with(SEALED_V1);
            match decode_catalog_bytes(&prev_bytes, sealer) {
                DecodeOutcome::Ok(doc, sealed) => return (TrashCatalogState::Recovering, sealed, doc),
                DecodeOutcome::Locked => return (TrashCatalogState::Locked, true, CatalogDoc::default()),
                DecodeOutcome::Corrupt => return (TrashCatalogState::Corrupt, prev_sealed, CatalogDoc::default()),
            }
        }
        // Neither `trash.bin` nor `trash.bin.prev` exists: genuine fresh catalog.
        (TrashCatalogState::Ready, sealer.available(), CatalogDoc::default())
    }

    fn state(&self) -> TrashCatalogState {
        self.inner.read().map(|i| i.state).unwrap_or(TrashCatalogState::Corrupt)
    }

    fn ensure_readable(&self) -> Result<()> {
        match self.state() {
            TrashCatalogState::Ready | TrashCatalogState::Recovering => Ok(()),
            TrashCatalogState::Locked => Err(AppError::DeviceKey),
            TrashCatalogState::Corrupt => Err(AppError::Damaged),
            TrashCatalogState::Missing => Err(AppError::Unavailable),
        }
    }

    fn ensure_writable(&self) -> Result<()> {
        match self.state() {
            TrashCatalogState::Ready => Ok(()),
            TrashCatalogState::Locked => Err(AppError::DeviceKey),
            TrashCatalogState::Corrupt => Err(AppError::Damaged),
            TrashCatalogState::Recovering | TrashCatalogState::Missing => Err(AppError::Unavailable),
        }
    }

    /// Re-attempts opening `state/trash.bin` (useful when Keystore was temporarily locked).
    fn retry_open(&self) -> TrashCatalogState {
        let _mut_guard = match self.mutation_lock.lock() {
            Ok(g) => g,
            Err(_) => return TrashCatalogState::Corrupt,
        };
        let (state, was_sealed, doc) = Self::load_state(&self.file, &self.prev_file, self.sealer.as_ref());
        if let Ok(mut inner) = self.inner.write() {
            *inner = CatalogInner::new(state, was_sealed, doc);
        }
        state
    }

    /// Persists an updated catalog doc atomically under `mutation_lock`.
    /// Refuses silent downgrade from sealed to plaintext and skips disk write if unchanged.
    fn commit_doc<T>(&self, allow_recovering: bool, change: impl FnOnce(&mut CatalogDoc) -> Result<(bool, T)>) -> Result<T> {
        let mut inner = self.inner.write().map_err(|_| AppError::Unavailable)?;
        match inner.state {
            TrashCatalogState::Ready => {}
            TrashCatalogState::Recovering if allow_recovering => {}
            TrashCatalogState::Locked => return Err(AppError::DeviceKey),
            TrashCatalogState::Corrupt => return Err(AppError::Damaged),
            _ => return Err(AppError::Unavailable),
        }
        let mut next = inner.doc.clone();
        let (dirty, result) = change(&mut next)?;
        if !dirty && inner.state == TrashCatalogState::Ready {
            return Ok(result);
        }
        next.version = CATALOG_VERSION;
        next.generation = next.generation.saturating_add(1);
        let json = zeroize::Zeroizing::new(serde_json::to_vec(&next).map_err(|_| AppError::Unavailable)?);
        let (bytes, prefix): (Vec<u8>, &[u8]) = if self.sealer.available() {
            let sealed = self.sealer.seal(json.to_vec());
            if sealed.error != 0 {
                return Err(AppError::DeviceKey);
            }
            ([SEALED_V2, &sealed.data].concat(), SEALED_V2)
        } else if inner.was_sealed {
            // never silently downgrade a previously sealed catalog to plaintext!
            return Err(AppError::DeviceKey);
        } else {
            ([PLAIN_V2, &json[..]].concat(), PLAIN_V2)
        };
        write_atomic_verified(&self.file, Some(&self.prev_file), &bytes, prefix)?;
        if prefix == SEALED_V2 {
            inner.was_sealed = true;
        }
        inner.state = TrashCatalogState::Ready;
        inner.doc = next;
        inner.rebuild_index();
        self.writes.fetch_add(1, Ordering::Relaxed);
        Ok(result)
    }

    #[cfg(any(test, feature = "test-hooks"))]
    fn write_count(&self) -> u64 {
        self.writes.load(Ordering::Relaxed)
    }

    /// Enqueues a folder for non-blocking background size calculation.
    fn enqueue_folder_size(self: &Arc<Self>, id: String, payload_path: PathBuf) {
        if !self.size_worker_started.swap(true, Ordering::SeqCst) {
            let weak: Weak<TrashCatalog> = Arc::downgrade(self);
            let _ = std::thread::Builder::new()
                .name("trash-size".into())
                .spawn(move || run_size_worker(weak));
        }
        if let Ok(mut q) = self.size_queue.lock() {
            if !q.shutdown {
                q.queue.push(SizeTask { id, payload_path });
                self.size_cv.notify_one();
            }
        }
    }

    fn is_entry_still_sizable(&self, id: &str) -> bool {
        let Ok(inner) = self.inner.read() else { return false };
        inner
            .by_id
            .get(id)
            .and_then(|&idx| inner.doc.entries.get(idx))
            .is_some_and(|e| e.size_pending && matches!(e.state, TrashEntryState::Ready | TrashEntryState::Orphaned))
    }

    fn finish_folder_size(&self, id: &str, bytes: u64, approx: bool) {
        // Update in-memory entry & O(1) stats immediately without blocking mutations;
        // persist cleanly if mutation_lock is uncontended (or next mutation persists it).
        if let Ok(mut inner) = self.inner.write() {
            if let Some(&idx) = inner.by_id.get(id) {
                if let Some(entry) = inner.doc.entries.get_mut(idx) {
                    if entry.size_pending && matches!(entry.state, TrashEntryState::Ready | TrashEntryState::Orphaned) {
                        let prev = entry.bytes;
                        entry.bytes = bytes;
                        entry.approx = approx;
                        entry.size_pending = false;
                        inner.total_bytes = inner.total_bytes.saturating_sub(prev).saturating_add(bytes);
                    }
                }
            }
        }
    }
}

fn run_size_worker(weak: Weak<TrashCatalog>) {
    loop {
        let Some(catalog) = weak.upgrade() else { return };
        let task = {
            let mut q = match catalog.size_queue.lock() {
                Ok(g) => g,
                Err(_) => return,
            };
            while q.queue.is_empty() && !q.shutdown {
                q = match catalog.size_cv.wait(q) {
                    Ok(g) => g,
                    Err(_) => return,
                };
            }
            if q.shutdown {
                return;
            }
            q.queue.remove(0)
        };
        if !catalog.is_entry_still_sizable(&task.id) {
            continue;
        }
        if let Some((bytes, approx)) = measure_folder_cancellable(&task.payload_path, || catalog.is_entry_still_sizable(&task.id)) {
            catalog.finish_folder_size(&task.id, bytes, approx);
        }
    }
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// Validates a trash payload ID: strict UUID/alphanumeric token, never `.nomedia`, `.volume-id`, or path traversal.
fn valid_trash_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 128
        && id != "."
        && id != ".."
        && id != NOMEDIA_FILE
        && id != VOLUME_ID_FILE
        && !id.contains('/')
        && !id.contains('\\')
        && !id.contains('\0')
}

fn valid_rel_path(path: &str) -> bool {
    if path.is_empty() || path.starts_with('/') || path.ends_with('/') || path.contains('\\') || path.contains('\0') {
        return false;
    }
    let mut parts = path.split('/');
    let Some(first) = parts.next() else { return false };
    if first == TRASH_DIR || first.is_empty() || first == "." || first == ".." {
        return false;
    }
    for part in parts {
        if part.is_empty() || part == "." || part == ".." {
            return false;
        }
    }
    true
}

fn split_parent_and_name(path: &str) -> (&str, &str) {
    match path.rsplit_once('/') {
        Some((parent, name)) => (parent, name),
        None => ("", path),
    }
}

fn join_rel(parent: &str, name: &str) -> String {
    if parent.is_empty() {
        name.to_owned()
    } else {
        format!("{parent}/{name}")
    }
}

fn numbered_name(name: &str, folder: bool, n: u32) -> String {
    if n <= 1 {
        return name.to_owned();
    }
    if !folder {
        if let Some((stem, ext)) = name.rsplit_once('.') {
            if !stem.is_empty() && !ext.is_empty() {
                return format!("{stem} ({n}).{ext}");
            }
        }
    }
    format!("{name} ({n})")
}

/// Pure eligibility rule for automatic expiration purge.
/// Never uses `mtime`; only confirmed `Ready` entries with valid `deleted_ms` qualify.
pub(crate) fn can_auto_purge(state: TrashEntryState, deleted_ms: u64, now_ms: u64, retention_ms: u64) -> bool {
    state == TrashEntryState::Ready
        && deleted_ms > 0
        && now_ms >= deleted_ms
        && now_ms - deleted_ms >= retention_ms
}

/// What is known about encrypted folders inside a folder that is about to be deleted.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NestedVault {
    /// The whole tree was checked: nothing encrypted inside.
    None,
    /// An encrypted folder is at this path of the place (the folder itself or one below it).
    Found(String),
    /// Too many folders to check in the allowed time: an encrypted folder inside is possible.
    Unknown,
}

fn has_vault_marker<'a>(mut names: impl Iterator<Item = &'a str>) -> bool {
    names.any(|name| crate::search::VAULT_MARKERS.contains(&name))
}

/// Walks `start` breadth-first; `list` returns the file names and the subfolder names of a folder.
/// `None` from `list` is a folder that cannot be read: it stays as it is, so it is skipped.
fn find_nested_vault(
    start: &str,
    max_dirs: usize,
    budget: Duration,
    mut list: impl FnMut(&str) -> Option<(Vec<String>, Vec<String>)>,
) -> NestedVault {
    let until = Instant::now() + budget;
    let mut queue = std::collections::VecDeque::from([start.to_owned()]);
    let mut opened = 0usize;
    while let Some(dir) = queue.pop_front() {
        if opened >= max_dirs || Instant::now() >= until {
            return NestedVault::Unknown;
        }
        opened += 1;
        let Some((files, folders)) = list(&dir) else { continue };
        if has_vault_marker(files.iter().map(String::as_str)) {
            return NestedVault::Found(dir);
        }
        for name in folders {
            queue.push_back(if dir.is_empty() { name } else { format!("{dir}/{name}") });
        }
    }
    NestedVault::None
}

/// Checks the folder `rel` of a local place and everything inside it. Never follows symlinks.
fn local_nested_vault(root: &Path, rel: &str) -> NestedVault {
    find_nested_vault(rel, VAULT_SCAN_DIRS, VAULT_SCAN_TIME, |dir| {
        let entries = std::fs::read_dir(root.join(dir)).ok()?;
        let (mut files, mut folders) = (Vec::new(), Vec::new());
        for entry in entries.flatten() {
            let Ok(kind) = entry.file_type() else { continue };
            let name = entry.file_name().to_string_lossy().into_owned();
            if kind.is_dir() { folders.push(name) } else { files.push(name) }
        }
        Some((files, folders))
    })
}

/// Safely resolves and creates missing parent folders inside `root` component-by-component without
/// ever traversing a symlink. Guarantees no folder is created outside `root`.
fn ensure_safe_parent_dir(root: &Path, parent_rel: &str) -> Result<PathBuf> {
    if parent_rel.is_empty() {
        return Ok(root.to_path_buf());
    }
    if !valid_rel_path(parent_rel) {
        return Err(AppError::Invalid);
    }
    let real_root = root.canonicalize().map_err(|_| AppError::Unavailable)?;
    let mut cur = root.to_path_buf();
    for seg in parent_rel.split('/') {
        if seg.is_empty() || seg == "." || seg == ".." {
            return Err(AppError::Invalid);
        }
        cur.push(seg);
        match std::fs::symlink_metadata(&cur) {
            Ok(meta) => {
                if meta.file_type().is_symlink() || !meta.file_type().is_dir() {
                    return Err(AppError::Denied);
                }
            }
            Err(e) if e.kind() == ErrorKind::NotFound => {
                std::fs::create_dir(&cur).map_err(|err| match err.kind() {
                    ErrorKind::PermissionDenied => AppError::Denied,
                    _ => AppError::Unavailable,
                })?;
                let meta = std::fs::symlink_metadata(&cur).map_err(|_| AppError::Unavailable)?;
                if meta.file_type().is_symlink() || !meta.file_type().is_dir() {
                    return Err(AppError::Denied);
                }
            }
            Err(e) if e.kind() == ErrorKind::PermissionDenied => return Err(AppError::Denied),
            Err(_) => return Err(AppError::Unavailable),
        }
    }
    let real_cur = cur.canonicalize().map_err(|_| AppError::Unavailable)?;
    if !real_cur.starts_with(&real_root) {
        return Err(AppError::Denied);
    }
    Ok(cur)
}

/// Cancellable folder size walk (never follows symlinks, bounded to `FOLDER_WALK_LIMIT` entries).
fn measure_folder_cancellable(path: &Path, mut keep_going: impl FnMut() -> bool) -> Option<(u64, bool)> {
    let meta = std::fs::symlink_metadata(path).ok()?;
    if meta.file_type().is_symlink() {
        return Some((0, false));
    }
    if meta.file_type().is_file() {
        return Some((meta.len(), false));
    }
    let mut total = 0u64;
    let mut visited = 0usize;
    let mut approx = false;
    let mut stack = vec![(path.to_path_buf(), 0usize)];
    while let Some((dir, depth)) = stack.pop() {
        if !keep_going() {
            return None;
        }
        if depth >= FOLDER_WALK_DEPTH {
            approx = true;
            continue;
        }
        let Ok(entries) = std::fs::read_dir(&dir) else { continue };
        for entry in entries.flatten() {
            visited += 1;
            if visited.is_multiple_of(64) && !keep_going() {
                return None;
            }
            if visited > FOLDER_WALK_LIMIT {
                approx = true;
                return Some((total, approx));
            }
            let Ok(ft) = entry.file_type() else { continue };
            if ft.is_symlink() {
                continue;
            }
            if ft.is_dir() {
                stack.push((entry.path(), depth + 1));
            } else if ft.is_file() {
                if let Ok(m) = entry.metadata() {
                    total = total.saturating_add(m.len());
                }
            }
        }
    }
    Some((total, approx))
}

/// Atomically writes `dir/.volume-id` via temp file + `sync_all` + `rename` + dir `sync_all`.
fn write_volume_id_atomic(dir: &Path, vol_id: &str) -> Result<()> {
    let tmp = dir.join(format!(".volume-id.tmp.{}", uuid::Uuid::new_v4()));
    let mut f = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&tmp)
        .map_err(|e| if e.kind() == ErrorKind::PermissionDenied { AppError::Denied } else { AppError::Unavailable })?;
    if f.write_all(vol_id.as_bytes()).and_then(|()| f.sync_all()).is_err() {
        let _ = std::fs::remove_file(&tmp);
        return Err(AppError::Unavailable);
    }
    drop(f);
    let target = dir.join(VOLUME_ID_FILE);
    if let Err(e) = std::fs::rename(&tmp, &target) {
        let _ = std::fs::remove_file(&tmp);
        return Err(if e.kind() == ErrorKind::PermissionDenied { AppError::Denied } else { AppError::Unavailable });
    }
    if let Ok(d) = std::fs::File::open(dir) {
        let _ = d.sync_all();
    }
    Ok(())
}

/// If `.volume-id` was truncated/deleted by power loss, checks whether physical `<uuid>` payloads inside
/// `dir` unambiguously prove this volume's prior `volume_id` from the sealed catalog.
fn recover_volume_id_from_payloads(dir: &Path, place_id: &str, existing_entries: &[CatalogEntry]) -> Option<String> {
    let mut matched: Option<&str> = None;
    for entry in existing_entries {
        if entry.place_id != place_id {
            continue;
        }
        let Some(vid) = entry.volume_id.as_deref() else { continue };
        if vid.is_empty() || vid.len() > 64 {
            continue;
        }
        if std::fs::symlink_metadata(dir.join(&entry.id)).is_ok() {
            match matched {
                None => matched = Some(vid),
                Some(prev) if prev == vid => {}
                Some(_) => return None, // Ambiguous: require explicit user rebind.
            }
        }
    }
    matched.map(str::to_owned)
}

/// Ensures `root/.pfm-trash` is a genuine directory (never a symlink), creates `.nomedia`, and
/// establishes/reads the stable per-volume `.volume-id` marker.
/// NEVER silently overwrites a damaged `.volume-id` with a fresh UUID.
fn ensure_trash_dir_and_volume(root: &Path, place_id: &str, existing_entries: &[CatalogEntry]) -> Result<String> {
    let root_meta = std::fs::symlink_metadata(root).map_err(|e| match e.kind() {
        ErrorKind::PermissionDenied => AppError::Denied,
        _ => AppError::Unavailable,
    })?;
    if !root_meta.file_type().is_dir() {
        return Err(AppError::Unavailable);
    }
    let dir = root.join(TRASH_DIR);
    match std::fs::symlink_metadata(&dir) {
        Ok(meta) => {
            if meta.file_type().is_symlink() || !meta.file_type().is_dir() {
                return Err(AppError::Denied);
            }
        }
        Err(e) if e.kind() == ErrorKind::NotFound => {
            std::fs::create_dir(&dir).map_err(|e| match e.kind() {
                ErrorKind::AlreadyExists => AppError::Conflict,
                ErrorKind::PermissionDenied => AppError::Denied,
                _ => AppError::Unavailable,
            })?;
            let meta = std::fs::symlink_metadata(&dir).map_err(|_| AppError::Unavailable)?;
            if meta.file_type().is_symlink() || !meta.file_type().is_dir() {
                return Err(AppError::Denied);
            }
        }
        Err(e) if e.kind() == ErrorKind::PermissionDenied => return Err(AppError::Denied),
        Err(_) => return Err(AppError::Unavailable),
    }

    // Create `.nomedia` safely (refuse symlink, report real write error).
    let nomedia = dir.join(NOMEDIA_FILE);
    match std::fs::symlink_metadata(&nomedia) {
        Ok(meta) => {
            if meta.file_type().is_symlink() || !meta.file_type().is_file() {
                return Err(AppError::Denied);
            }
        }
        Err(e) if e.kind() == ErrorKind::NotFound => {
            match std::fs::OpenOptions::new().write(true).create_new(true).open(&nomedia) {
                Ok(_) => {}
                Err(e) if e.kind() == ErrorKind::AlreadyExists => {}
                Err(e) if e.kind() == ErrorKind::PermissionDenied => return Err(AppError::Denied),
                Err(_) => return Err(AppError::Unavailable),
            }
        }
        Err(e) if e.kind() == ErrorKind::PermissionDenied => return Err(AppError::Denied),
        Err(_) => return Err(AppError::Unavailable),
    }

    // Stable per-volume identity stored on the physical storage itself.
    let vol_file = dir.join(VOLUME_ID_FILE);
    match std::fs::symlink_metadata(&vol_file) {
        Ok(meta) if !meta.file_type().is_symlink() && meta.file_type().is_file() => {
            if let Ok(raw) = std::fs::read_to_string(&vol_file) {
                let trimmed = raw.trim();
                if !trimmed.is_empty() && trimmed.len() <= 64 {
                    return Ok(trimmed.to_owned());
                }
            }
            // Existing `.volume-id` is empty/damaged (e.g. power loss): heal ONLY if physical
            // cataloged payloads unambiguously identify this volume; NEVER overwrite with a new ID!
            if let Some(recovered) = recover_volume_id_from_payloads(&dir, place_id, existing_entries) {
                write_volume_id_atomic(&dir, &recovered)?;
                return Ok(recovered);
            }
            return Err(AppError::Unavailable);
        }
        Ok(_) => return Err(AppError::Denied),
        Err(e) if e.kind() == ErrorKind::NotFound => {}
        Err(e) if e.kind() == ErrorKind::PermissionDenied => return Err(AppError::Denied),
        Err(_) => return Err(AppError::Unavailable),
    }
    // `.volume-id` did not exist: recover prior ID if physical payloads match, else create atomically.
    let vol_id = recover_volume_id_from_payloads(&dir, place_id, existing_entries)
        .unwrap_or_else(|| uuid::Uuid::new_v4().to_string());
    write_volume_id_atomic(&dir, &vol_id)?;
    Ok(vol_id)
}

/// Reads the existing `.volume-id` marker on `root` without modifying the volume.
fn read_volume_id(root: &Path) -> Option<String> {
    let dir = root.join(TRASH_DIR);
    let dir_meta = std::fs::symlink_metadata(&dir).ok()?;
    if dir_meta.file_type().is_symlink() || !dir_meta.file_type().is_dir() {
        return None;
    }
    let vol_file = dir.join(VOLUME_ID_FILE);
    let meta = std::fs::symlink_metadata(&vol_file).ok()?;
    if meta.file_type().is_symlink() || !meta.file_type().is_file() {
        return None;
    }
    let text = std::fs::read_to_string(&vol_file).ok()?;
    let trimmed = text.trim();
    if trimmed.is_empty() || trimmed.len() > 64 {
        None
    } else {
        Some(trimmed.to_owned())
    }
}

/// Checks if a mounted root matches the expected `volume_id` of a catalog entry.
/// If `expected` is `None` (legacy v1 entry before volume binding), accepts the connected root.
fn volume_matches(root: &Path, expected: Option<&str>) -> bool {
    let Some(expected) = expected else { return true };
    read_volume_id(root).as_deref() == Some(expected)
}

/// Classifies payload status in `root/.pfm-trash/<id>` without conflating permission/IO errors with `Missing`.
fn probe_payload(root: &Path, id: &str) -> PayloadStatus {
    if !valid_trash_id(id) {
        return PayloadStatus::PermissionDenied;
    }
    match std::fs::symlink_metadata(root) {
        Ok(m) if m.file_type().is_dir() => {}
        Ok(_) => return PayloadStatus::VolumeOffline,
        Err(e) if e.kind() == ErrorKind::NotFound => return PayloadStatus::VolumeOffline,
        Err(e) if e.kind() == ErrorKind::PermissionDenied => return PayloadStatus::PermissionDenied,
        Err(_) => return PayloadStatus::IoError,
    }
    let dir = root.join(TRASH_DIR);
    match std::fs::symlink_metadata(&dir) {
        Ok(m) if !m.file_type().is_symlink() && m.file_type().is_dir() => {}
        Ok(_) => return PayloadStatus::PermissionDenied,
        Err(e) if e.kind() == ErrorKind::NotFound => return PayloadStatus::Missing,
        Err(e) if e.kind() == ErrorKind::PermissionDenied => return PayloadStatus::PermissionDenied,
        Err(_) => return PayloadStatus::IoError,
    }
    match std::fs::symlink_metadata(dir.join(id)) {
        Ok(_) => PayloadStatus::Present,
        Err(e) if e.kind() == ErrorKind::NotFound => PayloadStatus::Missing,
        Err(e) if e.kind() == ErrorKind::PermissionDenied => PayloadStatus::PermissionDenied,
        Err(_) => PayloadStatus::IoError,
    }
}

/// Lightweight magic-byte content sniffer for `Orphaned` payloads.
fn sniff_orphan_kind(path: &Path, folder: bool) -> String {
    if folder {
        return "folder".to_owned();
    }
    let Ok(mut f) = std::fs::File::open(path) else {
        return "application/octet-stream".to_owned();
    };
    let mut buf = [0u8; 64];
    let n = f.read(&mut buf).unwrap_or(0);
    let head = &buf[..n];
    if head.starts_with(&[0xFF, 0xD8, 0xFF]) {
        "image/jpeg".to_owned()
    } else if head.starts_with(&[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A]) {
        "image/png".to_owned()
    } else if head.len() >= 12 && &head[..4] == b"RIFF" && &head[8..12] == b"WEBP" {
        "image/webp".to_owned()
    } else if head.starts_with(b"GIF87a") || head.starts_with(b"GIF89a") {
        "image/gif".to_owned()
    } else if head.starts_with(b"%PDF-") {
        "application/pdf".to_owned()
    } else if head.starts_with(b"PK\x03\x04") || head.starts_with(b"PK\x05\x06") {
        "application/zip".to_owned()
    } else if head.starts_with(&[0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) {
        "application/x-7z-compressed".to_owned()
    } else if head.len() >= 12 && &head[4..8] == b"ftyp" {
        "video/mp4".to_owned()
    } else if head.starts_with(b"ID3") || (head.len() >= 2 && head[0] == 0xFF && (head[1] & 0xE0) == 0xE0) {
        "audio/mpeg".to_owned()
    } else if head.starts_with(b"fLaC") {
        "audio/flac".to_owned()
    } else if head.starts_with(b"OggS") {
        "audio/ogg".to_owned()
    } else if head.starts_with(b"PRNFIL01") {
        "application/x-paranoic".to_owned()
    } else if !head.is_empty() && std::str::from_utf8(head).is_ok() && head.iter().all(|&b| b == b'\n' || b == b'\r' || b == b'\t' || b >= 0x20) {
        "text/plain".to_owned()
    } else {
        "application/octet-stream".to_owned()
    }
}

fn default_orphan_extension(kind: Option<&str>) -> &'static str {
    match kind {
        Some("image/jpeg") => ".jpg",
        Some("image/png") => ".png",
        Some("image/webp") => ".webp",
        Some("image/gif") => ".gif",
        Some("application/pdf") => ".pdf",
        Some("application/zip") => ".zip",
        Some("application/x-7z-compressed") => ".7z",
        Some("video/mp4") => ".mp4",
        Some("audio/mpeg") => ".mp3",
        Some("audio/flac") => ".flac",
        Some("audio/ogg") => ".ogg",
        Some("application/x-paranoic") => ".paranoic",
        Some("text/plain") => ".txt",
        _ => "",
    }
}

fn job_error_to_app(code: Option<u8>) -> AppError {
    match code {
        Some(1) => AppError::Denied,
        Some(2) => AppError::Conflict,
        Some(4) => AppError::Changed,
        Some(5) => AppError::Limit,
        Some(6) => AppError::Unsupported,
        Some(7) => AppError::Cancelled,
        Some(8) => AppError::Attention,
        Some(9) => AppError::Invalid,
        Some(12) => AppError::NoSpace,
        _ => AppError::Unavailable,
    }
}

impl App {
    /// Returns the local filesystem root of `place_id` iff it is a currently connected, writable,
    /// non-SAF, non-cloud place that supports `.pfm-trash`.
    pub(crate) fn trash_place_root(&self, place_id: &str) -> Option<PathBuf> {
        let spaces = self.runtime.spaces().ok()?;
        let space = spaces.into_iter().find(|s| s.id == place_id)?;
        if !space.writable {
            return None;
        }
        if !space.detachable {
            return Some(self.workspace_root.clone());
        }
        let grants = self.runtime.grants().ok()?;
        let grant = grants.into_iter().find(|g| g.id == place_id)?;
        if paranoic_bridge::saf::is_saf(&grant) || grant.reference.starts_with("webdav:") {
            return None;
        }
        let path = PathBuf::from(&grant.reference);
        if path.is_absolute() && path.is_dir() {
            Some(path)
        } else {
            None
        }
    }

    fn place_parallelism(&self, place_id: &str) -> usize {
        let is_removable = self
            .runtime
            .spaces()
            .ok()
            .and_then(|s| s.into_iter().find(|p| p.id == place_id))
            .is_some_and(|p| p.detachable);
        if is_removable { REMOVABLE_PARALLELISM } else { LOCAL_PARALLELISM }
    }

    /// Explicit 3-way trash support check:
    /// - `Supported`: local writable volume + healthy catalog.
    /// - `Unsupported`: SAF, WebDAV server, read-only, or unknown non-local place.
    /// - `Unavailable`: locked/corrupt trash catalog, offline saved local volume, or permission/IO error.
    pub fn trash_support(&self, place_id: String) -> TrashSupport {
        if !matches!(self.trash.state(), TrashCatalogState::Ready | TrashCatalogState::Recovering) {
            return TrashSupport::Unavailable;
        }
        let Ok(spaces) = self.runtime.spaces() else {
            return TrashSupport::Unavailable;
        };
        if let Some(space) = spaces.into_iter().find(|s| s.id == place_id) {
            if !space.writable {
                return TrashSupport::Unsupported;
            }
            if !space.detachable {
                return TrashSupport::Supported;
            }
            let Ok(grants) = self.runtime.grants() else {
                return TrashSupport::Unavailable;
            };
            let Some(grant) = grants.into_iter().find(|g| g.id == place_id) else {
                return TrashSupport::Unavailable;
            };
            if paranoic_bridge::saf::is_saf(&grant) || grant.reference.starts_with("webdav:") {
                return TrashSupport::Unsupported;
            }
            let path = PathBuf::from(&grant.reference);
            if !path.is_absolute() {
                return TrashSupport::Unsupported;
            }
            return match std::fs::symlink_metadata(&path) {
                Ok(m) if m.file_type().is_dir() => {
                    // Check `.pfm-trash` isn't a hostile symlink or permission-denied.
                    let dir = path.join(TRASH_DIR);
                    match std::fs::symlink_metadata(&dir) {
                        Ok(dm) if dm.file_type().is_symlink() || !dm.file_type().is_dir() => TrashSupport::Unavailable,
                        Ok(_) => TrashSupport::Supported,
                        Err(e) if e.kind() == ErrorKind::NotFound => TrashSupport::Supported,
                        Err(_) => TrashSupport::Unavailable,
                    }
                }
                _ => TrashSupport::Unavailable,
            };
        }
        // Not currently mounted: check if it is a known saved local place that is temporarily offline.
        if let Ok(saved) = self.places.saved() {
            if let Some(grant) = saved.into_iter().find(|g| g.id == place_id) {
                if paranoic_bridge::saf::is_saf(&grant) || grant.reference.starts_with("webdav:") {
                    return TrashSupport::Unsupported;
                }
                return TrashSupport::Unavailable;
            }
        }
        TrashSupport::Unsupported
    }

    /// Backwards-compatible boolean helper (`trash_support == Supported`).
    pub fn trash_supported(&self, place_id: String) -> bool {
        self.trash_support(place_id) == TrashSupport::Supported
    }

    /// Current catalog state (`Ready`, `Locked`, `Corrupt`, `Recovering`, `Missing`).
    pub fn trash_catalog_state(&self) -> TrashCatalogState {
        self.trash.state()
    }

    /// Re-attempts opening a locked trash catalog (e.g. after Keystore unlocks).
    pub fn trash_retry_open(&self) -> TrashCatalogState {
        let state = self.trash.retry_open();
        if matches!(state, TrashCatalogState::Ready | TrashCatalogState::Recovering) {
            let _ = self.reconcile_trash_startup();
        }
        self.trash.state()
    }

    /// Explicit owner recovery from a `Corrupt` catalog:
    /// archives `trash.bin` as `trash.bin.corrupt-<ts>`, creates a fresh catalog, and discovers
    /// all payloads in connected `.pfm-trash` directories as `Orphaned` so nothing is lost.
    pub fn trash_recover_corrupt(&self) -> Result<u32> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        if self.trash.state() != TrashCatalogState::Corrupt {
            return Err(AppError::Invalid);
        }
        let ts = now_ms();
        for (path, label) in [(&self.trash.file, "trash.bin"), (&self.trash.prev_file, "trash.bin.prev")] {
            if path.exists() {
                if let Some(parent) = path.parent() {
                    let aside = parent.join(format!("{label}.corrupt-{ts}"));
                    let _ = std::fs::rename(path, aside);
                }
            }
        }
        {
            let mut inner = self.trash.inner.write().map_err(|_| AppError::Unavailable)?;
            *inner = CatalogInner::new(TrashCatalogState::Ready, self.trash.sealer.available(), CatalogDoc::default());
        }
        self.trash.commit_doc(false, |_| Ok((true, ())))?;
        self.scan_orphans_locked()
    }

    /// O(1) summary stats without cloning or iterating catalog entries.
    pub fn trash_stats(&self) -> TrashStats {
        let Ok(inner) = self.trash.inner.read() else {
            return TrashStats {
                ready_count: 0,
                total_bytes: 0,
                unavailable_count: 0,
                pending_count: 0,
                orphaned_count: 0,
                catalog_state: TrashCatalogState::Corrupt,
                clock_jump_paused: false,
            };
        };
        // O(distinct volumes): iterate only over aggregated per-volume counts (typically 1–4 volumes).
        let mut unavailable_count = 0u32;
        for ((place_id, volume_id), &count) in &inner.ready_by_volume {
            let ok = self
                .trash_place_root(place_id)
                .is_some_and(|root| volume_matches(&root, volume_id.as_deref()));
            if !ok {
                unavailable_count = unavailable_count.saturating_add(count);
            }
        }
        TrashStats {
            ready_count: inner.ready_count,
            total_bytes: inner.total_bytes,
            unavailable_count,
            pending_count: inner.pending_count,
            orphaned_count: inner.orphaned_count,
            catalog_state: inner.state,
            clock_jump_paused: inner.doc.clock_jump_paused,
        }
    }

    /// Pure read-only O(1) count of `Ready` items in trash — NEVER calls `reconcile_trash`.
    pub fn trash_count(&self) -> Result<u32> {
        self.trash.ensure_readable()?;
        let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
        Ok(inner.ready_count)
    }

    fn build_trash_item(&self, e: &CatalogEntry, avail_cache: &mut HashMap<(String, Option<String>), bool>) -> TrashItem {
        let key = (e.place_id.clone(), e.volume_id.clone());
        let available = *avail_cache.entry(key).or_insert_with(|| {
            self.trash_place_root(&e.place_id)
                .is_some_and(|root| volume_matches(&root, e.volume_id.as_deref()))
        });
        let name = if e.state == TrashEntryState::Orphaned && e.path.is_empty() {
            let ext = default_orphan_extension(e.detected_kind.as_deref());
            let short = &e.id[..e.id.len().min(8)];
            format!("recovered-{short}{ext}")
        } else {
            split_parent_and_name(&e.path).1.to_owned()
        };
        TrashItem {
            id: e.id.clone(),
            place_id: e.place_id.clone(),
            path: e.path.clone(),
            name,
            folder: e.folder,
            bytes: e.bytes,
            approx: e.approx,
            size_pending: e.size_pending,
            deleted_ms: e.deleted_ms,
            discovered_ms: e.discovered_ms,
            detected_kind: e.detected_kind.clone(),
            state: e.state,
            available,
        }
    }

    /// Pure read-only listing of all visible items (`Ready`, `Orphaned`, `NeedsAttention`),
    /// pre-sorted newest-first. NEVER mutates catalog or runs reconciliation.
    pub fn trash_list(&self) -> Result<Vec<TrashItem>> {
        self.trash_list_page(0, u32::MAX)
    }

    /// Pure read-only paginated listing for large catalogs up to 20 000 entries.
    pub fn trash_list_page(&self, offset: u32, limit: u32) -> Result<Vec<TrashItem>> {
        self.trash.ensure_readable()?;
        let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
        let start = (offset as usize).min(inner.sorted_indices.len());
        let end = start.saturating_add(limit as usize).min(inner.sorted_indices.len());
        let mut avail_cache: HashMap<(String, Option<String>), bool> = HashMap::new();
        let mut items = Vec::with_capacity(end - start);
        for &idx in &inner.sorted_indices[start..end] {
            items.push(self.build_trash_item(&inner.doc.entries[idx], &mut avail_cache));
        }
        Ok(items)
    }

    /// Waits for a single Core job by ID with exponential backoff `1 -> 2 -> 4 -> 8 -> 10 ms`.
    fn wait_trash_job(&self, job_id: &str) -> Result<()> {
        let deadline = Instant::now() + JOB_TIMEOUT;
        let mut pause_ms = 1u64;
        loop {
            let Some(raw) = self.runtime.job(job_id.to_owned())? else {
                return Err(AppError::Unavailable);
            };
            let job: crate::Job = raw.into();
            match job.phase {
                JobPhase::Done if !job.skipped => return Ok(()),
                JobPhase::Done => return Err(AppError::Conflict),
                JobPhase::Queued | JobPhase::Running => {
                    if Instant::now() > deadline {
                        return Err(AppError::Attention);
                    }
                    std::thread::sleep(Duration::from_millis(pause_ms));
                    pause_ms = (pause_ms * 2).min(10);
                }
                JobPhase::Cancelled => return Err(AppError::Cancelled),
                JobPhase::NeedsAttention => return Err(AppError::Attention),
                JobPhase::Failed => return Err(job_error_to_app(job.error)),
            }
        }
    }

    /// Startup & explicit crash reconciliation under `mutation_lock`.
    /// Cross-checks every in-flight operation (`Moving`, `Restoring`, `Purging`) against Core's
    /// journal and filesystem `PayloadStatus` — never drops entries on `PermissionDenied`/`VolumeOffline`/`IoError`.
    pub fn reconcile_trash_startup(&self) -> Result<()> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        let state = self.trash.state();
        if !matches!(state, TrashCatalogState::Ready | TrashCatalogState::Recovering) {
            return Ok(());
        }
        self.reconcile_locked(state == TrashCatalogState::Recovering)
    }

    fn reconcile_locked(&self, from_recovering: bool) -> Result<()> {
        let entries_snapshot: Vec<CatalogEntry> = {
            let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
            inner.doc.entries.clone()
        };
        let has_inflight = entries_snapshot.iter().any(|e| {
            matches!(
                e.state,
                TrashEntryState::Moving | TrashEntryState::Restoring | TrashEntryState::Purging
            )
        });
        if !has_inflight && !from_recovering {
            return Ok(());
        }

        // Pre-resolve job states and payload statuses without holding inner write lock.
        enum Decision {
            Keep,
            PromoteReady,
            Remove,
            NeedsAttention,
        }
        let mut decisions: HashMap<String, Decision> = HashMap::new();
        for entry in &entries_snapshot {
            if !matches!(
                entry.state,
                TrashEntryState::Moving | TrashEntryState::Restoring | TrashEntryState::Purging
            ) {
                continue;
            }
            let job_phase = entry
                .op_job_id
                .as_ref()
                .and_then(|jid| self.runtime.job(jid.clone()).ok().flatten())
                .map(|raw| crate::Job::from(raw).phase);
            if matches!(job_phase, Some(JobPhase::Queued | JobPhase::Running)) {
                decisions.insert(entry.id.clone(), Decision::Keep);
                continue;
            }
            let Some(root) = self.trash_place_root(&entry.place_id) else {
                // Volume offline: keep entry intact until volume reconnects.
                decisions.insert(entry.id.clone(), Decision::Keep);
                continue;
            };
            if !volume_matches(&root, entry.volume_id.as_deref()) {
                decisions.insert(entry.id.clone(), Decision::Keep);
                continue;
            }
            let status = probe_payload(&root, &entry.id);
            let decision = match (entry.state, status) {
                (TrashEntryState::Moving, PayloadStatus::Present) => Decision::PromoteReady,
                (TrashEntryState::Moving, PayloadStatus::Missing) => Decision::Remove,
                (TrashEntryState::Restoring, PayloadStatus::Missing) => {
                    // Only remove if restore job succeeded or target file is present on disk;
                    // otherwise retain visibility as NeedsAttention rather than silently dropping.
                    let target_exists = entry
                        .op_target_path
                        .as_deref()
                        .or(Some(entry.path.as_str()))
                        .is_some_and(|p| !p.is_empty() && std::fs::symlink_metadata(root.join(p)).is_ok());
                    if matches!(job_phase, Some(JobPhase::Done)) || target_exists {
                        Decision::Remove
                    } else {
                        Decision::NeedsAttention
                    }
                }
                (TrashEntryState::Restoring, PayloadStatus::Present) => Decision::PromoteReady,
                (TrashEntryState::Purging, PayloadStatus::Missing) => Decision::Remove,
                (TrashEntryState::Purging, PayloadStatus::Present) => Decision::PromoteReady,
                // PermissionDenied / VolumeOffline / IoError NEVER deletes catalog entries!
                (_, PayloadStatus::PermissionDenied | PayloadStatus::VolumeOffline | PayloadStatus::IoError) => {
                    Decision::Keep
                }
                _ => Decision::Keep,
            };
            decisions.insert(entry.id.clone(), decision);
        }

        self.trash.commit_doc(true, |doc| {
            let mut dirty = from_recovering;
            doc.entries.retain_mut(|entry| {
                let Some(decision) = decisions.get(&entry.id) else {
                    return true;
                };
                match decision {
                    Decision::Keep => true,
                    Decision::PromoteReady => {
                        dirty = true;
                        entry.state = TrashEntryState::Ready;
                        entry.op_job_id = None;
                        entry.op_started_ms = None;
                        entry.op_target_path = None;
                        true
                    }
                    Decision::NeedsAttention => {
                        dirty = true;
                        entry.state = TrashEntryState::NeedsAttention;
                        entry.op_job_id = None;
                        entry.op_started_ms = None;
                        true
                    }
                    Decision::Remove => {
                        dirty = true;
                        false
                    }
                }
            });
            Ok((dirty, ()))
        })
    }

    /// Scans connected `.pfm-trash` folders for payloads missing from the catalog and registers them
    /// as `TrashEntryState::Orphaned` for manual recovery without moving or auto-purging them.
    pub fn trash_scan_orphans(&self) -> Result<u32> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        self.trash.ensure_writable()?;
        self.scan_orphans_locked()
    }

    fn scan_orphans_locked(&self) -> Result<u32> {
        let known: HashSet<(String, String)> = {
            let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
            inner
                .doc
                .entries
                .iter()
                .map(|e| (e.place_id.clone(), e.id.clone()))
                .collect()
        };
        let Ok(spaces) = self.runtime.spaces() else {
            return Ok(0);
        };
        let ts = now_ms();
        let mut discovered: Vec<(CatalogEntry, Option<PathBuf>)> = Vec::new();
        for space in spaces {
            let Some(root) = self.trash_place_root(&space.id) else { continue };
            let dir = root.join(TRASH_DIR);
            let Ok(dir_meta) = std::fs::symlink_metadata(&dir) else { continue };
            if dir_meta.file_type().is_symlink() || !dir_meta.file_type().is_dir() {
                continue;
            }
            let vol_id = read_volume_id(&root);
            let Ok(read_dir) = std::fs::read_dir(&dir) else { continue };
            for entry in read_dir.flatten() {
                let name = entry.file_name().to_string_lossy().into_owned();
                if !valid_trash_id(&name) || known.contains(&(space.id.clone(), name.clone())) {
                    continue;
                }
                let path = entry.path();
                let Ok(meta) = std::fs::symlink_metadata(&path) else { continue };
                if meta.file_type().is_symlink() {
                    continue;
                }
                let is_dir = meta.file_type().is_dir();
                let bytes = if is_dir { 0 } else { meta.len() };
                let kind = sniff_orphan_kind(&path, is_dir);
                discovered.push((
                    CatalogEntry {
                        id: name,
                        place_id: space.id.clone(),
                        volume_id: vol_id.clone(),
                        path: String::new(),
                        folder: is_dir,
                        bytes,
                        approx: false,
                        size_pending: is_dir,
                        deleted_ms: 0,
                        discovered_ms: ts,
                        detected_kind: Some(kind),
                        state: TrashEntryState::Orphaned,
                        op_job_id: None,
                        op_started_ms: None,
                        op_target_path: None,
                    },
                    if is_dir { Some(path) } else { None },
                ));
            }
        }
        if discovered.is_empty() {
            return Ok(0);
        }
        let added = self.trash.commit_doc(false, |doc| {
            let mut count = 0u32;
            for (entry, _) in &discovered {
                if doc.entries.len() >= CATALOG_LIMIT {
                    break;
                }
                if !doc.entries.iter().any(|e| e.place_id == entry.place_id && e.id == entry.id) {
                    doc.entries.push(entry.clone());
                    count = count.saturating_add(1);
                }
            }
            Ok((count > 0, count))
        })?;
        for (entry, dir_path) in discovered {
            if let Some(p) = dir_path {
                self.trash.enqueue_folder_size(entry.id, p);
            }
        }
        Ok(added)
    }

    /// Moves files and folders into `.pfm-trash` on the same volume via journaled `Move` (`Conflict::Refuse`).
    /// Serialized through `mutation_lock`, writes `state/trash.bin` at most twice per batch (`Moving` → `Ready`),
    /// pre-persists Core journal `op_job_id` before submission, moves folders immediately without blocking on
    /// recursive sizing, and refuses encrypted vaults.
    pub fn trash_move(&self, items: Vec<TrashTarget>) -> Result<TrashReport> {
        self.trash_move_internal(items, now_ms(), None, false)
    }

    /// The same after the owner was told that a folder is too large to check for encrypted folders and agreed.
    /// A folder where one is actually found is still refused.
    pub fn trash_move_unchecked(&self, items: Vec<TrashTarget>) -> Result<TrashReport> {
        self.trash_move_internal(items, now_ms(), None, true)
    }

    /// Looks for an encrypted folder in the folder `at`, for an honest question before deleting it.
    pub fn nested_vault(&self, at: Spot) -> NestedVault {
        let is_local = self.runtime.grants().is_ok_and(|grants| {
            grants.iter().find(|g| g.id == at.place_id)
                .is_none_or(|g| !paranoic_bridge::saf::is_saf(g) && !g.reference.starts_with("webdav:"))
        });
        if is_local {
            return match self.local_path(Spot { place_id: at.place_id.clone(), path: String::new() }) {
                Ok(root) if valid_rel_path(&at.path) => local_nested_vault(Path::new(&root), &at.path),
                _ => NestedVault::Unknown,
            };
        }
        find_nested_vault(&at.path, VAULT_SCAN_REMOTE_DIRS, VAULT_SCAN_TIME, |dir| {
            let listing = self.list(Spot { place_id: at.place_id.clone(), path: dir.to_owned() }).ok()?;
            let (folders, files): (Vec<_>, Vec<_>) = listing.entries.into_iter().partition(|e| e.kind == crate::EntryKind::Folder);
            Some((files.into_iter().map(|e| e.name).collect(), folders.into_iter().map(|e| e.name).collect()))
        })
    }

    /// Moves a verified duplicate file into `.pfm-trash` ONLY if BOTH the target
    /// and its keeper still match their verified filesystem identity (`dev`, `ino`, `size`, `mtime_ns`)
    /// inside the serialized trash mutation lock right before submitting the move.
    pub(crate) fn trash_move_verified_file(
        &self,
        target: Spot,
        target_id: &ExpectedLocalIdentity,
        keeper: &Spot,
        keeper_id: &ExpectedLocalIdentity,
    ) -> Result<TrashReport> {
        self.trash_move_internal(
            vec![TrashTarget { at: target, folder: false }],
            now_ms(),
            Some((target_id, keeper, keeper_id)),
            false,
        )
    }

    fn trash_move_internal(
        &self,
        items: Vec<TrashTarget>,
        ts: u64,
        expected: Option<(&ExpectedLocalIdentity, &Spot, &ExpectedLocalIdentity)>,
        allow_unchecked: bool,
    ) -> Result<TrashReport> {
        if items.is_empty() {
            return Ok(TrashReport::default());
        }
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        self.trash.ensure_writable()?;
        let mut report = TrashReport::default();
        let (existing_len, existing_entries) = {
            let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
            (inner.doc.entries.len(), inner.doc.entries.clone())
        };

        struct Prepared {
            spot: Spot,
            entry: CatalogEntry,
            job_id: String,
            root: PathBuf,
        }

        let mut roots: HashMap<String, Option<PathBuf>> = HashMap::new();
        let mut vol_ids: HashMap<String, Result<String>> = HashMap::new();
        let mut prepared: Vec<Prepared> = Vec::with_capacity(items.len());
        let mut seen_spots: HashSet<(String, String)> = HashSet::with_capacity(items.len());

        for target in items {
            if !valid_rel_path(&target.at.path) {
                report.failed.push(TrashFailure { at: target.at, error: AppError::Invalid });
                continue;
            }
            if !seen_spots.insert((target.at.place_id.clone(), target.at.path.clone())) {
                continue;
            }
            let root = roots
                .entry(target.at.place_id.clone())
                .or_insert_with(|| self.trash_place_root(&target.at.place_id))
                .clone();
            let Some(root) = root else {
                report.failed.push(TrashFailure { at: target.at, error: AppError::Unsupported });
                continue;
            };
            if existing_len + prepared.len() >= CATALOG_LIMIT {
                report.failed.push(TrashFailure { at: target.at, error: AppError::Limit });
                continue;
            }
            let full_path = root.join(&target.at.path);
            let meta = match std::fs::symlink_metadata(&full_path) {
                Ok(m) => m,
                Err(e) if e.kind() == ErrorKind::PermissionDenied => {
                    report.failed.push(TrashFailure { at: target.at, error: AppError::Denied });
                    continue;
                }
                Err(_) => {
                    report.failed.push(TrashFailure { at: target.at, error: AppError::Unavailable });
                    continue;
                }
            };
            if let Some((target_id, keeper_spot, keeper_id)) = expected {
                // Re-check target inode/size/mtime AND keeper inode/size/mtime atomically under mutation_lock!
                let keeper_ok = self
                    .local_path(keeper_spot.clone())
                    .ok()
                    .and_then(|kp| std::fs::symlink_metadata(kp).ok())
                    .is_some_and(|km| keeper_id.matches(&km));
                if !keeper_ok
                    || !target_id.matches(&meta)
                    || target_id.same_inode(keeper_id)
                {
                    report.failed.push(TrashFailure { at: target.at, error: AppError::Changed });
                    continue;
                }
            }
            let is_dir = meta.file_type().is_dir();
            // Encrypted vaults (including nested inside a deleted folder) are never placed
            // in `.pfm-trash` — they must be moved or deleted permanently with explicit warning.
            // A folder too large to check needs the owner's explicit agreement (`Limit`).
            if is_dir {
                let refused = match local_nested_vault(&root, &target.at.path) {
                    NestedVault::None => None,
                    NestedVault::Found(_) => Some(AppError::Unsupported),
                    NestedVault::Unknown => (!allow_unchecked).then_some(AppError::Limit),
                };
                if let Some(error) = refused {
                    report.failed.push(TrashFailure { at: target.at, error });
                    continue;
                }
            }
            let place_for_vol = target.at.place_id.clone();
            let vol_res = vol_ids
                .entry(place_for_vol.clone())
                .or_insert_with(|| ensure_trash_dir_and_volume(&root, &place_for_vol, &existing_entries));
            let vol_id = match vol_res {
                Ok(v) => v.clone(),
                Err(err) => {
                    report.failed.push(TrashFailure { at: target.at, error: err.clone() });
                    continue;
                }
            };
            // Never walk folders on the critical path! Files use `meta.len()`, folders move immediately.
            let bytes = if is_dir || meta.file_type().is_symlink() { 0 } else { meta.len() };
            let id = uuid::Uuid::new_v4().to_string();
            // Pre-generate Core journal `JobId` BEFORE committing `Moving` intention!
            let job_id = App::new_request_id();
            let entry = CatalogEntry {
                id,
                place_id: target.at.place_id.clone(),
                volume_id: Some(vol_id),
                path: target.at.path.clone(),
                folder: is_dir,
                bytes,
                approx: false,
                size_pending: is_dir,
                deleted_ms: ts,
                discovered_ms: 0,
                detected_kind: None,
                state: TrashEntryState::Moving,
                op_job_id: Some(job_id.clone()),
                op_started_ms: Some(ts),
                op_target_path: None,
            };
            prepared.push(Prepared { spot: target.at, entry, job_id, root });
        }

        if prepared.is_empty() {
            return Ok(report);
        }

        // Step 1: Write `Moving` intention (including pre-generated `op_job_id`) in ONE catalog commit.
        // Never overwrite `last_clock_ms` across a forward clock jump or clear `clock_jump_paused`!
        self.trash.commit_doc(false, |doc| {
            if doc.entries.len() + prepared.len() > CATALOG_LIMIT {
                return Err(AppError::Limit);
            }
            if !doc.clock_jump_paused {
                let has_existing_ready = doc.entries.iter().any(|e| e.state == TrashEntryState::Ready);
                let jumped_forward =
                    doc.last_clock_ms > 0 && ts > doc.last_clock_ms.saturating_add(MIN_CLOCK_JUMP_THRESHOLD_MS);
                if (!jumped_forward || !has_existing_ready) && ts > doc.last_clock_ms {
                    doc.last_clock_ms = ts;
                }
            }
            for p in &prepared {
                if let Some(vid) = &p.entry.volume_id {
                    doc.volumes.insert(p.entry.place_id.clone(), vid.clone());
                }
                doc.entries.push(p.entry.clone());
            }
            Ok((true, ()))
        })?;

        // Step 2: Submit journaled same-volume moves with per-storage bounded concurrency.
        let mut succeeded_ids: HashSet<String> = HashSet::with_capacity(prepared.len());
        let mut failed_ids: HashSet<String> = HashSet::new();
        let mut timed_out_jobs: HashMap<String, String> = HashMap::new();
        let mut forget_targets: Vec<(Spot, bool)> = Vec::with_capacity(prepared.len());
        let mut folder_size_tasks: Vec<(String, PathBuf)> = Vec::new();

        // Group chunks by concurrency limit of the first item's place (4 local, 2 removable).
        let chunk_size = prepared
            .first()
            .map(|p| self.place_parallelism(&p.entry.place_id))
            .unwrap_or(LOCAL_PARALLELISM);

        for chunk in prepared.chunks(chunk_size) {
            let mut in_flight: Vec<(&Prepared, String)> = Vec::with_capacity(chunk.len());
            for p in chunk {
                let parent = Spot { place_id: p.entry.place_id.clone(), path: TRASH_DIR.to_owned() };
                match self.runtime.transfer(
                    p.spot.clone().into(),
                    parent.into(),
                    p.entry.id.clone(),
                    1, // Move
                    Conflict::Refuse.code(),
                    p.job_id.clone(),
                ) {
                    Ok(job) => in_flight.push((p, job.id)),
                    Err(err) => {
                        failed_ids.insert(p.entry.id.clone());
                        report.failed.push(TrashFailure { at: p.spot.clone(), error: err.into() });
                    }
                }
            }
            for (p, job_id) in in_flight {
                match self.wait_trash_job(&job_id) {
                    Ok(()) => {
                        succeeded_ids.insert(p.entry.id.clone());
                        report.items.push(p.spot.clone());
                        report.succeeded_ids.push(p.entry.id.clone());
                        forget_targets.push((p.spot.clone(), p.entry.folder));
                        if p.entry.folder {
                            folder_size_tasks.push((p.entry.id.clone(), p.root.join(TRASH_DIR).join(&p.entry.id)));
                        }
                    }
                    Err(AppError::Attention) => {
                        // On timeout/unknown outcome, keep `Moving` with its journal `job_id` for recovery!
                        timed_out_jobs.insert(p.entry.id.clone(), job_id);
                        report.failed.push(TrashFailure { at: p.spot.clone(), error: AppError::Attention });
                    }
                    Err(err) => {
                        failed_ids.insert(p.entry.id.clone());
                        report.failed.push(TrashFailure { at: p.spot.clone(), error: err });
                    }
                }
            }
        }

        // Step 3: Promote succeeded to `Ready`, attach `job_id` to timed-out ops, remove failed in ONE commit.
        self.trash.commit_doc(false, |doc| {
            doc.entries.retain_mut(|entry| {
                if succeeded_ids.contains(&entry.id) {
                    entry.state = TrashEntryState::Ready;
                    entry.op_job_id = None;
                    entry.op_started_ms = None;
                    true
                } else if let Some(jid) = timed_out_jobs.get(&entry.id) {
                    entry.op_job_id = Some(jid.clone());
                    true
                } else {
                    !failed_ids.contains(&entry.id)
                }
            });
            Ok((true, ()))
        })?;

        if !forget_targets.is_empty() {
            let _ = self.private.forget_many(&forget_targets);
        }
        // Kick off non-blocking background folder sizing AFTER UI-visible commit.
        for (id, payload_path) in folder_size_tasks {
            self.trash.enqueue_folder_size(id, payload_path);
        }

        Ok(report)
    }

    /// Restores the given trash IDs back to their original paths, creating missing parent folders
    /// and appending ` (2)`, ` (3)`, … on collision (never overwriting existing files).
    pub fn trash_restore(&self, ids: Vec<String>) -> Result<TrashReport> {
        if ids.is_empty() {
            return Ok(TrashReport::default());
        }
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        self.trash.ensure_writable()?;

        let entries_map: HashMap<String, CatalogEntry> = {
            let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
            ids.iter()
                .filter_map(|id| inner.by_id.get(id).and_then(|&idx| inner.doc.entries.get(idx)).cloned())
                .map(|e| (e.id.clone(), e))
                .collect()
        };

        struct RestorePlan {
            entry: CatalogEntry,
            root: PathBuf,
            parent_rel: String,
            candidate: String,
            job_id: String,
        }

        let mut report = TrashReport::default();
        let mut seen_ids: HashSet<String> = HashSet::new();
        let mut to_restore: Vec<RestorePlan> = Vec::new();
        let mut confirmed_missing: HashSet<String> = HashSet::new();
        let ts = now_ms();

        for id in ids {
            if !seen_ids.insert(id.clone()) {
                continue;
            }
            let Some(entry) = entries_map.get(&id).cloned() else { continue };
            if entry.state != TrashEntryState::Ready {
                // Orphaned entries have no original path — must use `trash_restore_to`.
                let orig_spot = Spot { place_id: entry.place_id.clone(), path: entry.path.clone() };
                report.failed.push(TrashFailure { at: orig_spot, error: AppError::Invalid });
                continue;
            }
            let orig_spot = Spot { place_id: entry.place_id.clone(), path: entry.path.clone() };
            let Some(root) = self.trash_place_root(&entry.place_id) else {
                report.failed.push(TrashFailure { at: orig_spot, error: AppError::Unavailable });
                continue;
            };
            if !volume_matches(&root, entry.volume_id.as_deref()) {
                report.failed.push(TrashFailure { at: orig_spot, error: AppError::Unavailable });
                continue;
            }
            // Classify payload status honestly — never remove catalog record on PermissionDenied/IoError!
            match probe_payload(&root, &entry.id) {
                PayloadStatus::Present => {}
                PayloadStatus::Missing => {
                    confirmed_missing.insert(entry.id.clone());
                    report.failed.push(TrashFailure { at: orig_spot, error: AppError::Unavailable });
                    continue;
                }
                PayloadStatus::PermissionDenied => {
                    report.failed.push(TrashFailure { at: orig_spot, error: AppError::Denied });
                    continue;
                }
                PayloadStatus::VolumeOffline | PayloadStatus::IoError => {
                    report.failed.push(TrashFailure { at: orig_spot, error: AppError::Unavailable });
                    continue;
                }
            }
            if !valid_rel_path(&entry.path) {
                report.failed.push(TrashFailure { at: orig_spot, error: AppError::Invalid });
                continue;
            }
            let (parent_rel, base_name) = split_parent_and_name(&entry.path);
            let parent_fs = match ensure_safe_parent_dir(&root, parent_rel) {
                Ok(p) => p,
                Err(err) => {
                    report.failed.push(TrashFailure { at: orig_spot, error: err });
                    continue;
                }
            };
            let mut chosen_name: Option<String> = None;
            for n in 1..=1000u32 {
                let candidate = numbered_name(base_name, entry.folder, n);
                if std::fs::symlink_metadata(parent_fs.join(&candidate)).is_err() {
                    chosen_name = Some(candidate);
                    break;
                }
            }
            let Some(candidate) = chosen_name else {
                report.failed.push(TrashFailure { at: orig_spot, error: AppError::Conflict });
                continue;
            };
            let parent_rel_owned = parent_rel.to_owned();
            // Pre-generate Core journal `JobId` BEFORE committing `Restoring` intention!
            let job_id = App::new_request_id();
            to_restore.push(RestorePlan {
                entry,
                root,
                parent_rel: parent_rel_owned,
                candidate,
                job_id,
            });
        }

        // Step 1: Mark `Restoring` intention (with pre-generated `op_job_id`) + drop confirmed-missing in ONE commit.
        if !to_restore.is_empty() || !confirmed_missing.is_empty() {
            let restore_meta: HashMap<String, (String, String)> = to_restore
                .iter()
                .map(|p| (p.entry.id.clone(), (join_rel(&p.parent_rel, &p.candidate), p.job_id.clone())))
                .collect();
            self.trash.commit_doc(false, |doc| {
                doc.entries.retain_mut(|e| {
                    if confirmed_missing.contains(&e.id) {
                        return false;
                    }
                    if let Some((target, job_id)) = restore_meta.get(&e.id) {
                        e.state = TrashEntryState::Restoring;
                        e.op_job_id = Some(job_id.clone());
                        e.op_started_ms = Some(ts);
                        e.op_target_path = Some(target.clone());
                    }
                    true
                });
                Ok((true, ()))
            })?;
        }

        if to_restore.is_empty() {
            return Ok(report);
        }

        // Step 2: Execute restore moves with bounded per-storage parallelism and collision retry.
        let mut restored_ids: HashSet<String> = HashSet::new();
        let mut revert_ready_ids: HashSet<String> = HashSet::new();
        let mut timed_out_jobs: HashMap<String, String> = HashMap::new();

        let chunk_size = to_restore
            .first()
            .map(|p| self.place_parallelism(&p.entry.place_id))
            .unwrap_or(LOCAL_PARALLELISM);

        for chunk in to_restore.chunks(chunk_size) {
            let mut in_flight: Vec<(&RestorePlan, String, String)> =
                Vec::with_capacity(chunk.len());
            for item in chunk {
                let entry = &item.entry;
                let root = &item.root;
                let parent_rel = &item.parent_rel;
                let first_cand = &item.candidate;
                let parent_fs = if parent_rel.is_empty() { root.clone() } else { root.join(parent_rel) };
                let src_spot = Spot { place_id: entry.place_id.clone(), path: format!("{TRASH_DIR}/{}", entry.id) };
                let parent_spot = Spot { place_id: entry.place_id.clone(), path: parent_rel.clone() };
                let base_name = split_parent_and_name(&entry.path).1;

                let mut submitted: Option<(String, String)> = None;
                let mut last_err = AppError::Conflict;
                for n in 1..=1000u32 {
                    let candidate = if n == 1 {
                        first_cand.clone()
                    } else {
                        numbered_name(base_name, entry.folder, n)
                    };
                    if n > 1 && std::fs::symlink_metadata(parent_fs.join(&candidate)).is_ok() {
                        continue;
                    }
                    let req_id = if n == 1 { item.job_id.clone() } else { App::new_request_id() };
                    match self.runtime.transfer(
                        src_spot.clone().into(),
                        parent_spot.clone().into(),
                        candidate.clone(),
                        1, // Move
                        Conflict::Refuse.code(),
                        req_id,
                    ) {
                        Ok(job) => {
                            submitted = Some((job.id, candidate));
                            break;
                        }
                        Err(err) => {
                            let app_err: AppError = err.into();
                            if app_err == AppError::Conflict {
                                last_err = AppError::Conflict;
                                continue;
                            }
                            last_err = app_err;
                            break;
                        }
                    }
                }
                if let Some((job_id, candidate)) = submitted {
                    in_flight.push((item, job_id, candidate));
                } else {
                    revert_ready_ids.insert(entry.id.clone());
                    let orig_spot = Spot { place_id: entry.place_id.clone(), path: entry.path.clone() };
                    report.failed.push(TrashFailure { at: orig_spot, error: last_err });
                }
            }

            for (item, job_id, candidate) in in_flight {
                let entry = &item.entry;
                let root = &item.root;
                let parent_rel = &item.parent_rel;
                let orig_spot = Spot { place_id: entry.place_id.clone(), path: entry.path.clone() };
                match self.wait_trash_job(&job_id) {
                    Ok(()) => {
                        restored_ids.insert(entry.id.clone());
                        report.succeeded_ids.push(entry.id.clone());
                        report.items.push(Spot {
                            place_id: entry.place_id.clone(),
                            path: join_rel(parent_rel, &candidate),
                        });
                    }
                    Err(AppError::Conflict) => {
                        // Rare race where two items targeted the exact same candidate name: retry sequentially.
                        let parent_fs = if parent_rel.is_empty() { root.clone() } else { root.join(parent_rel) };
                        let src_spot = Spot { place_id: entry.place_id.clone(), path: format!("{TRASH_DIR}/{}", entry.id) };
                        let parent_spot = Spot { place_id: entry.place_id.clone(), path: parent_rel.clone() };
                        let base_name = split_parent_and_name(&entry.path).1;
                        let mut recovered = None;
                        let mut last_err = AppError::Conflict;
                        for n in 2..=1000u32 {
                            let cand = numbered_name(base_name, entry.folder, n);
                            if std::fs::symlink_metadata(parent_fs.join(&cand)).is_ok() {
                                continue;
                            }
                            match self.runtime.transfer(
                                src_spot.clone().into(),
                                parent_spot.clone().into(),
                                cand.clone(),
                                1,
                                Conflict::Refuse.code(),
                                App::new_request_id(),
                            ) {
                                Ok(job) => match self.wait_trash_job(&job.id) {
                                    Ok(()) => {
                                        recovered = Some(Spot {
                                            place_id: entry.place_id.clone(),
                                            path: join_rel(parent_rel, &cand),
                                        });
                                        break;
                                    }
                                    Err(AppError::Conflict) => continue,
                                    Err(e) => {
                                        last_err = e;
                                        break;
                                    }
                                },
                                Err(e) => {
                                    last_err = e.into();
                                    if last_err == AppError::Conflict {
                                        continue;
                                    }
                                    break;
                                }
                            }
                        }
                        if let Some(spot) = recovered {
                            restored_ids.insert(entry.id.clone());
                            report.succeeded_ids.push(entry.id.clone());
                            report.items.push(spot);
                        } else {
                            revert_ready_ids.insert(entry.id.clone());
                            report.failed.push(TrashFailure { at: orig_spot, error: last_err });
                        }
                    }
                    Err(AppError::Attention) => {
                        timed_out_jobs.insert(entry.id.clone(), job_id);
                        report.failed.push(TrashFailure { at: orig_spot, error: AppError::Attention });
                    }
                    Err(err) => {
                        revert_ready_ids.insert(entry.id.clone());
                        report.failed.push(TrashFailure { at: orig_spot, error: err });
                    }
                }
            }
        }

        // Step 3: Remove restored entries, revert failed back to `Ready`, keep timed-out as `Restoring` in ONE commit.
        self.trash.commit_doc(false, |doc| {
            doc.entries.retain_mut(|e| {
                if restored_ids.contains(&e.id) {
                    false
                } else if revert_ready_ids.contains(&e.id) {
                    e.state = TrashEntryState::Ready;
                    e.op_job_id = None;
                    e.op_started_ms = None;
                    e.op_target_path = None;
                    true
                } else if let Some(jid) = timed_out_jobs.get(&e.id) {
                    e.op_job_id = Some(jid.clone());
                    true
                } else {
                    true
                }
            });
            Ok((true, ()))
        })?;

        Ok(report)
    }

    /// Restores an `Orphaned` (or `Ready`) trash item into an explicit user-chosen folder.
    /// Never overwrites existing files (uses ` (2)` collision numbering).
    pub fn trash_restore_to(&self, id: String, target_parent: Spot, file_name: Option<String>) -> Result<Spot> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        self.trash.ensure_writable()?;
        let entry = {
            let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
            inner
                .by_id
                .get(&id)
                .and_then(|&idx| inner.doc.entries.get(idx))
                .cloned()
                .ok_or(AppError::Invalid)?
        };
        if !matches!(entry.state, TrashEntryState::Orphaned | TrashEntryState::Ready | TrashEntryState::NeedsAttention) {
            return Err(AppError::Busy);
        }
        let Some(src_root) = self.trash_place_root(&entry.place_id) else {
            return Err(AppError::Unavailable);
        };
        if !volume_matches(&src_root, entry.volume_id.as_deref()) {
            return Err(AppError::Unavailable);
        }
        match probe_payload(&src_root, &entry.id) {
            PayloadStatus::Present => {}
            PayloadStatus::PermissionDenied => return Err(AppError::Denied),
            _ => return Err(AppError::Unavailable),
        }
        let Some(dst_root) = self.trash_place_root(&target_parent.place_id) else {
            return Err(AppError::Unsupported);
        };
        if !target_parent.path.is_empty() && !valid_rel_path(&target_parent.path) {
            return Err(AppError::Invalid);
        }
        let dst_dir = ensure_safe_parent_dir(&dst_root, &target_parent.path)?;

        let base_name = file_name
            .map(|n| n.trim().to_owned())
            .filter(|n| !n.is_empty() && !n.contains('/') && !n.contains('\\') && n != "." && n != "..")
            .unwrap_or_else(|| {
                if !entry.path.is_empty() {
                    split_parent_and_name(&entry.path).1.to_owned()
                } else {
                    let ext = default_orphan_extension(entry.detected_kind.as_deref());
                    format!("recovered-{}{ext}", &entry.id[..entry.id.len().min(8)])
                }
            });

        let src_spot = Spot { place_id: entry.place_id.clone(), path: format!("{TRASH_DIR}/{}", entry.id) };
        let mut restored: Option<Spot> = None;
        let mut last_err = AppError::Conflict;
        for n in 1..=1000u32 {
            let cand = numbered_name(&base_name, entry.folder, n);
            if std::fs::symlink_metadata(dst_dir.join(&cand)).is_ok() {
                continue;
            }
            match self.runtime.transfer(
                src_spot.clone().into(),
                target_parent.clone().into(),
                cand.clone(),
                1, // Move (same-volume rename or cross-volume move+delete via Core journal)
                Conflict::Refuse.code(),
                App::new_request_id(),
            ) {
                Ok(job) => match self.wait_trash_job(&job.id) {
                    Ok(()) => {
                        restored = Some(Spot {
                            place_id: target_parent.place_id.clone(),
                            path: join_rel(&target_parent.path, &cand),
                        });
                        break;
                    }
                    Err(AppError::Conflict) => continue,
                    Err(e) => {
                        last_err = e;
                        break;
                    }
                },
                Err(e) => {
                    let app_err: AppError = e.into();
                    if app_err == AppError::Conflict {
                        continue;
                    }
                    last_err = app_err;
                    break;
                }
            }
        }
        let restored_spot = restored.ok_or(last_err)?;
        self.trash.commit_doc(false, |doc| {
            doc.entries.retain(|e| e.id != entry.id);
            Ok((true, ()))
        })?;
        Ok(restored_spot)
    }

    /// Permanently deletes the given trash IDs (`Ready`, `Orphaned`, or `NeedsAttention`) through
    /// Core's journal with bounded parallelism.
    /// NEVER removes catalog entries on `PermissionDenied`, `VolumeOffline`, or `IoError`.
    pub fn trash_purge(&self, ids: Vec<String>) -> Result<TrashReport> {
        if ids.is_empty() {
            return Ok(TrashReport::default());
        }
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        self.trash.ensure_writable()?;
        self.purge_ids_locked(ids)
    }

    /// Permanently deletes ALL `Ready` trash items on currently mounted volumes whose `.volume-id` matches
    /// Avoids «Empty all» only purging the currently loaded UI page).
    /// Strictly excludes `Orphaned`, `NeedsAttention`, in-flight items, and offline/mismatched drives.
    pub fn trash_purge_all_available(&self) -> Result<TrashReport> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        self.trash.ensure_writable()?;
        let eligible_ids: Vec<String> = {
            let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
            let mut place_ok: HashMap<(String, Option<String>), bool> = HashMap::new();
            inner
                .doc
                .entries
                .iter()
                .filter(|e| e.state == TrashEntryState::Ready)
                .filter(|e| {
                    let key = (e.place_id.clone(), e.volume_id.clone());
                    *place_ok.entry(key).or_insert_with(|| {
                        self.trash_place_root(&e.place_id)
                            .is_some_and(|root| volume_matches(&root, e.volume_id.as_deref()))
                    })
                })
                .map(|e| e.id.clone())
                .collect()
        };
        if eligible_ids.is_empty() {
            return Ok(TrashReport::default());
        }
        self.purge_ids_locked(eligible_ids)
    }

    fn purge_ids_locked(&self, ids: Vec<String>) -> Result<TrashReport> {
        let entries_map: HashMap<String, CatalogEntry> = {
            let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
            ids.iter()
                .filter_map(|id| inner.by_id.get(id).and_then(|&idx| inner.doc.entries.get(idx)).cloned())
                .map(|e| (e.id.clone(), e))
                .collect()
        };

        struct PurgePlan {
            entry: CatalogEntry,
            job_id: String,
        }

        let mut report = TrashReport::default();
        let mut seen_ids: HashSet<String> = HashSet::new();
        let mut to_purge: Vec<PurgePlan> = Vec::new();
        let mut confirmed_missing: HashSet<String> = HashSet::new();
        let ts = now_ms();

        for id in ids {
            if !seen_ids.insert(id.clone()) {
                continue;
            }
            let Some(entry) = entries_map.get(&id).cloned() else { continue };
            if !matches!(entry.state, TrashEntryState::Ready | TrashEntryState::Orphaned | TrashEntryState::NeedsAttention) {
                continue;
            }
            let orig_spot = Spot { place_id: entry.place_id.clone(), path: entry.path.clone() };
            let Some(root) = self.trash_place_root(&entry.place_id) else {
                report.failed.push(TrashFailure { at: orig_spot, error: AppError::Unavailable });
                continue;
            };
            if !volume_matches(&root, entry.volume_id.as_deref()) {
                report.failed.push(TrashFailure { at: orig_spot, error: AppError::Unavailable });
                continue;
            }
            // Only treat genuine `NotFound` as already gone; preserve record on PermissionDenied/IoError!
            match probe_payload(&root, &entry.id) {
                PayloadStatus::Present => {
                    // Pre-generate Core journal `JobId` BEFORE committing `Purging` intention!
                    let job_id = App::new_request_id();
                    to_purge.push(PurgePlan { entry, job_id });
                }
                PayloadStatus::Missing => {
                    confirmed_missing.insert(entry.id.clone());
                    report.succeeded_ids.push(entry.id.clone());
                    report.items.push(orig_spot);
                }
                PayloadStatus::PermissionDenied => {
                    report.failed.push(TrashFailure { at: orig_spot, error: AppError::Denied });
                }
                PayloadStatus::VolumeOffline | PayloadStatus::IoError => {
                    report.failed.push(TrashFailure { at: orig_spot, error: AppError::Unavailable });
                }
            }
        }

        // Step 1: Mark `Purging` intention (with pre-generated `op_job_id`) + drop confirmed-missing in ONE commit.
        let orig_states: HashMap<String, TrashEntryState> =
            to_purge.iter().map(|p| (p.entry.id.clone(), p.entry.state)).collect();
        if !to_purge.is_empty() || !confirmed_missing.is_empty() {
            let purge_jobs: HashMap<&str, &str> =
                to_purge.iter().map(|p| (p.entry.id.as_str(), p.job_id.as_str())).collect();
            self.trash.commit_doc(false, |doc| {
                doc.entries.retain_mut(|e| {
                    if confirmed_missing.contains(&e.id) {
                        return false;
                    }
                    if let Some(&job_id) = purge_jobs.get(e.id.as_str()) {
                        e.state = TrashEntryState::Purging;
                        e.op_job_id = Some(job_id.to_owned());
                        e.op_started_ms = Some(ts);
                    }
                    true
                });
                Ok((true, ()))
            })?;
        }

        if to_purge.is_empty() {
            return Ok(report);
        }

        // Step 2: Execute permanent deletes with bounded per-storage parallelism.
        let mut purged_ids: HashSet<String> = HashSet::new();
        let mut revert_ids: HashSet<String> = HashSet::new();
        let mut timed_out_jobs: HashMap<String, String> = HashMap::new();

        let chunk_size = to_purge
            .first()
            .map(|p| self.place_parallelism(&p.entry.place_id))
            .unwrap_or(LOCAL_PARALLELISM);

        for chunk in to_purge.chunks(chunk_size) {
            let mut in_flight: Vec<(&PurgePlan, String)> = Vec::with_capacity(chunk.len());
            for plan in chunk {
                let entry = &plan.entry;
                let trash_spot = Spot {
                    place_id: entry.place_id.clone(),
                    path: format!("{TRASH_DIR}/{}", entry.id),
                };
                match self.runtime.delete(trash_spot.into(), entry.folder, plan.job_id.clone()) {
                    Ok(job) => in_flight.push((plan, job.id)),
                    Err(err) => {
                        revert_ids.insert(entry.id.clone());
                        let orig_spot = Spot { place_id: entry.place_id.clone(), path: entry.path.clone() };
                        report.failed.push(TrashFailure { at: orig_spot, error: err.into() });
                    }
                }
            }
            for (plan, job_id) in in_flight {
                let entry = &plan.entry;
                let orig_spot = Spot { place_id: entry.place_id.clone(), path: entry.path.clone() };
                match self.wait_trash_job(&job_id) {
                    Ok(()) => {
                        purged_ids.insert(entry.id.clone());
                        report.succeeded_ids.push(entry.id.clone());
                        report.items.push(orig_spot);
                    }
                    Err(AppError::Attention) => {
                        timed_out_jobs.insert(entry.id.clone(), job_id);
                        report.failed.push(TrashFailure { at: orig_spot, error: AppError::Attention });
                    }
                    Err(err) => {
                        revert_ids.insert(entry.id.clone());
                        report.failed.push(TrashFailure { at: orig_spot, error: err });
                    }
                }
            }
        }

        // Step 3: Remove confirmed-purged, revert failed to previous state, keep timed-out in ONE commit.
        self.trash.commit_doc(false, |doc| {
            doc.entries.retain_mut(|e| {
                if purged_ids.contains(&e.id) {
                    false
                } else if revert_ids.contains(&e.id) {
                    e.state = orig_states.get(&e.id).copied().unwrap_or(TrashEntryState::Ready);
                    e.op_job_id = None;
                    e.op_started_ms = None;
                    true
                } else if let Some(jid) = timed_out_jobs.get(&e.id) {
                    e.op_job_id = Some(jid.clone());
                    true
                } else {
                    true
                }
            });
            Ok((true, ()))
        })?;

        Ok(report)
    }

    /// Safe automatic expiration purge:
    /// - Refuses when catalog state is not `Ready`.
    /// - Uses strictly confirmed `deleted_ms` (NEVER `mtime`).
    /// - NEVER auto-purges `Orphaned` or in-flight entries.
    /// - Skips offline volumes or volumes whose `.volume-id` does not match.
    /// - Persists `clock_jump_paused` in `trash.bin` on forward clock jump (> 3 days) so neither
    ///   new moves nor restarts can bypass the protection until explicit confirmation or clock return.
    pub fn trash_purge_expired(&self, days: u32) -> Result<u32> {
        self.trash_purge_expired_internal(days, now_ms(), false)
    }

    /// Owner explicitly confirms that the currently mounted volume at `place_id` is the same drive
    /// after a `.volume-id` change/corruption. Rebinds ONLY entries whose physical `<uuid>`
    /// payload is genuinely present in `root/.pfm-trash/<uuid>`.
    pub fn trash_rebind_volume(&self, place_id: &str) -> Result<u32> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        self.trash.ensure_writable()?;
        let Some(root) = self.trash_place_root(place_id) else {
            return Err(AppError::Unavailable);
        };
        let dir = root.join(TRASH_DIR);
        let dir_meta = std::fs::symlink_metadata(&dir).map_err(|_| AppError::Unavailable)?;
        if dir_meta.file_type().is_symlink() || !dir_meta.file_type().is_dir() {
            return Err(AppError::Denied);
        }
        let existing_entries = self.trash.inner.read().map_err(|_| AppError::Unavailable)?.doc.entries.clone();
        let target_vid = if let Some(valid) = read_volume_id(&root) {
            valid
        } else {
            let vid = recover_volume_id_from_payloads(&dir, place_id, &existing_entries)
                .unwrap_or_else(|| uuid::Uuid::new_v4().to_string());
            write_volume_id_atomic(&dir, &vid)?;
            vid
        };
        let mut present_ids: HashSet<String> = HashSet::new();
        for entry in &existing_entries {
            if entry.place_id != place_id {
                continue;
            }
            if entry.volume_id.as_deref() == Some(target_vid.as_str()) {
                continue;
            }
            if matches!(probe_payload(&root, &entry.id), PayloadStatus::Present) {
                present_ids.insert(entry.id.clone());
            }
        }
        if present_ids.is_empty() {
            return Ok(0);
        }
        self.trash.commit_doc(false, |doc| {
            let mut rebound = 0u32;
            for entry in &mut doc.entries {
                if present_ids.contains(&entry.id) {
                    entry.volume_id = Some(target_vid.clone());
                    rebound = rebound.saturating_add(1);
                }
            }
            if rebound > 0 {
                doc.volumes.insert(place_id.to_owned(), target_vid.clone());
            }
            Ok((rebound > 0, rebound))
        })
    }

    /// Owner explicitly confirmed the current system clock after a large forward jump and approves
    /// expiring items older than `days` days.
    pub fn trash_confirm_clock_purge(&self, days: u32) -> Result<u32> {
        self.trash_purge_expired_internal(days, now_ms(), true)
    }

    fn trash_purge_expired_internal(&self, days: u32, current_ms: u64, force_clock: bool) -> Result<u32> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        // Never auto-purge when catalog is Locked, Corrupt, Recovering, or Missing!
        if self.trash.state() != TrashCatalogState::Ready {
            return Ok(0);
        }
        let retention_ms = u64::from(days).saturating_mul(86_400_000);
        let jump_threshold_ms = retention_ms.saturating_add(CLOCK_JUMP_GRACE_MS);
        let (last_clock_ms, paused_already, entries_snapshot) = {
            let inner = self.trash.inner.read().map_err(|_| AppError::Unavailable)?;
            (inner.doc.last_clock_ms, inner.doc.clock_jump_paused, inner.doc.entries.clone())
        };

        let clock_jumped_forward =
            last_clock_ms > 0 && current_ms > last_clock_ms.saturating_add(jump_threshold_ms);

        // If clock_jump_paused is already persisted, stay paused across moves and restarts
        // until the user confirms (`force_clock == true`) OR the clock returns within the trusted range!
        if !force_clock && paused_already {
            if clock_jumped_forward {
                return Ok(0);
            }
            // Clock returned into trusted range: clear pause cleanly and continue.
            let _ = self.trash.commit_doc(false, |doc| {
                doc.clock_jump_paused = false;
                Ok((true, ()))
            });
        }

        // Fresh anomalous forward clock jump (> retention + 7 days since last confirmed timestamp).
        if !force_clock && clock_jumped_forward {
            let newly_expired = entries_snapshot.iter().any(|e| {
                can_auto_purge(e.state, e.deleted_ms, current_ms, retention_ms)
                    && !can_auto_purge(e.state, e.deleted_ms, last_clock_ms, retention_ms)
            });
            if newly_expired {
                let _ = self.trash.commit_doc(false, |doc| {
                    if !doc.clock_jump_paused {
                        doc.clock_jump_paused = true;
                        Ok((true, ()))
                    } else {
                        Ok((false, ()))
                    }
                });
                return Ok(0);
            }
        }

        let expired_ids: Vec<String> = entries_snapshot
            .iter()
            .filter(|e| {
                can_auto_purge(e.state, e.deleted_ms, current_ms, retention_ms)
                    && self
                        .trash_place_root(&e.place_id)
                        .is_some_and(|root| volume_matches(&root, e.volume_id.as_deref()))
            })
            .map(|e| e.id.clone())
            .collect();

        let purged = if expired_ids.is_empty() {
            0u32
        } else {
            let report = self.purge_ids_locked(expired_ids)?;
            u32::try_from(report.succeeded_ids.len()).unwrap_or(u32::MAX)
        };

        // Persist clock advancement & cleared pause state once confirmed or within trusted range.
        let should_advance_clock = current_ms > last_clock_ms
            && (force_clock || !clock_jumped_forward || last_clock_ms == 0);
        if force_clock || should_advance_clock {
            let _ = self.trash.commit_doc(false, |doc| {
                let mut dirty = false;
                if force_clock && doc.clock_jump_paused {
                    doc.clock_jump_paused = false;
                    dirty = true;
                }
                if should_advance_clock && current_ms > doc.last_clock_ms {
                    doc.last_clock_ms = current_ms;
                    dirty = true;
                }
                Ok((dirty, ()))
            });
        }

        // NEVER auto-delete unknown/orphaned payloads by mtime!
        // Instead, discover any untracked files as `Orphaned` for manual user recovery.
        let _ = self.scan_orphans_locked();

        Ok(purged)
    }

    /// Diagnostic / test helper: total disk writes performed to `state/trash.bin` in this session.
    #[cfg(any(test, feature = "test-hooks"))]
    #[doc(hidden)]
    pub fn trash_catalog_writes(&self) -> u64 {
        self.trash.write_count()
    }

    /// Test helper: adjust a catalog entry's `deleted_ms` timestamp (used by expiration tests).
    #[cfg(any(test, feature = "test-hooks"))]
    #[doc(hidden)]
    pub fn trash_set_deleted_ms_for_test(&self, id: &str, deleted_ms: u64) -> Result<()> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        self.trash.commit_doc(false, |doc| {
            let mut changed = false;
            for e in doc.entries.iter_mut().filter(|e| e.id == id) {
                e.deleted_ms = deleted_ms;
                changed = true;
            }
            Ok((changed, ()))
        })
    }

    /// Test helper: move items into trash using an explicit synthetic clock.
    #[cfg(any(test, feature = "test-hooks"))]
    #[doc(hidden)]
    pub fn trash_move_at_for_test(&self, items: Vec<TrashTarget>, synthetic_now_ms: u64) -> Result<TrashReport> {
        self.trash_move_internal(items, synthetic_now_ms, None, false)
    }

    /// Test helper: run expiration purge with an explicit synthetic clock (P4 test #15).
    #[cfg(any(test, feature = "test-hooks"))]
    #[doc(hidden)]
    pub fn trash_purge_expired_at_for_test(&self, days: u32, synthetic_now_ms: u64, force_clock: bool) -> Result<u32> {
        self.trash_purge_expired_internal(days, synthetic_now_ms, force_clock)
    }

    /// Test helper: insert a raw `Moving`/`Restoring`/`Purging` record to simulate crash recovery.
    #[cfg(any(test, feature = "test-hooks"))]
    #[doc(hidden)]
    pub fn trash_insert_pending_for_test(&self, id: String, place_id: String, path: String, folder: bool, bytes: u64) -> Result<()> {
        self.trash_insert_state_for_test(id, place_id, path, folder, bytes, TrashEntryState::Moving, None)
    }

    /// Test helper: insert an entry in any explicit `TrashEntryState` (for crash-recovery tests).
    #[cfg(any(test, feature = "test-hooks"))]
    #[doc(hidden)]
    #[allow(clippy::too_many_arguments)]
    pub fn trash_insert_state_for_test(
        &self,
        id: String,
        place_id: String,
        path: String,
        folder: bool,
        bytes: u64,
        state: TrashEntryState,
        op_target_path: Option<String>,
    ) -> Result<()> {
        let _mut_guard = self.trash.mutation_lock.lock().map_err(|_| AppError::Unavailable)?;
        let vol_id = self.trash_place_root(&place_id).and_then(|r| read_volume_id(&r));
        self.trash.commit_doc(false, |doc| {
            doc.entries.push(CatalogEntry {
                id,
                place_id,
                volume_id: vol_id,
                path,
                folder,
                bytes,
                approx: false,
                size_pending: false,
                deleted_ms: now_ms(),
                discovered_ms: 0,
                detected_kind: None,
                state,
                op_job_id: None,
                op_started_ms: Some(now_ms()),
                op_target_path,
            });
            Ok((true, ()))
        })
    }
}
