//! Name search across a place (moved from v3's Kotlin into Rust). Breadth-first, bounded, nothing stored.

use crate::{App, Entry, EntryKind, Result, Spot};
use std::collections::{BTreeMap, VecDeque};

/// At most this many folders are opened per search, so a huge drive cannot stall the app.
const MAX_FOLDERS: usize = 4000;
pub(crate) const VAULT_MARKERS: &[&str] = &["paranoic.vault", "vault.cryptomator", "masterkey.cryptomator"];

impl App {
    /// Entries whose name contains `query` (case-insensitive), folders first by depth; at most `limit`.
    /// Hidden entries (".name") and the trash are skipped.
    pub fn search(&self, place_id: String, query: String, limit: u32) -> Result<Vec<Entry>> {
        let needle = query.trim().to_lowercase();
        if needle.is_empty() { return Ok(Vec::new()); }
        let mut found = Vec::new();
        let mut queue = VecDeque::from([String::new()]);
        let mut opened = 0;
        while let Some(path) = queue.pop_front() {
            if opened >= MAX_FOLDERS || found.len() >= limit as usize { break; }
            opened += 1;
            let Ok(listing) = self.list(Spot { place_id: place_id.clone(), path }) else { continue };
            for entry in listing.entries {
                if entry.name.starts_with('.') { continue; }
                if entry.kind == EntryKind::Folder { queue.push_back(entry.at.path.clone()); }
                if entry.name.to_lowercase().contains(&needle) {
                    found.push(entry);
                    if found.len() >= limit as usize { break; }
                }
            }
        }
        Ok(found)
    }
}

/// Photo, video and audio extensions the Media screen collects.
pub const GALLERY: &[&str] = &["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp", "avif",
    "mp4", "mkv", "webm", "mov", "avi", "3gp", "m4v", "mp3", "flac", "ogg", "opus", "m4a", "wav", "aac"];

impl App {
    /// Photos, videos and audio of a place for the Media screen.
    /// Uses the platform's native media index (Android MediaStore) when available for sub-100ms
    /// results without walking FUSE; falls back to a bounded walk on platforms without one.
    /// Always skips dot folders, Android/data|obb, and encrypted vault directories.
    pub fn media_scan(&self, place_id: String, limit: u32) -> Result<Vec<Entry>> {
        if let Some(media) = self.runtime.media_host() {
            if let Ok(root) = self.local_path(Spot { place_id: place_id.clone(), path: String::new() }) {
                if let Some(items) = media.query_media(&root, limit) {
                    let prefix = if root.ends_with('/') { root.clone() } else { format!("{root}/") };
                    let mut vault_dirs = std::collections::HashMap::<String, bool>::new();
                    let mut found = Vec::with_capacity(items.len().min(limit as usize));
                    for item in items {
                        if found.len() >= limit as usize { break; }
                        let Some(relative) = item.path.strip_prefix(&prefix) else { continue };
                        if relative.is_empty() || relative.split('/').any(|p| p.is_empty() || p.starts_with('.')) {
                            continue;
                        }
                        let lower = relative.to_ascii_lowercase();
                        if lower.starts_with("android/data/") || lower.starts_with("android/obb/") {
                            continue;
                        }
                        if is_inside_vault(&root, relative, &mut vault_dirs) {
                            continue;
                        }
                        let name = relative.rsplit_once('/').map_or(relative, |(_, n)| n).to_owned();
                        found.push(Entry {
                            at: Spot { place_id: place_id.clone(), path: relative.to_owned() },
                            name,
                            kind: EntryKind::File,
                            bytes: item.bytes,
                            modified_ms: Some(item.modified_ms),
                        });
                    }
                    return Ok(found);
                }
            }
        }
        let mut found = Vec::new();
        let mut queue = VecDeque::from([String::new()]);
        let mut opened = 0;
        while let Some(path) = queue.pop_front() {
            if opened >= MAX_FOLDERS || found.len() >= limit as usize { break; }
            opened += 1;
            let Ok(listing) = self.list(Spot { place_id: place_id.clone(), path }) else { continue };
            if listing.entries.iter().any(|e| VAULT_MARKERS.contains(&e.name.as_str())) { continue; }
            for entry in listing.entries {
                if entry.name.starts_with('.') { continue; }
                if entry.kind == EntryKind::Folder {
                    let p = entry.at.path.to_lowercase();
                    if p == "android/data" || p == "android/obb" { continue; }
                    queue.push_back(entry.at.path.clone());
                    continue;
                }
                // Links never reach the gallery: it decodes and plays by path.
                if entry.kind != EntryKind::File { continue; }
                let ext = entry.name.rsplit_once('.').map(|(_, e)| e.to_lowercase()).unwrap_or_default();
                if GALLERY.contains(&ext.as_str()) {
                    found.push(entry);
                    if found.len() >= limit as usize { break; }
                }
            }
        }
        Ok(found)
    }
}

