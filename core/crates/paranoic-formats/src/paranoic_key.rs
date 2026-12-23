// SPDX-License-Identifier: MIT
//! 256-bit key material for Paranoic "key + password" mode.
//!
//! The same canonical text representation (`PRNKEY1:<grouped-base32>`) is used for
//! `.key` files and QR cards, so a key saved as a file and a key printed/scanned as QR
//! are interchangeable and cannot be confused with arbitrary files or transfer QR codes.

use paranoic_crypto::{CryptoError, Result};
use zeroize::Zeroizing;

use crate::paranoic_v1::RandomSource;

/// Canonical prefix identifying a Paranoic key file or QR card.
pub const KEY_PREFIX: &str = "PRNKEY1:";
/// Maximum accepted text length when parsing a key file or QR string.
const MAX_KEY_TEXT: usize = 512;

/// Generates a fresh 256-bit random key.
pub fn generate_key(rng: &mut dyn RandomSource) -> Result<Zeroizing<[u8; 32]>> {
    let mut key = Zeroizing::new([0u8; 32]);
    rng.fill(key.as_mut())?;
    Ok(key)
}

/// Encodes a 32-byte key as `PRNKEY1:xxxx-xxxx-...` (13 groups of 4 base32 chars).
pub fn format_key_text(key: &[u8; 32]) -> Zeroizing<String> {
    let raw = Zeroizing::new(data_encoding::BASE32_NOPAD.encode(key).to_ascii_lowercase());
    let mut out = String::with_capacity(KEY_PREFIX.len() + raw.len() + raw.len() / 4);
    out.push_str(KEY_PREFIX);
    for (i, c) in raw.chars().enumerate() {
        if i > 0 && i % 4 == 0 {
            out.push('-');
        }
        out.push(c);
    }
    Zeroizing::new(out)
}

/// Encodes a 32-byte key as `.key` file bytes (`PRNKEY1:...\n`).
pub fn encode_key_file(key: &[u8; 32]) -> Zeroizing<Vec<u8>> {
    let text = format_key_text(key);
    let mut out = Vec::with_capacity(text.len() + 1);
    out.extend_from_slice(text.as_bytes());
    out.push(b'\n');
    Zeroizing::new(out)
}

/// Parses `PRNKEY1:...` from a QR card, pasted text, or `.key` file.
///
/// Prefix matching is ASCII case-insensitive; spaces, tabs, newlines and dashes
/// inside the base32 body are ignored. Rejects anything that does not start with
/// `PRNKEY1:` or does not decode to exactly 32 bytes.
pub fn parse_key_text(text: &str) -> Result<Zeroizing<[u8; 32]>> {
    let trimmed = text.trim();
    if trimmed.len() > MAX_KEY_TEXT || trimmed.len() <= KEY_PREFIX.len() {
        return Err(CryptoError::InvalidInput);
    }
    // `get` instead of slicing: a multi-byte character across the prefix boundary is an invalid key, not a panic.
    let Some(prefix) = trimmed.get(..KEY_PREFIX.len()) else { return Err(CryptoError::InvalidInput) };
    if !prefix.eq_ignore_ascii_case(KEY_PREFIX) {
        return Err(CryptoError::InvalidInput);
    }
    let rest = &trimmed[KEY_PREFIX.len()..];
    let body: Zeroizing<String> = Zeroizing::new(
        rest.chars()
            .filter(|c| !matches!(c, '-' | ' ' | '\t' | '\n' | '\r'))
            .map(|c| c.to_ascii_uppercase())
            .collect(),
    );
    let decoded = Zeroizing::new(
        data_encoding::BASE32_NOPAD
            .decode(body.as_bytes())
            .map_err(|_| CryptoError::InvalidInput)?,
    );
    if decoded.len() != 32 {
        return Err(CryptoError::InvalidInput);
    }
    let mut key = Zeroizing::new([0u8; 32]);
    key.copy_from_slice(&decoded);
    Ok(key)
}

/// Parses `.key` file bytes (UTF-8 `PRNKEY1:...`).
pub fn parse_key_bytes(bytes: &[u8]) -> Result<Zeroizing<[u8; 32]>> {
    if bytes.len() > MAX_KEY_TEXT {
        return Err(CryptoError::InvalidInput);
    }
    let text = std::str::from_utf8(bytes).map_err(|_| CryptoError::InvalidInput)?;
    parse_key_text(text)
}
