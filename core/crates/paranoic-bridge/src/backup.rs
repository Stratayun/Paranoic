//! Encrypted full backup and restore of the app's internal memory («В приложении»).
//!
//! Creates a single `.paranoic` file (`PRNFIL01`, Argon2id + XChaCha20-Poly1305) wrapping a
//! ZIP archive of all user files and folders inside the app's internal storage (skipping
//! internal spools and old trash), publishes it via Core's journal without overwriting to any
//! chosen place (phone storage, USB/SD drive, SAF folder, or WebDAV server), and verifies
//! the written ciphertext against the plaintext BLAKE3 digest before returning.

use std::collections::BTreeMap;
use std::io::{Read, Seek, SeekFrom, Write};
use std::sync::{Arc, Mutex};

use paranoic_core::{EntryKind, JobId, Location, Operation, ResourcePath, Storage};
use paranoic_crypto::SecretKey;
use paranoic_documents::{ArchiveLimits, ZipService, ZipSource};
use paranoic_formats::paranoic_file::{self as pf, FILE_EXTENSION};
use paranoic_formats::paranoic_v1::{NewFile, OsRandom};
use serde::{Deserialize, Serialize};
use zeroize::Zeroizing;

use crate::archives::{extraction_space, file_space, require_space, DeferredArchiveSource};
use crate::crypto_errors::crypto_error;
use crate::features::{finish, is_spool, kdf, kdf_read_min, now_ms, run_wait};
use crate::spool::PublicationSpool;
use crate::*;

const BACKUP_INNER_NAME: &str = "paranoic-internal-backup.zip";
const RESTORE_JOURNAL_FILE: &str = "backup_restore_journal.json";
const EPHEMERAL_PAGE_SIZE: usize = 64 * 1024;
/// `SecretKey::seal` envelope overhead: 8-byte magic + 24-byte XNonce + 16-byte Poly1305 tag.
const EPHEMERAL_ENVELOPE_OVERHEAD: usize = 8 + 24 + 16;
const EPHEMERAL_SLOT_SIZE: usize = EPHEMERAL_PAGE_SIZE + EPHEMERAL_ENVELOPE_OVERHEAD;

/// Outcome of creating an encrypted internal-memory backup.
#[derive(Clone, Debug)]
pub struct NativeBackupResult {
    pub output_name: String,
    pub files_count: u64,
    pub dirs_count: u64,
    pub bytes: u64,
}

/// Outcome of restoring an encrypted backup into internal memory.
#[derive(Clone, Debug)]
pub struct NativeRestoreResult {
    pub restored_files: u64,
    pub restored_dirs: u64,
    pub skipped_existing: u64,
}

struct VerifySink(std::rc::Rc<std::cell::RefCell<blake3::Hasher>>);
impl Write for VerifySink {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        self.0.borrow_mut().update(data);
        Ok(data.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}
impl paranoic_crypto::StreamSink for VerifySink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> {
        Ok(())
    }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> {
        Ok(())
    }
}

/// Seekable temporary file encrypted page-by-page (64 KiB) with a one-time random 256-bit
/// `SecretKey` kept exclusively in RAM.
/// Plaintext ZIP bytes never touch disk; if the process is killed abruptly, any leftover temp
/// file contains only authenticated XChaCha20-Poly1305 ciphertext whose key died with the process.
struct EphemeralEncryptedTempFile {
    file: std::fs::File,
    key: SecretKey,
    file_id: [u8; 16],
    logical_len: u64,
    pos: u64,
    cached_page: Option<u64>,
    cached_buf: Zeroizing<Vec<u8>>,
    dirty: bool,
    allocated_pages: u64,
}

impl EphemeralEncryptedTempFile {
    fn new(file: std::fs::File) -> Result<Self> {
        let key = SecretKey::generate().map_err(crypto_error)?;
        let file_id = *Uuid::new_v4().as_bytes();
        Ok(Self {
            file,
            key,
            file_id,
            logical_len: 0,
            pos: 0,
            cached_page: None,
            cached_buf: Zeroizing::new(vec![0u8; EPHEMERAL_PAGE_SIZE]),
            dirty: false,
            allocated_pages: 0,
        })
    }

    fn page_context(&self, page_idx: u64) -> [u8; 28 + 16 + 8] {
        let mut ctx = [0u8; 28 + 16 + 8];
        ctx[..28].copy_from_slice(b"paranoic.backup.ephemeral.v1");
        ctx[28..44].copy_from_slice(&self.file_id);
        ctx[44..52].copy_from_slice(&page_idx.to_le_bytes());
        ctx
    }

