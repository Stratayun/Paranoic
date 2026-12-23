//! Transfer between the owner's devices by QR code. The protocol and its crypto
//! live in `paranoic-transfer`; here: reading sources through Core, and storing received files
//! through a private spool and a Core job (CopyExpected: size and BLAKE3 checked, never replaces).
use crate::*;
use paranoic_documents::IncomingVerdict;
use paranoic_transfer as pt;
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::OnceLock;

/// QR side waits at most this long for the other device.
const OFFER_LIFETIME: Duration = Duration::from_secs(10 * 60);
/// Maximum time to wait for the receiver to confirm an incoming manifest or file warning (fits within IDLE_TIMEOUT).
const CONFIRM_TIMEOUT: Duration = Duration::from_secs(60);
/// Maximum total bytes accepted in a single QR receive session.
const RECEIVE_SESSION_LIMIT: u64 = if cfg!(target_os = "android") { 4 << 30 } else { pt::MAX_SESSION_BYTES };
const MAX_TASKS: usize = 8;

#[derive(Clone)]
pub struct NativeTransferOffer { pub id: String, pub payload: String, pub qr_size: u32, pub qr: Vec<u8> }
/// What a scanned code asks of this device: `we_receive` (the QR side sends) or we send.
#[derive(Clone)]
pub struct NativeTransferCode { pub we_receive: bool, pub hosts: Vec<String> }

/// One normalized entry of an incoming transfer manifest.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NativeTransferManifestItem {
    pub name: String,
    pub size: u64,
}

/// Paginated slice of the full incoming transfer manifest stored in Rust.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NativeTransferManifestPage {
    pub items: Vec<NativeTransferManifestItem>,
    pub total: u32,
    pub offset: u32,
    pub digest: String,
}

/// Incoming file held in private staging awaiting an explicit allow/decline decision from the owner
/// because the unified incoming security filter marked it `warning` or `uninspectable`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NativeTransferFileWarning {
    pub file_name: String,
    pub verdict: String,
    pub issues: Vec<String>,
}

/// `outcome`: 0 in progress, 1 completed, 2 partial (some files saved before interruption),
/// 3 cancelled (0 saved), 4 failed (0 saved).
pub const OUTCOME_IN_PROGRESS: u8 = 0;
pub const OUTCOME_COMPLETED: u8 = 1;
pub const OUTCOME_PARTIAL: u8 = 2;
pub const OUTCOME_CANCELLED: u8 = 3;
pub const OUTCOME_FAILED: u8 = 4;

/// `phase`: 1 waiting for the other device, 2 transferring, 3 done, 4 failed, 5 cancelled,
/// 6 awaiting user confirmation of incoming manifest,
/// 7 awaiting user decision on a `warning` / `uninspectable` incoming file.
/// `error`: 0 none, 1 authentication, 2 timeout, 3 declined, 4 integrity, 5 network, 6 storage,
/// 7 limits, 8 invalid code.
#[derive(Clone)]
pub struct NativeTransferStatus {
    pub phase: u8,
    pub outcome: u8,
    pub files_done: u32,
    pub files_total: u32,
    pub bytes_done: u64,
    pub bytes_total: u64,
    pub current: String,
    pub stored: Vec<String>,
    pub error: u8,
    pub manifest_digest: String,
    pub pending_warning: Option<NativeTransferFileWarning>,
}

#[derive(Default)]
struct StoredManifest {
    digest: String,
    items: Vec<NativeTransferManifestItem>,
}

/// `decision`: 0 pending, 1 accepted by user, 2 declined by user.
/// `file_decision`: 0 pending, 1 allow current warning file, 2 decline current warning file.
struct Task {
    status: Arc<Mutex<NativeTransferStatus>>,
    cancel: Arc<AtomicBool>,
    decision: Arc<AtomicU8>,
    file_decision: Arc<AtomicU8>,
    manifest: Arc<Mutex<StoredManifest>>,
}
fn tasks() -> &'static Mutex<HashMap<String, Task>> { static T: OnceLock<Mutex<HashMap<String, Task>>> = OnceLock::new(); T.get_or_init(Default::default) }

fn error_code(error: &pt::Error) -> u8 {
    match error {
        pt::Error::Authentication => 1, pt::Error::Timeout => 2, pt::Error::Declined => 3, pt::Error::Integrity => 4,
        pt::Error::Io(_) => 5, pt::Error::Store(_) => 6, pt::Error::Limit => 7, pt::Error::InvalidCode => 8,
        pt::Error::Cancelled => 0,
    }
}

