// SPDX-License-Identifier: MIT
//! Paranoic single-file encryption format v1 (`PRNFIL01`, extension `.paranoic`).
//!
//! Uses the same primitives as Paranoic folder format v1:
//! - Argon2id (with `kdf_gate` memory admission) + HKDF-SHA256
//! - Modes: "password only" (flag bit 1 = 0) and "key + password" (flag bit 1 = 1)
//! - XChaCha20-Poly1305 authenticated metadata header (fixed 328-byte payload, hides name length)
//! - HMAC-SHA256 header authentication tag
//! - 64 KiB XChaCha20-Poly1305 content chunks with optional Padmé size padding and
//!   per-chunk nonce binding (`file_id[..15] || chunk_index_be || final_flag`)
//! - Random-access chunk decryption (`SingleFileCipher`) for in-memory viewers and streaming.

use std::io::{Read, Write};

use chacha20poly1305::{
    aead::{Aead, KeyInit, Payload},
    XChaCha20Poly1305, XNonce,
};
use hmac::{Hmac, Mac};
use paranoic_crypto::{CryptoError, Result, StreamSink};
use sha2::Sha256;
use unicode_normalization::UnicodeNormalization;
use zeroize::Zeroizing;

use crate::paranoic_v1::{padme, KdfParams, NewFile, RandomSource};

/// Canonical file extension for encrypted standalone Paranoic files.
pub const FILE_EXTENSION: &str = "paranoic";

const MAGIC: &[u8; 8] = b"PRNFIL01";
const VERSION: u16 = 1;
const FLAG_PADDING: u16 = 1;
const FLAG_KEY_REQUIRED: u16 = 2;
const META_PAYLOAD_LEN: usize = 328;
const META_SEALED_LEN: usize = META_PAYLOAD_LEN + 16;
const FIXED_PREFIX_LEN: usize = 8 + 2 + 16 + 2 + 12 + 32; // 72 bytes (AAD for meta)
/// Total fixed length of a `PRNFIL01` header before the encrypted chunk stream starts.
pub const FILE_HEADER_LEN: usize = FIXED_PREFIX_LEN + 24 + META_SEALED_LEN + 32; // 472 bytes
const CHUNK: usize = 64 * 1024;
const NAME_MAX: usize = 255;

/// Header parameters inspected without spending KDF work.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FileHeaderInfo {
    pub file_id: [u8; 16],
    pub padding: bool,
    pub requires_key: bool,
    pub kdf: KdfParams,
    pub header_hash: [u8; 32],
}

/// Decrypted metadata of an opened `.paranoic` file.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OpenedFileMeta {
    pub file_id: [u8; 16],
    pub name: String,
    pub modified_ms: u64,
    pub size: u64,
    pub padding: bool,
    pub requires_key: bool,
}

struct ParsedHeader {
    file_id: [u8; 16],
    flags: u16,
    kdf: KdfParams,
    salt: [u8; 32],
    meta_nonce: [u8; 24],
    meta_sealed: [u8; META_SEALED_LEN],
    header_mac: [u8; 32],
}

/// Inspects a `PRNFIL01` header without running Argon2id.
pub fn inspect_header(bytes: &[u8]) -> Result<FileHeaderInfo> {
    if bytes.len() < FILE_HEADER_LEN {
        return Err(CryptoError::InvalidInput);
    }
    let slice = &bytes[..FILE_HEADER_LEN];
    let parsed = decode_header(slice)?;
    Ok(FileHeaderInfo {
        file_id: parsed.file_id,
        padding: parsed.flags & FLAG_PADDING != 0,
        requires_key: parsed.flags & FLAG_KEY_REQUIRED != 0,
        kdf: parsed.kdf,
        header_hash: *blake3::hash(slice).as_bytes(),
    })
}

/// Checks whether a header requires manual KDF confirmation against `minimum` / `max_auto`.
pub fn inspect_kdf_cost(
    header_bytes: &[u8],
    minimum: Option<KdfParams>,
    max_auto: KdfParams,
) -> Result<(FileHeaderInfo, Option<KdfParams>)> {
    let info = inspect_header(header_bytes)?;
    if minimum.is_some_and(|min| !info.kdf.meets(min)) {
        return Err(CryptoError::InvalidInput);
    }
    paranoic_crypto::kdf_gate::check_memory(u64::from(info.kdf.memory_kib))?;
    let high = (info.kdf.work() > max_auto.work()).then_some(info.kdf);
    Ok((info, high))
}

