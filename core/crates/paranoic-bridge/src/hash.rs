#![forbid(unsafe_code)]

use crate::{BridgeError, NativeLocation, NativeRuntime, Result};
use paranoic_core::EntryKind;

impl NativeRuntime {
    /// Cleanup: BLAKE3 of a file's bytes, hex, to group exact duplicates.
    /// Read through Core with the metadata pinned before and after.
    pub fn file_hash(&self, location: NativeLocation) -> Result<String> {
        let location = location.core()?;
        let metadata = self.core.metadata(&location)?;
        if metadata.kind != EntryKind::File {
            return Err(BridgeError::Invalid);
        }
        let digest = self.content_digest(&location, &metadata)?;
        Ok(digest.iter().map(|b| format!("{b:02x}")).collect())
    }

    /// Properties pane: SHA-256 of a file's bytes, lowercase hex, for comparing
    /// with a published checksum. Read through Core with the metadata pinned before and after,
    /// so a file that changes while it is read fails with `Changed` instead of a wrong digest.
    pub fn file_sha256(&self, location: NativeLocation) -> Result<String> {
        use sha2::{Digest, Sha256};
        use std::io::Read;
        let location = location.core()?;
        let metadata = self.core.metadata(&location)?;
        if metadata.kind != EntryKind::File {
            return Err(BridgeError::Invalid);
        }
        let mut input = self.core.open_read(&location)?;
        if input.metadata()? != metadata {
            return Err(BridgeError::Changed);
        }
        let mut hash = Sha256::new();
        let mut buffer = vec![0u8; 256 * 1024];
        let mut total = 0u64;
        loop {
            let n = input.read(&mut buffer).map_err(paranoic_core::CoreError::io)?;
            if n == 0 {
                break;
            }
            total += n as u64;
            if total > metadata.bytes {
                return Err(BridgeError::Changed);
            }
            hash.update(&buffer[..n]);
        }
        if total != metadata.bytes || input.metadata()? != metadata {
            return Err(BridgeError::Changed);
        }
        Ok(hash.finalize().iter().map(|b| format!("{b:02x}")).collect())
    }

    /// Cleanup pre-filter: BLAKE3 of the size, the first and the last 64 KiB.
    /// Equal samples only make a full `file_hash` worthwhile; different samples
    /// prove the files differ. Without random access the tail is read through.
    pub fn file_sample_hash(&self, location: NativeLocation) -> Result<String> {
        use std::io::Read;
        const SAMPLE: u64 = 64 * 1024;
        let location = location.core()?;
        let metadata = self.core.metadata(&location)?;
        if metadata.kind != EntryKind::File {
            return Err(BridgeError::Invalid);
        }
        let mut input = self.core.open_read(&location)?;
        if input.metadata()? != metadata {
            return Err(BridgeError::Changed);
        }
        let mut hash = blake3::Hasher::new();
        hash.update(&metadata.bytes.to_le_bytes());
        let mut buffer = vec![0u8; SAMPLE as usize];
        let mut read_exact = |input: &mut Box<dyn paranoic_core::ReadHandle>, len: usize, hash: &mut blake3::Hasher| -> Result<()> {
            let mut filled = 0;
            while filled < len {
                let n = input.read(&mut buffer[filled..len]).map_err(paranoic_core::CoreError::io)?;
                if n == 0 {
                    return Err(BridgeError::Changed);
                }
                filled += n;
            }
            hash.update(&buffer[..len]);
            Ok(())
        };
        let head = metadata.bytes.min(SAMPLE);
        read_exact(&mut input, head as usize, &mut hash)?;
        if metadata.bytes > SAMPLE {
            let tail_start = metadata.bytes.saturating_sub(SAMPLE).max(SAMPLE);
            if input.seek_to(tail_start).is_err() {
                let mut skip = tail_start - head;
                let mut scratch = vec![0u8; 256 * 1024];
                while skip > 0 {
                    let n = input.read(&mut scratch[..skip.min(256 * 1024) as usize]).map_err(paranoic_core::CoreError::io)?;
                    if n == 0 {
                        return Err(BridgeError::Changed);
                    }
                    skip -= n as u64;
                }
            }
            read_exact(&mut input, (metadata.bytes - tail_start) as usize, &mut hash)?;
        }
        if input.metadata()? != metadata {
            return Err(BridgeError::Changed);
        }
        Ok(hash.finalize().to_hex().to_string())
    }