/// What this device does in the session.
enum Role { Send(Vec<Location>), Receive(Location) }

struct Reader(Box<dyn ReadHandle>);
impl Read for Reader { fn read(&mut self, buffer: &mut [u8]) -> std::io::Result<usize> { self.0.read(buffer) } }

/// Received file → private spool → unified incoming security filter → Core job into the chosen folder.
/// A taken name gets " (2)" etc.; that is a new request after a clean refusal, never a retry of an unknown outcome.
struct CoreSink<'a> {
    runtime: &'a NativeRuntime,
    target: Location,
    status: &'a Mutex<NativeTransferStatus>,
    cancel: &'a AtomicBool,
    file_decision: &'a AtomicU8,
    spool: Option<spool::PublicationSpool<'a>>,
    staged: Option<Box<dyn paranoic_core::StagedWrite>>,
    name: String,
}

impl pt::Sink for CoreSink<'_> {
    fn begin(&mut self, file: &pt::FileInfo) -> std::result::Result<(), String> {
        let spool_need = crate::archives::file_space(file.size);
        crate::archives::require_space(self.runtime.app.as_ref(), &ResourcePath::root(), spool_need)
            .map_err(|e| e.message)?;
        let spool = spool::PublicationSpool::new(self.runtime).map_err(|_| "spool".to_owned())?;
        self.staged = Some(self.runtime.app.stage(spool.path(), JobId(Uuid::new_v4())).map_err(|e| e.message)?);
        self.spool = Some(spool);
        self.name = file.name.clone();
        Ok(())
    }
    fn write(&mut self, data: &[u8]) -> std::result::Result<(), String> {
        use std::io::Write;
        self.staged.as_mut().ok_or("closed")?.write_all(data).map_err(|e| e.kind().to_string())
    }
    fn finish(&mut self, size: u64, blake3: &[u8; 32]) -> std::result::Result<String, String> {
        let staged = self.staged.take().ok_or("closed")?;
        staged.publish().map_err(|e| e.message)?;
        let mut spool = self.spool.take().ok_or("closed")?;
        // Unified incoming file policy across Share and QR transfer.
        // Inspect the received spool before publishing:
        // - `blocked` is rejected immediately and spool is deleted;
        // - `warning` / `uninspectable` pauses in phase 7 for explicit owner confirmation;
        // - `ok` publishes directly.
        let spool_fs_path = self.runtime.workspace_root.join(spool.path().as_str());
        let report = paranoic_documents::incoming::inspect_incoming_file_with_limit(
            &self.name,
            &spool_fs_path,
            RECEIVE_SESSION_LIMIT,
        )
        .map_err(|_| "incoming inspection failed".to_owned())?;
        match report.verdict_kind() {
            IncomingVerdict::Blocked => {
                crate::diagnostics::note(
                    "Transfer",
                    &format!("blocked unsafe incoming file: {}", report.issues.join(",")),
                );
                drop(spool); // Removes private spool immediately; never touches destination.
                return Err("blocked unsafe incoming file".to_owned());
            }
            IncomingVerdict::Warning | IncomingVerdict::Uninspectable => {
                self.file_decision.store(0, Ordering::Release);
                if let Ok(mut s) = self.status.lock() {
                    s.phase = 7;
                    s.pending_warning = Some(NativeTransferFileWarning {
                        file_name: report.safe_name.clone(),
                        verdict: report.verdict.clone(),
                        issues: report.issues.clone(),
                    });
                }
                let deadline = Instant::now() + CONFIRM_TIMEOUT;
                loop {
                    if self.cancel.load(Ordering::Relaxed) {
                        if let Ok(mut s) = self.status.lock() { s.pending_warning = None; }
                        drop(spool);
                        return Err("cancelled".to_owned());
                    }
                    match self.file_decision.load(Ordering::Acquire) {
                        1 => {
                            self.file_decision.store(0, Ordering::Release);
                            if let Ok(mut s) = self.status.lock() {
                                s.pending_warning = None;
                                s.phase = 2;
                            }
                            break;
                        }
                        2 => {
                            self.file_decision.store(0, Ordering::Release);
                            if let Ok(mut s) = self.status.lock() {
                                s.pending_warning = None;
                                s.phase = 2;
                            }
                            drop(spool);
                            return Err("declined unsafe incoming file".to_owned());
                        }
                        _ => {}
                    }
                    if Instant::now() >= deadline {
                        if let Ok(mut s) = self.status.lock() { s.pending_warning = None; }
                        drop(spool);
                        return Err("warning confirmation timed out".to_owned());
                    }
                    std::thread::sleep(Duration::from_millis(50));
                }
            }
            IncomingVerdict::Ok => {}
        }
        let safe_name = report.safe_name;
        let source = spool.handoff();
        let (stem, extension) = match safe_name.rfind('.') { Some(dot) if dot > 0 => (&safe_name[..dot], &safe_name[dot..]), _ => (safe_name.as_str(), "") };
        for attempt in 1..=50 {
            let name = if attempt == 1 { safe_name.clone() } else { format!("{stem} ({attempt}){extension}") };
            let path = self.target.path.join(&name).map_err(|e| e.message)?;
            let job = self.runtime.core.submit_with_id(JobId(Uuid::new_v4()), Operation::CopyExpected {
                source: source.clone(), target: Location { storage: self.target.storage, path }, bytes: size, blake3: *blake3 })
                .map_err(|e| e.message)?;
            match features::run_wait(&self.runtime.core, job.id).and_then(|records| features::finish(records, 1)) {
                Ok(()) => {
                    spool.completed();
                    // Record each confirmed saved file immediately so interrupted
                    // sessions report an accurate partial list instead of a generic error.
                    if let Ok(mut s) = self.status.lock() {
                        s.stored.push(name.clone());
                    }
                    return Ok(name);
                }
                Err(BridgeError::Conflict) => continue,
                Err(error) => return Err(format!("{error:?}")),
            }
        }
        Err("no free name".to_owned())
    }
    fn abort(&mut self) {
        if let Some(staged) = self.staged.take() { let _ = staged.abort(); }
        self.spool = None; // not handed off: removed
    }
}