    fn flush_cached_page(&mut self) -> std::io::Result<()> {
        if !self.dirty {
            return Ok(());
        }
        let Some(page_idx) = self.cached_page else {
            self.dirty = false;
            return Ok(());
        };
        let ctx = self.page_context(page_idx);
        let sealed = self
            .key
            .seal(&self.cached_buf, &ctx)
            .map_err(|_| std::io::Error::other("ephemeral temp encrypt failed"))?;
        if sealed.len() != EPHEMERAL_SLOT_SIZE {
            return Err(std::io::Error::other("unexpected ephemeral ciphertext slot size"));
        }
        let disk_offset = page_idx
            .checked_mul(EPHEMERAL_SLOT_SIZE as u64)
            .ok_or_else(|| std::io::Error::other("ephemeral offset overflow"))?;
        self.file.seek(SeekFrom::Start(disk_offset))?;
        self.file.write_all(&sealed)?;
        if page_idx >= self.allocated_pages {
            self.allocated_pages = page_idx + 1;
        }
        self.dirty = false;
        Ok(())
    }

    fn load_page(&mut self, page_idx: u64) -> std::io::Result<()> {
        if self.cached_page == Some(page_idx) {
            return Ok(());
        }
        self.flush_cached_page()?;
        if page_idx < self.allocated_pages {
            let disk_offset = page_idx
                .checked_mul(EPHEMERAL_SLOT_SIZE as u64)
                .ok_or_else(|| std::io::Error::other("ephemeral offset overflow"))?;
            self.file.seek(SeekFrom::Start(disk_offset))?;
            let mut slot = vec![0u8; EPHEMERAL_SLOT_SIZE];
            self.file.read_exact(&mut slot)?;
            let ctx = self.page_context(page_idx);
            let plain = self
                .key
                .open(&slot, &ctx)
                .map_err(|_| std::io::Error::other("ephemeral temp decrypt failed"))?;
            if plain.len() != EPHEMERAL_PAGE_SIZE {
                return Err(std::io::Error::other("corrupted ephemeral page size"));
            }
            self.cached_buf.copy_from_slice(&plain);
        } else {
            self.cached_buf.fill(0);
        }
        self.cached_page = Some(page_idx);
        self.dirty = false;
        Ok(())
    }

    fn len(&self) -> u64 {
        self.logical_len
    }

    fn sync_all(&mut self) -> std::io::Result<()> {
        self.flush_cached_page()?;
        self.file.sync_all()
    }
}

impl Read for EphemeralEncryptedTempFile {
    fn read(&mut self, out: &mut [u8]) -> std::io::Result<usize> {
        if out.is_empty() || self.pos >= self.logical_len {
            return Ok(0);
        }
        let avail = (self.logical_len - self.pos).min(out.len() as u64) as usize;
        let page_idx = self.pos / EPHEMERAL_PAGE_SIZE as u64;
        let in_page = (self.pos % EPHEMERAL_PAGE_SIZE as u64) as usize;
        self.load_page(page_idx)?;
        let take = avail.min(EPHEMERAL_PAGE_SIZE - in_page);
        out[..take].copy_from_slice(&self.cached_buf[in_page..in_page + take]);
        self.pos += take as u64;
        Ok(take)
    }
}

impl Write for EphemeralEncryptedTempFile {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        if data.is_empty() {
            return Ok(0);
        }
        // Flush any dirty cached page BEFORE checking `allocated_pages < target_page`,
        // otherwise writing sequentially starting exactly on a 64 KiB page boundary flushes the real page and then
        // overwrites that exact same page index with zeros!
        let target_page = self.pos / EPHEMERAL_PAGE_SIZE as u64;
        self.flush_cached_page()?;
        while self.allocated_pages < target_page {
            let gap_page = self.allocated_pages;
            self.cached_buf.fill(0);
            self.cached_page = Some(gap_page);
            self.dirty = true;
            self.flush_cached_page()?;
        }

        let mut remaining = data;
        while !remaining.is_empty() {
            let page_idx = self.pos / EPHEMERAL_PAGE_SIZE as u64;
            let in_page = (self.pos % EPHEMERAL_PAGE_SIZE as u64) as usize;
            self.load_page(page_idx)?;
            let take = remaining.len().min(EPHEMERAL_PAGE_SIZE - in_page);
            self.cached_buf[in_page..in_page + take].copy_from_slice(&remaining[..take]);
            self.dirty = true;
            self.pos += take as u64;
            if self.pos > self.logical_len {
                self.logical_len = self.pos;
            }
            remaining = &remaining[take..];
        }
        Ok(data.len())
    }

    fn flush(&mut self) -> std::io::Result<()> {
        self.flush_cached_page()?;
        self.file.flush()
    }
}

impl Seek for EphemeralEncryptedTempFile {
    fn seek(&mut self, style: SeekFrom) -> std::io::Result<u64> {
        let next = match style {
            SeekFrom::Start(p) => Some(p),
            SeekFrom::End(delta) => self.logical_len.checked_add_signed(delta),
            SeekFrom::Current(delta) => self.pos.checked_add_signed(delta),
        }
        .ok_or_else(|| std::io::Error::new(std::io::ErrorKind::InvalidInput, "invalid seek offset"))?;
        self.pos = next;
        Ok(next)
    }
}

