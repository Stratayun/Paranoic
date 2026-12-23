//! Standalone encrypted files in Paranoic format v1 (`PRNFIL01`, `.paranoic`) and
//! key card / key file helpers (`PRNKEY1:`) over Core storage.
//!
//! Encryption always writes to a private ciphertext spool, publishes without overwriting,
//! re-reads and verifies the published `.paranoic` copy (header MAC, every chunk tag,
//! filename, size, and BLAKE3 digest of plaintext), and only then removes the original
//! via `Operation::DeleteFileContent` (У-69) when `delete_original` was requested.

use std::io::{Read, Write};
use std::sync::atomic::Ordering;
use std::sync::{Arc, Weak};

use paranoic_core::{EntryKind, Location, Metadata, Operation};
use paranoic_formats::paranoic_file::{self as pf, OpenedFileMeta, SingleFileCipher, FILE_EXTENSION, FILE_HEADER_LEN};
use paranoic_formats::paranoic_key as pk;
use paranoic_formats::paranoic_v1::{NewFile, OsRandom, RandomSource};
use zeroize::Zeroizing;

use crate::features::{finish, kdf_auto_max, kdf_for, kdf_read_min, now_ms, ok, run_wait, KdfProfile};
use crate::spool::{EphemeralPlaintextBuffer, PublicationSpool};
use crate::vault_io::{register_stream, RandomRead, VaultKind, VaultSeek};
use crate::*;

/// Header details inspected before spending KDF work (vaults and standalone `.paranoic` files).
#[derive(Clone, Debug)]
pub struct NativeVaultInfo {
    pub requires_key: bool,
    pub device_bound: bool,
    pub cost: Option<NativeVaultPasswordCost>,
}

/// Generated 256-bit key card: canonical `PRNKEY1:...` text and QR matrix (`qr_size` × `qr_size`).
#[derive(Clone, Debug)]
pub struct NativeGeneratedKey {
    pub text: String,
    pub qr_size: u32,
    pub qr: Vec<u8>,
}

/// Result of encrypting a standalone file into `<name>.paranoic`.
#[derive(Clone, Debug)]
pub struct NativeEncryptFileResult {
    pub output_path: String,
    pub original_deleted: bool,
    pub bytes: u64,
}

/// Handle and decrypted metadata of an opened `.paranoic` file.
#[derive(Clone, Debug)]
pub struct NativeOpenedFile {
    pub handle: String,
    pub name: String,
    pub size: u64,
    pub modified_ms: u64,
}

/// In-memory session for one opened `.paranoic` file. Dropped on `single_file_lock` or Quick Lock.
pub(crate) struct OpenSingleFile {
    location: Location,
    meta: OpenedFileMeta,
    cipher: Arc<SingleFileCipher>,
    object_meta: Metadata,
    alive: Arc<()>,
}

/// Random-access reader over an open `.paranoic` file for viewers and media streaming.
pub(crate) struct SingleFileReader {
    handle: Box<dyn paranoic_core::ReadHandle>,
    before: Metadata,
    cipher: Arc<SingleFileCipher>,
    alive: Weak<()>,
}

impl RandomRead for SingleFileReader {
    fn size(&self) -> u64 {
        self.cipher.size()
    }

    fn read_at(&mut self, offset: u64, len: usize) -> Result<Zeroizing<Vec<u8>>> {
        if self.alive.strong_count() == 0 {
            return Err(BridgeError::Locked);
        }
        let mut out = Zeroizing::new(Vec::new());
        if offset >= self.size() || len == 0 {
            return Ok(out);
        }
        let end = (offset + len as u64).min(self.size());
        let chunk = SingleFileCipher::CHUNK as u64;
        for index in offset / chunk..=(end - 1) / chunk {
            let (start, sealed_len) = self.cipher.chunk_range(index);
            self.handle.seek_to(start)?;
            let mut sealed = vec![0u8; sealed_len];
            self.handle.read_exact(&mut sealed).map_err(|_| BridgeError::Damaged)?;
            let plain = self.cipher.open_chunk(index, &sealed).map_err(|_| BridgeError::Damaged)?;
            let from = offset.saturating_sub(index * chunk) as usize;
            let to = ((end - index * chunk) as usize).min(plain.len());
            out.extend_from_slice(&plain[from.min(to)..to]);
        }
        if self.handle.metadata()? != self.before {
            return Err(BridgeError::Changed);
        }
        Ok(out)
    }
}

