//! Platform-confined worker transport. Protocol callers retain their existing
//! message limits/deadlines; Android must provide an isolated-service host.
use std::{io::{self, Read, Write}, path::Path, sync::{Arc, atomic::{AtomicBool, Ordering}}};
use crate::{CoreError, ErrorCode, Result};

/// Android host: 1 PDF, 2 7z, 3 Office, 4 ZIP, 5 image, 6 metadata (7, text recognition, is started by the
/// Android side itself, see `ocr_worker`). Carries only bounded bytes, never document paths,
/// grants, journal handles or keys. `stop` must revoke both pipe directions.
pub trait WorkerHost: Send + Sync {
    fn start(&self, kind: u8) -> Result<u64>;
    fn read(&self, id: u64, size: u32) -> Result<Vec<u8>>;
    fn write(&self, id: u64, data: Vec<u8>) -> Result<()>;
    fn stop(&self, id: u64);
}
fn unavailable() -> CoreError { CoreError::new(ErrorCode::Unsupported, "isolated document worker unavailable") }

enum Backend {
    #[cfg(not(any(windows, target_os = "android")))] Native(std::process::Child),
    #[cfg(windows)] Windows(paranoic_windows::SandboxedWorker),
    Host(Arc<HostControl>),
}
struct HostControl { host: Arc<dyn WorkerHost>, id: u64, stopped: AtomicBool }
impl HostControl {
    fn stop(&self) { if !self.stopped.swap(true, Ordering::AcqRel) { self.host.stop(self.id); } }
    fn check(&self) -> io::Result<()> {
        if self.stopped.load(Ordering::Acquire) { Err(io::Error::new(io::ErrorKind::BrokenPipe, "worker stopped")) } else { Ok(()) }
    }
}
struct HostRead(Arc<HostControl>);
impl Read for HostRead {
    fn read(&mut self, output: &mut [u8]) -> io::Result<usize> {
        self.0.check()?;
        if output.is_empty() { return Ok(0); }
        let count = output.len().min(1 << 20);
        let data = zeroize::Zeroizing::new(self.0.host.read(self.0.id, count as u32).map_err(|_| io::Error::other("worker read failed"))?);
        self.0.check()?;
        if data.len() > count { return Err(io::Error::new(io::ErrorKind::InvalidData, "oversized worker reply")); }
        output[..data.len()].copy_from_slice(&data);
        Ok(data.len())
    }
}
struct HostWrite(Arc<HostControl>);
impl Write for HostWrite {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.0.check()?;
        let count = bytes.len().min(1 << 20);
        self.0.host.write(self.0.id, bytes[..count].to_vec()).map_err(|_| io::Error::other("worker write failed"))?;
        self.0.check()?; Ok(count)
    }
    fn flush(&mut self) -> io::Result<()> { self.0.check() }
}

pub struct WorkerProcess {
    backend: Backend,
    pub stdin: Option<Box<dyn Write + Send>>,
    pub stdout: Option<Box<dyn Read + Send>>,
}
#[derive(Clone, Copy)]
#[repr(u8)]
enum Kind { Pdf = 1, SevenZip = 2, Office = 3, Zip = 4, Image = 5, Metadata = 6 }

impl WorkerProcess {
    pub fn spawn(worker: &Path, pdfium: Option<&Path>, host: Option<Arc<dyn WorkerHost>>) -> Result<Self> {
        let kind = if pdfium.is_some() { Kind::Pdf } else { Kind::SevenZip };
        Self::spawn_kind(worker, pdfium, kind, host)
    }
    pub fn spawn_office(worker: &Path, host: Option<Arc<dyn WorkerHost>>) -> Result<Self> {
        Self::spawn_kind(worker, None, Kind::Office, host)
    }
    pub(crate) fn spawn_zip(worker: &Path, host: Option<Arc<dyn WorkerHost>>) -> Result<Self> {
        Self::spawn_kind(worker, None, Kind::Zip, host)
    }
    pub(crate) fn spawn_image(worker: &Path, host: Option<Arc<dyn WorkerHost>>) -> Result<Self> {
        Self::spawn_kind(worker, None, Kind::Image, host)
    }
    pub(crate) fn spawn_metadata(worker: &Path, host: Option<Arc<dyn WorkerHost>>) -> Result<Self> {
        Self::spawn_kind(worker, None, Kind::Metadata, host)
    }
    fn spawn_kind(worker: &Path, pdfium: Option<&Path>, kind: Kind, host: Option<Arc<dyn WorkerHost>>) -> Result<Self> {
        if !worker.is_absolute() || pdfium.is_some_and(|p| !p.is_absolute()) { return Err(unavailable()); }
        if let Some(host) = host {
            if !cfg!(target_os = "android") { return Err(unavailable()); }
            let id = host.start(kind as u8)?;
            if id == 0 { return Err(unavailable()); }
            let control = Arc::new(HostControl { host, id, stopped: AtomicBool::new(false) });
            return Ok(Self { backend: Backend::Host(Arc::clone(&control)),
                stdin: Some(Box::new(HostWrite(Arc::clone(&control)))), stdout: Some(Box::new(HostRead(control))) });
        }
        // Never run a same-UID executable as an Android fallback.
        #[cfg(target_os = "android")]
        { Err(unavailable()) }
        #[cfg(not(target_os = "android"))]
        let args = {
            let mut args = vec![std::ffi::OsStr::new(match kind {
                Kind::Pdf => "--pdfium", Kind::SevenZip => "--sevenz", Kind::Office => "--office",
                Kind::Zip => "--zip", Kind::Image => "--image", Kind::Metadata => "--metadata",
            })];
            if let Some(library) = pdfium { args.push(library.as_os_str()); }
            args
        };
        #[cfg(windows)]
        {
            let mut child = paranoic_windows::spawn_document_worker(worker, &args).map_err(|_| unavailable())?;
            let stdin = child.stdin.take().map(|p| Box::new(p) as Box<dyn Write + Send>);
            let stdout = child.stdout.take().map(|p| Box::new(p) as Box<dyn Read + Send>);
            Ok(Self { backend: Backend::Windows(child), stdin, stdout })
        }
        #[cfg(not(any(windows, target_os = "android")))]
        {
            use std::process::{Command, Stdio};
            let mut command = Command::new(worker);
            command.args(args).env_clear().stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null());
            if let Some(dir) = worker.parent() { command.current_dir(dir); }
            let mut child = command.spawn().map_err(|_| unavailable())?;
            let stdin = child.stdin.take().map(|p| Box::new(p) as Box<dyn Write + Send>);
            let stdout = child.stdout.take().map(|p| Box::new(p) as Box<dyn Read + Send>);
            Ok(Self { backend: Backend::Native(child), stdin, stdout })
        }
    }
    pub fn kill(&mut self) -> io::Result<()> {
        match &mut self.backend {
            #[cfg(not(any(windows, target_os = "android")))] Backend::Native(c) => c.kill(),
            #[cfg(windows)] Backend::Windows(c) => c.kill(),
            Backend::Host(c) => { c.stop(); Ok(()) },
        }
    }
    pub fn wait(&mut self) -> io::Result<()> {
        match &mut self.backend {
            #[cfg(not(any(windows, target_os = "android")))] Backend::Native(c) => c.wait().map(|_| ()),
            #[cfg(windows)] Backend::Windows(c) => c.wait(),
            Backend::Host(_) => Ok(()),
        }
    }
}
impl Drop for WorkerProcess { fn drop(&mut self) { let _ = self.kill(); let _ = self.wait(); } }
