//! Byte streams for players: a file of a place or of an open vault, read in ranges and never copied to disk.

use crate::{App, AppError, Result, Spot};
use paranoic_bridge::NativeReader;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};

/// Open place streams; vault streams live in the core and carry the `v:` prefix here.
#[derive(Default)]
pub(crate) struct Streams(Mutex<HashMap<String, Arc<NativeReader>>>);

/// An open stream: its id and length.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StreamInfo { pub id: String, pub size: u64 }

const MAX_OPEN: usize = 8;

impl App {
    pub fn stream_open(&self, at: Spot) -> Result<StreamInfo> {
        let reader = self.runtime.open_stream(at.into())?;
        let size = reader.length();
        let mut open = self.streams.0.lock().map_err(|_| AppError::Busy)?;
        if open.len() >= MAX_OPEN { return Err(AppError::Limit); }
        let id = format!("{:016x}{:016x}", rand(), rand());
        open.insert(id.clone(), reader);
        Ok(StreamInfo { id, size })
    }

    /// A file of an open vault (Paranoic or Cryptomator) or open standalone `.paranoic` file, decrypted range by range in memory.
    pub fn vault_stream_open_for(&self, handle: String, path: Vec<String>, name: String) -> Result<StreamInfo> {
        let s = if let Some(h) = handle.strip_prefix("f:") {
            self.runtime.single_file_stream_open(h.to_owned())?
        } else if let Some(h) = handle.strip_prefix("c:") {
            self.runtime.cryptomator_stream_open(h.to_owned(), path, name)?
        } else {
            self.runtime.vault_stream_open(handle, path, name)?
        };
        Ok(StreamInfo { id: format!("v:{}", s.id), size: s.size })
    }

    /// Up to `len` bytes (≤ 1 MiB) from `offset`; empty at the end.
    pub fn stream_read(&self, id: String, offset: u64, len: u32) -> Result<Vec<u8>> {
        if let Some(v) = id.strip_prefix("v:") { return Ok(self.runtime.vault_stream_read(v.to_owned(), offset, len)?); }
        let reader = self.streams.0.lock().map_err(|_| AppError::Busy)?.get(&id).cloned().ok_or(AppError::Locked)?;
        Ok(reader.read_at(offset, len)?)
    }

    pub fn stream_close(&self, id: String) {
        if let Some(v) = id.strip_prefix("v:") { self.runtime.vault_stream_close(v.to_owned()); return; }
        if let Ok(mut open) = self.streams.0.lock() {
            if let Some(reader) = open.remove(&id) { reader.release_stream(); }
        }
    }
}

fn rand() -> u64 {
    use std::hash::{BuildHasher, Hasher};
    let mut h = std::collections::hash_map::RandomState::new().build_hasher();
    h.write_u128(std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0));
    h.finish()
}