/// BLAKE3 sink used to verify the encrypted `.paranoic` copy before removing any original.
struct VerifyHashSink(std::rc::Rc<std::cell::RefCell<blake3::Hasher>>);
impl Write for VerifyHashSink {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        self.0.borrow_mut().update(data);
        Ok(data.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}
impl paranoic_crypto::StreamSink for VerifyHashSink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> {
        Ok(())
    }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> {
        Ok(())
    }
}

/// Tee writer that counts bytes and computes ciphertext BLAKE3 while staging into the private spool.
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

/// Reader that computes plaintext BLAKE3 as plaintext streams into the encryptor.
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

fn read_file_header(core: &Core, location: &Location) -> Result<([u8; FILE_HEADER_LEN], Metadata)> {
    let mut input = core.open_read(location)?;
    let meta = input.metadata()?;
    if meta.kind != EntryKind::File {
        return Err(BridgeError::Unsupported);
    }
    if meta.bytes < FILE_HEADER_LEN as u64 {
        return Err(BridgeError::Invalid);
    }
    let mut header = [0u8; FILE_HEADER_LEN];
    input.read_exact(&mut header).map_err(|_| BridgeError::Unavailable)?;
    Ok((header, meta))
}

fn map_crypto(err: paranoic_crypto::CryptoError) -> BridgeError {
    use paranoic_crypto::CryptoError as C;
    match err {
        C::Authentication => BridgeError::WrongPassword,
        C::LimitExceeded => BridgeError::Limit,
        C::Unsupported => BridgeError::Unsupported,
        C::InvalidInput => BridgeError::Invalid,
        C::Cancelled => BridgeError::Locked,
        _ => BridgeError::Unavailable,
    }
}

impl NativeRuntime {
    pub(crate) fn single_file(&self, handle: &str) -> Result<Arc<OpenSingleFile>> {
        self.single_files.lock().map_err(lock_error)?.get(handle).cloned().ok_or(BridgeError::Locked)
    }

    pub(crate) fn forget_all_single_files(&self) {
        if let Ok(mut map) = self.single_files.lock() {
            for (handle, _) in map.drain() {
                crate::vault_io::forget_streams_of(&handle);
            }
        }
    }

    /// Generates a fresh 256-bit key card (`PRNKEY1:...`) and its QR module matrix.
    pub fn key_generate(&self) -> Result<NativeGeneratedKey> {
        let key = pk::generate_key(&mut OsRandom).map_err(map_crypto)?;
        let text = pk::format_key_text(&key);
        let (qr_size, modules) = paranoic_transfer::qr_matrix(&text).map_err(|_| BridgeError::Unavailable)?;
        Ok(NativeGeneratedKey {
            text: text.to_string(),
            qr_size,
            qr: modules.into_iter().map(u8::from).collect(),
        })
    }

    /// Parses a `PRNKEY1:...` key string or `.key` file bytes into a 32-byte key.
    pub fn parse_key_bytes(raw: &[u8]) -> Result<Zeroizing<[u8; 32]>> {
        pk::parse_key_bytes(raw).map_err(map_crypto)
    }

    /// Inspects a `.paranoic` file header (mode and KDF cost) without running Argon2id.
    pub fn single_file_info(&self, at: NativeLocation) -> Result<NativeVaultInfo> {
        let loc = at.core()?;
        let (header, _) = read_file_header(&self.core, &loc)?;
        let (info, high) = pf::inspect_kdf_cost(&header, Some(kdf_read_min()), kdf_auto_max()).map_err(map_crypto)?;
        let cost = high.map(|params| NativeVaultPasswordCost {
            memory_kib: params.memory_kib,
            iterations: params.iterations,
            lanes: params.lanes,
            header_hash: blake3::Hash::from(info.header_hash).to_hex().to_string(),
        });
        Ok(NativeVaultInfo {
            requires_key: info.requires_key,
            device_bound: false,
            cost,
        })
    }


    /// Encrypts `source` into `<name>.paranoic` with an explicit Argon2id profile.
    pub fn single_file_encrypt_with_kdf(
        &self,
        source: NativeLocation,
        password: String,
        key: Option<[u8; 32]>,
        delete_original: bool,
        request_id: String,
        kdf_profile: Option<KdfProfile>,
    ) -> Result<NativeEncryptFileResult> {
        self.single_file_encrypt_with_options(source, password, key, delete_original, request_id, kdf_profile, false)
    }

