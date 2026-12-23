//! Long work outside the journal (packing, unpacking, backup, encrypting one file) stops on request and leaves
//! nothing half-done behind.

use paranoic_app::{AppError, Spot};
use paranoic_tests::{Temp, TestApp};
use std::sync::atomic::{AtomicBool, Ordering};

const PASS: &[u8] = b"strong-pass-123";
const BIG: usize = 48 << 20;

/// Presses «stop» again and again until `work` returns, so it always lands while the work runs.
fn stopped<T: Send>(t: &TestApp, work: impl FnOnce() -> Result<T, AppError> + Send) -> Result<T, AppError> {
    let done = AtomicBool::new(false);
    std::thread::scope(|scope| {
        let running = scope.spawn(|| { let r = work(); done.store(true, Ordering::SeqCst); r });
        while !done.load(Ordering::SeqCst) {
            t.app.stop_long_work();
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        running.join().expect("no panic")
    })
}

fn names(dir: &std::path::Path) -> Vec<String> {
    let mut out: Vec<String> = std::fs::read_dir(dir).expect("dir").map(|e| e.expect("entry").file_name().to_string_lossy().into_owned())
        .filter(|n| !n.starts_with('.')).collect();
    out.sort();
    out
}

#[test]
fn stopping_leaves_no_partial_result_and_the_same_work_succeeds_later() {
    let t = TestApp::new();
    let ext = Temp::new("stop-work");
    let place = t.app.attach_folder(ext.path().display().to_string()).expect("attach").id;
    let at = |path: &str| Spot { place_id: place.clone(), path: path.into() };
    // Not compressible, so every step has real work.
    let mut x = 7u64;
    let big: Vec<u8> = (0..BIG / 8).flat_map(|_| { x ^= x << 13; x ^= x >> 7; x ^= x << 17; x.to_le_bytes() }).collect();
    std::fs::write(ext.path().join("big.bin"), &big).expect("big");
    std::fs::write(t.workspace_dir.join("big.bin"), &big).expect("own big");

    // One file: the original stays even though its deletion was asked for.
    let r = stopped(&t, || t.app.file_encrypt_with_options(at("big.bin"), PASS.to_vec(), None, true, None, false));
    assert!(matches!(r, Err(AppError::Cancelled)), "{:?}", r.err());
    assert_eq!(names(ext.path()), ["big.bin"]);

    // Packing.
    let r = stopped(&t, || t.app.archive_create(vec![at("big.bin")], vec![], at(""), "a.zip".into()));
    assert!(matches!(r, Err(AppError::Cancelled)), "{:?}", r.err());
    assert_eq!(names(ext.path()), ["big.bin"]);

    // Backup.
    let r = stopped(&t, || t.app.create_internal_backup(at(""), "copy".into(), PASS.to_vec()));
    assert!(matches!(r, Err(AppError::Cancelled)), "{:?}", r.err());
    assert_eq!(names(ext.path()), ["big.bin"]);

    // Nothing stays stopped: the same work goes through afterwards.
    t.app.archive_create(vec![at("big.bin")], vec![], at(""), "a.zip".into()).expect("pack");
    let backup = t.app.create_internal_backup(at(""), "copy".into(), PASS.to_vec()).expect("backup");

    // Unpacking and restoring.
    let r = stopped(&t, || t.app.archive_extract(at("a.zip"), vec![], at(""), "out".into()));
    assert!(matches!(r, Err(AppError::Cancelled)), "{:?}", r.err());
    assert_eq!(names(ext.path()), ["a.zip", "big.bin", "copy.paranoic"]);
    std::fs::remove_file(t.workspace_dir.join("big.bin")).expect("lose it");
    let r = stopped(&t, || t.app.restore_internal_backup(at(&backup.output_name), PASS.to_vec()));
    assert!(matches!(r, Err(AppError::Cancelled)), "{:?}", r.err());
    let restored = t.app.restore_internal_backup(at(&backup.output_name), PASS.to_vec()).expect("restore");
    assert_eq!(restored.restored_files, 1);
    assert_eq!(std::fs::read(t.workspace_dir.join("big.bin")).expect("back"), big);
}
