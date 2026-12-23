use paranoic_bridge::{NativeEntry, NativeJob, NativeListing, NativeLocation, NativeSpace};

/// A place: the app's own folder, a connected folder, a drive.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Place { pub id: String, pub name: String, pub writable: bool, pub removable: bool }

impl From<NativeSpace> for Place {
    fn from(s: NativeSpace) -> Self { Self { id: s.id, name: s.name, writable: s.writable, removable: s.detachable } }
}

/// A point inside a place: `path` is relative, "" is the place root, segments joined by "/".
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct Spot { pub place_id: String, pub path: String }

impl From<Spot> for NativeLocation {
    fn from(s: Spot) -> Self { Self { storage_id: s.place_id, path: s.path } }
}
impl From<NativeLocation> for Spot {
    fn from(l: NativeLocation) -> Self { Self { place_id: l.storage_id, path: l.path } }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EntryKind { File, Folder, Link, Other }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry { pub at: Spot, pub name: String, pub kind: EntryKind, pub bytes: u64, pub modified_ms: Option<u64> }

impl From<NativeEntry> for Entry {
    fn from(e: NativeEntry) -> Self {
        let kind = match e.kind { 1 => EntryKind::File, 2 => EntryKind::Folder, 3 => EntryKind::Link, _ => EntryKind::Other };
        Self { at: e.location.into(), name: e.name, kind, bytes: e.bytes, modified_ms: e.modified_ms }
    }
}

/// A folder listing; `skipped` counts entries that cannot be shown (non-portable or duplicate names).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Listing { pub entries: Vec<Entry>, pub skipped: u64 }

impl From<NativeListing> for Listing {
    fn from(l: NativeListing) -> Self { Self { entries: l.entries.into_iter().map(Entry::from).collect(), skipped: l.skipped } }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TransferMode { Copy, Move }

/// What to do when the name is taken. A move accepts only `Refuse`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Conflict { Refuse, Skip, KeepBoth, Replace }

impl Conflict {
    pub(crate) fn code(self) -> u8 { match self { Self::Refuse => 0, Self::Skip => 1, Self::KeepBoth => 2, Self::Replace => 3 } }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum JobPhase { Queued, Running, Done, Failed, Cancelled, NeedsAttention }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum JobKind { CreateFolder, CreateFile, Copy, Move, Delete, Save, Recovery, Rename }

/// A journal job as the interface shows it. `error` is a stable category code (see `paranoic-bridge`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Job {
    pub id: String,
    pub kind: JobKind,
    pub phase: JobPhase,
    pub bytes_done: u64,
    pub bytes_total: Option<u64>,
    pub can_cancel: bool,
    pub source: Option<Spot>,
    pub target: Option<Spot>,
    /// Where the result actually is when another name was chosen ("keep both").
    pub result: Option<Spot>,
    /// Done but nothing written: the name was taken and the job skipped it.
    pub skipped: bool,
    pub error: Option<u8>,
}

impl Job {
    pub fn active(&self) -> bool { matches!(self.phase, JobPhase::Queued | JobPhase::Running) }
}

impl From<NativeJob> for Job {
    fn from(j: NativeJob) -> Self {
        let phase = match j.phase {
            1 => JobPhase::Queued, 2 => JobPhase::Running, 3 => JobPhase::Done, 5 => JobPhase::Cancelled,
            6 => JobPhase::NeedsAttention, _ => JobPhase::Failed,
        };
        let kind = match j.kind {
            1 => JobKind::CreateFolder, 2 => JobKind::CreateFile, 3 => JobKind::Copy, 4 => JobKind::Move, 5 => JobKind::Delete,
            6 => JobKind::Save, 7 => JobKind::Recovery, _ => JobKind::Rename,
        };
        Self { id: j.id, kind, phase, bytes_done: j.bytes_done, bytes_total: j.bytes_total, can_cancel: j.can_cancel,
            source: j.source.map(Into::into), target: j.target.map(Into::into), result: j.result_target.map(Into::into),
            skipped: j.outcome == 2, error: j.error }
    }
}
