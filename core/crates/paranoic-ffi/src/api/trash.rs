//! Same-volume Trash v2 FFI surface.

use super::app::app;
use super::model::{CoreError, Result, Spot};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrashSupport {
    Supported,
    Unsupported,
    Unavailable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrashCatalogState {
    Ready,
    Missing,
    Locked,
    Corrupt,
    Recovering,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrashEntryState {
    Moving,
    Ready,
    Restoring,
    Purging,
    NeedsAttention,
    Orphaned,
}

/// An encrypted folder inside a folder about to be deleted: `path` when one was found; `complete` is false when
/// there were too many folders to check them all.
#[derive(Clone, Debug)]
pub struct NestedVaultInfo {
    pub path: Option<String>,
    pub complete: bool,
}

#[derive(Clone, Debug)]
pub struct TrashStats {
    pub ready_count: u32,
    pub total_bytes: u64,
    pub unavailable_count: u32,
    pub pending_count: u32,
    pub orphaned_count: u32,
    pub catalog_state: TrashCatalogState,
    pub clock_jump_paused: bool,
}

#[derive(Clone, Debug)]
pub struct TrashTarget {
    pub at: Spot,
    pub folder: bool,
}

#[derive(Clone, Debug)]
pub struct TrashItem {
    pub id: String,
    pub place_id: String,
    pub path: String,
    pub name: String,
    pub folder: bool,
    pub bytes: u64,
    pub approx: bool,
    pub size_pending: bool,
    pub deleted_ms: u64,
    pub discovered_ms: u64,
    pub detected_kind: Option<String>,
    pub state: TrashEntryState,
    pub available: bool,
}

#[derive(Clone, Debug)]
pub struct TrashFailure {
    pub at: Spot,
    pub error: CoreError,
}

#[derive(Clone, Debug)]
pub struct TrashReport {
    pub items: Vec<Spot>,
    pub succeeded_ids: Vec<String>,
    pub failed: Vec<TrashFailure>,
}

impl From<paranoic_app::TrashSupport> for TrashSupport {
    fn from(s: paranoic_app::TrashSupport) -> Self {
        match s {
            paranoic_app::TrashSupport::Supported => Self::Supported,
            paranoic_app::TrashSupport::Unsupported => Self::Unsupported,
            paranoic_app::TrashSupport::Unavailable => Self::Unavailable,
        }
    }
}

impl From<paranoic_app::TrashCatalogState> for TrashCatalogState {
    fn from(s: paranoic_app::TrashCatalogState) -> Self {
        match s {
            paranoic_app::TrashCatalogState::Ready => Self::Ready,
            paranoic_app::TrashCatalogState::Missing => Self::Missing,
            paranoic_app::TrashCatalogState::Locked => Self::Locked,
            paranoic_app::TrashCatalogState::Corrupt => Self::Corrupt,
            paranoic_app::TrashCatalogState::Recovering => Self::Recovering,
        }
    }
}

impl From<paranoic_app::TrashEntryState> for TrashEntryState {
    fn from(s: paranoic_app::TrashEntryState) -> Self {
        match s {
            paranoic_app::TrashEntryState::Moving => Self::Moving,
            paranoic_app::TrashEntryState::Ready => Self::Ready,
            paranoic_app::TrashEntryState::Restoring => Self::Restoring,
            paranoic_app::TrashEntryState::Purging => Self::Purging,
            paranoic_app::TrashEntryState::NeedsAttention => Self::NeedsAttention,
            paranoic_app::TrashEntryState::Orphaned => Self::Orphaned,
        }
    }
}

impl From<paranoic_app::TrashStats> for TrashStats {
    fn from(s: paranoic_app::TrashStats) -> Self {
        Self {
            ready_count: s.ready_count,
            total_bytes: s.total_bytes,
            unavailable_count: s.unavailable_count,
            pending_count: s.pending_count,
            orphaned_count: s.orphaned_count,
            catalog_state: s.catalog_state.into(),
            clock_jump_paused: s.clock_jump_paused,
        }
    }
}

impl From<paranoic_app::TrashItem> for TrashItem {
    fn from(i: paranoic_app::TrashItem) -> Self {
        Self {
            id: i.id,
            place_id: i.place_id,
            path: i.path,
            name: i.name,
            folder: i.folder,
            bytes: i.bytes,
            approx: i.approx,
            size_pending: i.size_pending,
            deleted_ms: i.deleted_ms,
            discovered_ms: i.discovered_ms,
            detected_kind: i.detected_kind,
            state: i.state.into(),
            available: i.available,
        }
    }
}

impl From<paranoic_app::TrashReport> for TrashReport {
    fn from(r: paranoic_app::TrashReport) -> Self {
        Self {
            items: r.items.into_iter().map(Into::into).collect(),
            succeeded_ids: r.succeeded_ids,
            failed: r
                .failed
                .into_iter()
                .map(|f| TrashFailure {
                    at: f.at.into(),
                    error: f.error.into(),
                })
                .collect(),
        }
    }
}

pub fn trash_support(place_id: String) -> Result<TrashSupport> {
    Ok(app()?.trash_support(place_id).into())
}

pub fn trash_supported(place_id: String) -> Result<bool> {
    Ok(app()?.trash_supported(place_id))
}

pub fn trash_stats() -> Result<TrashStats> {
    Ok(app()?.trash_stats().into())
}

pub fn trash_retry_open() -> Result<TrashCatalogState> {
    Ok(app()?.trash_retry_open().into())
}

pub fn trash_recover_corrupt() -> Result<u32> {
    Ok(app()?.trash_recover_corrupt()?)
}

pub fn trash_scan_orphans() -> Result<u32> {
    Ok(app()?.trash_scan_orphans()?)
}

pub fn nested_vault(at: Spot) -> Result<NestedVaultInfo> {
    Ok(match app()?.nested_vault(at.into()) {
        paranoic_app::NestedVault::None => NestedVaultInfo { path: None, complete: true },
        paranoic_app::NestedVault::Found(path) => NestedVaultInfo { path: Some(path), complete: true },
        paranoic_app::NestedVault::Unknown => NestedVaultInfo { path: None, complete: false },
    })
}

/// `unchecked`: the owner agreed to move folders that are too large to check for encrypted folders.
pub fn trash_move(items: Vec<TrashTarget>, unchecked: bool) -> Result<TrashReport> {
    let targets = items
        .into_iter()
        .map(|t| paranoic_app::TrashTarget {
            at: t.at.into(),
            folder: t.folder,
        })
        .collect();
    let app = app()?;
    Ok(if unchecked { app.trash_move_unchecked(targets)? } else { app.trash_move(targets)? }.into())
}

pub fn trash_list() -> Result<Vec<TrashItem>> {
    Ok(app()?.trash_list()?.into_iter().map(Into::into).collect())
}

pub fn trash_list_page(offset: u32, limit: u32) -> Result<Vec<TrashItem>> {
    Ok(app()?.trash_list_page(offset, limit)?.into_iter().map(Into::into).collect())
}

pub fn trash_restore(ids: Vec<String>) -> Result<TrashReport> {
    Ok(app()?.trash_restore(ids)?.into())
}

pub fn trash_restore_to(id: String, target_parent: Spot, file_name: Option<String>) -> Result<Spot> {
    Ok(app()?.trash_restore_to(id, target_parent.into(), file_name)?.into())
}

pub fn trash_purge(ids: Vec<String>) -> Result<TrashReport> {
    Ok(app()?.trash_purge(ids)?.into())
}

pub fn trash_purge_all_available() -> Result<TrashReport> {
    Ok(app()?.trash_purge_all_available()?.into())
}

pub fn trash_purge_expired(days: u32) -> Result<u32> {
    Ok(app()?.trash_purge_expired(days)?)
}

pub fn trash_confirm_clock_purge(days: u32) -> Result<u32> {
    Ok(app()?.trash_confirm_clock_purge(days)?)
}

/// Explicitly confirms that the currently mounted volume at `place_id` is the same physical drive
/// after `.volume-id` corruption/change, rebinding only entries whose physical payloads exist on disk.
pub fn trash_rebind_volume(place_id: String) -> Result<u32> {
    Ok(app()?.trash_rebind_volume(&place_id)?)
}

pub fn trash_count() -> Result<u32> {
    Ok(app()?.trash_count()?)
}
