//! Opening the app must not get slower as the history of operations grows (every record is a key store call).
#![allow(clippy::unwrap_used)]
use paranoic_app::*;
use paranoic_bridge::{HostBytes, RecordSealer};
use paranoic_tests::*;
use std::{sync::{Arc, atomic::{AtomicUsize, Ordering::SeqCst}}, time::{Duration, Instant}};

struct Counting { inner: Arc<TestSealer>, opens: AtomicUsize }
impl RecordSealer for Counting {
    fn available(&self) -> bool { true }
    fn seal(&self, data: Vec<u8>) -> HostBytes { self.inner.seal(data) }
    fn open(&self, data: Vec<u8>) -> HostBytes { self.opens.fetch_add(1, SeqCst); self.inner.open(data) }
    fn established(&self) -> bool { true }
}

#[test]
fn start_does_not_read_the_whole_history() {
    let root = std::env::temp_dir().join(format!("paranoic-start-cost-{}", std::process::id()));
    std::fs::create_dir_all(root.join("docs")).unwrap();
    let config = || StartConfig { state_root: root.join("state").display().to_string(), workspace_root: root.join("own").display().to_string(),
        pdfium_library: String::new(), pdf_worker: String::new() };
    let first = App::start_with(config(), PlatformKeys { sealer: Some(TestSealer::new(0x42)), ..Default::default() }).unwrap();
    let docs = first.attach_folder(root.join("docs").display().to_string()).unwrap().id;
    for i in 0..60 {
        let job = first.create_folder(Spot { place_id: docs.clone(), path: String::new() }, format!("d{i}"), App::new_request_id()).unwrap();
        while matches!(first.job(job.id.clone()).unwrap().unwrap().phase, JobPhase::Queued | JobPhase::Running) { std::thread::sleep(Duration::from_millis(2)); }
    }
    drop(first);
    let sealer = Arc::new(Counting { inner: TestSealer::new(0x42), opens: AtomicUsize::new(0) });
    // The first app lets go of its journal a moment after the drop.
    let deadline = Instant::now() + Duration::from_secs(10);
    let second = loop {
        sealer.opens.store(0, SeqCst);
        match App::start_with(config(), PlatformKeys { sealer: Some(sealer.clone()), ..Default::default() }) {
            Ok(app) => break app,
            Err(error) => { assert!(Instant::now() < deadline, "second start: {error:?}"); std::thread::sleep(Duration::from_millis(50)); }
        }
    };
    let opens = sealer.opens.load(SeqCst);
    assert!(opens <= 8, "the start asked the key store {opens} times for 60 finished operations");
    // The history itself is still there, and is read only once.
    assert!(second.jobs().unwrap().len() >= 60);
    let once = sealer.opens.load(SeqCst);
    assert!(second.jobs().unwrap().len() >= 60);
    assert_eq!(sealer.opens.load(SeqCst), once);
    drop(second);
    let _ = std::fs::remove_dir_all(root);
}