/// Streaming single-file encryptor: writes the 472-byte header immediately, then
/// seals 64 KiB chunks as plaintext arrives; `finish` pads and seals the final chunk.
pub struct SingleFileWriter<'w> {
    output: Box<dyn Write + 'w>,
    cipher: XChaCha20Poly1305,
    prefix: [u8; 15],
    ad: Vec<u8>,
    size: u64,
    total: u64,
    chunks: u64,
    index: u64,
    written: u64,
    buffer: Zeroizing<Vec<u8>>,
}

impl SingleFileWriter<'_> {
    fn seal(&mut self, last: bool) -> Result<()> {
        let sealed = self
            .cipher
            .encrypt(
                XNonce::from_slice(&chunk_nonce(&self.prefix, self.index, last)),
                Payload { msg: &self.buffer, aad: &self.ad },
            )
            .map_err(|_| CryptoError::Authentication)?;
        self.output.write_all(&sealed).map_err(|_| CryptoError::Io)?;
        self.buffer.clear();
        self.index += 1;
        Ok(())
    }

    /// Pads, seals the final chunk and verifies exact declared byte count.
    pub fn finish(mut self) -> Result<()> {
        if self.written != self.size {
            return Err(CryptoError::InvalidInput);
        }
        let mut remaining = self.total - self.size;
        loop {
            let room = CHUNK - self.buffer.len();
            let fill = remaining.min(room as u64) as usize;
            let len = self.buffer.len();
            self.buffer.resize(len + fill, 0);
            remaining -= fill as u64;
            let last = self.index + 1 == self.chunks;
            if last {
                if remaining != 0 {
                    return Err(CryptoError::InvalidInput);
                }
                return self.seal(true);
            }
            if self.buffer.len() == CHUNK {
                self.seal(false)?;
            } else {
                return Err(CryptoError::InvalidInput);
            }
        }
    }
}

impl Write for SingleFileWriter<'_> {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        if data.len() as u64 > self.size.saturating_sub(self.written) {
            return Err(std::io::Error::other("more data than declared"));
        }
        let mut rest = data;
        while !rest.is_empty() {
            let take = rest.len().min(CHUNK - self.buffer.len());
            self.buffer.extend_from_slice(&rest[..take]);
            rest = &rest[take..];
            if self.buffer.len() == CHUNK && self.index + 1 < self.chunks {
                self.seal(false).map_err(|_| std::io::Error::other("seal failed"))?;
            }
        }
        self.written += data.len() as u64;
        Ok(data.len())
    }

    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

