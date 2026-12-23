//! ZIP and 7z extraction in a separate, confined OS process (register У-5).
//!
//! The archive decoders run only in the worker
//! (`paranoic-pdf-worker --sevenz` or `--zip`, the same confined binary as PDF: seccomp
//! and rlimits on Linux/Android, AppContainer + job on Windows, isolated UID
//! on Android). The
//! worker has no file access: it reads the archive by asking the application
//! for byte ranges over its stdin/stdout, and streams back the index and the
//! decoded entries. The application re-validates the index (names, sizes,
//! limits), enforces every entry's declared size while writing to its private
//! staging, and publishes only a complete, verified extraction. A crash, a
//! hang (no message within the deadline) or any protocol violation kills the
//! worker and discards the staging.
//!
//! Protocol (all integers little endian).
//! App → worker: config `u64 length, u32 entries, u64 entry_bytes, u64 total_bytes,
//! u64 directory_bytes, u32 depth, u64 ratio, u32 password_len, password`; read reply
//! `u32 n, n bytes`; command `u8` (1 extract, 2 verify ZIP password, 0 quit).
//! Worker → app: `u8 tag, u32 len, payload`: 1 READ(u64 offset, u32 len),
//! 2 INDEX(entries), 3 BEGIN(u32 index), 4 DATA(bytes ≤ 64 KiB), 5 END,
//! 6 DONE, 7 ERROR(u8: 1 invalid, 2 limit, 3 password required, 4 wrong password).
//! INDEX entry: `u8 flags (bit 0 folder, bit 1 encrypted, bit 2 ZipCrypto), u64 bytes, u64 compressed, u32 name_len, name`.
use std::{cell::RefCell, io::{Read, Seek, SeekFrom, Write}, path::Path, rc::Rc, sync::{mpsc, Arc, atomic::{AtomicBool, Ordering}}, time::{Duration, Instant}};
use crate::worker_process::{WorkerHost, WorkerProcess};
use paranoic_core::{ResourcePath, Storage};
use zeroize::Zeroizing;
use crate::{ArchiveEntry, ArchiveLimits, CodecLimits, CoreError, ErrorCode, PreparedExtraction, Result, SevenZipService, ZipService};

const READ_MAX: u32 = 1 << 20;
const DATA_MAX: usize = 64 * 1024;
const MESSAGE_MAX: u32 = 64 << 20;
/// No message from the worker for this long = hung; it is killed.
const DEADLINE: Duration = Duration::from_secs(60);

fn unavailable() -> CoreError { CoreError::new(ErrorCode::Unsupported, "archive worker is unavailable") }
fn protocol() -> CoreError { CoreError::new(ErrorCode::InvalidInput, "archive worker protocol violation") }
fn invalid() -> CoreError { CoreError::new(ErrorCode::InvalidInput, "archive codec or layout rejected") }
fn large() -> CoreError { CoreError::new(ErrorCode::LimitExceeded, "archive codec limit exceeded") }
/// Worker error code → error (the worker cannot send messages, only codes).
fn worker_error(code: u8) -> CoreError {
    match code { 2 => large(), 3 => crate::archive::password_required(), 4 => crate::archive::wrong_password(), _ => invalid() }
}
fn error_code(error: &CoreError) -> u8 {
    if error.code == ErrorCode::LimitExceeded { 2 }
    else if crate::is_password_required(error) { 3 }
    else if crate::is_wrong_password(error) { 4 }
    else { 1 }
}

// ------------------------------------------------------------------ worker side

struct Channel<I, O> { input: I, output: O }
impl<I: Read, O: Write> Channel<I, O> {
    fn send(&mut self, tag: u8, payload: &[u8]) -> std::io::Result<()> {
        self.output.write_all(&[tag])?;
        self.output.write_all(&(payload.len() as u32).to_le_bytes())?;
        self.output.write_all(payload)?;
        self.output.flush()
    }
}