struct EphemeralSink(Arc<Mutex<EphemeralEncryptedTempFile>>);
impl Write for EphemeralSink {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        self.0
            .lock()
            .map_err(|_| std::io::Error::other("ephemeral sink lock poisoned"))?
            .write(data)
    }
    fn flush(&mut self) -> std::io::Result<()> {
        self.0
            .lock()
            .map_err(|_| std::io::Error::other("ephemeral sink lock poisoned"))?
            .flush()
    }
}
impl paranoic_crypto::StreamSink for EphemeralSink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> {
        self.0
            .lock()
            .map_err(|_| paranoic_crypto::CryptoError::Io)?
            .sync_all()
            .map_err(|_| paranoic_crypto::CryptoError::Io)
    }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> {
        Ok(())
    }
}

struct SpoolTee<'a> {
    stage: &'a mut dyn Write,
    hasher: blake3::Hasher,
    bytes: u64,
}
impl Write for SpoolTee<'_> {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        self.stage.write_all(data)?;
        self.hasher.update(data);
        self.bytes += data.len() as u64;
        Ok(data.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        self.stage.flush()
    }
}

struct HashingReader<'a> {
    inner: &'a mut dyn Read,
    hasher: blake3::Hasher,
}
impl Read for HashingReader<'_> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let n = self.inner.read(buf)?;
        if n > 0 {
            self.hasher.update(&buf[..n]);
        }
        Ok(n)
    }
}

const RESTORE_JOURNAL_SEALED: &[u8; 4] = b"PBR1";
const RESTORE_JOURNAL_PLAIN: &[u8; 4] = b"PBP1";

/// Persistent progress journal for resumable backup restore.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
struct RestoreJournal {
    backup_blake3: String,
    total_files: u64,
    completed: BTreeMap<String, String>,
}

impl RestoreJournal {
    fn path(state_root: &std::path::Path) -> std::path::PathBuf {
        state_root.join(RESTORE_JOURNAL_FILE)
    }

    fn load_for(
        state_root: &std::path::Path,
        sealer: &dyn crate::RecordSealer,
        backup_blake3: &str,
        total_files: u64,
    ) -> Self {
        let p = Self::path(state_root);
        if let Ok(raw) = std::fs::read(&p) {
            let plain: Option<Vec<u8>> = if let Some(body) = raw.strip_prefix(RESTORE_JOURNAL_SEALED) {
                let opened = sealer.open(body.to_vec());
                (opened.error == 0).then_some(opened.data)
            } else if let Some(body) = raw.strip_prefix(RESTORE_JOURNAL_PLAIN) {
                (!sealer.established()).then(|| body.to_vec())
            } else {
                // Legacy unprefixed JSON: only accept when no device sealer is established.
                (!sealer.established()).then_some(raw)
            };
            if let Some(bytes) = plain {
                if let Ok(journal) = serde_json::from_slice::<RestoreJournal>(&bytes) {
                    if journal.backup_blake3 == backup_blake3 {
                        return RestoreJournal {
                            backup_blake3: backup_blake3.to_owned(),
                            total_files,
                            completed: journal.completed,
                        };
                    }
                }
            }
        }
        Self {
            backup_blake3: backup_blake3.to_owned(),
            total_files,
            completed: BTreeMap::new(),
        }
    }

    fn save(&self, state_root: &std::path::Path, sealer: &dyn crate::RecordSealer) {
        let p = Self::path(state_root);
        let tmp = state_root.join(format!("{RESTORE_JOURNAL_FILE}.tmp"));
        let Ok(json) = serde_json::to_vec(self) else { return };
        let payload = if sealer.available() || sealer.established() {
            if !sealer.available() {
                // Never downgrade to plaintext when a device sealer is established.
                return;
            }
            let sealed = sealer.seal(json);
            if sealed.error != 0 {
                return;
            }
            let mut out = Vec::with_capacity(RESTORE_JOURNAL_SEALED.len() + sealed.data.len());
            out.extend_from_slice(RESTORE_JOURNAL_SEALED);
            out.extend_from_slice(&sealed.data);
            out
        } else {
            let mut out = Vec::with_capacity(RESTORE_JOURNAL_PLAIN.len() + json.len());
            out.extend_from_slice(RESTORE_JOURNAL_PLAIN);
            out.extend_from_slice(&json);
            out
        };
        if let Ok(mut f) = open_private_temp_overwrite(&tmp) {
            if f.write_all(&payload).is_ok() && f.sync_all().is_ok() {
                let _ = std::fs::rename(&tmp, &p);
            } else {
                let _ = std::fs::remove_file(&tmp);
            }
        }
    }