    /// Encrypts `source` into `.paranoic` with explicit Argon2id profile and optional filename hiding.
    /// When `hide_name` is true, the external filename is random (`pnc-<16hex>.paranoic`) while the real
    /// filename stays authenticated inside the encrypted `PRNFIL01` header.
    #[allow(clippy::too_many_arguments)]
    pub fn single_file_encrypt_with_options(
        &self,
        source: NativeLocation,
        password: String,
        key: Option<[u8; 32]>,
        delete_original: bool,
        request_id: String,
        kdf_profile: Option<KdfProfile>,
        hide_name: bool,
    ) -> Result<NativeEncryptFileResult> {
        let password = Zeroizing::new(password);
        let key = key.map(Zeroizing::new);
        crate::types::require_new_password(&password)?;
        let source = source.core()?;
        let (parent_path, name) = source.path.parent_and_name()?;
        let name = name.to_owned();
        let (target_path, target) = if hide_name {
            let mut chosen = None;
            for _ in 0..16 {
                let mut rnd = [0u8; 8];
                OsRandom.fill(&mut rnd).map_err(map_crypto)?;
                let hex: String = rnd.iter().map(|b| format!("{b:02x}")).collect();
                let candidate = format!("pnc-{hex}.{FILE_EXTENSION}");
                let tp = parent_path.join(&candidate)?;
                let loc = Location { storage: source.storage, path: tp.clone() };
                if self.core.metadata(&loc).is_err() {
                    chosen = Some((tp, loc));
                    break;
                }
            }
            chosen.ok_or(BridgeError::Conflict)?
        } else {
            let target_name = format!("{name}.{FILE_EXTENSION}");
            let tp = parent_path.join(&target_name)?;
            let loc = Location { storage: source.storage, path: tp.clone() };
            // Never overwrite an existing `.paranoic` file.
            if self.core.metadata(&loc).is_ok() {
                return Err(BridgeError::Conflict);
            }
            (tp, loc)
        };

        let stop = self.stoppable();
        // Stream source -> encrypt into private ciphertext spool while hashing plaintext.
        let mut input = self.core.open_read(&source)?;
        let meta = input.metadata()?;
        if meta.kind != EntryKind::File {
            return Err(BridgeError::Unsupported);
        }

        let mut spool = PublicationSpool::new(self)?;
        let stage_id = paranoic_core::JobId(Uuid::new_v4());
        let mut staged = self.app.stage(spool.path(), stage_id)?;
        let mut tee = SpoolTee {
            stage: &mut *staged,
            hasher: blake3::Hasher::new(),
            bytes: 0,
        };
        let mut hashing_input = HashingReader {
            inner: &mut *input,
            hasher: blake3::Hasher::new(),
        };
        let params = kdf_for(kdf_profile);
        let enc_result = pf::encrypt_file(
            NewFile {
                name: &name,
                modified_ms: meta.modified_unix_ms.unwrap_or_else(now_ms),
                size: meta.bytes,
            },
            password.as_bytes(),
            key.as_deref(),
            params,
            true,
            &mut hashing_input,
            &mut tee,
            &mut OsRandom,
            &mut |_| stop.check_crypto(),
        );
        let cipher_bytes = tee.bytes;
        let cipher_blake3 = *tee.hasher.finalize().as_bytes();
        let source_blake3 = *hashing_input.hasher.finalize().as_bytes();
        if let Err(err) = enc_result {
            let _ = staged.abort();
            stop.check()?;
            return Err(map_crypto(err));
        }
        // Source must not have changed while we read it.
        if input.metadata()? != meta || self.core.metadata(&source)? != meta {
            let _ = staged.abort();
            return Err(BridgeError::Changed);
        }
        staged.publish()?;

        // Publish ciphertext spool to `<name>.paranoic` via Core journal (no silent overwrite).
        let spool_loc = spool.handoff();
        let pub_job = self.core.submit(Operation::CopyExpected {
            source: spool_loc,
            target: target.clone(),
            bytes: cipher_bytes,
            blake3: cipher_blake3,
        })?;
        stop.publishing(pub_job.id);
        finish(run_wait(&self.core, pub_job.id)?, 1)?;
        spool.completed();

        // Mandatory verification of the written `.paranoic` copy before any deletion of the original.
        let mut verify_reader = self.core.open_read(&target)?;
        let verify_hasher = std::rc::Rc::new(std::cell::RefCell::new(blake3::Hasher::new()));
        let verified_meta = pf::decrypt_file(
            &mut verify_reader,
            password.as_bytes(),
            key.as_deref(),
            Some(kdf_read_min()),
            kdf_auto_max(),
            None,
            Box::new(VerifyHashSink(verify_hasher.clone())),
            u64::MAX,
            &mut |_| Ok(()),
        )
        .map_err(map_crypto)?;
        let verified_blake3 = *verify_hasher.borrow().finalize().as_bytes();
        if verified_meta.size != meta.bytes || verified_meta.name != name || verified_blake3 != source_blake3 {
            return Err(BridgeError::Damaged);
        }

        // Delete original ONLY after full copy verification, using pinned content-hash delete (У-69).
        // A stop pressed meanwhile leaves the original where it is.
        let original_deleted = if delete_original && !stop.stopped() {
            let del_res = (|| -> Result<()> {
                let job = self.core.submit_with_id(
                    paranoic_core::JobId(Uuid::parse_str(&request_id).map_err(|_| BridgeError::Invalid)?),
                    Operation::DeleteFileContent {
                        target: source.clone(),
                        expected: meta.clone(),
                        expected_blake3: source_blake3,
                    },
                )?;
                finish(run_wait(&self.core, job.id)?, 1)
            })();
            match del_res {
                Ok(()) => true,
                Err(BridgeError::Invalid) => return Err(BridgeError::Invalid),
                Err(_) => false,
            }
        } else {
            false
        };

        Ok(NativeEncryptFileResult {
            output_path: target_path.as_str().to_owned(),
            original_deleted,
            bytes: cipher_bytes,
        })
    }

