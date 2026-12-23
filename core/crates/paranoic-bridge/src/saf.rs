//! Storage Access Framework (SAF) backend for Android's "selected folders only" mode.
//!
//! `PlatformSaf` is implemented on Android through JNI (`SafBridge.kt` → `ContentResolver` /
//! `DocumentsContract`) and in tests with an in-memory mock. `SafStorage` exposes any SAF tree URI
//! as a full `paranoic_core::Storage`, so browsing, journaled copy/move, viewers, encryption, and
//! duplicate scans all work identically on SAF folders without requiring "All files access".

use std::io::{Read, Write};
use std::sync::Arc;

use paranoic_core::{
    Capabilities, CoreError, DirectoryEntry, EntryKind, ErrorCode, JobId, Metadata, PartialListing,
    ReadHandle, ResourcePath, Result, StagedWrite, Storage, StorageDomain, StorageId,
};
use uuid::Uuid;
use zeroize::Zeroizing;

use crate::NativeGrant;

pub const SAF_PREFIX: &str = "saf:";
const READ_CHUNK_SIZE: usize = 256 * 1024;
const WRITE_CHUNK_SIZE: usize = 256 * 1024;
const SAF_TEMP_PREFIX: &str = ".paranoic_tmp_";

pub fn is_saf(grant: &NativeGrant) -> bool {
    grant.reference.starts_with(SAF_PREFIX)
}

pub fn saf_tree_uri(grant: &NativeGrant) -> Option<&str> {
    grant.reference.strip_prefix(SAF_PREFIX).filter(|u| !u.is_empty())
}

/// Platform status codes returned by `PlatformSaf`.
pub const SAF_OK: u8 = 0;
pub const SAF_NOT_FOUND: u8 = 1;
pub const SAF_ALREADY_EXISTS: u8 = 2;
pub const SAF_PERMISSION_DENIED: u8 = 3;
pub const SAF_INVALID: u8 = 4;
pub const SAF_IO: u8 = 5;
pub const SAF_LIMIT: u8 = 6;
pub const SAF_NEEDS_ATTENTION: u8 = 7;