    fn clear(state_root: &std::path::Path) {
        let _ = std::fs::remove_file(Self::path(state_root));
    }
}

fn is_internal_service_name(name: &str) -> bool {
    is_spool(name)
        || name == crate::LEGACY_SAFE_DIR
        || name == ".pfm-trash"
        || name == ".Trash-Paranoic"
        || name == ".paranoic-trash"
        || name == ".pfm-opened"
        || name.starts_with(".paranoic-tmp")
}

fn backup_limits() -> ArchiveLimits {
    if cfg!(target_os = "android") {
        ArchiveLimits {
            archive_bytes: 2 << 30,
            entry_bytes: 512 << 20,
            total_bytes: 2 << 30,
            entries: 8192,
            directory_bytes: 16 << 20,
            ratio: 250,
            depth: 32,
        }
    } else {
        ArchiveLimits::default()
    }
}

fn open_private_temp(path: &std::path::Path) -> Result<std::fs::File> {
    let mut opts = std::fs::OpenOptions::new();
    opts.read(true).write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        opts.mode(0o600);
    }
    opts.open(path).map_err(|_| BridgeError::Unavailable)
}

fn open_private_temp_overwrite(path: &std::path::Path) -> std::io::Result<std::fs::File> {
    let mut opts = std::fs::OpenOptions::new();
    opts.write(true).create(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        opts.mode(0o600);
    }
    opts.open(path)
}