    /// Opens a standalone `.paranoic` file in memory (verifying header MAC and exact length).
    pub fn single_file_open(
        &self,
        at: NativeLocation,
        password: String,
        key: Option<[u8; 32]>,
        header_hash: Option<String>,
    ) -> Result<NativeOpenedFile> {
        let password = Zeroizing::new(password);
        let key = key.map(Zeroizing::new);
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let loc = at.core()?;
        let approved = match header_hash {
            Some(hex_str) => Some(blake3::Hash::from_hex(&hex_str).map_err(|_| BridgeError::Invalid)?),
            None => None,
        };
        let gate = crate::password_gate::PasswordGate::key("paranoic-file", &loc.storage.0.to_string(), loc.path.as_str());
        self.password_gate.admit(&gate)?;

        let opened = (|| -> Result<(OpenedFileMeta, SingleFileCipher, Metadata)> {
            let (header, object_meta) = read_file_header(&self.core, &loc)?;
            let (meta, cipher) = pf::open_header(
                &header,
                password.as_bytes(),
                key.as_deref(),
                Some(kdf_read_min()),
                kdf_auto_max(),
                approved.as_ref().map(|h| h.as_bytes()),
                &mut ok,
            )
            .map_err(map_crypto)?;
            if object_meta.bytes != cipher.object_len() {
                return Err(BridgeError::Damaged);
            }
            Ok((meta, cipher, object_meta))
        })();

        let (meta, cipher, object_meta) = self.password_gate.settle(&gate, opened)?;
        let handle = Uuid::new_v4().to_string();
        let mut map = self.single_files.lock().map_err(lock_error)?;
        if self.secrets_epoch.load(Ordering::SeqCst) != epoch {
            return Err(BridgeError::Locked);
        }
        let info = NativeOpenedFile {
            handle: handle.clone(),
            name: meta.name.clone(),
            size: meta.size,
            modified_ms: meta.modified_ms,
        };
        map.insert(
            handle,
            Arc::new(OpenSingleFile {
                location: loc,
                meta,
                cipher: Arc::new(cipher),
                object_meta,
                alive: Arc::new(()),
            }),
        );
        Ok(info)
    }

    /// Closes an open `.paranoic` file, forgetting its keys and stopping all streams and PDF workers.
    pub fn single_file_lock(&self, handle: String) {
        crate::vault_io::forget_streams_of(&handle);
        self.forget_vault_pdf(Some(&handle));
        if let Ok(mut map) = self.single_files.lock() {
            map.remove(&handle);
        }
    }