fn map_status(code: u8, context: &str) -> CoreError {
    let err = match code {
        SAF_NOT_FOUND => ErrorCode::NotFound,
        SAF_ALREADY_EXISTS => ErrorCode::AlreadyExists,
        SAF_PERMISSION_DENIED => ErrorCode::PermissionDenied,
        SAF_INVALID => ErrorCode::InvalidInput,
        SAF_LIMIT => ErrorCode::LimitExceeded,
        SAF_NEEDS_ATTENTION => ErrorCode::NeedsAttention,
        _ => ErrorCode::Io,
    };
    CoreError::new(err, context)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SafMeta {
    /// 0 = file, 1 = directory.
    pub kind: u8,
    pub bytes: u64,
    pub modified_ms: Option<u64>,
}

impl SafMeta {
    fn into_core(self) -> Metadata {
        Metadata {
            kind: if self.kind == 1 { EntryKind::Directory } else { EntryKind::File },
            bytes: self.bytes,
            modified_unix_ms: self.modified_ms,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SafChild {
    pub name: String,
    /// 0 = file, 1 = directory.
    pub kind: u8,
    pub bytes: u64,
    pub modified_ms: Option<u64>,
}

/// Result of listing a SAF directory up to `limit`, carrying an explicit truncation signal
/// (`has_more`) so callers never mistake a truncated listing for a complete directory.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SafListPage {
    pub children: Vec<SafChild>,
    pub has_more: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SafSpace {
    pub total: u64,
    pub free: u64,
}

/// Persistent streaming read session opened once per SAF file operation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SafReadSession {
    pub handle: u64,
    pub size: u64,
    pub seekable: bool,
}

/// Platform host adapter for Android SAF tree URIs.
pub trait PlatformSaf: Send + Sync {
    fn stat(&self, tree_uri: &str, rel_path: &str) -> std::result::Result<SafMeta, u8>;
    /// Lists up to `limit` entries and sets `has_more = true` if the provider has additional items.
    /// A null/unavailable provider cursor MUST return `Err(SAF_IO)`, never an empty list.
    fn list(&self, tree_uri: &str, rel_path: &str, limit: u32) -> std::result::Result<SafListPage, u8>;
    /// Opens a persistent streaming read descriptor for `rel_path` inside `tree_uri`.
    fn open_read_session(&self, tree_uri: &str, rel_path: &str) -> std::result::Result<SafReadSession, u8>;
    /// Opens a persistent streaming read descriptor directly by provider-assigned document URI.
    fn open_read_session_uri(&self, doc_uri: &str) -> std::result::Result<SafReadSession, u8>;
    /// Reads up to `len` bytes from an open read session at `offset` without re-resolving path or PFD.
    fn read_session_at(&self, handle: u64, offset: u64, len: u32) -> std::result::Result<Vec<u8>, u8>;
    /// Closes an open SAF read session and releases its OS descriptor.
    fn close_read_session(&self, handle: u64);
    /// Opens a streaming temporary document (`temp_name`) inside `parent_rel` and returns a handle.
    fn open_write_temp(&self, tree_uri: &str, parent_rel: &str, temp_name: &str) -> std::result::Result<u64, u8>;
    /// Streams a bounded chunk (typically 256–512 KiB) into an open temporary document handle.
    fn write_temp_chunk(&self, handle: u64, data: &[u8]) -> std::result::Result<(), u8>;
    /// Flushes/closes the temp document, verifies `expected_bytes`, checks destination absence,
    /// renames to `final_name`, and returns the provider-assigned published document URI.
    fn commit_write_temp(&self, handle: u64, final_name: &str, expected_bytes: u64) -> std::result::Result<String, u8>;
    /// Closes and deletes an uncommitted temporary document handle.
    fn abort_write_temp(&self, handle: u64);
    fn create_dir(&self, tree_uri: &str, rel_path: &str) -> std::result::Result<(), u8>;
    fn delete_entry(&self, tree_uri: &str, rel_path: &str) -> std::result::Result<(), u8>;
    fn rename_entry(&self, tree_uri: &str, rel_path: &str, new_name: &str) -> std::result::Result<(), u8>;
    fn space(&self, tree_uri: &str) -> Option<SafSpace>;
}

pub struct SafStorage {
    id: StorageId,
    tree_uri: String,
    backend: Arc<dyn PlatformSaf>,
}

impl SafStorage {
    pub fn open(id: StorageId, tree_uri: String, backend: Arc<dyn PlatformSaf>) -> Result<Self> {
        if tree_uri.is_empty() {
            return Err(CoreError::new(ErrorCode::InvalidInput, "empty SAF tree URI"));
        }
        let meta = backend.stat(&tree_uri, "").map_err(|c| map_status(c, "SAF folder unavailable"))?;
        if meta.kind != 1 {
            return Err(CoreError::new(ErrorCode::InvalidInput, "SAF root is not a directory"));
        }
        Ok(Self { id, tree_uri, backend })
    }
}

struct ReadSessionGuard {
    backend: Arc<dyn PlatformSaf>,
    handle: Option<u64>,
}

impl ReadSessionGuard {
    fn new(backend: Arc<dyn PlatformSaf>, handle: u64) -> Self {
        Self { backend, handle: Some(handle) }
    }
    fn handle(&self) -> Option<u64> {
        self.handle
    }
}

impl Drop for ReadSessionGuard {
    fn drop(&mut self) {
        if let Some(h) = self.handle.take() {
            self.backend.close_read_session(h);
        }
    }
}

struct SafReader {
    backend: Arc<dyn PlatformSaf>,
    session: ReadSessionGuard,
    meta: Metadata,
    offset: u64,
    buf: Vec<u8>,
    buf_pos: usize,
}

impl Read for SafReader {
    fn read(&mut self, out: &mut [u8]) -> std::io::Result<usize> {
        if out.is_empty() {
            return Ok(0);
        }
        if self.buf_pos >= self.buf.len() {
            let Some(handle) = self.session.handle() else {
                return Err(std::io::Error::other("SAF read session closed"));
            };
            let ask = out.len().clamp(READ_CHUNK_SIZE, READ_CHUNK_SIZE * 2) as u32;
            let chunk = self
                .backend
                .read_session_at(handle, self.offset, ask)
                .map_err(|c| std::io::Error::other(format!("SAF read error {c}")))?;
            if chunk.is_empty() {
                return Ok(0);
            }
            self.offset = self.offset.saturating_add(chunk.len() as u64);
            self.buf = chunk;
            self.buf_pos = 0;
        }
        let n = (self.buf.len() - self.buf_pos).min(out.len());
        out[..n].copy_from_slice(&self.buf[self.buf_pos..self.buf_pos + n]);
        self.buf_pos += n;
        Ok(n)
    }
}

impl ReadHandle for SafReader {
    fn metadata(&self) -> Result<Metadata> {
        Ok(self.meta.clone())
    }
    fn seek_to(&mut self, offset: u64) -> Result<()> {
        self.offset = offset;
        self.buf.clear();
        self.buf_pos = 0;
        Ok(())
    }
}

/// Streaming SAF staged writer:
/// - Before publication: automatic deletion is strictly limited to our own temporary document handle.
/// - Publication returns the provider-assigned published document URI.
/// - Post-publish BLAKE3 verification streams directly from that published URI (never re-resolving path).
/// - After publication: on ANY verification error or mismatch, the published document is NEVER
///   auto-deleted by path; it is preserved intact and `ErrorCode::NeedsAttention` is returned!
struct SafStagedWrite {
    backend: Arc<dyn PlatformSaf>,
    tree_uri: String,
    target: ResourcePath,
    final_name: String,
    handle: Option<u64>,
    chunk_buf: Zeroizing<Vec<u8>>,
    hasher: blake3::Hasher,
    written_bytes: u64,
    failed: bool,
}

impl SafStagedWrite {
    fn flush_chunk_buf(&mut self) -> std::io::Result<()> {
        if self.chunk_buf.is_empty() {
            return Ok(());
        }
        let Some(handle) = self.handle else {
            return Err(std::io::Error::other("SAF write handle closed"));
        };
        if let Err(code) = self.backend.write_temp_chunk(handle, &self.chunk_buf) {
            self.failed = true;
            if let Some(h) = self.handle.take() {
                self.backend.abort_write_temp(h);
            }
            return Err(std::io::Error::other(format!("SAF stream write error {code}")));
        }
        self.chunk_buf.clear();
        Ok(())
    }

    /// Verifies the published document directly via its provider-assigned URI
    /// using a single streaming read session. NEVER deletes a published file by path!
    fn verify_published_uri(
        &self,
        published_uri: &str,
        expected_bytes: u64,
        expected_hash: [u8; 32],
    ) -> Result<()> {
        let session = self
            .backend
            .open_read_session_uri(published_uri)
            .map_err(|_| {
                CoreError::new(
                    ErrorCode::NeedsAttention,
                    "published SAF file could not be opened for verification; kept intact",
                )
            })?;
        let guard = ReadSessionGuard::new(Arc::clone(&self.backend), session.handle);
        if session.size != expected_bytes {
            return Err(CoreError::new(
                ErrorCode::NeedsAttention,
                "published SAF file size changed after publish; kept intact",
            ));
        }
        let mut hasher = blake3::Hasher::new();
        let mut offset = 0u64;
        while offset < expected_bytes {
            let want = (expected_bytes - offset).min(READ_CHUNK_SIZE as u64) as u32;
            let chunk = self
                .backend
                .read_session_at(session.handle, offset, want)
                .map_err(|_| {
                    CoreError::new(
                        ErrorCode::NeedsAttention,
                        "published SAF file readback failed; kept intact",
                    )
                })?;
            if chunk.is_empty() {
                return Err(CoreError::new(
                    ErrorCode::NeedsAttention,
                    "published SAF file ended early during verification; kept intact",
                ));
            }
            hasher.update(&chunk);
            offset = offset.saturating_add(chunk.len() as u64);
        }
        drop(guard);
        if offset != expected_bytes || *hasher.finalize().as_bytes() != expected_hash {
            return Err(CoreError::new(
                ErrorCode::NeedsAttention,
                "published SAF file changed after publish (BLAKE3 mismatch); kept intact",
            ));
        }
        Ok(())
    }
}

impl Write for SafStagedWrite {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        if self.failed || self.handle.is_none() {
            return Err(std::io::Error::other("SAF staged write already failed or closed"));
        }
        if data.is_empty() {
            return Ok(0);
        }
        self.hasher.update(data);
        self.written_bytes = self
            .written_bytes
            .checked_add(data.len() as u64)
            .ok_or_else(|| std::io::Error::other("SAF write size overflow"))?;

        let mut remaining = data;
        while !remaining.is_empty() {
            let space = WRITE_CHUNK_SIZE.saturating_sub(self.chunk_buf.len());
            if space == 0 {
                self.flush_chunk_buf()?;
                continue;
            }
            let take = space.min(remaining.len());
            self.chunk_buf.extend_from_slice(&remaining[..take]);
            remaining = &remaining[take..];
            if self.chunk_buf.len() >= WRITE_CHUNK_SIZE {
                self.flush_chunk_buf()?;
            }
        }
        Ok(data.len())
    }

    fn flush(&mut self) -> std::io::Result<()> {
        self.flush_chunk_buf()
    }
}

impl Drop for SafStagedWrite {
    fn drop(&mut self) {
        if let Some(handle) = self.handle.take() {
            self.backend.abort_write_temp(handle);
        }
    }
}

impl StagedWrite for SafStagedWrite {
    fn publish(mut self: Box<Self>) -> Result<()> {
        if self.failed {
            return Err(CoreError::new(ErrorCode::Io, "SAF write failed prior to publish"));
        }
        self.flush_chunk_buf().map_err(CoreError::io)?;
        let handle = self
            .handle
            .take()
            .ok_or_else(|| CoreError::new(ErrorCode::Io, "SAF write handle missing"))?;
        let rel = self.target.as_str();
        // Never silently replace an existing entry (only our uncommitted temp handle is aborted).
        match self.backend.stat(&self.tree_uri, rel) {
            Ok(_) => {
                self.backend.abort_write_temp(handle);
                return Err(CoreError::new(ErrorCode::AlreadyExists, "SAF target already exists"));
            }
            Err(SAF_NOT_FOUND) => {}
            Err(code) => {
                self.backend.abort_write_temp(handle);
                return Err(map_status(code, "could not verify SAF target"));
            }
        }
        let expected_bytes = self.written_bytes;
        let expected_hash = *self.hasher.finalize().as_bytes();
        let published_uri = self
            .backend
            .commit_write_temp(handle, &self.final_name, expected_bytes)
            .map_err(|c| map_status(c, "could not publish SAF file"))?;
        self.verify_published_uri(&published_uri, expected_bytes, expected_hash)
    }

    fn abort(mut self: Box<Self>) -> Result<()> {
        if let Some(handle) = self.handle.take() {
            self.backend.abort_write_temp(handle);
        }
        Ok(())
    }
}

impl Storage for SafStorage {
    fn id(&self) -> StorageId {
        self.id
    }

    fn binding_key(&self) -> Result<String> {
        Ok(format!("{SAF_PREFIX}{}", self.tree_uri))
    }

    fn domain(&self) -> StorageDomain {
        StorageDomain::Files
    }

    fn capabilities(&self) -> Capabilities {
        Capabilities {
            read: true,
            write: true,
            delete: true,
            atomic_move_no_replace: false,
            durable_directory_sync: false,
            conditional_move_source: false,
            pinned_destination: false,
            directory_sync_waived: true,
        }
    }

    fn available_bytes(&self, _directory: &ResourcePath) -> Result<Option<u64>> {
        Ok(self.backend.space(&self.tree_uri).map(|s| s.free))
    }

    fn metadata(&self, path: &ResourcePath) -> Result<Metadata> {
        self.backend
            .stat(&self.tree_uri, path.as_str())
            .map(SafMeta::into_core)
            .map_err(|c| map_status(c, "SAF metadata failed"))
    }

    fn list(&self, path: &ResourcePath, limit: usize) -> Result<Vec<DirectoryEntry>> {
        let ask = limit.min(u32::MAX as usize) as u32;
        let page = self
            .backend
            .list(&self.tree_uri, path.as_str(), ask)
            .map_err(|c| map_status(c, "SAF list failed"))?;
        // NEVER accept a truncated listing as a complete directory.
        if page.has_more || page.children.len() > limit {
            return Err(CoreError::new(
                ErrorCode::LimitExceeded,
                "SAF directory exceeds listing limit",
            ));
        }
        let mut out = Vec::with_capacity(page.children.len());
        let mut seen = std::collections::HashSet::with_capacity(page.children.len());
        for child in page.children {
            let child_path = path.join(&child.name)?;
            if !seen.insert(child_path.as_str().to_owned()) {
                return Err(CoreError::new(ErrorCode::AlreadyExists, "duplicate entry name in SAF directory"));
            }
            out.push(DirectoryEntry {
                location: paranoic_core::Location { storage: self.id, path: child_path },
                metadata: Metadata {
                    kind: if child.kind == 1 { EntryKind::Directory } else { EntryKind::File },
                    bytes: child.bytes,
                    modified_unix_ms: child.modified_ms,
                },
            });
        }
        Ok(out)
    }

    fn list_for_display(&self, path: &ResourcePath, limit: usize) -> Result<PartialListing> {
        let ask = limit.min(u32::MAX as usize) as u32;
        let page = self
            .backend
            .list(&self.tree_uri, path.as_str(), ask)
            .map_err(|c| map_status(c, "SAF list failed"))?;
        let mut entries = Vec::with_capacity(page.children.len().min(limit));
        let mut seen = std::collections::HashSet::with_capacity(page.children.len().min(limit));
        let mut skipped = if page.has_more { 1u64 } else { 0u64 };
        for child in page.children {
            if entries.len() >= limit {
                skipped += 1;
                continue;
            }
            let Ok(child_path) = path.join(&child.name) else {
                skipped += 1;
                continue;
            };
            if !seen.insert(child_path.as_str().to_owned()) {
                skipped += 1;
                continue;
            }
            entries.push(DirectoryEntry {
                location: paranoic_core::Location { storage: self.id, path: child_path },
                metadata: Metadata {
                    kind: if child.kind == 1 { EntryKind::Directory } else { EntryKind::File },
                    bytes: child.bytes,
                    modified_unix_ms: child.modified_ms,
                },
            });
        }
        Ok(PartialListing { entries, skipped })
    }

    fn open_read(&self, path: &ResourcePath) -> Result<Box<dyn ReadHandle>> {
        let meta = self.metadata(path)?;
        if meta.kind != EntryKind::File {
            return Err(CoreError::new(ErrorCode::InvalidInput, "cannot read a SAF directory as a file"));
        }
        let session = self
            .backend
            .open_read_session(&self.tree_uri, path.as_str())
            .map_err(|c| map_status(c, "could not open SAF read session"))?;
        Ok(Box::new(SafReader {
            backend: Arc::clone(&self.backend),
            session: ReadSessionGuard::new(Arc::clone(&self.backend), session.handle),
            meta,
            offset: 0,
            buf: Vec::new(),
            buf_pos: 0,
        }))
    }

    fn stage(&self, target: &ResourcePath, _job: JobId) -> Result<Box<dyn StagedWrite>> {
        if target.is_root() {
            return Err(CoreError::new(ErrorCode::InvalidInput, "cannot stage over SAF root"));
        }
        match self.backend.stat(&self.tree_uri, target.as_str()) {
            Ok(_) => return Err(CoreError::new(ErrorCode::AlreadyExists, "SAF target already exists")),
            Err(SAF_NOT_FOUND) => {}
            Err(code) => return Err(map_status(code, "could not verify SAF target")),
        }
        let (parent, final_name) = target.parent_and_name()?;
        let temp_name = format!("{SAF_TEMP_PREFIX}{}", Uuid::new_v4().simple());
        let handle = self
            .backend
            .open_write_temp(&self.tree_uri, parent.as_str(), &temp_name)
            .map_err(|c| map_status(c, "could not open temporary SAF document"))?;
        Ok(Box::new(SafStagedWrite {
            backend: Arc::clone(&self.backend),
            tree_uri: self.tree_uri.clone(),
            target: target.clone(),
            final_name: final_name.to_owned(),
            handle: Some(handle),
            chunk_buf: Zeroizing::new(Vec::with_capacity(WRITE_CHUNK_SIZE)),
            hasher: blake3::Hasher::new(),
            written_bytes: 0,
            failed: false,
        }))
    }

    fn create_directory(&self, path: &ResourcePath) -> Result<()> {
        if path.is_root() {
            return Err(CoreError::new(ErrorCode::AlreadyExists, "SAF root already exists"));
        }
        match self.backend.stat(&self.tree_uri, path.as_str()) {
            Ok(_) => return Err(CoreError::new(ErrorCode::AlreadyExists, "SAF directory already exists")),
            Err(SAF_NOT_FOUND) => {}
            Err(code) => return Err(map_status(code, "could not inspect SAF directory")),
        }
        self.backend
            .create_dir(&self.tree_uri, path.as_str())
            .map_err(|c| map_status(c, "could not create SAF directory"))
    }

    fn move_no_replace(&self, source: &ResourcePath, target: &ResourcePath) -> Result<()> {
        let (src_parent, _) = source.parent_and_name()?;
        let (dst_parent, dst_name) = target.parent_and_name()?;
        if src_parent != dst_parent {
            return Err(CoreError::new(ErrorCode::Unsupported, "SAF cross-folder move uses copy+delete"));
        }
        match self.backend.stat(&self.tree_uri, target.as_str()) {
            Ok(_) => return Err(CoreError::new(ErrorCode::AlreadyExists, "SAF destination already exists")),
            Err(SAF_NOT_FOUND) => {}
            Err(code) => return Err(map_status(code, "could not verify SAF destination")),
        }
        self.backend
            .rename_entry(&self.tree_uri, source.as_str(), dst_name)
            .map_err(|c| map_status(c, "could not rename SAF entry"))
    }

    fn delete_file(&self, path: &ResourcePath) -> Result<()> {
        let meta = self.metadata(path)?;
        if meta.kind != EntryKind::File {
            return Err(CoreError::new(ErrorCode::InvalidInput, "SAF target is not a file"));
        }
        self.backend
            .delete_entry(&self.tree_uri, path.as_str())
            .map_err(|c| map_status(c, "could not delete SAF file"))
    }

    fn delete_empty_directory(&self, path: &ResourcePath) -> Result<()> {
        if path.is_root() {
            return Err(CoreError::new(ErrorCode::PermissionDenied, "cannot delete SAF root"));
        }
        let meta = self.metadata(path)?;
        if meta.kind != EntryKind::Directory {
            return Err(CoreError::new(ErrorCode::InvalidInput, "SAF target is not a directory"));
        }
        // Any query failure, non-empty result, or truncation forbids deletion.
        let page = self
            .backend
            .list(&self.tree_uri, path.as_str(), 1)
            .map_err(|c| map_status(c, "could not verify SAF directory emptiness"))?;
        if !page.children.is_empty() || page.has_more {
            return Err(CoreError::new(ErrorCode::InvalidInput, "SAF directory is not empty"));
        }
        self.backend
            .delete_entry(&self.tree_uri, path.as_str())
            .map_err(|c| map_status(c, "could not delete SAF directory"))
    }
}
