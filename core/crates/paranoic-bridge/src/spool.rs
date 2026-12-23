//! Lifetime of private preparation data used by journaled document jobs.
//! A lost/failed acknowledgement is never permission to delete a job's source.
use crate::*;

pub(crate) struct PublicationSpool<'a> {
    runtime: &'a NativeRuntime,
    path: ResourcePath,
    retained: bool,
}
impl<'a> PublicationSpool<'a> {
    pub(crate) fn new(runtime: &'a NativeRuntime) -> Result<Self> {
        Ok(Self { runtime, path: NativeRuntime::spool_path()?, retained: false })
    }
    pub(crate) fn path(&self) -> &ResourcePath { &self.path }
    /// Call BEFORE submitting: even an enqueue error can have a lost commit reply.
    pub(crate) fn handoff(&mut self) -> Location {
        self.retained = true;
        Location { storage: self.runtime.app.id(), path: self.path.clone() }
    }
    /// Only the completed and verified publication releases the source.
    pub(crate) fn completed(&mut self) { self.retained = false; }
}
impl Drop for PublicationSpool<'_> {
    fn drop(&mut self) {
        if !self.retained {
            if let Ok(meta) = self.runtime.app.metadata(&self.path) {
                features::remove_tree(self.runtime.app.as_ref(), &self.path, meta.kind, 0);
            }
        }
    }
}

/// Snapshot every retained journal record, not just the recent-jobs UI window.
/// If the journal cannot be read completely, perform NO cleanup. A retained
/// failure/NeedsAttention can still need its source for inspection/recovery.
pub(crate) fn referenced(core: &Core, storage: StorageId) -> paranoic_core::Result<std::collections::BTreeSet<String>> {
    let mut keep = std::collections::BTreeSet::new();
    let mut after = 0;
    loop {
        let page = core.jobs(after, None, 1000)?;
        for job in page.jobs {
            // A publication that Core recorded as Succeeded no longer needs its spool
            // (the result is published); keeping it would keep a plaintext copy after a crash.
            // Unfinished, failed and NeedsAttention jobs still keep theirs for recovery.
            if job.state == paranoic_core::JobState::Succeeded { continue; }
            for location in job.operation.locations() {
                if location.storage != storage { continue; }
                let name = location.path.as_str().split('/').next().unwrap_or("");
                if features::is_spool(name) { keep.insert(name.to_owned()); }
            }
        }
        match page.next_cursor {
            Some(next) if next > after => after = next,
            Some(_) => return Err(paranoic_core::CoreError::new(paranoic_core::ErrorCode::Internal, "invalid spool journal cursor")),
            None => return Ok(keep),
        }
    }
}

/// Buffers verified plaintext purely in RAM (≤ 4 MiB) or spills chunks encrypted
/// with a fresh ephemeral in-memory `SecretKey` (XChaCha20-Poly1305, chunk-index bound) into
/// a private ciphertext-only spool file. A process crash never leaves plaintext on disk in
/// the app's private directory; plaintext is published ONLY into the user's chosen destination.
pub(crate) struct EphemeralPlaintextBuffer {
    app: Arc<LocalStorage>,
    state: Arc<Mutex<EphemeralState>>,
}

const EPHEMERAL_RAM_LIMIT: usize = 4 << 20;
const EPHEMERAL_CHUNK: usize = 64 << 10;
const EPHEMERAL_CTX_PREFIX: &[u8] = b"paranoic/bridge/ephemeral-export/v1/";

struct EphemeralState {
    key: paranoic_crypto::SecretKey,
    ram: zeroize::Zeroizing<Vec<u8>>,
    spool_path: Option<ResourcePath>,
    spool_stage: Option<Box<dyn paranoic_core::StagedWrite>>,
    chunk_index: u64,
    committed: bool,
    aborted: bool,
}

impl EphemeralState {
    fn chunk_ctx(index: u64) -> [u8; 44] {
        let mut ctx = [0u8; 44];
        ctx[..36].copy_from_slice(EPHEMERAL_CTX_PREFIX);
        ctx[36..44].copy_from_slice(&index.to_le_bytes());
        ctx
    }

    fn flush_ram_to_spool(&mut self, app: &LocalStorage) -> std::io::Result<()> {
        if self.spool_stage.is_none() {
            let path = NativeRuntime::spool_path().map_err(|_| std::io::Error::other("spool path"))?;
            let staged = app.stage(&path, JobId(Uuid::new_v4())).map_err(|_| std::io::Error::other("spool stage"))?;
            self.spool_path = Some(path);
            self.spool_stage = Some(staged);
        }
        let stage = self.spool_stage.as_mut().ok_or_else(|| std::io::Error::other("spool missing"))?;
        for chunk in self.ram.chunks(EPHEMERAL_CHUNK) {
            let ctx = Self::chunk_ctx(self.chunk_index);
            let sealed = self.key.seal(chunk, &ctx).map_err(|_| std::io::Error::other("ephemeral seal"))?;
            let len = u32::try_from(sealed.len()).map_err(|_| std::io::Error::other("chunk too large"))?;
            use std::io::Write;
            stage.write_all(&len.to_le_bytes())?;
            stage.write_all(&sealed)?;
            self.chunk_index = self.chunk_index.checked_add(1).ok_or_else(|| std::io::Error::other("too many chunks"))?;
        }
        self.ram.clear();
        Ok(())
    }

