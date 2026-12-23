//! Places, folders and file jobs.

use super::app::app;
use super::model::{Conflict, Entry, Job, Listing, Place, Result, Spot, TransferMode};
use paranoic_app::App;

pub fn places() -> Result<Vec<Place>> { Ok(app()?.places()?.into_iter().map(Into::into).collect()) }

pub fn attach_folder(path: String) -> Result<Place> { Ok(app()?.attach_folder(path)?.into()) }

pub fn list(at: Spot) -> Result<Listing> { Ok(app()?.list(at.into())?.into()) }

pub struct Cleanup {
    pub duplicates: Vec<Vec<Entry>>,
    pub duplicate_hashes: Vec<String>,
    pub large_files: Vec<Entry>,
    pub partial: bool,
    pub deep: bool,
    pub scanned_files: u64,
    pub reclaimable_bytes: u64,
}

pub fn cleanup_scan(place_id: String) -> Result<Cleanup> {
    cleanup_scan_mode(place_id, false)
}

pub fn cleanup_scan_mode(place_id: String, deep: bool) -> Result<Cleanup> {
    let report = app()?.cleanup_scan_with_mode(place_id, deep)?;
    Ok(Cleanup {
        duplicates: report.duplicates.into_iter().map(|group| group.into_iter().map(Into::into).collect()).collect(),
        duplicate_hashes: report.duplicate_hashes,
        large_files: report.large_files.into_iter().map(Into::into).collect(),
        partial: report.partial,
        deep: report.deep,
        scanned_files: report.scanned_files,
        reclaimable_bytes: report.reclaimable_bytes,
    })
}

/// One duplicate candidate verified by Rust before trashing or permanent deletion.
#[derive(Clone, Debug)]
pub struct DuplicateCandidate {
    pub target: Spot,
    pub keeper: Spot,
    pub expected_size: u64,
    pub expected_hash: String,
    pub hash_kind: String,
}

/// Honest outcome of verified duplicate deletion (Trash vs permanent delete vs skipped changed).
#[derive(Clone, Debug)]
pub struct VerifiedDuplicateDelete {
    pub trashed: Vec<Spot>,
    pub deleted_permanently: Vec<Spot>,
    pub skipped_changed: Vec<Spot>,
    pub failed: Vec<Spot>,
    pub trashed_bytes: u64,
    pub freed_bytes: u64,
}

/// Re-verifies every keeper and duplicate target in Rust immediately before deletion.
pub fn cleanup_delete_verified_duplicates(
    candidates: Vec<DuplicateCandidate>,
    permanent: bool,
) -> Result<VerifiedDuplicateDelete> {
    let mapped = candidates
        .into_iter()
        .map(|c| paranoic_app::DuplicateDeleteCandidate {
            target: c.target.into(),
            keeper: c.keeper.into(),
            expected_size: c.expected_size,
            expected_hash: c.expected_hash,
            hash_kind: c.hash_kind,
        })
        .collect();
    let res = app()?.cleanup_delete_verified_duplicates(mapped, permanent)?;
    Ok(VerifiedDuplicateDelete {
        trashed: res.trashed.into_iter().map(Into::into).collect(),
        deleted_permanently: res.deleted_permanently.into_iter().map(Into::into).collect(),
        skipped_changed: res.skipped_changed.into_iter().map(Into::into).collect(),
        failed: res.failed.into_iter().map(Into::into).collect(),
        trashed_bytes: res.trashed_bytes,
        freed_bytes: res.freed_bytes,
    })
}

pub fn recent_files() -> Result<Vec<Entry>> {
    Ok(app()?.recent_files()?.into_iter().map(Into::into).collect())
}

pub fn remember_file(at: Spot) -> Result<()> { Ok(app()?.remember_file(at.into())?) }
pub fn clear_recent_files() -> Result<()> { Ok(app()?.clear_recent_files()?) }

/// Create the request ID before submitting; a lost reply is looked up with `job`.
#[flutter_rust_bridge::frb(sync)]
pub fn new_request_id() -> String { App::new_request_id() }

pub fn create_folder(parent: Spot, name: String, request_id: String) -> Result<Job> {
    Ok(app()?.create_folder(parent.into(), name, request_id)?.into())
}

pub fn transfer(source: Spot, parent: Spot, name: String, mode: TransferMode, conflict: Conflict, request_id: String) -> Result<Job> {
    Ok(app()?.transfer(source.into(), parent.into(), name, mode, conflict, request_id)?.into())
}

pub fn rename(at: Spot, new_name: String, request_id: String) -> Result<Job> {
    Ok(app()?.rename(at.into(), new_name, request_id)?.into())
}

pub fn delete(at: Spot, recursive: bool, request_id: String) -> Result<Job> {
    Ok(app()?.delete(at.into(), recursive, request_id)?.into())
}

pub fn jobs() -> Result<Vec<Job>> { Ok(app()?.jobs()?.into_iter().map(Into::into).collect()) }

pub fn cancel(id: String) -> Result<Job> { Ok(app()?.cancel(id)?.into()) }

/// Connects a folder under a given name (Android volumes).
pub fn attach_folder_named(path: String, name: String) -> Result<Place> { Ok(app()?.attach_folder_named(path, name)?.into()) }