type RegisteredTask = (
    String,
    Arc<Mutex<NativeTransferStatus>>,
    Arc<AtomicBool>,
    Arc<AtomicU8>,
    Arc<AtomicU8>,
    Arc<Mutex<StoredManifest>>,
);

impl NativeRuntime {
    fn outgoing(&self, files: &[Location]) -> Result<Vec<pt::Outgoing>> {
        files.iter().map(|location| {
            let (_, name) = location.path.parent_and_name()?;
            let reader = self.core.open_read(location)?;
            let metadata = reader.metadata()?;
            if metadata.kind != EntryKind::File { return Err(BridgeError::Unsupported); }
            Ok(pt::Outgoing { name: name.to_owned(), size: metadata.bytes, reader: Box::new(Reader(reader)) })
        }).collect()
    }

    fn register_transfer(&self, waiting: bool) -> Result<RegisteredTask> {
        let mut all = tasks().lock().map_err(lock_error)?;
        all.retain(|_, task| task.status.lock().map(|s| s.phase <= 2 || s.phase == 6 || s.phase == 7).unwrap_or(false));
        if all.len() >= MAX_TASKS { return Err(BridgeError::Limit); }
        let id = Uuid::new_v4().to_string();
        let status = Arc::new(Mutex::new(NativeTransferStatus {
            phase: if waiting { 1 } else { 2 },
            outcome: OUTCOME_IN_PROGRESS,
            files_done: 0,
            files_total: 0,
            bytes_done: 0,
            bytes_total: 0,
            current: String::new(),
            stored: vec![],
            error: 0,
            manifest_digest: String::new(),
            pending_warning: None,
        }));
        let cancel = Arc::new(AtomicBool::new(false));
        let decision = Arc::new(AtomicU8::new(0));
        let file_decision = Arc::new(AtomicU8::new(0));
        let manifest = Arc::new(Mutex::new(StoredManifest::default()));
        all.insert(id.clone(), Task {
            status: status.clone(),
            cancel: cancel.clone(),
            decision: decision.clone(),
            file_decision: file_decision.clone(),
            manifest: manifest.clone(),
        });
        Ok((id, status, cancel, decision, file_decision, manifest))
    }