/// The archive as seen by the worker: ranges fetched from the application.
struct Remote<I, O> { channel: Rc<RefCell<Channel<I, O>>>, length: u64, position: u64 }
impl<I: Read, O: Write> Read for Remote<I, O> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let want = (buf.len() as u64).min(self.length.saturating_sub(self.position)).min(u64::from(READ_MAX)) as u32;
        if want == 0 { return Ok(0); }
        let mut channel = self.channel.borrow_mut();
        let mut request = self.position.to_le_bytes().to_vec(); request.extend_from_slice(&want.to_le_bytes());
        channel.send(1, &request)?;
        let mut n = [0u8; 4]; channel.input.read_exact(&mut n)?;
        let n = u32::from_le_bytes(n);
        if n == 0 || n > want { return Err(std::io::Error::other("bad read reply")); }
        channel.input.read_exact(&mut buf[..n as usize])?;
        self.position += u64::from(n);
        Ok(n as usize)
    }
}
impl<I, O> Seek for Remote<I, O> {
    fn seek(&mut self, pos: SeekFrom) -> std::io::Result<u64> {
        let next = match pos {
            SeekFrom::Start(p) => Some(p),
            SeekFrom::End(d) => self.length.checked_add_signed(d),
            SeekFrom::Current(d) => self.position.checked_add_signed(d),
        }.ok_or_else(|| std::io::Error::other("seek out of range"))?;
        self.position = next;
        Ok(next)
    }
}

fn read_u32(input: &mut impl Read) -> std::io::Result<u32> { let mut b = [0u8; 4]; input.read_exact(&mut b)?; Ok(u32::from_le_bytes(b)) }
fn read_u64(input: &mut impl Read) -> std::io::Result<u64> { let mut b = [0u8; 8]; input.read_exact(&mut b)?; Ok(u64::from_le_bytes(b)) }

/// Worker main loop (call after the process confined itself). Not for app use.
#[doc(hidden)]
pub fn serve_worker(input: impl Read, output: impl Write) { serve(input, output, false); }

/// ZIP mode of the same range and stream protocol.
#[doc(hidden)]
pub fn serve_zip_worker(input: impl Read, output: impl Write) { serve(input, output, true); }

fn serve<I: Read, O: Write>(mut input: I, output: O, zip: bool) {
    let Ok(config) = (|| -> std::io::Result<_> {
        let length = read_u64(&mut input)?;
        let entries = read_u32(&mut input)? as usize;
        let (entry_bytes, total_bytes, directory_bytes) = (read_u64(&mut input)?, read_u64(&mut input)?, read_u64(&mut input)?);
        let depth = read_u32(&mut input)? as usize;
        let ratio = read_u64(&mut input)?;
        let password_len = read_u32(&mut input)?;
        if password_len > 4096 { return Err(std::io::Error::other("password too long")); }
        let mut password = Zeroizing::new(vec![0u8; password_len as usize]);
        input.read_exact(&mut password)?;
        Ok((length, entries, entry_bytes, total_bytes, directory_bytes, depth, ratio, password))
    })() else { return };
    let (length, entries, entry_bytes, total_bytes, directory_bytes, depth, ratio, password) = config;
    let channel = Rc::new(RefCell::new(Channel { input, output }));
    let finish = |tag: u8, data: &[u8]| {
        // Android closes both pipes on process exit. Wait until the host has
        // received the terminal frame and stopped this worker.
        if send_frame(&channel, tag, data).is_ok() { let _ = command(&channel); }
    };
    let fail = |code: u8| finish(7, &[code]);
    let code = error_code;
    let limits = CodecLimits { archive: ArchiveLimits { archive_bytes: length.max(32), entries, entry_bytes, total_bytes, directory_bytes,
        ratio, depth }, pending_files: CodecLimits::default().pending_files };
    let password = match std::str::from_utf8(&password) {
        Ok("") => None,
        Ok(p) => Some(Zeroizing::new(p.to_owned())),
        Err(_) => { fail(1); return; }
    };
    let remote = Remote { channel: Rc::clone(&channel), length, position: 0 };
    if zip {
        let mut service = match ZipService::open(remote, limits.archive, || Ok(())) {
            Ok(service) => service,
            Err(error) => { fail(code(&error)); return; }
        };
        if send_index(&channel, service.entries()).is_err() { return; }
        let mut verified = false;
        loop {
            match command(&channel) {
                Some(2) if !verified => {
                    if let Err(error) = service.check_password(password.as_ref()) { fail(code(&error)); return; }
                    verified = true;
                    if channel.borrow_mut().send(6, &[]).is_err() { return; }
                }
                Some(1) => break,
                _ => return,
            }
        }
        let result = (|| {
            if !verified { service.check_password(password.as_ref())?; }
            // ZIP verifies CRC/AES after the callback returns. Delay END until
            // that succeeds, before sending the next BEGIN or final DONE.
            let mut end_pending = false;
            service.for_each_verified(password.as_ref(), |position, _, stream| {
                if end_pending { send_frame(&channel, 5, &[])?; }
                send_entry(&channel, position, stream)?;
                end_pending = true;
                Ok(())
            })?;
            if end_pending { send_frame(&channel, 5, &[])?; }
            Ok(())
        })();
        match result { Ok(()) => finish(6, &[]), Err(error) => fail(code(&error)) }
    } else {
        let mut service = match SevenZipService::open(remote, limits, password, || Ok(())) {
            Ok(service) => service,
            Err(error) => { fail(code(&error)); return; }
        };
        if send_index(&channel, service.entries()).is_err() || command(&channel) != Some(1) { return; }
        let result = service.for_each(|position, stream| {
            send_entry(&channel, position, stream)?;
            send_frame(&channel, 5, &[])
        });
        match result { Ok(()) => finish(6, &[]), Err(error) => fail(code(&error)) }
    }
}