/// Connects an Android SAF folder chosen via `ACTION_OPEN_DOCUMENT_TREE`.
pub fn attach_saf_folder(tree_uri: String, label: String) -> Result<Place> { Ok(app()?.attach_saf_folder(tree_uri, label)?.into()) }

/// Returns the SAF tree URI if [place_id] is a SAF folder.
pub fn place_saf_uri(place_id: String) -> Result<Option<String>> { Ok(app()?.place_saf_uri(place_id)?) }

/// Withdraws places whose drive is gone and brings back saved ones that returned; true when the list changed.
pub fn refresh_places() -> Result<bool> { Ok(app()?.refresh_places()?) }

pub use paranoic_app::{ContentKind, FileInfo};

/// The real type of a file, by its content.
pub fn inspect(at: Spot) -> Result<FileInfo> { Ok(app()?.inspect(at.into())?) }
/// SHA-256 of a file's content, hex.
/// SHA-256 of the file, as lowercase hex.
pub fn file_hash(at: Spot) -> Result<String> { Ok(app()?.file_hash(at.into())?) }

#[flutter_rust_bridge::frb(mirror(ContentKind))]
pub enum _ContentKind { Unknown, Pdf, Image, Audio, Video }
#[flutter_rust_bridge::frb(mirror(FileInfo))]
pub struct _FileInfo { pub kind: ContentKind, pub mime: String, pub bytes: u64 }

/// Name search across a place; at most `limit` results.
pub fn search(place_id: String, query: String, limit: u32) -> Result<Vec<super::model::Entry>> {
    Ok(app()?.search(place_id, query, limit)?.into_iter().map(Into::into).collect())
}


/// Where a file of a place lies on this device, for «Открыть с помощью» (explicit owner action only).
pub fn local_path(at: Spot) -> Result<String> { Ok(app()?.local_path(at.into())?) }

/// A label in use and how many files carry it.
#[derive(Clone, Debug)]
pub struct LabelCount { pub name: String, pub count: u32 }

/// The owner's labels of a file ("Избранное" is one of them); stored sealed with the device key.
pub fn file_labels(at: Spot) -> Result<Vec<String>> { Ok(app()?.file_labels(at.into())?) }
/// Replaces a file's labels; an empty list removes them.
pub fn set_file_labels(at: Spot, labels: Vec<String>) -> Result<()> { Ok(app()?.set_file_labels(at.into(), labels)?) }
/// Files carrying `label` that still exist.
pub fn labelled_files(label: String) -> Result<Vec<super::model::Entry>> {
    Ok(app()?.labelled_files(label)?.into_iter().map(Into::into).collect())
}
pub fn all_labels() -> Result<Vec<LabelCount>> {
    Ok(app()?.all_labels()?.into_iter().map(|(name, count)| LabelCount { name, count }).collect())
}

/// Result of inspecting an incoming file received via «Share».
#[derive(Clone, Debug)]
pub struct IncomingFileCheck {
    pub safe_name: String,
    pub bytes: u64,
    pub detected_kind: String,
    pub detected_mime: String,
    pub verdict: String,
    pub issues: Vec<String>,
}

/// Inspects a staged file shared from another app before saving.
pub fn inspect_incoming_file(staged_path: String, raw_name: String) -> Result<IncomingFileCheck> {
    let r = app()?.inspect_incoming_file(staged_path, raw_name)?;
    Ok(IncomingFileCheck {
        safe_name: r.safe_name,
        bytes: r.bytes,
        detected_kind: r.detected_kind,
        detected_mime: r.detected_mime,
        verdict: r.verdict,
        issues: r.issues,
    })
}

/// Streams a verified incoming file into `parent` without overwriting; refuses `blocked` files.
pub fn import_incoming_file(staged_path: String, parent: Spot, raw_name: String) -> Result<String> {
    Ok(app()?.import_incoming_file(staged_path, parent.into(), raw_name)?)
}

/// Outcome of creating an encrypted internal-memory backup.
#[derive(Clone, Debug)]
pub struct BackupResult {
    pub output_name: String,
    pub files_count: u64,
    pub dirs_count: u64,
    pub bytes: u64,
}

/// Outcome of restoring an encrypted internal-memory backup.
#[derive(Clone, Debug)]
pub struct RestoreResult {
    pub restored_files: u64,
    pub restored_dirs: u64,
    pub skipped_existing: u64,
}

/// Creates a single password-encrypted `.paranoic` backup of internal memory into `target_parent`.
pub fn create_internal_backup(target_parent: Spot, file_name: String, password: Vec<u8>) -> Result<BackupResult> {
    let r = app()?.create_internal_backup(target_parent.into(), file_name, password)?;
    Ok(BackupResult {
        output_name: r.output_name,
        files_count: r.files_count,
        dirs_count: r.dirs_count,
        bytes: r.bytes,
    })
}

/// Decrypts a `.paranoic` internal-memory backup and restores files without overwriting.
pub fn restore_internal_backup(source: Spot, password: Vec<u8>) -> Result<RestoreResult> {
    let r = app()?.restore_internal_backup(source.into(), password)?;
    Ok(RestoreResult {
        restored_files: r.restored_files,
        restored_dirs: r.restored_dirs,
        skipped_existing: r.skipped_existing,
    })
}