    /// Validates incoming manifest size budget + free space on spool & destination before asking the user.
    fn check_receive_budget(&self, target: &Location, files: &[pt::FileInfo]) -> pt::Result<u64> {
        let mut total = 0u64;
        let mut total_spaced = 0u64;
        let mut largest_spaced = 0u64;
        for f in files {
            total = total.checked_add(f.size).ok_or(pt::Error::Limit)?;
            if total > RECEIVE_SESSION_LIMIT { return Err(pt::Error::Limit); }
            let spaced = crate::archives::file_space(f.size);
            largest_spaced = largest_spaced.max(spaced);
            total_spaced = total_spaced.saturating_add(spaced);
        }
        let storage = self.core.storage(target.storage).map_err(|_| pt::Error::Store("target".into()))?;
        let spool_on_same = if target.storage == self.app.id() { largest_spaced } else { 0 };
        crate::archives::require_space(storage.as_ref(), &target.path, total_spaced.saturating_add(spool_on_same))
            .map_err(|_| pt::Error::Store("insufficient destination space".into()))?;
        crate::archives::require_space(self.app.as_ref(), &ResourcePath::root(), largest_spaced)
            .map_err(|_| pt::Error::Store("insufficient spool space".into()))?;
        Ok(total)
    }

    #[allow(clippy::too_many_arguments)]
    fn run_session(
        &self,
        mut session: pt::Session,
        role: Role,
        status: &Mutex<NativeTransferStatus>,
        cancel: &AtomicBool,
        decision: &AtomicU8,
        file_decision: &AtomicU8,
        manifest_store: &Mutex<StoredManifest>,
    ) -> pt::Result<()> {
        if let Ok(mut s) = status.lock() { s.phase = 2; }
        let mut progress = |p: pt::Progress, current: &str| if let Ok(mut s) = status.lock() {
            s.files_done = p.files_done as u32; s.files_total = p.files_total as u32;
            s.bytes_done = p.bytes_done; s.bytes_total = p.bytes_total; s.current = current.to_owned();
        };
        match role {
            Role::Send(files) => {
                let outgoing = self.outgoing(&files).map_err(|_| pt::Error::Store("source".into()))?;
                pt::send(&mut session, outgoing, &mut progress, cancel).map(|_| ())
            }
            Role::Receive(target) => {
                let target_check = target.clone();
                let mut sink = CoreSink {
                    runtime: self,
                    target,
                    status,
                    cancel,
                    file_decision,
                    spool: None,
                    staged: None,
                    name: String::new(),
                };
                let mut local_rejection: Option<pt::Error> = None;
                let mut accept = |files: &[pt::FileInfo]| -> bool {
                    let total = match self.check_receive_budget(&target_check, files) {
                        Ok(total) => total,
                        Err(err) => { local_rejection = Some(err); return false; }
                    };
                    let digest = match pt::manifest_digest(files) {
                        Ok(d) => d,
                        Err(err) => { local_rejection = Some(err); return false; }
                    };
                    let normalized: Vec<NativeTransferManifestItem> = files
                        .iter()
                        .map(|f| NativeTransferManifestItem {
                            name: paranoic_documents::sanitize_incoming_name(&f.name).0,
                            size: f.size,
                        })
                        .collect();
                    if let Ok(mut m) = manifest_store.lock() {
                        m.digest = digest.clone();
                        m.items = normalized;
                    }
                    if let Ok(mut s) = status.lock() {
                        s.phase = 6;
                        s.files_total = files.len() as u32;
                        s.bytes_total = total;
                        s.manifest_digest = digest;
                    }
                    let deadline = Instant::now() + CONFIRM_TIMEOUT;
                    loop {
                        if cancel.load(Ordering::Relaxed) {
                            local_rejection = Some(pt::Error::Cancelled);
                            return false;
                        }
                        match decision.load(Ordering::Acquire) {
                            1 => {
                                if let Ok(mut s) = status.lock() { s.phase = 2; }
                                return true;
                            }
                            2 => return false,
                            _ => {}
                        }
                        if Instant::now() >= deadline {
                            local_rejection = Some(pt::Error::Timeout);
                            return false;
                        }
                        std::thread::sleep(Duration::from_millis(50));
                    }
                };
                match pt::receive(&mut session, &mut accept, &mut sink, &mut progress, cancel) {
                    Ok(_) => Ok(()),
                    Err(pt::Error::Declined) if local_rejection.is_some() => {
                        Err(local_rejection.take().unwrap_or(pt::Error::Declined))
                    }
                    Err(pt::Error::Store(_)) if cancel.load(Ordering::Relaxed) => Err(pt::Error::Cancelled),
                    Err(err) => Err(err),
                }
            }
        }
    }