/// Starts a streaming `.paranoic` encryptor.
#[allow(clippy::too_many_arguments)]
pub fn file_writer<'w>(
    file: NewFile<'_>,
    password: &[u8],
    key: Option<&[u8; 32]>,
    kdf: KdfParams,
    padding: bool,
    mut output: Box<dyn Write + 'w>,
    rng: &mut dyn RandomSource,
    checkpoint: &mut dyn FnMut() -> Result<()>,
) -> Result<SingleFileWriter<'w>> {
    kdf.validate_public()?;
    validate_password(password)?;
    let normal_name = normalized(file.name)?;
    let mut file_id = [0u8; 16];
    rng.fill(&mut file_id)?;
    let mut salt = [0u8; 32];
    rng.fill(&mut salt)?;
    let mut content_key = Zeroizing::new([0u8; 32]);
    rng.fill(content_key.as_mut())?;
    let mut meta_nonce = [0u8; 24];
    rng.fill(&mut meta_nonce)?;

    let mut flags = 0u16;
    if padding {
        flags |= FLAG_PADDING;
    }
    if key.is_some() {
        flags |= FLAG_KEY_REQUIRED;
    }

    let kek = derive_kek(password, key, &file_id, &salt, kdf, checkpoint)?;
    let meta_key = hkdf(kek.as_ref(), &file_id, b"paranoic/file/v1/meta")?;
    let mac_key = hkdf(kek.as_ref(), &file_id, b"paranoic/file/v1/header-mac")?;

    let mut prefix_bytes = Vec::with_capacity(FIXED_PREFIX_LEN);
    prefix_bytes.extend_from_slice(MAGIC);
    prefix_bytes.extend_from_slice(&VERSION.to_le_bytes());
    prefix_bytes.extend_from_slice(&file_id);
    prefix_bytes.extend_from_slice(&flags.to_le_bytes());
    for v in [kdf.memory_kib, kdf.iterations, kdf.lanes] {
        prefix_bytes.extend_from_slice(&v.to_le_bytes());
    }
    prefix_bytes.extend_from_slice(&salt);

    let mut payload = Zeroizing::new([0u8; META_PAYLOAD_LEN]);
    payload[..2].copy_from_slice(&(normal_name.len() as u16).to_le_bytes());
    payload[2..2 + normal_name.len()].copy_from_slice(normal_name.as_bytes());
    payload[258..266].copy_from_slice(&file.modified_ms.to_le_bytes());
    payload[266..274].copy_from_slice(&file.size.to_le_bytes());
    payload[274..306].copy_from_slice(content_key.as_ref());

    let meta_cipher = XChaCha20Poly1305::new_from_slice(meta_key.as_ref()).map_err(|_| CryptoError::InvalidInput)?;
    let meta_sealed = meta_cipher
        .encrypt(
            XNonce::from_slice(&meta_nonce),
            Payload { msg: payload.as_ref(), aad: &prefix_bytes },
        )
        .map_err(|_| CryptoError::Authentication)?;

    let mut header = Vec::with_capacity(FILE_HEADER_LEN);
    header.extend_from_slice(&prefix_bytes);
    header.extend_from_slice(&meta_nonce);
    header.extend_from_slice(&meta_sealed);
    let mut mac = <Hmac<Sha256> as Mac>::new_from_slice(mac_key.as_ref()).map_err(|_| CryptoError::InvalidInput)?;
    mac.update(&header);
    header.extend_from_slice(&mac.finalize().into_bytes());
    output.write_all(&header).map_err(|_| CryptoError::Io)?;

    let total = if padding { padme(file.size) } else { file.size };
    let cipher = XChaCha20Poly1305::new_from_slice(content_key.as_ref()).map_err(|_| CryptoError::InvalidInput)?;
    let mut nonce_prefix = [0u8; 15];
    nonce_prefix.copy_from_slice(&file_id[..15]);
    Ok(SingleFileWriter {
        output,
        cipher,
        prefix: nonce_prefix,
        ad: chunk_ad(&file_id),
        size: file.size,
        total,
        chunks: total.div_ceil(CHUNK as u64).max(1),
        index: 0,
        written: 0,
        buffer: Zeroizing::new(Vec::with_capacity(CHUNK)),
    })
}

/// Encrypts `file.size` bytes from `input` into a standalone `.paranoic` stream.
#[allow(clippy::too_many_arguments)]
pub fn encrypt_file(
    file: NewFile<'_>,
    password: &[u8],
    key: Option<&[u8; 32]>,
    kdf: KdfParams,
    padding: bool,
    mut input: impl Read,
    output: &mut dyn Write,
    rng: &mut dyn RandomSource,
    checkpoint: &mut dyn FnMut(u64) -> Result<()>,
) -> Result<()> {
    let size = file.size;
    let mut kdf_check = || checkpoint(0);
    let mut writer = file_writer(file, password, key, kdf, padding, Box::new(output), rng, &mut kdf_check)?;
    let mut buffer = Zeroizing::new(vec![0u8; CHUNK]);
    let mut consumed = 0u64;
    while consumed < size {
        checkpoint(consumed)?;
        let want = (size - consumed).min(CHUNK as u64) as usize;
        input.read_exact(&mut buffer[..want]).map_err(|_| CryptoError::Io)?;
        writer.write_all(&buffer[..want]).map_err(|_| CryptoError::Io)?;
        consumed += want as u64;
    }
    let mut extra = [0u8; 1];
    if input.read(&mut extra).map_err(|_| CryptoError::Io)? != 0 {
        return Err(CryptoError::InvalidInput);
    }
    writer.finish()?;
    checkpoint(consumed)
}

/// Random-access chunk decryptor for an unlocked `.paranoic` file.
pub struct SingleFileCipher {
    cipher: XChaCha20Poly1305,
    prefix: [u8; 15],
    ad: Vec<u8>,
    size: u64,
    total: u64,
    chunks: u64,
}

impl SingleFileCipher {
    pub const CHUNK: usize = CHUNK;
    pub const HEADER_LEN: usize = FILE_HEADER_LEN;

