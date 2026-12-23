//! Shared helpers for the core tests. Every test lives in `tests/`.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};

use paranoic_app::{App, Job, JobPhase, Place, PlatformKeys, Spot, StartConfig};
use paranoic_bridge::{HostBytes, RecordSealer};

pub mod fuzz;

/// The repository root (two levels above this crate).
pub fn repo() -> PathBuf { PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..") }

/// A binary built by the core workspace (`cargo build` in `core/`), or the path set in `var`.
pub fn core_binary(var: &str, name: &str) -> PathBuf {
    std::env::var(var).map(PathBuf::from).unwrap_or_else(|_| repo().join("core/target/debug").join(name))
}

/// A fresh private directory, removed on drop.
pub struct Temp(pub PathBuf);
impl Temp {
    pub fn new(tag: &str) -> Self {
        let p = std::env::temp_dir().join(format!("paranoic-{tag}-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&p).unwrap();
        #[cfg(unix)] { use std::os::unix::fs::PermissionsExt; std::fs::set_permissions(&p, std::fs::Permissions::from_mode(0o700)).unwrap(); }
        Self(p)
    }
    pub fn path(&self) -> &Path { &self.0 }
}
impl Drop for Temp { fn drop(&mut self) { let _ = std::fs::remove_dir_all(&self.0); } }

/// Device sealer for tests. Like Keystore AES-GCM or the desktop sealer it authenticates what it
/// opens: a changed byte fails. Stream from BLAKE3 XOF, tag from keyed BLAKE3 (test only).
pub struct TestSealer { key: [u8; 32] }
impl TestSealer {
    pub fn new(seed: u8) -> Arc<Self> { Arc::new(Self { key: [seed; 32] }) }
    fn stream(&self, nonce: &[u8], len: usize) -> Vec<u8> {
        let mut h = blake3::Hasher::new_keyed(&self.key); h.update(b"stream"); h.update(nonce);
        let mut out = vec![0; len]; h.finalize_xof().fill(&mut out); out
    }
    fn tag(&self, nonce: &[u8], body: &[u8]) -> [u8; 32] {
        let mut h = blake3::Hasher::new_keyed(&self.key); h.update(b"tag"); h.update(nonce); h.update(body);
        *h.finalize().as_bytes()
    }
}
impl RecordSealer for TestSealer {
    fn available(&self) -> bool { true }
    fn seal(&self, data: Vec<u8>) -> HostBytes {
        let nonce = *uuid::Uuid::new_v4().as_bytes();
        let body: Vec<u8> = data.iter().zip(self.stream(&nonce, data.len())).map(|(a, b)| a ^ b).collect();
        let tag = self.tag(&nonce, &body);
        HostBytes { error: 0, data: [nonce.as_slice(), &body, &tag].concat() }
    }
    fn open(&self, data: Vec<u8>) -> HostBytes {
        if data.len() < 48 { return HostBytes { error: 1, data: Vec::new() }; }
        let (nonce, rest) = data.split_at(16);
        let (body, tag) = rest.split_at(rest.len() - 32);
        if self.tag(nonce, body) != tag { return HostBytes { error: 1, data: Vec::new() }; }
        HostBytes { error: 0, data: body.iter().zip(self.stream(nonce, body.len())).map(|(a, b)| a ^ b).collect() }
    }
    fn established(&self) -> bool { true }
}

/// A running app on temporary folders: private state, the app's own place, and one ordinary folder
/// ("Docs") attached as a place, as a user would on a desktop.
pub struct TestApp {
    pub app: Arc<App>,
    pub docs: Place,
    pub docs_dir: PathBuf,
    pub state_dir: PathBuf,
    pub workspace_dir: PathBuf,
    _temp: Temp,
}
impl TestApp {
    pub fn new() -> Self { Self::with_keys(|| PlatformKeys { sealer: Some(TestSealer::new(0x42)), ..Default::default() }) }
    pub fn without_device_key() -> Self { Self::with_keys(PlatformKeys::default) }
    pub fn with_keys(keys: impl FnOnce() -> PlatformKeys) -> Self {
        let temp = Temp::new("app");
        let (state, workspace, docs) = (temp.0.join("state"), temp.0.join("own"), temp.0.join("docs"));
        std::fs::create_dir_all(&docs).unwrap();
        let worker = core_binary("PARANOIC_PDF_WORKER", "paranoic-pdf-worker");
        let pdfium = std::env::var("PARANOIC_PDFIUM").unwrap_or_default();
        let app = App::start_with(StartConfig { state_root: state.display().to_string(), workspace_root: workspace.display().to_string(),
            pdfium_library: pdfium, pdf_worker: worker.display().to_string() }, keys()).unwrap();
        let place = app.attach_folder(docs.display().to_string()).unwrap();
        Self { app, docs: place, docs_dir: docs, state_dir: state, workspace_dir: workspace, _temp: temp }
    }
    /// A spot in the attached "Docs" folder.
    pub fn at(&self, path: &str) -> Spot { Spot { place_id: self.docs.id.clone(), path: path.into() } }
    /// Writes a file straight into the "Docs" folder, as another program would.
    pub fn put(&self, path: &str, data: &[u8]) {
        let full = self.docs_dir.join(path);
        if let Some(parent) = full.parent() { std::fs::create_dir_all(parent).unwrap(); }
        std::fs::write(full, data).unwrap();
    }
    pub fn read(&self, path: &str) -> Option<Vec<u8>> { std::fs::read(self.docs_dir.join(path)).ok() }
    /// Waits until a job leaves the queue and returns its final state.
    pub fn finish(&self, job: Job) -> Job {
        let deadline = Instant::now() + Duration::from_secs(60);
        loop {
            let now = self.app.job(job.id.clone()).unwrap().unwrap_or(job.clone());
            if !matches!(now.phase, JobPhase::Queued | JobPhase::Running) { return now; }
            assert!(Instant::now() < deadline, "job {} did not finish", job.id);
            std::thread::sleep(Duration::from_millis(20));
        }
    }
}

/// Every file under `dir`, recursively, with its bytes.
pub fn files_under(dir: &Path) -> Vec<(PathBuf, Vec<u8>)> {
    let mut out = Vec::new();
    let Ok(entries) = std::fs::read_dir(dir) else { return out };
    for e in entries.flatten() {
        let p = e.path();
        if p.is_dir() { out.extend(files_under(&p)); } else if let Ok(b) = std::fs::read(&p) { out.push((p, b)); }
    }
    out
}

/// True when `needle` appears anywhere in any file under `dir` (plaintext leak check).
pub fn leaks(dir: &Path, needle: &[u8]) -> Option<PathBuf> {
    files_under(dir).into_iter().find(|(_, b)| b.windows(needle.len()).any(|w| w == needle)).map(|(p, _)| p)
}

/// A running `paranoic-server` (WebDAV) on loopback, serving a temporary folder.
pub struct Server { child: std::process::Child, pub port: u16, pub root: PathBuf, _temp: Temp }
pub const SERVER_TOKEN: &str = "server-test-token-0123456789abcdefghij";
impl Server {
    pub fn start() -> Self {
        let temp = Temp::new("server");
        let root = temp.0.join("served");
        std::fs::create_dir_all(&root).unwrap();
        let port = std::net::TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap().port();
        let config = temp.0.join("config.json");
        std::fs::write(&config, serde_json::json!({ "root": root, "listen": format!("127.0.0.1:{port}"), "username": "me",
            "secure_root": true, "token_blake3": blake3::hash(SERVER_TOKEN.as_bytes()).to_hex().to_string(), "read_only": false }).to_string()).unwrap();
        let child = std::process::Command::new(core_binary("PARANOIC_SERVER", "paranoic-server")).arg("run").arg(&config)
            .stderr(std::process::Stdio::null()).spawn().expect("paranoic-server not built (cargo build -p paranoic-server in core/)");
        let until = Instant::now() + Duration::from_secs(10);
        while std::net::TcpStream::connect(("127.0.0.1", port)).is_err() {
            assert!(Instant::now() < until, "server did not start");
            std::thread::sleep(Duration::from_millis(50));
        }
        Self { child, port, root, _temp: temp }
    }
    pub fn url(&self) -> String { format!("http://127.0.0.1:{}/", self.port) }
}
impl Drop for Server { fn drop(&mut self) { let _ = self.child.kill(); let _ = self.child.wait(); } }