fn send_index<I: Read, O: Write>(channel: &RefCell<Channel<I, O>>, entries: &[ArchiveEntry]) -> std::io::Result<()> {
    let mut index = Zeroizing::new(Vec::new());
    for entry in entries {
        let name = entry.path.as_str().as_bytes();
        index.push(u8::from(entry.directory) | (u8::from(entry.encrypted) << 1) | (u8::from(entry.weak_encryption) << 2));
        index.extend_from_slice(&entry.bytes.to_le_bytes());
        index.extend_from_slice(&entry.compressed_bytes.to_le_bytes());
        index.extend_from_slice(&(name.len() as u32).to_le_bytes());
        index.extend_from_slice(name);
    }
    channel.borrow_mut().send(2, &index)
}

fn command<I: Read, O: Write>(channel: &RefCell<Channel<I, O>>) -> Option<u8> {
    let mut command = [0u8; 1];
    channel.borrow_mut().input.read_exact(&mut command).ok()?;
    Some(command[0])
}

fn send_frame<I: Read, O: Write>(channel: &RefCell<Channel<I, O>>, tag: u8, data: &[u8]) -> Result<()> {
    channel.borrow_mut().send(tag, data).map_err(|_| CoreError::new(ErrorCode::Io, "archive worker pipe closed"))
}

fn send_entry<I: Read, O: Write>(channel: &RefCell<Channel<I, O>>, position: usize, stream: &mut dyn Read) -> Result<()> {
    send_frame(channel, 3, &(position as u32).to_le_bytes())?;
    let mut buffer = Zeroizing::new(vec![0u8; DATA_MAX]);
    loop {
        let n = stream.read(&mut buffer).map_err(|_| invalid())?;
        if n == 0 { return Ok(()); }
        send_frame(channel, 4, &buffer[..n])?;
    }
}

// ------------------------------------------------------------- application side

enum Message { Read(u64, u32), Index(Vec<u8>), Begin(u32), Data(Vec<u8>), End, Done, Error(u8) }

struct Session<R> { child: WorkerProcess, requests: mpsc::SyncSender<Zeroizing<Vec<u8>>>, messages: mpsc::Receiver<Option<(u8, Vec<u8>)>>,
    source: R, length: u64, dead: bool, cancelled: Arc<AtomicBool>, until: Instant,
    read_requests: u64, remaining_read_bytes: u64 }