    pub fn size(&self) -> u64 {
        self.size
    }

    pub fn chunks(&self) -> u64 {
        self.chunks
    }

    /// Exact expected length of the whole `.paranoic` file (header + all sealed chunks).
    pub fn object_len(&self) -> u64 {
        FILE_HEADER_LEN as u64 + self.total + self.chunks * 16
    }

    /// Byte offset and sealed byte length of chunk `index` within the `.paranoic` file.
    pub fn chunk_range(&self, index: u64) -> (u64, usize) {
        let len = (self.total - index * CHUNK as u64).min(CHUNK as u64) as usize;
        (FILE_HEADER_LEN as u64 + index * (CHUNK as u64 + 16), len + 16)
    }

    /// Authenticates and decrypts chunk `index`, verifying zero padding on the final chunk.
    pub fn open_chunk(&self, index: u64, sealed: &[u8]) -> Result<Zeroizing<Vec<u8>>> {
        if index >= self.chunks || sealed.len() != self.chunk_range(index).1 {
            return Err(CryptoError::Authentication);
        }
        let mut plain = Zeroizing::new(
            self.cipher
                .decrypt(
                    XNonce::from_slice(&chunk_nonce(&self.prefix, index, index + 1 == self.chunks)),
                    Payload { msg: sealed, aad: &self.ad },
                )
                .map_err(|_| CryptoError::Authentication)?,
        );
        let data = self.size.saturating_sub(index * CHUNK as u64).min(plain.len() as u64) as usize;
        if plain[data..].iter().any(|b| *b != 0) {
            return Err(CryptoError::Authentication);
        }
        plain.truncate(data);
        Ok(plain)
    }
}

/// Unlocks a `.paranoic` file header and returns its metadata + chunk cipher.
/// Enforces `max_auto` unless `confirmed_header_hash` matches `blake3(header)`.
#[allow(clippy::too_many_arguments)]
pub fn open_header(
    header_bytes: &[u8],
    password: &[u8],
    key: Option<&[u8; 32]>,
    minimum: Option<KdfParams>,
    max_auto: KdfParams,
    confirmed_header_hash: Option<&[u8; 32]>,
    checkpoint: &mut dyn FnMut() -> Result<()>,
) -> Result<(OpenedFileMeta, SingleFileCipher)> {
    validate_password(password)?;
    if header_bytes.len() != FILE_HEADER_LEN {
        return Err(CryptoError::InvalidInput);
    }
    let actual_hash = *blake3::hash(header_bytes).as_bytes();
    if confirmed_header_hash.is_some_and(|approved| approved != &actual_hash) {
        return Err(CryptoError::Authentication);
    }
    let parsed = decode_header(header_bytes)?;
    if minimum.is_some_and(|min| !parsed.kdf.meets(min)) {
        return Err(CryptoError::InvalidInput);
    }
    paranoic_crypto::kdf_gate::check_memory(u64::from(parsed.kdf.memory_kib))?;
    if parsed.kdf.work() > max_auto.work() && confirmed_header_hash.is_none() {
        return Err(CryptoError::LimitExceeded);
    }
    let requires_key = parsed.flags & FLAG_KEY_REQUIRED != 0;
    if requires_key && key.is_none() {
        return Err(CryptoError::Authentication);
    }
    if !requires_key && key.is_some() {
        return Err(CryptoError::Authentication);
    }

    let kek = derive_kek(password, key, &parsed.file_id, &parsed.salt, parsed.kdf, checkpoint)?;
    let mac_key = hkdf(kek.as_ref(), &parsed.file_id, b"paranoic/file/v1/header-mac")?;
    let mut mac = <Hmac<Sha256> as Mac>::new_from_slice(mac_key.as_ref()).map_err(|_| CryptoError::InvalidInput)?;
    mac.update(&header_bytes[..FILE_HEADER_LEN - 32]);
    mac.verify_slice(&parsed.header_mac).map_err(|_| CryptoError::Authentication)?;

    let meta_key = hkdf(kek.as_ref(), &parsed.file_id, b"paranoic/file/v1/meta")?;
    let meta_cipher = XChaCha20Poly1305::new_from_slice(meta_key.as_ref()).map_err(|_| CryptoError::InvalidInput)?;
    let payload = Zeroizing::new(
        meta_cipher
            .decrypt(
                XNonce::from_slice(&parsed.meta_nonce),
                Payload { msg: &parsed.meta_sealed, aad: &header_bytes[..FIXED_PREFIX_LEN] },
            )
            .map_err(|_| CryptoError::Authentication)?,
    );
    if payload.len() != META_PAYLOAD_LEN {
        return Err(CryptoError::Authentication);
    }
    let name_len = u16::from_le_bytes([payload[0], payload[1]]) as usize;
    if name_len == 0 || name_len > NAME_MAX || payload[2 + name_len..258].iter().any(|b| *b != 0) {
        return Err(CryptoError::Authentication);
    }
    let name = std::str::from_utf8(&payload[2..2 + name_len])
        .map_err(|_| CryptoError::Authentication)?
        .to_owned();
    if normalized(&name)? != name {
        return Err(CryptoError::Authentication);
    }
    let mut mod_bytes = [0u8; 8];
    mod_bytes.copy_from_slice(&payload[258..266]);
    let modified_ms = u64::from_le_bytes(mod_bytes);
    let mut size_bytes = [0u8; 8];
    size_bytes.copy_from_slice(&payload[266..274]);
    let size = u64::from_le_bytes(size_bytes);
    if payload[306..].iter().any(|b| *b != 0) {
        return Err(CryptoError::Authentication);
    }
    let mut content_key = Zeroizing::new([0u8; 32]);
    content_key.copy_from_slice(&payload[274..306]);

    let padding = parsed.flags & FLAG_PADDING != 0;
    let total = if padding { padme(size) } else { size };
    let cipher = XChaCha20Poly1305::new_from_slice(content_key.as_ref()).map_err(|_| CryptoError::InvalidInput)?;
    let mut nonce_prefix = [0u8; 15];
    nonce_prefix.copy_from_slice(&parsed.file_id[..15]);
    let chunks = total.div_ceil(CHUNK as u64).max(1);
    Ok((
        OpenedFileMeta {
            file_id: parsed.file_id,
            name,
            modified_ms,
            size,
            padding,
            requires_key,
        },
        SingleFileCipher {
            cipher,
            prefix: nonce_prefix,
            ad: chunk_ad(&parsed.file_id),
            size,
            total,
            chunks,
        },
    ))
}

