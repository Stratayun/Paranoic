//! Media: the gallery's photos and videos, and byte streams for players (place files and vault files).

use super::app::app;
use super::model::{Entry, Result, Spot};
pub use paranoic_app::{FolderUsage, Overview, StreamInfo};

#[flutter_rust_bridge::frb(mirror(StreamInfo))]
pub struct _StreamInfo { pub id: String, pub size: u64 }

/// Photos and videos of a place (bounded walk, skips dot folders and Android/data|obb).
pub fn media_scan(place_id: String, limit: u32) -> Result<Vec<Entry>> {
    Ok(app()?.media_scan(place_id, limit)?.into_iter().map(Into::into).collect())
}
pub fn stream_open(at: Spot) -> Result<StreamInfo> { Ok(app()?.stream_open(at.into())?) }
/// A file of an open vault, decrypted range by range in memory.
pub fn vault_stream_open(handle: String, path: Vec<String>, name: String) -> Result<StreamInfo> {
    Ok(app()?.vault_stream_open_for(handle, path, name)?)
}
/// Up to `len` bytes (≤ 1 MiB) from `offset`; empty at the end.
pub fn stream_read(id: String, offset: u64, len: u32) -> Result<Vec<u8>> { Ok(app()?.stream_read(id, offset, len)?) }
pub fn stream_close(id: String) -> Result<()> { app()?.stream_close(id); Ok(()) }

#[flutter_rust_bridge::frb(mirror(FolderUsage))]
pub struct _FolderUsage { pub path: String, pub bytes: u64 }

#[flutter_rust_bridge::frb(mirror(Overview))]
pub struct _Overview { pub total_bytes: u64, pub free_bytes: u64, pub kind_bytes: Vec<u64>, pub kind_counts: Vec<u64>, pub downloads: u64,
    pub week: Vec<u32>, pub partial: bool, pub folders: Vec<FolderUsage> }

/// One place at a glance for Home (bounded walk): disk space, sizes and counts by kind, changes per day.
pub fn overview(place_id: String) -> Result<Overview> { Ok(app()?.overview(place_id)?) }