impl<R: Read + Seek> Session<R> {
    fn check(&mut self) -> Result<()> {
        if self.cancelled.load(Ordering::Acquire) {
            self.kill(); return Err(CoreError::new(ErrorCode::Cancelled, "archive worker cancelled"));
        }
        if Instant::now() >= self.until { self.kill(); return Err(large()); }
        if self.dead { return Err(unavailable()); }
        Ok(())
    }
    fn kill(&mut self) { self.dead = true; let _ = self.child.kill(); let _ = self.child.wait(); }
    fn send(&mut self, message: Zeroizing<Vec<u8>>) -> Result<()> {
        let deadline = (Instant::now() + DEADLINE).min(self.until);
        let mut pending = Some(message);
        while let Some(message) = pending.take() {
            self.check()?;
            match self.requests.try_send(message) {
                Ok(()) => {}
                Err(mpsc::TrySendError::Full(m)) if std::time::Instant::now() < deadline => { std::thread::sleep(Duration::from_millis(2)); pending = Some(m); }
                Err(_) => { self.kill(); return Err(unavailable()); }
            }
        }
        Ok(())
    }
    /// Next message other than READ; READ requests are answered here.
    fn next(&mut self) -> Result<Message> {
        // READ frames cannot extend the wait for the next meaningful frame.
        let deadline = (Instant::now() + DEADLINE).min(self.until);
        loop {
            self.check()?;
            let remaining = deadline.saturating_duration_since(Instant::now());
            if remaining.is_zero() { self.kill(); return Err(unavailable()); }
            let (tag, payload) = match self.messages.recv_timeout(remaining.min(Duration::from_millis(100))) {
                Ok(Some(m)) => m,
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
                _ => { self.kill(); return Err(unavailable()); }
            };
            let message = match (tag, payload.len()) {
                (1, 12) => Message::Read(u64::from_le_bytes(payload[..8].try_into().map_err(|_| protocol())?),
                    u32::from_le_bytes(payload[8..].try_into().map_err(|_| protocol())?)),
                (2, _) => Message::Index(payload),
                (3, 4) => Message::Begin(u32::from_le_bytes(payload[..4].try_into().map_err(|_| protocol())?)),
                (4, n) if (1..=DATA_MAX).contains(&n) => Message::Data(payload),
                (5, 0) => Message::End,
                (6, 0) => Message::Done,
                (7, 1) => Message::Error(payload[0]),
                _ => { self.kill(); return Err(protocol()); }
            };
            let Message::Read(offset, len) = message else { return Ok(message) };
            if len == 0 || len > READ_MAX || offset.checked_add(u64::from(len)).is_none_or(|end| end > self.length) { self.kill(); return Err(protocol()); }
            if self.read_requests >= 1_000_000 || u64::from(len) > self.remaining_read_bytes {
                self.kill(); return Err(large());
            }
            self.read_requests += 1;
            self.remaining_read_bytes -= u64::from(len);
            let mut reply = Zeroizing::new(vec![0u8; 4 + len as usize]);
            self.source.seek(SeekFrom::Start(offset)).map_err(CoreError::io)?;
            self.source.read_exact(&mut reply[4..]).map_err(CoreError::io)?;
            self.check()?;
            reply[..4].copy_from_slice(&len.to_le_bytes());
            self.send(reply)?;
        }
    }
}
impl<R> Drop for Session<R> { fn drop(&mut self) { let _ = self.child.kill(); let _ = self.child.wait(); } }

/// One decoded entry as a stream of DATA messages up to END.
struct EntryStream<'s, R> { session: &'s mut Session<R>, buffer: Vec<u8>, at: usize, ended: bool, failure: Option<CoreError> }