/// Decrypts an entire `.paranoic` stream, committing `output` only after every chunk,
/// padding and EOF verified.
#[allow(clippy::too_many_arguments)]
pub fn decrypt_file(
    mut input: impl Read,
    password: &[u8],
    key: Option<&[u8; 32]>,
    minimum: Option<KdfParams>,
    max_auto: KdfParams,
    confirmed_header_hash: Option<&[u8; 32]>,
    mut output: Box<dyn StreamSink>,
    max_size: u64,
    checkpoint: &mut dyn FnMut(u64) -> Result<()>,
) -> Result<OpenedFileMeta> {
    let result = (|| {
        let mut header = [0u8; FILE_HEADER_LEN];
        input.read_exact(&mut header).map_err(|_| CryptoError::Authentication)?;
        let mut kdf_check = || checkpoint(0);
        let (meta, cipher) = open_header(&header, password, key, minimum, max_auto, confirmed_header_hash, &mut kdf_check)?;
        if meta.size > max_size {
            return Err(CryptoError::LimitExceeded);
        }
        let mut sealed = vec![0u8; CHUNK + 16];
        let mut written = 0u64;
        for index in 0..cipher.chunks() {
            checkpoint(written)?;
            let (_, sealed_len) = cipher.chunk_range(index);
            input.read_exact(&mut sealed[..sealed_len]).map_err(|_| CryptoError::Authentication)?;
            let plain = cipher.open_chunk(index, &sealed[..sealed_len])?;
            output.write_all(&plain).map_err(|_| CryptoError::Io)?;
            written += plain.len() as u64;
        }
        let mut extra = [0u8; 1];
        if input.read(&mut extra).map_err(|_| CryptoError::Io)? != 0 {
            return Err(CryptoError::Authentication);
        }
        Ok(meta)
    })();
    match result {
        Ok(meta) => {
            output.commit()?;
            Ok(meta)
        }
        Err(error) => {
            output.abort().map_err(|_| CryptoError::CleanupFailed)?;
            Err(error)
        }
    }
}