    fn open_single_file_reader(&self, file: &OpenSingleFile) -> Result<SingleFileReader> {
        let handle = self.core.open_read(&file.location)?;
        let before = handle.metadata()?;
        if before != file.object_meta {
            return Err(BridgeError::Changed);
        }
        Ok(SingleFileReader {
            handle,
            before,
            cipher: Arc::clone(&file.cipher),
            alive: Arc::downgrade(&file.alive),
        })
    }

    /// Opens a random-access byte stream over an unlocked `.paranoic` file (shared with `vault_stream_read`).
    pub fn single_file_stream_open(&self, handle: String) -> Result<NativeVaultStream> {
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let file = self.single_file(&handle)?;
        let reader = self.open_single_file_reader(&file)?;
        register_stream(handle, VaultKind::SingleFile, epoch, &self.secrets_epoch, Box::new(reader))
    }

    /// Reads the entire decrypted `.paranoic` file into zeroizing memory (capped by `limit`).
    pub(crate) fn single_file_bytes(&self, handle: &str, limit: usize) -> Result<Zeroizing<Vec<u8>>> {
        let file = self.single_file(handle)?;
        if file.meta.size > limit as u64 {
            return Err(BridgeError::Limit);
        }
        let mut reader = self.open_single_file_reader(&file)?;
        let total = file.meta.size as usize;
        let mut out = Zeroizing::new(Vec::with_capacity(total));
        let mut pos = 0u64;
        while pos < file.meta.size {
            let chunk = reader.read_at(pos, SingleFileCipher::CHUNK)?;
            if chunk.is_empty() {
                break;
            }
            out.extend_from_slice(&chunk);
            pos += chunk.len() as u64;
        }
        if out.len() as u64 != file.meta.size {
            return Err(BridgeError::Damaged);
        }
        Ok(out)
    }

    pub(crate) fn single_file_stat(&self, handle: &str) -> Result<Metadata> {
        let file = self.single_file(handle)?;
        Ok(self.core.metadata(&file.location)?)
    }