    fn conclude(status: &Mutex<NativeTransferStatus>, result: pt::Result<()>) {
        if let Ok(mut s) = status.lock() {
            s.pending_warning = None;
            let has_partial = !s.stored.is_empty();
            match result {
                Ok(()) => {
                    s.phase = 3;
                    s.outcome = OUTCOME_COMPLETED;
                }
                Err(pt::Error::Cancelled) => {
                    s.phase = 5;
                    s.outcome = if has_partial { OUTCOME_PARTIAL } else { OUTCOME_CANCELLED };
                }
                Err(error) => {
                    s.phase = 4;
                    s.error = error_code(&error);
                    s.outcome = if has_partial { OUTCOME_PARTIAL } else { OUTCOME_FAILED };
                }
            }
        }
    }

    fn role(&self, we_send: bool, files: Vec<NativeLocation>, target: Option<NativeLocation>) -> Result<Role> {
        if we_send {
            if files.is_empty() || files.len() > pt::MAX_FILES { return Err(BridgeError::Invalid); }
            let locations: Vec<Location> = files.iter().map(NativeLocation::core).collect::<Result<_>>()?;
            // Pre-check serialized manifest size (<= MAX_MANIFEST_BYTES) and file kinds
            // BEFORE opening a QR offer or connecting to the peer.
            let mut infos = Vec::with_capacity(locations.len());
            for location in &locations {
                let (_, name) = location.path.parent_and_name()?;
                let meta = self.core.metadata(location)?;
                if meta.kind != EntryKind::File { return Err(BridgeError::Unsupported); }
                infos.push(pt::FileInfo { name: name.to_owned(), size: meta.bytes });
            }
            pt::checked_manifest(&infos).map_err(|_| BridgeError::Limit)?;
            Ok(Role::Send(locations))
        } else {
            let target = target.ok_or(BridgeError::Invalid)?.core()?;
            if self.core.metadata(&target).map(|m| m.kind != EntryKind::Directory).unwrap_or(true) { return Err(BridgeError::Invalid); }
            Ok(Role::Receive(target))
        }
    }
}

impl NativeRuntime {
    /// Show a QR code: this device sends `files` (`send`) or receives into `target`. `hosts`: this
    /// device's local addresses (literal IPs). Returns at once; the session runs in the background.
    pub fn transfer_offer(self: Arc<Self>, send: bool, hosts: Vec<String>, files: Vec<NativeLocation>,
        target: Option<NativeLocation>) -> Result<NativeTransferOffer> {
        let role = self.role(send, files, target)?;
        if hosts.is_empty() || hosts.len() > 8 || hosts.iter().any(|h| h.parse::<std::net::IpAddr>().is_err()) { return Err(BridgeError::Invalid); }
        let (listener, offer) = pt::Listener::open(if send { pt::Mode::Send } else { pt::Mode::Receive }, hosts)
            .map_err(|_| BridgeError::Unavailable)?;
        let payload = offer.payload();
        let (qr_size, modules) = pt::qr_matrix(&payload).map_err(|_| BridgeError::Limit)?;
        let (id, status, cancel, decision, file_decision, manifest) = self.register_transfer(true)?;
        let runtime = self.clone();
        std::thread::Builder::new().name("paranoic-transfer".into()).spawn(move || {
            let result = listener.accept(Instant::now() + OFFER_LIFETIME, &cancel)
                .and_then(|session| runtime.run_session(session, role, &status, &cancel, &decision, &file_decision, &manifest));
            Self::conclude(&status, result);
        }).map_err(|_| BridgeError::Unavailable)?;
        Ok(NativeTransferOffer { id, payload, qr_size, qr: modules.into_iter().map(u8::from).collect() })
    }

    /// What a scanned code needs from this device. Invalid codes are refused here.
    pub fn transfer_code(&self, payload: String) -> Result<NativeTransferCode> {
        let offer = pt::Offer::parse(&payload).map_err(|_| BridgeError::Invalid)?;
        Ok(NativeTransferCode { we_receive: offer.mode == pt::Mode::Send, hosts: offer.hosts })
    }

    /// Connect to a scanned code: send `files` or receive into `target`, as the code asks.
    pub fn transfer_join(self: Arc<Self>, payload: String, files: Vec<NativeLocation>, target: Option<NativeLocation>) -> Result<String> {
        let offer = pt::Offer::parse(&payload).map_err(|_| BridgeError::Invalid)?;
        let role = self.role(offer.mode == pt::Mode::Receive, files, target)?;
        let (id, status, cancel, decision, file_decision, manifest) = self.register_transfer(false)?;
        let runtime = self.clone();
        std::thread::Builder::new().name("paranoic-transfer".into()).spawn(move || {
            let result = pt::connect(&offer, &cancel)
                .and_then(|session| runtime.run_session(session, role, &status, &cancel, &decision, &file_decision, &manifest));
            Self::conclude(&status, result);
        }).map_err(|_| BridgeError::Unavailable)?;
        Ok(id)
    }