struct VerifiedEntry<'a, 's, R> { stream: &'a mut EntryStream<'s, R>, left: u64 }
impl<R: Read + Seek> Read for VerifiedEntry<'_, '_, R> {
    fn read(&mut self, out: &mut [u8]) -> std::io::Result<usize> {
        let want = self.left.min(out.len() as u64) as usize;
        if want == 0 { return Ok(0); }
        let count = self.stream.read(&mut out[..want])?;
        self.left -= count as u64;
        if count == 0 || (self.left == 0 && self.stream.read(&mut [0u8; 1])? != 0) {
            self.stream.failure = Some(invalid());
            return Err(std::io::Error::other("archive entry length differs from index"));
        }
        Ok(count)
    }
}
impl<R: Read + Seek> Read for EntryStream<'_, R> {
    fn read(&mut self, out: &mut [u8]) -> std::io::Result<usize> {
        while self.at == self.buffer.len() {
            if self.ended { return Ok(0); }
            match self.session.next() {
                Ok(Message::Data(d)) => { self.buffer = d; self.at = 0; }
                Ok(Message::End) => { self.ended = true; return Ok(0); }
                Ok(Message::Error(c)) => { self.failure = Some(worker_error(c)); return Err(std::io::Error::other("worker error")); }
                Ok(_) => { self.session.kill(); self.failure = Some(protocol()); return Err(std::io::Error::other("protocol")); }
                Err(e) => { self.failure = Some(e); return Err(std::io::Error::other("worker")); }
            }
        }
        let n = out.len().min(self.buffer.len() - self.at);
        out[..n].copy_from_slice(&self.buffer[self.at..self.at + n]);
        self.at += n;
        Ok(n)
    }
}

/// Archive opened through the confined worker.
pub struct IsolatedArchive<R: Read + Seek> { session: Session<R>, entries: Vec<ArchiveEntry>, limits: CodecLimits, zip_needs_password_check: bool, _budget: crate::budget::BudgetLease }
pub type IsolatedSevenZip<R> = IsolatedArchive<R>;