fn normalize_backup_stem(raw: &str) -> String {
    let trimmed = raw.trim();
    let stripped = trimmed
        .strip_suffix(&format!(".{FILE_EXTENSION}"))
        .unwrap_or(trimmed)
        .trim();
    let clean: String = stripped
        .chars()
        .filter(|c| !c.is_control() && !matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|'))
        .collect();
    let clean = clean.trim_matches(|c: char| c == '.' || c.is_whitespace()).to_owned();
    if clean.is_empty() {
        "paranoic-backup".to_owned()
    } else {
        clean
    }
}

fn hash_core_file(core: &Core, location: &Location) -> Result<[u8; 32]> {
    let mut reader = core.open_read(location)?;
    let mut hasher = blake3::Hasher::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = reader.read(&mut buf).map_err(|_| BridgeError::Unavailable)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(*hasher.finalize().as_bytes())
}

fn restore_candidate_name(orig_name: &str, stem: &str, ext: Option<&str>, attempt: u32) -> String {
    if attempt == 0 {
        orig_name.to_owned()
    } else if attempt == 1 {
        match ext {
            Some(e) => format!("{stem} (restored).{e}"),
            None => format!("{stem} (restored)"),
        }
    } else {
        match ext {
            Some(e) => format!("{stem} (restored {attempt}).{e}"),
            None => format!("{stem} (restored {attempt})"),
        }
    }
}

impl NativeRuntime {
    /// Collects internal storage entries using `DeferredArchiveSource` so zero file descriptors
    /// are held open before archiving starts.
    fn collect_backup_tree(
        &self,
        dir: &ResourcePath,
        depth: usize,
        out: &mut Vec<ZipSource>,
        files_count: &mut u64,
        dirs_count: &mut u64,
        total_source_bytes: &mut u64,
    ) -> Result<()> {
        if depth > 32 {
            return Err(BridgeError::Limit);
        }
        let loc = Location { storage: self.app.id(), path: dir.clone() };
        let entries = self.core.list(&loc)?;
        let app_storage: Arc<dyn Storage> = self.app.clone();
        for entry in entries {
            let name = entry.location.path.parent_and_name().map(|(_, n)| n).unwrap_or("");
            if name.is_empty() || is_internal_service_name(name) {
                continue;
            }
            match entry.metadata.kind {
                EntryKind::Directory => {
                    *dirs_count += 1;
                    let before = out.len();
                    self.collect_backup_tree(
                        &entry.location.path,
                        depth + 1,
                        out,
                        files_count,
                        dirs_count,
                        total_source_bytes,
                    )?;
                    if out.len() == before {
                        out.push(ZipSource { path: entry.location.path, bytes: 0, reader: None });
                    }
                }
                EntryKind::File => {
                    *files_count += 1;
                    *total_source_bytes = total_source_bytes.saturating_add(file_space(entry.metadata.bytes));
                    let reader = DeferredArchiveSource::new(
                        Arc::clone(&app_storage),
                        entry.location.path.clone(),
                        entry.metadata.clone(),
                    );
                    out.push(ZipSource {
                        path: entry.location.path,
                        bytes: entry.metadata.bytes,
                        reader: Some(Box::new(reader)),
                    });
                }
                EntryKind::Symlink | EntryKind::Other => {}
            }
        }
        Ok(())
    }

    /// Creates a single password-encrypted `.paranoic` backup of the app's internal memory
    /// and publishes it without overwriting into `target_parent` (phone, USB/SD, SAF, or WebDAV).
    pub fn create_internal_backup(
        &self,
        target_parent: NativeLocation,
        file_name: String,
        password: String,
    ) -> Result<NativeBackupResult> {
        let password = Zeroizing::new(password);
        crate::types::require_new_password(&password)?;
        let parent = target_parent.core()?;
        // Refuse backing up internal memory into itself to avoid recursive copies.
        if parent.storage == self.app.id() {
            return Err(BridgeError::Invalid);
        }

        let stop = self.stoppable();
        let mut sources = Vec::new();
        let mut files_count = 0u64;
        let mut dirs_count = 0u64;
        let mut total_source_bytes = 0u64;
        self.collect_backup_tree(
            &ResourcePath::root(),
            0,
            &mut sources,
            &mut files_count,
            &mut dirs_count,
            &mut total_source_bytes,
        )?;

        // Pre-check free space in app workspace for encrypted temp ZIP + ciphertext spool
        // plus OS safety reserve (512 MiB on Android / 64 MiB on desktop).
        let temp_budget = total_source_bytes
            .saturating_mul(2)
            .saturating_add(16 << 20);
        require_space(self.app.as_ref(), &ResourcePath::root(), temp_budget)?;

        // 1. Pack internal memory into an ephemeral RAM-keyed encrypted temp ZIP.
        // Zero plaintext ZIP bytes ever touch disk.
        let zip_spool = PublicationSpool::new(self)?;
        let zip_fs_path = self.workspace_root.join(zip_spool.path().as_str());
        let mut zip_file = EphemeralEncryptedTempFile::new(open_private_temp(&zip_fs_path)?)?;
        let limits = backup_limits();
        ZipService::create(&mut zip_file, sources, limits, None, |_| stop.check_core())?;
        zip_file.sync_all().map_err(|_| BridgeError::Unavailable)?;
        let zip_bytes = zip_file.len();
        zip_file.seek(SeekFrom::Start(0)).map_err(|_| BridgeError::Unavailable)?;

        // 2. Stream-encrypt the ephemeral ZIP into a PRNFIL01 (.paranoic) ciphertext spool.
        let mut cipher_spool = PublicationSpool::new(self)?;
        let mut staged = self.app.stage(cipher_spool.path(), JobId(Uuid::new_v4()))?;
        let mut tee = SpoolTee {
            stage: &mut *staged,
            hasher: blake3::Hasher::new(),
            bytes: 0,
        };
        let mut hashing_zip = HashingReader {
            inner: &mut zip_file,
            hasher: blake3::Hasher::new(),
        };
        let enc_res = pf::encrypt_file(
            NewFile {
                name: BACKUP_INNER_NAME,
                modified_ms: now_ms(),
                size: zip_bytes,
            },
            password.as_bytes(),
            None,
            kdf(),
            true,
            &mut hashing_zip,
            &mut tee,
            &mut OsRandom,
            &mut |_| stop.check_crypto(),
        );
        let cipher_bytes = tee.bytes;
        let cipher_blake3 = *tee.hasher.finalize().as_bytes();
        let plain_blake3 = *hashing_zip.hasher.finalize().as_bytes();
        drop(zip_file);
        drop(zip_spool); // Immediately remove ephemeral encrypted ZIP spool and zeroize RAM key.
        if let Err(err) = enc_res {
            let _ = staged.abort();
            return Err(crypto_error(err));
        }
        staged.publish()?;

        // Pre-check destination free space before publishing the ciphertext backup.
        let dst_storage = self.core.storage(parent.storage)?;
        require_space(dst_storage.as_ref(), &parent.path, file_space(cipher_bytes))?;

        // 3. Publish encrypted backup without overwriting any existing file.
        let stem = normalize_backup_stem(&file_name);
        let mut published_target = None;
        let mut published_name = String::new();
        for attempt in 1u32..=200 {
            let candidate = if attempt == 1 {
                format!("{stem}.{FILE_EXTENSION}")
            } else {
                format!("{stem} ({attempt}).{FILE_EXTENSION}")
            };
            let target = Location { storage: parent.storage, path: parent.path.join(&candidate)? };
            if self.core.metadata(&target).is_ok() {
                continue;
            }
            let job = self.core.submit_with_id(
                JobId(Uuid::new_v4()),
                Operation::CopyExpected {
                    source: cipher_spool.handoff(),
                    target: target.clone(),
                    bytes: cipher_bytes,
                    blake3: cipher_blake3,
                },
            )?;
            stop.publishing(job.id);
            match finish(run_wait(&self.core, job.id)?, 1) {
                Ok(()) => {
                    cipher_spool.completed();
                    published_target = Some(target);
                    published_name = candidate;
                    break;
                }
                Err(BridgeError::Conflict) => continue,
                Err(e) => return Err(e),
            }
        }
        let target = published_target.ok_or(BridgeError::Conflict)?;

        // 4. Verify the published backup end-to-end (header MAC, every chunk tag, BLAKE3).
        let mut verify_reader = self.core.open_read(&target)?;
        let verify_hasher = std::rc::Rc::new(std::cell::RefCell::new(blake3::Hasher::new()));
        let verified_meta = pf::decrypt_file(
            &mut verify_reader,
            password.as_bytes(),
            None,
            Some(kdf_read_min()),
            kdf_auto_max(),
            None,
            Box::new(VerifySink(verify_hasher.clone())),
            u64::MAX,
            &mut |_| Ok(()),
        )
        .map_err(crypto_error)?;
        let verified_blake3 = *verify_hasher.borrow().finalize().as_bytes();
        if verified_meta.size != zip_bytes || verified_blake3 != plain_blake3 {
            return Err(BridgeError::Damaged);
        }

        Ok(NativeBackupResult {
            output_name: published_name,
            files_count,
            dirs_count,
            bytes: cipher_bytes,
        })
    }

    fn ensure_app_dir(&self, path: &ResourcePath) -> Result<bool> {
        if path.is_root() {
            return Ok(false);
        }
        let mut current = ResourcePath::root();
        let mut created_any = false;
        for seg in path.as_str().split('/').filter(|s| !s.is_empty()) {
            current = current.join(seg)?;
            let loc = Location { storage: self.app.id(), path: current.clone() };
            match self.core.metadata(&loc) {
                Ok(meta) if meta.kind == EntryKind::Directory => {}
                Ok(_) => return Err(BridgeError::Conflict),
                Err(_) => {
                    self.app.create_directory(&current)?;
                    created_any = true;
                }
            }
        }
        Ok(created_any)
    }

    /// Publishes a single streamed backup entry into internal storage without overwriting.
    /// Checks EVERY existing candidate (`orig`, `(restored)`, `(restored 2)`, ...) by size and
    /// BLAKE3 so repeated or resumed restores never create duplicate restored copies.
    fn restore_single_entry(
        &self,
        rel_path: &ResourcePath,
        reader: &mut dyn Read,
        journal: &mut RestoreJournal,
        restored_files: &mut u64,
        skipped_existing: &mut u64,
    ) -> Result<()> {
        let rel_str = rel_path.as_str().to_owned();
        let (parent, orig_name) = rel_path.parent_and_name()?;
        if orig_name.is_empty() || is_internal_service_name(orig_name) {
            // Drain stream so ZipService's ExactRead + CRC check completes cleanly.
            let _ = std::io::copy(reader, &mut std::io::sink());
            return Ok(());
        }
        self.ensure_app_dir(&parent)?;

        // Stream entry once into a single private publication spool while computing size + BLAKE3.
        let mut file_spool = PublicationSpool::new(self)?;
        let mut staged = self.app.stage(file_spool.path(), JobId(Uuid::new_v4()))?;
        let mut tee = SpoolTee {
            stage: &mut *staged,
            hasher: blake3::Hasher::new(),
            bytes: 0,
        };
        std::io::copy(reader, &mut tee).map_err(|_| BridgeError::Unavailable)?;
        let src_len = tee.bytes;
        let src_hash = *tee.hasher.finalize().as_bytes();
        staged.publish()?;

        // Check previously journaled destination first if resuming an interrupted restore.
        if let Some(prev_path) = journal.completed.get(&rel_str) {
            if let Ok(parsed) = ResourcePath::parse(prev_path) {
                let prev_loc = Location { storage: self.app.id(), path: parsed };
                if let Ok(existing) = self.core.metadata(&prev_loc) {
                    if existing.kind == EntryKind::File
                        && existing.bytes == src_len
                        && hash_core_file(&self.core, &prev_loc).ok() == Some(src_hash)
                    {
                        *skipped_existing += 1;
                        return Ok(());
                    }
                }
            }
        }

        let (stem, ext) = match orig_name.rsplit_once('.') {
            Some((s, e)) if !s.is_empty() && !e.is_empty() => (s.to_owned(), Some(e.to_owned())),
            _ => (orig_name.to_owned(), None),
        };

        // Inspect every existing candidate (`orig`, `(restored)`, `(restored 2)`, ...)
        // by size + BLAKE3 before selecting a free target name.
        for attempt in 0u32..=200 {
            let candidate = restore_candidate_name(orig_name, &stem, ext.as_deref(), attempt);
            let target_path = parent.join(&candidate)?;
            let target = Location { storage: self.app.id(), path: target_path.clone() };
            if let Ok(existing) = self.core.metadata(&target) {
                if existing.kind == EntryKind::File
                    && existing.bytes == src_len
                    && hash_core_file(&self.core, &target).ok() == Some(src_hash)
                {
                    journal.completed.insert(rel_str, target_path.as_str().to_owned());
                    journal.save(&self.state_root, self.sealer.as_ref());
                    *skipped_existing += 1;
                    return Ok(());
                }
                continue;
            }

            // Re-check remaining workspace headroom before publishing this file.
            require_space(self.app.as_ref(), &parent, file_space(src_len))?;

            let job = self.core.submit_with_id(
                JobId(Uuid::new_v4()),
                Operation::CopyExpected {
                    source: file_spool.handoff(),
                    target,
                    bytes: src_len,
                    blake3: src_hash,
                },
            )?;
            match finish(run_wait(&self.core, job.id)?, 1) {
                Ok(()) => {
                    file_spool.completed();
                    journal.completed.insert(rel_str, target_path.as_str().to_owned());
                    journal.save(&self.state_root, self.sealer.as_ref());
                    *restored_files += 1;
                    return Ok(());
                }
                Err(BridgeError::Conflict) => continue,
                Err(e) => return Err(e),
            }
        }
        Err(BridgeError::Conflict)
    }

    /// Decrypts a `.paranoic` backup file into an ephemeral RAM-keyed encrypted temp ZIP and
    /// streams entries directly into internal memory without overwriting existing files
    /// (identical files and already-restored copies are skipped without duplicates).
    pub fn restore_internal_backup(
        &self,
        source: NativeLocation,
        password: String,
    ) -> Result<NativeRestoreResult> {
        let password = Zeroizing::new(password);
        let source = source.core()?;
        let source_meta = self.core.metadata(&source)?;
        if source_meta.kind != EntryKind::File {
            return Err(BridgeError::Invalid);
        }

        // Pre-check free space for the ephemeral encrypted ZIP + safety reserve.
        require_space(self.app.as_ref(), &ResourcePath::root(), file_space(source_meta.bytes))?;

        // 1. Decrypt the backup container into an ephemeral RAM-keyed encrypted temp ZIP
        // (verified by AEAD MAC; zero plaintext ZIP bytes on disk).
        let zip_spool = PublicationSpool::new(self)?;
        let zip_fs_path = self.workspace_root.join(zip_spool.path().as_str());
        let ephemeral = Arc::new(Mutex::new(EphemeralEncryptedTempFile::new(open_private_temp(
            &zip_fs_path,
        )?)?));
        let stop = self.stoppable();
        let mut raw_reader = self.core.open_read(&source)?;
        let mut hashing_source = HashingReader {
            inner: &mut raw_reader,
            hasher: blake3::Hasher::new(),
        };
        let meta = pf::decrypt_file(
            &mut hashing_source,
            password.as_bytes(),
            None,
            Some(kdf_read_min()),
            kdf_auto_max(),
            None,
            Box::new(EphemeralSink(Arc::clone(&ephemeral))),
            backup_limits().archive_bytes,
            &mut |_| stop.check_crypto(),
        )
        .map_err(crypto_error)?;
        if meta.name != BACKUP_INNER_NAME {
            return Err(BridgeError::Invalid);
        }
        let backup_blake3 = hashing_source.hasher.finalize().to_hex().to_string();

        let mut zip_file = Arc::try_unwrap(ephemeral)
            .map_err(|_| BridgeError::Unavailable)?
            .into_inner()
            .map_err(|_| BridgeError::Unavailable)?;
        zip_file.seek(SeekFrom::Start(0)).map_err(|_| BridgeError::Unavailable)?;

        // 2. Open decrypted ZIP through bounded ZipService (blocks zip-bombs & path traversal).
        let mut service = ZipService::open(zip_file, backup_limits(), || Ok(()))?;

        // Check free space for the unpacked files + OS reserve BEFORE writing files.
        let planned = extraction_space(service.entries())?;
        require_space(self.app.as_ref(), &ResourcePath::root(), planned.total)?;

        let total_files = service.entries().iter().filter(|e| !e.directory).count() as u64;
        let mut journal = RestoreJournal::load_for(&self.state_root, self.sealer.as_ref(), &backup_blake3, total_files);

        // 3. Ensure directories exist first (preserving empty folders).
        let mut restored_files = 0u64;
        let mut restored_dirs = 0u64;
        let mut skipped_existing = 0u64;
        for entry in service.entries() {
            if entry.directory {
                let skip = entry
                    .path
                    .as_str()
                    .split('/')
                    .any(is_internal_service_name);
                if !skip && self.ensure_app_dir(&entry.path)? {
                    restored_dirs += 1;
                }
            }
        }

        // 4. Stream each file entry directly from the encrypted temp ZIP into internal memory
        // (no intermediate plaintext extracted tree on disk).
        let mut restore_err: Option<BridgeError> = None;
        let walk = service.for_each_file(None, |entry, reader| {
            let skip = entry
                .path
                .as_str()
                .split('/')
                .any(is_internal_service_name);
            if skip {
                let _ = std::io::copy(reader, &mut std::io::sink());
                return Ok(());
            }
            // Stopped: files already restored stay, and the next run goes on from here.
            if let Err(err) = stop.check().and_then(|()| self.restore_single_entry(
                &entry.path,
                reader,
                &mut journal,
                &mut restored_files,
                &mut skipped_existing,
            )) {
                restore_err = Some(err);
                return Err(paranoic_core::CoreError::new(
                    paranoic_core::ErrorCode::Cancelled,
                    "backup restore stopped on error",
                ));
            }
            Ok(())
        });

        drop(service);
        drop(zip_spool); // Immediately delete ephemeral encrypted ZIP and zeroize RAM key.

        if let Some(err) = restore_err {
            // Keep RestoreJournal on disk so the next run resumes cleanly without duplicates.
            return Err(err);
        }
        walk?;

        // Restore completed cleanly — clear progress journal.
        RestoreJournal::clear(&self.state_root);

        Ok(NativeRestoreResult {
            restored_files,
            restored_dirs,
            skipped_existing,
        })
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    fn prng_bytes(seed: u64, len: usize) -> Vec<u8> {
        let mut x = seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1;
        (0..len)
            .map(|_| {
                x ^= x << 13;
                x ^= x >> 7;
                x ^= x << 17;
                x as u8
            })
            .collect()
    }

    fn make_temp(dir: &std::path::Path) -> EphemeralEncryptedTempFile {
        let path = dir.join(format!("eph-{}.tmp", Uuid::new_v4()));
        let file = std::fs::OpenOptions::new()
            .create(true)
            .truncate(true)
            .read(true)
            .write(true)
            .open(&path)
            .unwrap();
        EphemeralEncryptedTempFile::new(file).unwrap()
    }

    #[test]
    fn ephemeral_temp_exact_64k_boundary_writes_preserve_all_pages() {
        let dir = std::env::temp_dir().join(format!("pfm-eph-test-{}", Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let mut f = make_temp(&dir);

        // Exact 64 KiB chunks (the exact write pattern used by `decrypt_file` during backup restore).
        let payload = prng_bytes(42, EPHEMERAL_PAGE_SIZE * 4 + 1337);
        for chunk in payload.chunks(EPHEMERAL_PAGE_SIZE) {
            f.write_all(chunk).unwrap();
        }
        f.flush().unwrap();

        f.seek(SeekFrom::Start(0)).unwrap();
        let mut got = Vec::new();
        f.read_to_end(&mut got).unwrap();
        assert_eq!(got, payload, "exact 64 KiB boundary writes must preserve every page");

        // Seek backwards, overwrite across a page boundary, seek past EOF (creating a real zero hole), and verify.
        let patch = prng_bytes(99, 5000);
        let patch_offset = EPHEMERAL_PAGE_SIZE - 1234;
        f.seek(SeekFrom::Start(patch_offset as u64)).unwrap();
        f.write_all(&patch).unwrap();

        let hole_end = EPHEMERAL_PAGE_SIZE * 6 + 77;
        f.seek(SeekFrom::Start(hole_end as u64)).unwrap();
        f.write_all(b"TAIL").unwrap();
        f.flush().unwrap();

        let mut expected = payload;
        expected[patch_offset..patch_offset + patch.len()].copy_from_slice(&patch);
        expected.resize(hole_end + 4, 0);
        expected[hole_end..hole_end + 4].copy_from_slice(b"TAIL");

        f.seek(SeekFrom::Start(0)).unwrap();
        let mut got2 = Vec::new();
        f.read_to_end(&mut got2).unwrap();
        assert_eq!(got2, expected);

        drop(f);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn ephemeral_temp_byte_by_byte_across_pages() {
        let dir = std::env::temp_dir().join(format!("pfm-eph-byte-{}", Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let mut f = make_temp(&dir);

        let payload = prng_bytes(7, EPHEMERAL_PAGE_SIZE + 512);
        // Write 64 KiB - 1, then 1 byte to hit exact boundary, then 1 byte onto page 1, then rest.
        f.write_all(&payload[..EPHEMERAL_PAGE_SIZE - 1]).unwrap();
        f.write_all(&payload[EPHEMERAL_PAGE_SIZE - 1..EPHEMERAL_PAGE_SIZE]).unwrap();
        f.write_all(&payload[EPHEMERAL_PAGE_SIZE..EPHEMERAL_PAGE_SIZE + 1]).unwrap();
        f.write_all(&payload[EPHEMERAL_PAGE_SIZE + 1..]).unwrap();
        f.flush().unwrap();

        f.seek(SeekFrom::Start(0)).unwrap();
        let mut got = Vec::new();
        f.read_to_end(&mut got).unwrap();
        assert_eq!(got, payload);

        drop(f);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