    /// Exports an unlocked `.paranoic` file as a decrypted copy into `target_parent` (never overwrites).
    pub fn single_file_export(&self, handle: String, target_parent: NativeLocation, name: Option<String>) -> Result<()> {
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);
        let file = self.single_file(&handle)?;
        let parent = target_parent.core()?;
        let out_name = name.filter(|s| !s.is_empty()).unwrap_or_else(|| file.meta.name.clone());
        let target = Location {
            storage: parent.storage,
            path: parent.path.join(&out_name)?,
        };
        let buffer = EphemeralPlaintextBuffer::new(Arc::clone(&self.app))?;
        let still_valid = || -> Result<()> {
            if self.secrets_epoch.load(Ordering::SeqCst) != epoch {
                return Err(BridgeError::Locked);
            }
            let current = self.single_file(&handle)?;
            if !Arc::ptr_eq(&current, &file) {
                return Err(BridgeError::Locked);
            }
            Ok(())
        };
        let mut reader = self.open_single_file_reader(&file)?;
        let mut sink = buffer.sink();
        let mut pos = 0u64;
        let read_result = (|| -> Result<()> {
            while pos < file.meta.size {
                still_valid()?;
                let chunk = reader.read_at(pos, SingleFileCipher::CHUNK)?;
                if chunk.is_empty() {
                    return Err(BridgeError::Damaged);
                }
                sink.write_all(&chunk).map_err(|_| BridgeError::Unavailable)?;
                pos += chunk.len() as u64;
            }
            Ok(())
        })();
        match read_result {
            Ok(()) => {
                sink.commit().map_err(|_| BridgeError::Unavailable)?;
            }
            Err(err) => {
                let _ = sink.abort();
                return Err(err);
            }
        }
        buffer.publish_to(&self.core, &target, still_valid)
    }

    /// Lists entries of a ZIP/7z stored inside an unlocked `.paranoic` file in the isolated worker.
    pub fn single_file_archive_list(&self, handle: String, kind: u8, password: Option<String>) -> Result<Vec<NativeArchiveEntry>> {
        let file = self.single_file(&handle)?;
        let reader = self.open_single_file_reader(&file)?;
        self.archive_list_from(VaultSeek { reader: Box::new(reader), position: 0 }, kind, password)
    }

    pub fn single_file_image_png(&self, handle: String, side: u32) -> Result<Vec<u8>> {
        self.vault_image(VaultKind::SingleFile, &handle, &[], "", side)
    }

    pub fn single_file_pdf_page(&self, handle: String, page: u32, width: u32) -> Result<NativePdfPage> {
        self.with_vault_pdf(VaultKind::SingleFile, &handle, &[], "", |s| {
            Ok(NativePdfPage { pages: s.pages(), index: page, png: s.render(page, width)? })
        })
    }

    pub fn single_file_pdf_search(&self, handle: String, query: String, start: u32) -> Result<NativePdfMatches> {
        self.with_vault_pdf(VaultKind::SingleFile, &handle, &[], "", |s| {
            let (pages, next_page) = s.search(&query, start)?;
            Ok(NativePdfMatches { pages, next_page })
        })
    }

    pub fn single_file_office_open(&self, handle: String) -> Result<NativeOfficeView> {
        self.vault_office(VaultKind::SingleFile, &handle, &[], "")
    }

    /// Streams a file directly from an open Paranoic or Cryptomator vault into a new
    /// standalone `.paranoic` file (`PRNFIL01`, password or key+password) in `target_parent`,
    /// without ever writing plaintext to disk, publishes without overwriting, and verifies
    /// the written ciphertext end-to-end.
    #[allow(clippy::too_many_arguments)]
    pub fn vault_export_encrypted(
        &self,
        handle: String,
        cryptomator: bool,
        path: Vec<String>,
        name: String,
        target_parent: NativeLocation,
        password: String,
        key: Option<[u8; 32]>,
    ) -> Result<NativeEncryptFileResult> {
        self.vault_export_encrypted_with_kdf(handle, cryptomator, path, name, target_parent, password, key, None)
    }

    /// Streams a file directly from an open vault into `.paranoic` with an explicit Argon2id profile.
    #[allow(clippy::too_many_arguments)]
    pub fn vault_export_encrypted_with_kdf(
        &self,
        handle: String,
        cryptomator: bool,
        path: Vec<String>,
        name: String,
        target_parent: NativeLocation,
        password: String,
        key: Option<[u8; 32]>,
        kdf_profile: Option<KdfProfile>,
    ) -> Result<NativeEncryptFileResult> {
        self.vault_export_encrypted_with_options(handle, cryptomator, path, name, target_parent, password, key, kdf_profile, false)
    }

    /// Streams a file directly from an open vault into `.paranoic` with explicit Argon2id profile and optional filename hiding.
    #[allow(clippy::too_many_arguments)]
    pub fn vault_export_encrypted_with_options(
        &self,
        handle: String,
        cryptomator: bool,
        path: Vec<String>,
        name: String,
        target_parent: NativeLocation,
        password: String,
        key: Option<[u8; 32]>,
        kdf_profile: Option<KdfProfile>,
        hide_name: bool,
    ) -> Result<NativeEncryptFileResult> {
        let password = Zeroizing::new(password);
        let key = key.map(Zeroizing::new);
        crate::types::require_new_password(&password)?;
        let parent = target_parent.core()?;
        let epoch = self.secrets_epoch.load(Ordering::SeqCst);

        let reader: Box<dyn RandomRead> = if cryptomator {
            self.cm_seek(&handle, &path, &name)?.reader
        } else {
            let vault = self.vault(&handle)?;
            let folder = vault.resolve(&self.core, &path)?;
            Box::new(vault.open_reader(&self.core, &folder, &name)?)
        };
        let total_size = reader.size();

        struct VaultPlaintextReader<'a> {
            runtime: &'a NativeRuntime,
            epoch: u64,
            reader: Box<dyn RandomRead>,
            pos: u64,
            size: u64,
            hasher: blake3::Hasher,
        }
        impl Read for VaultPlaintextReader<'_> {
            fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
                if self.runtime.secrets_epoch.load(Ordering::SeqCst) != self.epoch {
                    return Err(std::io::Error::new(std::io::ErrorKind::PermissionDenied, "vault locked"));
                }
                if self.pos >= self.size || buf.is_empty() {
                    return Ok(0);
                }
                let want = buf.len().min(SingleFileCipher::CHUNK).min((self.size - self.pos) as usize);
                let chunk = self
                    .reader
                    .read_at(self.pos, want)
                    .map_err(|_| std::io::Error::other("vault read failed"))?;
                if chunk.is_empty() {
                    return Ok(0);
                }
                let n = chunk.len().min(buf.len());
                buf[..n].copy_from_slice(&chunk[..n]);
                self.hasher.update(&chunk[..n]);
                self.pos += n as u64;
                Ok(n)
            }
        }

        // 1. Stream vault plaintext -> private PRNFIL01 ciphertext spool (zero plaintext on disk).
        let mut spool = PublicationSpool::new(self)?;
        let mut staged = self.app.stage(spool.path(), paranoic_core::JobId(Uuid::new_v4()))?;
        let mut tee = SpoolTee {
            stage: &mut *staged,
            hasher: blake3::Hasher::new(),
            bytes: 0,
        };
        let mut input = VaultPlaintextReader {
            runtime: self,
            epoch,
            reader,
            pos: 0,
            size: total_size,
            hasher: blake3::Hasher::new(),
        };
        let enc_result = pf::encrypt_file(
            NewFile {
                name: &name,
                modified_ms: now_ms(),
                size: total_size,
            },
            password.as_bytes(),
            key.as_deref(),
            kdf_for(kdf_profile),
            true,
            &mut input,
            &mut tee,
            &mut OsRandom,
            &mut |_| {
                if self.secrets_epoch.load(Ordering::SeqCst) != epoch {
                    Err(paranoic_crypto::CryptoError::Cancelled)
                } else {
                    Ok(())
                }
            },
        );
        let cipher_bytes = tee.bytes;
        let cipher_blake3 = *tee.hasher.finalize().as_bytes();
        let plain_blake3 = *input.hasher.finalize().as_bytes();
        if let Err(err) = enc_result {
            let _ = staged.abort();
            return Err(map_crypto(err));
        }
        staged.publish()?;

        // 2. Publish ciphertext spool into target_parent without overwriting existing files.
        let mut published_target = None;
        let mut published_path = String::new();
        for attempt in 1u32..=200 {
            let candidate = if hide_name {
                let mut rnd = [0u8; 8];
                OsRandom.fill(&mut rnd).map_err(map_crypto)?;
                let hex: String = rnd.iter().map(|b| format!("{b:02x}")).collect();
                format!("pnc-{hex}.{FILE_EXTENSION}")
            } else if attempt == 1 {
                format!("{name}.{FILE_EXTENSION}")
            } else {
                format!("{name} ({attempt}).{FILE_EXTENSION}")
            };
            let target_path = parent.path.join(&candidate)?;
            let target = Location {
                storage: parent.storage,
                path: target_path.clone(),
            };
            if self.core.metadata(&target).is_ok() {
                continue;
            }
            let job = self.core.submit_with_id(
                paranoic_core::JobId(Uuid::new_v4()),
                Operation::CopyExpected {
                    source: spool.handoff(),
                    target: target.clone(),
                    bytes: cipher_bytes,
                    blake3: cipher_blake3,
                },
            )?;
            match finish(run_wait(&self.core, job.id)?, 1) {
                Ok(()) => {
                    spool.completed();
                    published_path = target_path.as_str().to_owned();
                    published_target = Some(target);
                    break;
                }
                Err(BridgeError::Conflict) => continue,
                Err(e) => return Err(e),
            }
        }
        let target = published_target.ok_or(BridgeError::Conflict)?;

        // 3. Verify the published `.paranoic` copy end-to-end (header MAC, every chunk tag, BLAKE3).
        let mut verify_reader = self.core.open_read(&target)?;
        let verify_hasher = std::rc::Rc::new(std::cell::RefCell::new(blake3::Hasher::new()));
        let verified_meta = pf::decrypt_file(
            &mut verify_reader,
            password.as_bytes(),
            key.as_deref(),
            Some(kdf_read_min()),
            kdf_auto_max(),
            None,
            Box::new(VerifyHashSink(verify_hasher.clone())),
            u64::MAX,
            &mut |_| Ok(()),
        )
        .map_err(map_crypto)?;
        let verified_blake3 = *verify_hasher.borrow().finalize().as_bytes();
        if verified_meta.size != total_size || verified_meta.name != name || verified_blake3 != plain_blake3 {
            return Err(BridgeError::Damaged);
        }

        Ok(NativeEncryptFileResult {
            output_path: published_path,
            original_deleted: false,
            bytes: cipher_bytes,
        })
    }
}