/// Checks (with per-parent memoization) whether any ancestor directory of `relative`
/// under `root` is an encrypted vault root so vault ciphertexts never leak into Media.
fn is_inside_vault(root: &str, relative: &str, cache: &mut std::collections::HashMap<String, bool>) -> bool {
    let Some((parent, _)) = relative.rsplit_once('/') else { return false };
    let mut cur = String::new();
    for segment in parent.split('/') {
        if !cur.is_empty() { cur.push('/'); }
        cur.push_str(segment);
        if let Some(&is_vault) = cache.get(&cur) {
            if is_vault { return true; }
            continue;
        }
        let dir = std::path::Path::new(root).join(&cur);
        let is_vault = VAULT_MARKERS.iter().any(|marker| dir.join(marker).exists());
        cache.insert(cur.clone(), is_vault);
        if is_vault { return true; }
    }
    false
}

/// Unified execution budget shared across walking, hashing, and scanning operations.
#[derive(Clone, Debug)]
pub struct OperationBudget {
    pub deadline: std::time::Instant,
    pub max_bytes: u64,
    pub max_entries: usize,
    pub max_folders: usize,
    pub cancelled: std::sync::Arc<std::sync::atomic::AtomicBool>,
}

impl OperationBudget {
    pub fn new(duration: std::time::Duration, max_bytes: u64, max_entries: usize, max_folders: usize) -> Self {
        Self {
            deadline: std::time::Instant::now() + duration,
            max_bytes,
            max_entries,
            max_folders,
            cancelled: std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false)),
        }
    }

    pub fn is_expired(&self) -> bool {
        std::time::Instant::now() >= self.deadline
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(std::sync::atomic::Ordering::Acquire)
    }

    pub fn should_stop(&self) -> bool {
        self.is_expired() || self.is_cancelled()
    }
}

/// A bounded breadth-first walk of ordinary files. The callback never receives the root itself.
pub(crate) fn walk_files(app: &App, place_id: &str, skip_vaults: bool, visit: impl FnMut(Entry)) -> bool {
    let budget = OperationBudget::new(std::time::Duration::from_secs(30), u64::MAX, 30_000, MAX_FOLDERS);
    walk_files_with_budget(app, place_id, skip_vaults, &budget, visit).0
}

/// Bounded breadth-first walk governed by `OperationBudget` (time deadline + cancellation + caps).
/// Returns `(partial, visited_files)`.
pub(crate) fn walk_files_with_budget(
    app: &App,
    place_id: &str,
    skip_vaults: bool,
    budget: &OperationBudget,
    mut visit: impl FnMut(Entry),
) -> (bool, u64) {
    let mut queue = VecDeque::from([String::new()]);
    let mut opened = 0;
    let mut files = 0usize;
    let mut partial = false;
    while let Some(path) = queue.pop_front() {
        if budget.should_stop() {
            return (true, files as u64);
        }
        opened += 1;
        let Ok(listing) = app.list(Spot { place_id: place_id.to_owned(), path }) else {
            partial = true;
            continue;
        };
        partial |= listing.skipped != 0;
        if skip_vaults && listing.entries.iter().any(|e| VAULT_MARKERS.contains(&e.name.as_str())) { continue; }
        for entry in listing.entries {
            if budget.should_stop() {
                return (true, files as u64);
            }
            if entry.name.starts_with('.') { continue; }
            match entry.kind {
                EntryKind::File => {
                    if files >= budget.max_entries { return (true, files as u64); }
                    files += 1;
                    visit(entry);
                }
                EntryKind::Folder => {
                    let path = entry.at.path.to_ascii_lowercase();
                    if path == "android/data" || path == "android/obb" { continue; }
                    if opened + queue.len() < budget.max_folders { queue.push_back(entry.at.path); }
                    else { partial = true; }
                }
                _ => {}
            }
        }
    }
    (partial, files as u64)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FolderUsage { pub path: String, pub bytes: u64 }

/// One place at a glance for Home: disk capacity and free space, sizes and counts by kind, files changed per day.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Overview {
    pub total_bytes: u64,
    pub free_bytes: u64,
    /// photos, videos, audio, documents, archives, other (same order in both).
    pub kind_bytes: Vec<u64>,
    pub kind_counts: Vec<u64>,
    /// Files in folders named Download(s).
    pub downloads: u64,
    /// Files changed on each of the last 7 days, oldest first (today last).
    pub week: Vec<u32>,
    /// The walk stopped at its folder limit: the numbers are a lower bound.
    pub partial: bool,
    /// Largest top-level folders, including descendants.
    pub folders: Vec<FolderUsage>,
}