fn decode_header(bytes: &[u8]) -> Result<ParsedHeader> {
    if bytes.len() != FILE_HEADER_LEN || &bytes[..8] != MAGIC {
        return Err(CryptoError::InvalidInput);
    }
    let u16_at = |i: usize| u16::from_le_bytes([bytes[i], bytes[i + 1]]);
    let u32_at = |i: usize| u32::from_le_bytes([bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]]);
    if u16_at(8) != VERSION {
        return Err(CryptoError::Unsupported);
    }
    let mut file_id = [0u8; 16];
    file_id.copy_from_slice(&bytes[10..26]);
    let flags = u16_at(26);
    if flags & !(FLAG_PADDING | FLAG_KEY_REQUIRED) != 0 {
        return Err(CryptoError::Unsupported);
    }
    let kdf = KdfParams {
        memory_kib: u32_at(28),
        iterations: u32_at(32),
        lanes: u32_at(36),
    };
    kdf.validate_public()?;
    let mut salt = [0u8; 32];
    salt.copy_from_slice(&bytes[40..72]);
    let mut meta_nonce = [0u8; 24];
    meta_nonce.copy_from_slice(&bytes[72..96]);
    let mut meta_sealed = [0u8; META_SEALED_LEN];
    meta_sealed.copy_from_slice(&bytes[96..96 + META_SEALED_LEN]);
    let mut header_mac = [0u8; 32];
    header_mac.copy_from_slice(&bytes[FILE_HEADER_LEN - 32..]);
    Ok(ParsedHeader {
        file_id,
        flags,
        kdf,
        salt,
        meta_nonce,
        meta_sealed,
        header_mac,
    })
}

fn derive_kek(
    password: &[u8],
    key: Option<&[u8; 32]>,
    file_id: &[u8; 16],
    salt: &[u8; 32],
    kdf: KdfParams,
    checkpoint: &mut dyn FnMut() -> Result<()>,
) -> Result<Zeroizing<[u8; 32]>> {
    let _permit = paranoic_crypto::kdf_gate::admit(u64::from(kdf.memory_kib), checkpoint)?;
    let params = argon2::Params::new(kdf.memory_kib, kdf.iterations, kdf.lanes, Some(32))
        .map_err(|_| CryptoError::Derivation)?;
    let argon = argon2::Argon2::new(argon2::Algorithm::Argon2id, argon2::Version::V0x13, params);
    let mut blocks = Zeroizing::new(vec![argon2::Block::default(); argon.params().block_count()]);
    let mut pass_key = Zeroizing::new([0u8; 32]);
    argon
        .hash_password_into_with_memory(password, salt, pass_key.as_mut(), &mut blocks[..])
        .map_err(|_| CryptoError::Derivation)?;
    match key {
        None => hkdf(pass_key.as_ref(), file_id, b"paranoic/file/v1/password"),
        Some(key_bytes) => {
            let mut ikm = Zeroizing::new([0u8; 64]);
            ikm[..32].copy_from_slice(pass_key.as_ref());
            ikm[32..].copy_from_slice(key_bytes);
            hkdf(&ikm[..], file_id, b"paranoic/file/v1/password-key")
        }
    }
}

fn hkdf(ikm: &[u8], salt: &[u8], info: &[u8]) -> Result<Zeroizing<[u8; 32]>> {
    let mut out = Zeroizing::new([0u8; 32]);
    hkdf::Hkdf::<Sha256>::new(Some(salt), ikm)
        .expand(info, out.as_mut())
        .map_err(|_| CryptoError::Derivation)?;
    Ok(out)
}

fn validate_password(password: &[u8]) -> Result<()> {
    if password.is_empty() || password.len() > 4096 {
        Err(CryptoError::InvalidInput)
    } else {
        Ok(())
    }
}

fn normalized(name: &str) -> Result<String> {
    let name: String = name.nfc().collect();
    if name.is_empty() || name.len() > NAME_MAX || name == "." || name == ".." || name.contains(['/', '\\', '\0']) {
        return Err(CryptoError::InvalidInput);
    }
    Ok(name)
}

fn chunk_ad(file_id: &[u8; 16]) -> Vec<u8> {
    [b"paranoic/file/v1/chunk".as_slice(), file_id].concat()
}

fn chunk_nonce(prefix: &[u8; 15], index: u64, last: bool) -> [u8; 24] {
    let mut n = [0u8; 24];
    n[..15].copy_from_slice(prefix);
    n[15..23].copy_from_slice(&index.to_be_bytes());
    n[23] = u8::from(last);
    n
}
