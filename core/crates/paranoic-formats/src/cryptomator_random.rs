//! Random-access reading of one Cryptomator file (E4.7: viewers, media,
//! archives inside the vault without plaintext files). Only the chunks
//! needed are read and authenticated. Format limitation (as for export):
//! Cryptomator does not authenticate the number of chunks, so removal of
//! complete trailing chunks is not detectable; everything read is authenticated.
use crate::cryptomator_ctrmac::{CtrMacChunks, CTRMAC_HEADER, CTRMAC_OVERHEAD};
use crate::cryptomator_gcm::{GcmChunks, GCM_HEADER, GCM_OVERHEAD};
use paranoic_core::{Metadata, ReadHandle};
use paranoic_crypto::{CryptoError, Result};
use zeroize::Zeroizing;

const CHUNK: u64 = 32 * 1024;

pub(crate) enum Chunks { Gcm(Box<GcmChunks>), CtrMac(CtrMacChunks) }
impl Chunks {
    fn header_len(&self) -> u64 { match self { Self::Gcm(_) => GCM_HEADER as u64, Self::CtrMac(_) => CTRMAC_HEADER as u64 } }
    fn overhead(&self) -> u64 { match self { Self::Gcm(_) => GCM_OVERHEAD as u64, Self::CtrMac(_) => CTRMAC_OVERHEAD as u64 } }
    fn open(&self, index: u64, sealed: &mut [u8]) -> Result<std::ops::Range<usize>> {
        match self { Self::Gcm(c) => c.open(index, sealed), Self::CtrMac(c) => c.open(index, sealed) }
    }
}
pub(crate) fn header_len_for(combo: crate::CryptomatorCipherCombo) -> usize {
    match combo { crate::CryptomatorCipherCombo::SivGcm => GCM_HEADER, crate::CryptomatorCipherCombo::SivCtrMac => CTRMAC_HEADER }
}

/// An opened Cryptomator file. `size()`: plaintext length derived from the
/// ciphertext length (see module note). The object must not change while open.
pub struct CryptomatorFileReader { handle: Box<dyn ReadHandle>, before: Metadata, chunks: Chunks, size: u64 }

impl CryptomatorFileReader {
    pub(crate) fn new(handle: Box<dyn ReadHandle>, before: Metadata, chunks: Chunks) -> Result<Self> {
        let (header, overhead, sealed) = (chunks.header_len(), chunks.overhead(), CHUNK + chunks.overhead());
        let body = before.bytes.checked_sub(header).ok_or(CryptoError::Authentication)?;
        let (full, rest) = (body / sealed, body % sealed);
        if rest != 0 && rest < overhead { return Err(CryptoError::Authentication); }
        let size = full * CHUNK + if rest == 0 { 0 } else { rest - overhead };
        Ok(Self { handle, before, chunks, size })
    }
    pub fn size(&self) -> u64 { self.size }
    /// Up to `len` plaintext bytes from `offset` (fewer at the end).
    pub fn read_at(&mut self, offset: u64, len: usize) -> Result<Zeroizing<Vec<u8>>> {
        let mut out = Zeroizing::new(Vec::new());
        if offset >= self.size || len == 0 { return Ok(out); }
        let end = offset.saturating_add(len as u64).min(self.size);
        let sealed_chunk = CHUNK + self.chunks.overhead();
        for index in offset / CHUNK..=(end - 1) / CHUNK {
            let start = self.chunks.header_len() + index * sealed_chunk;
            let sealed_len = sealed_chunk.min(self.before.bytes - start) as usize;
            self.handle.seek_to(start).map_err(|_| CryptoError::Io)?;
            let mut sealed = Zeroizing::new(vec![0u8; sealed_len]);
            std::io::Read::read_exact(&mut self.handle, &mut sealed).map_err(|_| CryptoError::Authentication)?;
            let plain = self.chunks.open(index, &mut sealed)?;
            let chunk_start = index * CHUNK;
            let from = offset.saturating_sub(chunk_start) as usize;
            let to = ((end - chunk_start) as usize).min(plain.len());
            out.extend_from_slice(&sealed[plain.start + from.min(to)..plain.start + to]);
        }
        if self.handle.metadata().map_err(|_| CryptoError::Io)? != self.before { return Err(CryptoError::Io); }
        Ok(out)
    }
}