const PHOTOS: &[&str] = &["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp", "avif"];
const VIDEOS: &[&str] = &["mp4", "mkv", "webm", "mov", "avi", "3gp", "m4v"];
const AUDIO: &[&str] = &["mp3", "flac", "ogg", "opus", "m4a", "wav", "aac", "wma"];
const ARCHIVES: &[&str] = &["zip", "7z", "rar", "tar", "gz", "xz", "zst", "bz2", "age"];

impl App {
    /// One place at a glance for Home. On Android shared storage uses the OS media catalog
    /// for instant (< 50 ms) statistics instead of a 30,000-file FUSE walk at cold start;
    /// falls back to the bounded walk on desktop, cloud, and the app's private workspace.
    pub fn overview(&self, place_id: String) -> Result<Overview> {
        let mut o = Overview { kind_bytes: vec![0; 6], kind_counts: vec![0; 6], week: vec![0; 7], ..Default::default() };
        let local_root = self.local_path(Spot { place_id: place_id.clone(), path: String::new() }).ok();
        if let Some(root) = local_root.as_deref() {
            o.total_bytes = fs2::total_space(root).unwrap_or(0);
            o.free_bytes = fs2::available_space(root).unwrap_or(0);
            // Fast path on Android shared volumes (never the app's private workspace, which is tiny and unindexed by MediaStore).
            let is_own = self.workspace_root.to_str().is_some_and(|w| w == root);
            if !is_own {
                if let Some(stats) = self.runtime.media_host().and_then(|h| h.media_stats(root)) {
                    o.kind_bytes = stats.kind_bytes.to_vec();
                    o.kind_counts = stats.kind_counts.to_vec();
                    o.downloads = stats.downloads;
                    o.week = stats.week.to_vec();
                    o.folders = stats.folders.into_iter().map(|f| FolderUsage { path: f.folder, bytes: f.bytes }).collect();
                    o.folders.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.path.cmp(&b.path)));
                    o.folders.truncate(20);
                    return Ok(o);
                }
            }
        } else if let Some((total, free)) = self.runtime.saf_space(&place_id) {
            o.total_bytes = total;
            o.free_bytes = free;
        }
        let now_ms = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0);
        const DAY: u64 = 86_400_000;
        let today_start = now_ms - now_ms % DAY;
        let mut folders = BTreeMap::<String, u64>::new();
        o.partial = walk_files(self, &place_id, true, |entry| {
            let path = &entry.at.path;
            if let Some((folder, _)) = path.split_once('/') {
                let bytes = folders.entry(folder.to_owned()).or_default();
                *bytes = bytes.saturating_add(entry.bytes);
            }
            let ext = entry.name.rsplit_once('.').map(|(_, e)| e.to_lowercase()).unwrap_or_default();
            let kind = [PHOTOS, VIDEOS, AUDIO, crate::documents::DOCUMENT_EXTENSIONS, ARCHIVES]
                .iter()
                .position(|set| set.contains(&ext.as_str()))
                .unwrap_or(5);
            o.kind_bytes[kind] = o.kind_bytes[kind].saturating_add(entry.bytes);
            o.kind_counts[kind] += 1;
            if path.rsplit_once('/').is_some_and(|(parent, _)| parent.split('/')
                .any(|folder| folder.eq_ignore_ascii_case("download") || folder.eq_ignore_ascii_case("downloads"))) {
                o.downloads += 1;
            }
            if let Some(m) = entry.modified_ms {
                if m.saturating_add(6 * DAY) >= today_start {
                    let back = today_start.saturating_sub(m - m % DAY) / DAY;
                    if back < 7 { o.week[6 - back as usize] += 1; }
                }
            }
        });
        o.folders = folders.into_iter().map(|(path, bytes)| FolderUsage { path, bytes }).collect();
        o.folders.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.path.cmp(&b.path)));
        o.folders.truncate(20);
        Ok(o)
    }
}