impl<R: Read + Seek> IsolatedArchive<R> {
    /// `worker`: absolute path of `paranoic-pdf-worker` shipped with the app.
    pub fn open(source: R, limits: CodecLimits, password: Option<Zeroizing<String>>, worker: &Path,
        check: impl FnMut() -> Result<()>) -> Result<Self> {
        Self::open_cancellable(source, limits, password, worker, Arc::new(AtomicBool::new(false)), check)
    }
    pub fn open_cancellable(source: R, limits: CodecLimits, password: Option<Zeroizing<String>>, worker: &Path,
        cancelled: Arc<AtomicBool>, check: impl FnMut() -> Result<()>) -> Result<Self> {
        Self::open_with_host(source, limits, password, worker, cancelled, None, check)
    }
    pub fn open_with_host(source: R, limits: CodecLimits, password: Option<Zeroizing<String>>, worker: &Path,
        cancelled: Arc<AtomicBool>, host: Option<Arc<dyn WorkerHost>>, check: impl FnMut() -> Result<()>) -> Result<Self> {
        Self::open_archive(source, limits, password, worker, cancelled, host, false, check)
    }
    pub fn open_zip_with_host(source: R, limits: ArchiveLimits, password: Option<Zeroizing<String>>, worker: &Path,
        cancelled: Arc<AtomicBool>, host: Option<Arc<dyn WorkerHost>>, check: impl FnMut() -> Result<()>) -> Result<Self> {
        Self::open_archive(source, CodecLimits { archive: limits, ..CodecLimits::default() }, password, worker, cancelled, host, true, check)
    }
    #[allow(clippy::too_many_arguments)] // shared transport for ZIP and 7z
    fn open_archive(mut source: R, limits: CodecLimits, password: Option<Zeroizing<String>>, worker: &Path,
        cancelled: Arc<AtomicBool>, host: Option<Arc<dyn WorkerHost>>, zip: bool, mut check: impl FnMut() -> Result<()>) -> Result<Self> {
        limits.archive.validate()?; check()?;
        if cancelled.load(Ordering::Acquire) { return Err(CoreError::new(ErrorCode::Cancelled, "archive worker cancelled")); }
        if !worker.is_absolute() { return Err(unavailable()); }
        let length = source.seek(SeekFrom::End(0)).map_err(CoreError::io)?;
        if length > limits.archive.archive_bytes { return Err(large()); }
        if zip && length < 22 { return Err(invalid()); }
        if !zip && length < 32 { return Err(large()); }
        if password.as_ref().is_some_and(|p| p.len() > 4096) { return Err(invalid()); }
        let budget_bytes = if zip {
            limits.archive.directory_bytes.saturating_add(16 << 20)
        } else {
            64 << 20
        };
        let budget = crate::budget::DocumentResourceBudget::global()
            .acquire(crate::budget::DocumentOpKind::Archive, budget_bytes)?;
        let mut child = if zip { WorkerProcess::spawn_zip(worker, host)? } else { WorkerProcess::spawn(worker, None, host)? };
        let (Some(mut stdin), Some(mut stdout)) = (child.stdin.take(), child.stdout.take()) else { let _ = child.kill(); let _ = child.wait(); return Err(unavailable()); };
        let (sender, messages) = mpsc::sync_channel(1);
        let (requests, outgoing) = mpsc::sync_channel::<Zeroizing<Vec<u8>>>(1);
        let index_limit = (limits.archive.directory_bytes + limits.archive.entries as u64 * 21).min(u64::from(MESSAGE_MAX)) as u32;
        std::thread::Builder::new().name("paranoic-archive-request".into()).spawn(move || {
            for message in outgoing { if stdin.write_all(&message).and_then(|_| stdin.flush()).is_err() { return; } }
        }).map_err(|_| { let _ = child.kill(); unavailable() })?;
        std::thread::Builder::new().name("paranoic-archive-reply".into()).spawn(move || loop {
            let mut head = [0u8; 5];
            if stdout.read_exact(&mut head).is_err() { let _ = sender.send(None); return; }
            let len = u32::from_le_bytes([head[1], head[2], head[3], head[4]]);
            // The frame type bounds its length before anything is allocated; only the
            // index may use the large limit.
            let limit = match head[0] { 1 => 12, 2 => index_limit, 3 => 4, 4 => DATA_MAX as u32, 5 | 6 => 0, 7 => 1, _ => { let _ = sender.send(None); return; } };
            if len > limit { let _ = sender.send(None); return; }
            let mut payload = vec![0u8; len as usize];
            if stdout.read_exact(&mut payload).is_err() || sender.send(Some((head[0], payload))).is_err() { return; }
        }).map_err(|_| { let _ = child.kill(); unavailable() })?;
        let mut session = Session { child, requests, messages, source, length, dead: false, cancelled,
            until: Instant::now() + Duration::from_secs(1800), read_requests: 0,
            remaining_read_bytes: length.saturating_mul(8).saturating_add(64 << 20) };
        let a = limits.archive;
        let mut config = Zeroizing::new(Vec::new());
        config.extend_from_slice(&length.to_le_bytes());
        config.extend_from_slice(&(a.entries as u32).to_le_bytes());
        for v in [a.entry_bytes, a.total_bytes, a.directory_bytes] { config.extend_from_slice(&v.to_le_bytes()); }
        config.extend_from_slice(&(a.depth as u32).to_le_bytes());
        config.extend_from_slice(&a.ratio.to_le_bytes());
        let secret = password.as_ref().map(|p| p.as_bytes()).unwrap_or_default();
        config.extend_from_slice(&(secret.len() as u32).to_le_bytes()); config.extend_from_slice(secret);
        session.send(config)?;
        check()?;
        let raw = match session.next()? {
            Message::Index(raw) => raw,
            Message::Error(c) => return Err(worker_error(c)),
            _ => { session.kill(); return Err(protocol()); }
        };
        // Re-validate in the application: names, kinds, sizes and totals.
        let mut entries = Vec::new();
        let mut at = 0usize;
        while at < raw.len() {
            if entries.len() >= limits.archive.entries || raw.len() - at < 21 { session.kill(); return Err(protocol()); }
            let flags = raw[at];
            let (directory, encrypted, weak) = (flags & 1 != 0, flags & 2 != 0, flags & 4 != 0);
            if flags & !0b111 != 0 || (directory && encrypted) || (weak && !(zip && encrypted)) {
                session.kill(); return Err(protocol());
            }
            let field = |i: usize| raw.get(i..i + 8).and_then(|b| b.try_into().ok()).map(u64::from_le_bytes);
            let (Some(bytes), Some(compressed)) = (field(at + 1), field(at + 9)) else { session.kill(); return Err(protocol()) };
            let name_len = u32::from_le_bytes(raw[at + 17..at + 21].try_into().map_err(|_| protocol())?) as usize;
            let end = (at + 21).checked_add(name_len).ok_or_else(protocol)?;
            let Some(name) = raw.get(at + 21..end) else { session.kill(); return Err(protocol()) };
            if zip && (compressed > length || bytes > compressed.max(1).saturating_mul(a.ratio)) {
                session.kill(); return Err(protocol());
            }
            let name = std::str::from_utf8(name).map_err(|_| invalid())?;
            entries.push(ArchiveEntry { path: ResourcePath::parse(name)?, directory, bytes, compressed_bytes: compressed, encrypted, weak_encryption: weak });
            at = end;
            check()?;
        }
        let entries = crate::other_archives::index(entries, limits)?;
        let total: u64 = entries.iter().map(|entry| entry.bytes).sum();
        if total > length.max(1).saturating_mul(a.ratio) { return Err(large()); }
        let zip_needs_password_check = zip && crate::any_encrypted(&entries);
        Ok(Self { session, entries, limits, zip_needs_password_check, _budget: budget })
    }
    pub fn entries(&self) -> &[ArchiveEntry] { &self.entries }

