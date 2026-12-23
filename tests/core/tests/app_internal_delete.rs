//! Integration tests for internal-memory deletion («В приложении»):
//! - Immediate cleanup of app-side traces (`recent_files` and `file_labels`)
//! - Strict refusal to follow symlinks pointing outside `workspace_root`
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use paranoic_app::{App, JobPhase, Spot};
use paranoic_tests::{Temp, TestApp};

fn wait_delete(app: &App, spot: Spot, recursive: bool) {
    let req = App::new_request_id();
    let job = app.delete(spot, recursive, req).unwrap();
    if job.phase == JobPhase::Done {
        return;
    }
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(10);
    while std::time::Instant::now() < deadline {
        if let Some(j) = app.job(job.id.clone()).unwrap() {
            if j.phase == JobPhase::Done {
                return;
            }
            assert_ne!(j.phase, JobPhase::Failed, "delete job failed: {j:?}");
        }
        std::thread::sleep(std::time::Duration::from_millis(20));
    }
    panic!("delete job timed out");
}

#[test]
fn internal_delete_clears_recent_and_labels() {
    let t = TestApp::new();
    let own_id = t.app.places().unwrap().into_iter().find(|p| !p.removable).unwrap().id;

    // 1. Single file inside internal memory with recent + label traces.
    let note_path = t.workspace_dir.join("secret-note.txt");
    std::fs::write(&note_path, b"sensitive internal note payload 12345").unwrap();
    let note_spot = Spot { place_id: own_id.clone(), path: "secret-note.txt".into() };
    t.app.remember_file(note_spot.clone()).unwrap();
    t.app.set_file_labels(note_spot.clone(), vec!["Избранное".into(), "Личное".into()]).unwrap();
    assert_eq!(t.app.file_labels(note_spot.clone()).unwrap().len(), 2);

    wait_delete(&t.app, note_spot.clone(), false);
    assert!(!note_path.exists());
    assert!(t.app.file_labels(note_spot.clone()).unwrap().is_empty());
    assert!(t.app.recent_files().unwrap().iter().all(|e| e.at != note_spot));

    // 2. Recursive folder inside internal memory with nested file traces.
    let folder = t.workspace_dir.join("Scans/2026");
    std::fs::create_dir_all(&folder).unwrap();
    let scan_path = folder.join("passport.pdf");
    std::fs::write(&scan_path, vec![0x42u8; 4096]).unwrap();
    let scan_spot = Spot { place_id: own_id.clone(), path: "Scans/2026/passport.pdf".into() };
    t.app.remember_file(scan_spot.clone()).unwrap();
    t.app.set_file_labels(scan_spot.clone(), vec!["Документы".into()]).unwrap();

    let root_folder_spot = Spot { place_id: own_id.clone(), path: "Scans".into() };
    wait_delete(&t.app, root_folder_spot, true);
    assert!(!t.workspace_dir.join("Scans").exists());
    assert!(t.app.file_labels(scan_spot.clone()).unwrap().is_empty());
    assert!(t.app.recent_files().unwrap().iter().all(|e| e.at != scan_spot));
}

#[cfg(unix)]
#[test]
fn internal_delete_never_follows_symlink_outside_workspace() {
    use std::os::unix::fs::symlink;

    let t = TestApp::new();
    let own_id = t.app.places().unwrap().into_iter().find(|p| !p.removable).unwrap().id;
    let outside = Temp::new("outside-target");
    let victim = outside.path().join("do-not-touch.txt");
    let original = b"outside data must stay untouched";
    std::fs::write(&victim, original).unwrap();

    let dir = t.workspace_dir.join("WithLink");
    std::fs::create_dir_all(&dir).unwrap();
    let link = dir.join("escape.txt");
    symlink(&victim, &link).unwrap();

    // Even if recursive delete removes the directory or fails on symlink, the external target
    // MUST remain completely intact.
    let _ = t.app.delete(Spot { place_id: own_id, path: "WithLink".into() }, true, App::new_request_id());
    std::thread::sleep(std::time::Duration::from_millis(100));
    assert_eq!(std::fs::read(&victim).unwrap(), original);
}