    pub fn transfer_status(&self, id: String) -> Result<NativeTransferStatus> {
        let status = tasks().lock().map_err(lock_error)?.get(&id).ok_or(BridgeError::Invalid)?.status.clone();
        let snapshot = status.lock().map_err(lock_error)?.clone();
        Ok(snapshot)
    }

    /// Returns a page of the full normalized incoming transfer manifest held in Rust.
    pub fn transfer_manifest_page(&self, id: String, offset: u32, limit: u32) -> Result<NativeTransferManifestPage> {
        let manifest = tasks().lock().map_err(lock_error)?.get(&id).ok_or(BridgeError::Invalid)?.manifest.clone();
        let guard = manifest.lock().map_err(lock_error)?;
        let total = guard.items.len() as u32;
        let start = (offset as usize).min(guard.items.len());
        let page_limit = (limit as usize).clamp(1, 200);
        let end = start.saturating_add(page_limit).min(guard.items.len());
        Ok(NativeTransferManifestPage {
            items: guard.items[start..end].to_vec(),
            total,
            offset: start as u32,
            digest: guard.digest.clone(),
        })
    }

    /// Approves an incoming QR transfer manifest awaiting confirmation (phase 6), bound strictly
    /// to this session and its exact `manifest_digest`.
    pub fn transfer_accept(&self, id: String, manifest_digest: String) -> Result<()> {
        let (status, manifest, decision) = {
            let all = tasks().lock().map_err(lock_error)?;
            let task = all.get(&id).ok_or(BridgeError::Invalid)?;
            (task.status.clone(), task.manifest.clone(), task.decision.clone())
        };
        if status.lock().map_err(lock_error)?.phase != 6 {
            return Err(BridgeError::Changed);
        }
        let current_digest = manifest.lock().map_err(lock_error)?.digest.clone();
        if current_digest.is_empty() || (!manifest_digest.is_empty() && current_digest != manifest_digest) {
            return Err(BridgeError::Changed);
        }
        decision.store(1, Ordering::Release);
        Ok(())
    }

    /// Owner's explicit decision for a `warning` or `uninspectable` incoming QR file (phase 7).
    pub fn transfer_decide_warning(&self, id: String, allow: bool) -> Result<()> {
        let (status, file_decision) = {
            let all = tasks().lock().map_err(lock_error)?;
            let task = all.get(&id).ok_or(BridgeError::Invalid)?;
            (task.status.clone(), task.file_decision.clone())
        };
        if status.lock().map_err(lock_error)?.phase != 7 {
            return Err(BridgeError::Changed);
        }
        file_decision.store(if allow { 1 } else { 2 }, Ordering::Release);
        Ok(())
    }

    /// Stops waiting or transferring; files already stored stay, partial ones are discarded.
    /// Keeps `"accept:<id>"` compatibility for legacy callers; prefer [`Self::transfer_accept`].
    pub fn transfer_cancel(&self, id: String) {
        if let Some(real_id) = id.strip_prefix("accept:") {
            let _ = self.transfer_accept(real_id.to_owned(), String::new());
            return;
        }
        if let Ok(all) = tasks().lock() {
            if let Some(task) = all.get(&id) {
                task.decision.store(2, Ordering::Release);
                task.file_decision.store(2, Ordering::Release);
                task.cancel.store(true, Ordering::Relaxed);
            }
        }
    }

    /// A Paranoic transfer code in a grayscale camera frame, if any. The frame is not kept.
    pub fn qr_decode(&self, gray: Vec<u8>, width: u32, height: u32) -> Option<String> {
        pt::qr_decode(&gray, width as usize, height as usize)
    }

    /// A Paranoic key card (`PRNKEY1:...`) in a grayscale camera frame, if any. The frame is not kept.
    pub fn qr_decode_key(&self, gray: Vec<u8>, width: u32, height: u32) -> Option<String> {
        let candidate = pt::qr_decode_prefix(&gray, width as usize, height as usize, paranoic_formats::paranoic_key::KEY_PREFIX)?;
        paranoic_formats::paranoic_key::parse_key_text(&candidate).ok()?;
        Some(candidate)
    }
}