    /// Validate the ZIP password before the caller creates a destination.
    pub fn check_password(&mut self) -> Result<()> {
        if !self.zip_needs_password_check { return Ok(()); }
        self.session.send(Zeroizing::new(vec![2]))?;
        match self.session.next()? {
            Message::Done => { self.zip_needs_password_check = false; Ok(()) }
            Message::Error(code) => Err(worker_error(code)),
            _ => { self.session.kill(); Err(protocol()) }
        }
    }

    /// Plan 4.7: every file entry as a stream of exactly its declared size,
    /// decoded in the confined worker — nothing is written here (the caller
    /// encrypts straight into a vault). Folders are skipped. A password
    /// problem or damage stops the walk with the same errors as extraction.
    pub fn for_each_file(mut self, mut f: impl FnMut(&ArchiveEntry, &mut dyn Read) -> Result<()>) -> Result<()> {
        let outcome = (|| -> Result<()> {
            self.session.send(Zeroizing::new(vec![1u8]))?;
            let mut seen = vec![false; self.entries.len()];
            loop {
                match self.session.next()? {
                    Message::Begin(index) => {
                        let index = index as usize;
                        if seen.get(index).copied() != Some(false) { self.session.kill(); return Err(protocol()); }
                        seen[index] = true;
                        let entry = self.entries[index].clone();
                        let mut stream = EntryStream { session: &mut self.session, buffer: Vec::new(), at: 0, ended: false, failure: None };
                        // The worker sends END only after the decoder verified the entry's
                        // CRC/AES at its end. An empty entry waits for that END before the
                        // callback can publish it.
                        if !entry.directory && entry.bytes == 0 {
                            let mut probe = [0u8; 1];
                            match stream.read(&mut probe) {
                                Ok(0) => {}
                                Ok(_) => { self.session.kill(); return Err(invalid()); }
                                Err(_) => return Err(stream.failure.take().unwrap_or_else(protocol)),
                            }
                        }
                        let given = if entry.directory { Ok(()) } else {
                            let mut exact = VerifiedEntry { stream: &mut stream, left: entry.bytes };
                            let result = f(&entry, &mut exact);
                            if result.is_ok() && exact.left != 0 { Err(invalid()) } else { result }
                        };
                        if let Some(failure) = stream.failure.take() { return Err(failure); }
                        given?;
                        // Nothing may follow the declared size: END must come now.
                        let mut rest = [0u8; 1];
                        if stream.read(&mut rest).map_err(|_| stream.failure.take().unwrap_or_else(protocol))? != 0 { self.session.kill(); return Err(invalid()); }
                    }
                    Message::Done if seen.iter().all(|s| *s) => return Ok(()),
                    Message::Error(c) => return Err(worker_error(c)),
                    _ => { self.session.kill(); return Err(protocol()); }
                }
            }
        })();
        self.session.kill();
        outcome
    }
    pub fn prepare_extraction(self, spool: &dyn Storage, spool_root: &ResourcePath,
        check: impl FnMut(u64) -> Result<()>) -> Result<PreparedExtraction> {
        self.prepare_extraction_filtered(spool, spool_root, None, check)
    }
    /// Extract either the full archive (`selected == None`) or only matching entries (`selected == Some(...)`).
    /// Unselected entries are drained from the isolated worker stream without writing to disk.
    pub fn prepare_extraction_filtered(mut self, spool: &dyn Storage, spool_root: &ResourcePath,
        selected: Option<&std::collections::BTreeSet<String>>, mut check: impl FnMut(u64) -> Result<()>) -> Result<PreparedExtraction> {
        self.check_password()?;
        crate::extraction::spool_ready(spool, spool_root)?;
        let mut record = crate::extraction::Recorder::default();
        let result = self.extract_into(spool, spool_root, selected, &mut check, &mut record);
        self.session.kill();
        crate::extraction::finish(spool, spool_root, record, result)
    }
    fn extract_into(&mut self, spool: &dyn Storage, root: &ResourcePath,
        selected: Option<&std::collections::BTreeSet<String>>, check: &mut impl FnMut(u64) -> Result<()>,
        record: &mut crate::extraction::Recorder) -> Result<u64> {
        check(0)?;
        let wanted: Vec<ArchiveEntry> = match selected {
            Some(set) => {
                let list: Vec<ArchiveEntry> = self.entries.iter().filter(|e| set.contains(e.path.as_str())).cloned().collect();
                if list.is_empty() { return Err(invalid()); }
                list
            }
            None => self.entries.clone(),
        };
        let mut destination = crate::other_archives::Destination::private(spool, root, &wanted, self.limits.pending_files, record)?;
        let mut drain_buf = Zeroizing::new(vec![0u8; 32768]);
        let outcome = (|| -> Result<()> {
            self.session.send(Zeroizing::new(vec![1u8]))?;
            let mut seen = vec![false; self.entries.len()];
            loop {
                match self.session.next()? {
                    Message::Begin(index) => {
                        let index = index as usize;
                        if seen.get(index).copied() != Some(false) { self.session.kill(); return Err(protocol()); }
                        seen[index] = true;
                        let entry = self.entries[index].clone();
                        let mut stream = EntryStream { session: &mut self.session, buffer: Vec::new(), at: 0, ended: false, failure: None };
                        let keep = selected.is_none_or(|set| set.contains(entry.path.as_str()));
                        if keep {
                            let pushed = destination.push(&entry, &mut stream, check);
                            if let Some(failure) = stream.failure.take() { return Err(failure); }
                            pushed?;
                            // Directories carry no data: END must follow at once.
                            let mut rest = [0u8; 1];
                            if stream.read(&mut rest).map_err(|_| stream.failure.take().unwrap_or_else(protocol))? != 0 { self.session.kill(); return Err(protocol()); }
                        } else {
                            loop {
                                match stream.read(&mut drain_buf) {
                                    Ok(0) => break,
                                    Ok(_) => {}
                                    Err(_) => return Err(stream.failure.take().unwrap_or_else(protocol)),
                                }
                            }
                            if let Some(failure) = stream.failure.take() { return Err(failure); }
                        }
                    }
                    Message::Done if seen.iter().all(|s| *s) => return Ok(()),
                    Message::Error(c) => return Err(worker_error(c)),
                    _ => { self.session.kill(); return Err(protocol()); }
                }
            }
        })();
        match outcome {
            Ok(()) => destination.publish(check),
            Err(error) => { destination.abort()?; Err(error) }
        }
    }
}

