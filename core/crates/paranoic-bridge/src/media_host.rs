//! Platform-native media catalog and thumbnail host contract.
//!
//! Each operating system has its own native storage and media subsystem:
//! - Android: MediaStore batch index, `ContentResolver.loadThumbnail`, pooled `MediaMetadataRetriever`.
//! - Windows (planned): Win32 `FindFirstFileExW` index, `IShellItemImageFactory`.
//! - Linux (planned): indexed POSIX walk, isolated worker (never `~/.cache/thumbnails`).
//! - macOS / iOS (planned): Photos framework (`PHAsset` / `PHImageManager`).
//!
//! This trait covers **ordinary device files only**. Encrypted vaults and the personal safe
//! always stay isolated in Rust + confined document workers and never call this host.

use std::sync::Arc;

/// One media file reported by the platform's native index.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SystemMediaItem {
    /// Absolute path on the device filesystem.
    pub path: String,
    pub bytes: u64,
    pub modified_ms: u64,
    pub duration_ms: u64,
    /// 0 = photo, 1 = video, 2 = audio.
    pub kind: u8,
}

/// Top-level folder size reported by a platform index.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SystemFolderUsage {
    pub folder: String,
    pub bytes: u64,
}

/// Fast overview statistics collected from the platform's native index (no full FUSE walk).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct SystemMediaStats {
    /// photos, videos, audio, documents, archives, other (bytes).
    pub kind_bytes: [u64; 6],
    /// photos, videos, audio, documents, archives, other (counts).
    pub kind_counts: [u64; 6],
    pub downloads: u64,
    /// Files modified on each of the last 7 days (oldest first, today last).
    pub week: [u32; 7],
    pub folders: Vec<SystemFolderUsage>,
}

/// Native per-platform media catalog and thumbnail engine plugged into `NativeRuntime`.
pub trait PlatformMedia: Send + Sync {
    /// Fast media listing under `root_prefix` (absolute path of a mounted volume/folder).
    /// Returns `None` when the platform has no native index (caller falls back to Rust walk).
    fn query_media(&self, root_prefix: &str, limit: u32) -> Option<Vec<SystemMediaItem>>;

    /// Fast hardware/OS thumbnail for an ordinary local image file, fitting `side` px.
    /// Returns encoded image bytes (WebP or PNG), or `None` to fall back to the isolated worker.
    fn thumbnail(&self, local_path: &str, side: u32) -> Option<Vec<u8>>;

    /// Fast hardware/OS cover frame for an ordinary local video file, fitting `side` px.
    fn video_frame(&self, local_path: &str, side: u32) -> Option<Vec<u8>>;

    /// Fast overview aggregation under `root_prefix` from the OS catalog, avoiding slow FUSE walks.
    fn media_stats(&self, root_prefix: &str) -> Option<SystemMediaStats> {
        let _ = root_prefix;
        None
    }
}

impl crate::NativeRuntime {
    /// Attach the platform's native media and thumbnail engine (Android MediaStore, Windows Shell, etc.).
    pub fn media_host_configure(&self, host: Option<Arc<dyn PlatformMedia>>) -> crate::Result<()> {
        *self.media_host.lock().map_err(crate::lock_error)? = host;
        Ok(())
    }

    /// The configured platform media engine, if any.
    pub fn media_host(&self) -> Option<Arc<dyn PlatformMedia>> {
        self.media_host.lock().ok().and_then(|g| g.clone())
    }
}