impl crate::CryptomatorReader {
    /// Cryptomator authenticates every chunk but not their number. Any
    /// truncation either breaks a chunk's authentication (a cut inside a chunk) or leaves a
    /// body that ends exactly on a chunk boundary (whole chunks removed): the cleartext length
    /// is then a multiple of 32 KiB. A genuine file ends there only when its length happens to
    /// be such a multiple (about 1 in 32 768), or when it is empty. True means "the format
    /// cannot confirm this length": shown to the owner as a warning, never silently trusted.
    /// `ciphertext_bytes` is the size of the content file; an impossible size counts as
    /// unconfirmed too (opening it fails anyway).
    pub fn length_unconfirmed(&self, ciphertext_bytes: u64) -> Result<bool> {
        let combo = self.session.cipher_combo()?;
        let (header, overhead) = match combo {
            crate::CryptomatorCipherCombo::SivGcm => (GCM_HEADER as u64, GCM_OVERHEAD as u64),
            crate::CryptomatorCipherCombo::SivCtrMac => (CTRMAC_HEADER as u64, CTRMAC_OVERHEAD as u64),
        };
        let Some(body) = ciphertext_bytes.checked_sub(header) else { return Ok(true) };
        let rest = body % (CHUNK + overhead);
        Ok(rest == 0 || rest < overhead)
    }
    /// Open a file of the vault for random access (components: decrypted names).
    pub fn open_file_reader(&self, components: &[String]) -> Result<CryptomatorFileReader> {
        let path = self.resolve_file_path(components, &mut || { self.session.id()?; Ok(()) })?;
        let mut handle = self.storage.open_read(&path).map_err(|_| CryptoError::Io)?;
        let before = handle.metadata().map_err(|_| CryptoError::Io)?;
        if before.kind != paranoic_core::EntryKind::File { return Err(CryptoError::InvalidInput); }
        let mut header = Zeroizing::new(vec![0u8; header_len_for(self.session.cipher_combo()?)]);
        std::io::Read::read_exact(&mut handle, &mut header).map_err(|_| CryptoError::Authentication)?;
        let chunks = self.session.open_chunks(&header)?;
        CryptomatorFileReader::new(handle, before, chunks)
    }
    /// Storage metadata of a file's content object (cheap freshness check).
    pub fn content_metadata(&self, components: &[String]) -> Result<Metadata> {
        let path = self.resolve_file_path(components, &mut || { self.session.id()?; Ok(()) })?;
        self.storage.metadata(&path).map_err(|_| CryptoError::Io)
    }
    /// Strong version of a file: its content location, storage metadata and
    /// BLAKE3 of the ciphertext (each write has a fresh header and file key).
    pub fn content_version(&self, components: &[String]) -> Result<(paranoic_core::Location, Metadata, [u8; 32])> {
        let path = self.resolve_file_path(components, &mut || { self.session.id()?; Ok(()) })?;
        let mut handle = self.storage.open_read(&path).map_err(|_| CryptoError::Io)?;
        let before = handle.metadata().map_err(|_| CryptoError::Io)?;
        if before.kind != paranoic_core::EntryKind::File { return Err(CryptoError::InvalidInput); }
        let mut hasher = blake3::Hasher::new();
        let mut buffer = vec![0u8; 1 << 16];
        loop {
            let n = std::io::Read::read(&mut handle, &mut buffer).map_err(|_| CryptoError::Io)?;
            if n == 0 { break; }
            hasher.update(&buffer[..n]);
        }
        if handle.metadata().map_err(|_| CryptoError::Io)? != before
            || self.storage.metadata(&path).map_err(|_| CryptoError::Io)? != before { return Err(CryptoError::Io); }
        Ok((paranoic_core::Location { storage: self.storage.id(), path }, before, *hasher.finalize().as_bytes()))
    }
    /// Replace an existing file's content with a prepared ciphertext spool
    /// (`prepare_file_import` of the same name) — only over the exact
    /// ciphertext `expected_blake3`, rechecked by Core when the job runs.
    pub fn submit_file_replace(&self, core: &paranoic_core::Core, prepared: &crate::CryptomatorPreparedImport,
        ciphertext_source: paranoic_core::Location, expected: (paranoic_core::Location, Metadata, [u8; 32]),
        job_id: paranoic_core::JobId) -> paranoic_core::Result<paranoic_core::JobRecord> {
        use paranoic_core::{CoreError, ErrorCode, Operation};
        let id = self.session.id().map_err(|_| CoreError::new(ErrorCode::PermissionDenied, "vault session locked"))?;
        let (location, metadata, digest) = expected;
        if id != prepared.vault_id() || location.storage != self.storage.id() || &location.path != prepared.content_path() {
            return Err(CoreError::new(ErrorCode::InvalidInput, "replacement belongs to another file"));
        }
        core.submit_with_id(job_id, Operation::ReplaceContentExpected { source: ciphertext_source, target: location,
            bytes: prepared.ciphertext_bytes(), blake3: *prepared.ciphertext_blake3(), expected_target: metadata,
            expected_target_blake3: digest })
    }
}