    /// Single-pass, metadata-pinned content verification for duplicate cleanup.
    /// Reads the file once through Core, pins metadata before and after reading, verifies exact
    /// size and `expected_hash` (`"blake3"` or `"sha256"`), and returns the canonical BLAKE3 hex
    /// digest + Core metadata fingerprint.
    pub fn verify_file_digest(
        &self,
        location: NativeLocation,
        expected_size: u64,
        expected_hash: &str,
        hash_kind: &str,
    ) -> Result<VerifiedFileDigest> {
        use sha2::{Digest, Sha256};
        use std::io::Read;

        let kind = hash_kind.trim().to_ascii_lowercase();
        let want_sha256 = match kind.as_str() {
            "blake3" => false,
            "sha256" => true,
            _ => return Err(BridgeError::Invalid),
        };
        if expected_hash.is_empty() {
            return Err(BridgeError::Invalid);
        }

        let location = location.core()?;
        let metadata = self.core.metadata(&location)?;
        if metadata.kind != EntryKind::File || metadata.bytes != expected_size {
            return Err(BridgeError::Changed);
        }
        let mut input = self.core.open_read(&location)?;
        if input.metadata()? != metadata {
            return Err(BridgeError::Changed);
        }

        let mut b3 = blake3::Hasher::new();
        let mut s256 = want_sha256.then(Sha256::new);
        let mut buffer = vec![0u8; 256 * 1024];
        let mut total = 0u64;
        loop {
            let n = input.read(&mut buffer).map_err(paranoic_core::CoreError::io)?;
            if n == 0 {
                break;
            }
            total = total.saturating_add(n as u64);
            if total > expected_size {
                return Err(BridgeError::Changed);
            }
            b3.update(&buffer[..n]);
            if let Some(ref mut sha) = s256 {
                sha.update(&buffer[..n]);
            }
        }
        if total != expected_size
            || input.metadata()? != metadata
            || self.core.metadata(&location)? != metadata
        {
            return Err(BridgeError::Changed);
        }

        let blake3_hex = b3.finalize().to_hex().to_string();
        if let Some(sha) = s256 {
            let sha_hex: String = sha.finalize().iter().map(|b| format!("{b:02x}")).collect();
            if !sha_hex.eq_ignore_ascii_case(expected_hash) {
                return Err(BridgeError::Changed);
            }
        } else if !blake3_hex.eq_ignore_ascii_case(expected_hash) {
            return Err(BridgeError::Changed);
        }

        Ok(VerifiedFileDigest {
            blake3: blake3_hex,
            bytes: metadata.bytes,
            modified_ms: metadata.modified_unix_ms,
        })
    }

    /// Cheap re-check that a verified keeper file still exists with the same Core metadata right
    /// before a duplicate target is removed.
    pub fn file_metadata_matches(&self, location: NativeLocation, digest: &VerifiedFileDigest) -> bool {
        let Ok(location) = location.core() else { return false };
        let Ok(meta) = self.core.metadata(&location) else { return false };
        meta.kind == EntryKind::File && meta.bytes == digest.bytes && meta.modified_unix_ms == digest.modified_ms
    }
}

/// Verified digest and metadata fingerprint returned by `NativeRuntime::verify_file_digest`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VerifiedFileDigest {
    pub blake3: String,
    pub bytes: u64,
    pub modified_ms: Option<u64>,
}

