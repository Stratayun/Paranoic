//! Types the interface sees. They mirror `paranoic-app`; FRB generates their Dart classes.

pub use paranoic_app::{Conflict, EntryKind, JobKind, JobPhase, TransferMode};

#[derive(Clone, Debug)]
pub struct Place { pub id: String, pub name: String, pub writable: bool, pub removable: bool }

/// A point inside a place: relative `path`, "" for the place root.
#[derive(Clone, Debug)]
pub struct Spot { pub place_id: String, pub path: String }

#[derive(Clone, Debug)]
pub struct Entry { pub at: Spot, pub name: String, pub kind: EntryKind, pub bytes: u64, pub modified_ms: Option<u64> }

#[derive(Clone, Debug)]
pub struct Listing { pub entries: Vec<Entry>, pub skipped: u64 }

#[derive(Clone, Debug)]
pub struct Job {
    pub id: String,
    pub kind: JobKind,
    pub phase: JobPhase,
    pub bytes_done: u64,
    pub bytes_total: Option<u64>,
    pub can_cancel: bool,
    pub source: Option<Spot>,
    pub target: Option<Spot>,
    pub result: Option<Spot>,
    pub skipped: bool,
    pub error: Option<u8>,
}

/// Stable error codes, never paths or OS text.
#[derive(Clone, Copy, Debug)]
pub enum CoreError {
    Denied, Unsupported, Invalid, Conflict, Limit, NoSpace, Changed, Attention, Busy, Cancelled, Unavailable, NotStarted,
    WrongPassword, WeakPassword, RateLimited, Wiped, NotSetUp, Locked, DeviceKey, Damaged, PasswordRequired, ReusedPassword, CertMismatch,
}

impl std::fmt::Display for CoreError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { write!(f, "{self:?}") }
}
impl std::error::Error for CoreError {}

impl From<paranoic_app::AppError> for CoreError {
    fn from(e: paranoic_app::AppError) -> Self {
        use paranoic_app::AppError as E;
        match e {
            E::Denied => Self::Denied, E::Unsupported => Self::Unsupported, E::Invalid => Self::Invalid,
            E::Conflict => Self::Conflict, E::Limit => Self::Limit, E::NoSpace => Self::NoSpace, E::Changed => Self::Changed,
            E::Attention => Self::Attention, E::Busy => Self::Busy, E::Cancelled => Self::Cancelled,
            E::Unavailable => Self::Unavailable, E::NotStarted => Self::NotStarted,
            E::WrongPassword => Self::WrongPassword, E::WeakPassword => Self::WeakPassword, E::RateLimited => Self::RateLimited,
            E::Wiped => Self::Wiped, E::NotSetUp => Self::NotSetUp, E::Locked => Self::Locked, E::DeviceKey => Self::DeviceKey,
            E::Damaged => Self::Damaged, E::PasswordRequired => Self::PasswordRequired, E::ReusedPassword => Self::ReusedPassword,
            E::CertMismatch => Self::CertMismatch,
        }
    }
}

pub(crate) type Result<T> = std::result::Result<T, CoreError>;

impl From<paranoic_app::Place> for Place {
    fn from(p: paranoic_app::Place) -> Self { Self { id: p.id, name: p.name, writable: p.writable, removable: p.removable } }
}
impl From<paranoic_app::Spot> for Spot {
    fn from(s: paranoic_app::Spot) -> Self { Self { place_id: s.place_id, path: s.path } }
}
impl From<Spot> for paranoic_app::Spot {
    fn from(s: Spot) -> Self { Self { place_id: s.place_id, path: s.path } }
}
impl From<paranoic_app::Entry> for Entry {
    fn from(e: paranoic_app::Entry) -> Self {
        Self { at: e.at.into(), name: e.name, kind: e.kind, bytes: e.bytes, modified_ms: e.modified_ms }
    }
}
impl From<paranoic_app::Listing> for Listing {
    fn from(l: paranoic_app::Listing) -> Self { Self { entries: l.entries.into_iter().map(Into::into).collect(), skipped: l.skipped } }
}
impl From<paranoic_app::Job> for Job {
    fn from(j: paranoic_app::Job) -> Self {
        Self { id: j.id, kind: j.kind, phase: j.phase, bytes_done: j.bytes_done, bytes_total: j.bytes_total,
            can_cancel: j.can_cancel, source: j.source.map(Into::into), target: j.target.map(Into::into),
            result: j.result.map(Into::into), skipped: j.skipped, error: j.error }
    }
}

// FRB mirrors of the enums defined in paranoic-app.
#[flutter_rust_bridge::frb(mirror(EntryKind))]
pub enum _EntryKind { File, Folder, Link, Other }
#[flutter_rust_bridge::frb(mirror(TransferMode))]
pub enum _TransferMode { Copy, Move }
#[flutter_rust_bridge::frb(mirror(Conflict))]
pub enum _Conflict { Refuse, Skip, KeepBoth, Replace }
#[flutter_rust_bridge::frb(mirror(JobPhase))]
pub enum _JobPhase { Queued, Running, Done, Failed, Cancelled, NeedsAttention }
#[flutter_rust_bridge::frb(mirror(JobKind))]
pub enum _JobKind { CreateFolder, CreateFile, Copy, Move, Delete, Save, Recovery, Rename }