    fn cleanup(&mut self, app: &LocalStorage) {
        self.ram.clear();
        if let Some(stage) = self.spool_stage.take() {
            let _ = stage.abort();
        }
        if let Some(path) = self.spool_path.take() {
            let _ = app.delete_file(&path);
        }
    }
}

pub(crate) struct EphemeralSink {
    app: Arc<LocalStorage>,
    state: Arc<Mutex<EphemeralState>>,
}

impl std::io::Write for EphemeralSink {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        let mut st = self.state.lock().map_err(|_| std::io::Error::other("ephemeral lock"))?;
        if st.aborted || st.committed { return Err(std::io::Error::other("sink closed")); }
        if st.spool_stage.is_none() && st.ram.len().saturating_add(data.len()) <= EPHEMERAL_RAM_LIMIT {
            st.ram.extend_from_slice(data);
            return Ok(data.len());
        }
        st.ram.extend_from_slice(data);
        if st.ram.len() >= EPHEMERAL_CHUNK {
            st.flush_ram_to_spool(&self.app)?;
        }
        Ok(data.len())
    }
    fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
}

impl paranoic_crypto::StreamSink for EphemeralSink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> {
        let mut st = self.state.lock().map_err(|_| paranoic_crypto::CryptoError::Io)?;
        if st.aborted { return Err(paranoic_crypto::CryptoError::Cancelled); }
        if st.spool_stage.is_some() {
            if !st.ram.is_empty() {
                st.flush_ram_to_spool(&self.app).map_err(|_| paranoic_crypto::CryptoError::Io)?;
            }
            if let Some(stage) = st.spool_stage.take() {
                stage.publish().map_err(|_| paranoic_crypto::CryptoError::Io)?;
            }
        }
        st.committed = true;
        Ok(())
    }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> {
        if let Ok(mut st) = self.state.lock() {
            st.aborted = true;
            st.cleanup(&self.app);
        }
        Ok(())
    }
}

impl EphemeralPlaintextBuffer {
    pub(crate) fn new(app: Arc<LocalStorage>) -> Result<Self> {
        let key = paranoic_crypto::SecretKey::generate().map_err(|_| BridgeError::Unavailable)?;
        let state = EphemeralState {
            key,
            ram: zeroize::Zeroizing::new(Vec::new()),
            spool_path: None,
            spool_stage: None,
            chunk_index: 0,
            committed: false,
            aborted: false,
        };
        Ok(Self { app, state: Arc::new(Mutex::new(state)) })
    }

    pub(crate) fn sink(&self) -> Box<dyn paranoic_crypto::StreamSink> {
        Box::new(EphemeralSink { app: Arc::clone(&self.app), state: Arc::clone(&self.state) })
    }

    /// Streams verified plaintext directly into `target` via the destination storage's atomic `stage`+`publish`.
    /// `check` is invoked before staging, on every chunk, and immediately before `publish`.
    pub(crate) fn publish_to(&self, core: &Core, target: &Location, mut check: impl FnMut() -> Result<()>) -> Result<()> {
        use std::io::{Read, Write};
        check()?;
        let st = self.state.lock().map_err(lock_error)?;
        if !st.committed || st.aborted { return Err(BridgeError::Unavailable); }
        let storage = core.storage(target.storage)?;
        let mut dest = storage.stage(&target.path, JobId(Uuid::new_v4()))?;
        let write_result: Result<()> = (|| {
            if let Some(spool_path) = &st.spool_path {
                let mut reader = self.app.open_read(spool_path)?;
                for idx in 0..st.chunk_index {
                    check()?;
                    let mut len_buf = [0u8; 4];
                    reader.read_exact(&mut len_buf).map_err(|_| BridgeError::Unavailable)?;
                    let sealed_len = u32::from_le_bytes(len_buf) as usize;
                    if sealed_len > EPHEMERAL_CHUNK + 128 { return Err(BridgeError::Damaged); }
                    let mut sealed = vec![0u8; sealed_len];
                    reader.read_exact(&mut sealed).map_err(|_| BridgeError::Unavailable)?;
                    let ctx = EphemeralState::chunk_ctx(idx);
                    let plain = st.key.open(&sealed, &ctx).map_err(|_| BridgeError::Damaged)?;
                    dest.write_all(&plain).map_err(|_| BridgeError::Unavailable)?;
                }
            } else {
                for chunk in st.ram.chunks(EPHEMERAL_CHUNK) {
                    check()?;
                    dest.write_all(chunk).map_err(|_| BridgeError::Unavailable)?;
                }
            }
            check()?;
            Ok(())
        })();
        match write_result {
            Ok(()) => {
                dest.publish()?;
                Ok(())
            }
            Err(err) => {
                let _ = dest.abort();
                Err(err)
            }
        }
    }
}

impl Drop for EphemeralPlaintextBuffer {
    fn drop(&mut self) {
        if let Ok(mut st) = self.state.lock() {
            st.cleanup(&self.app);
        }
    }
}
