//! Regression tests for deletion in the app's own memory («В приложении»):
//! failed or deduplicated deletes must never damage files on disk.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::time::Instant;

use paranoic_app::{App, JobPhase, Spot};
use paranoic_tests::{Temp, TestApp};

fn own(t: &TestApp) -> String { t.app.places().unwrap().into_iter().find(|p| !p.removable).unwrap().id }

/// Runs a delete and returns its final phase (or the error text if Core refused it at once).
fn delete(t: &TestApp, spot: Spot, recursive: bool) -> String {
    match t.app.delete(spot, recursive, App::new_request_id()) {
        Ok(job) => format!("{:?}", t.finish(job).phase),
        Err(error) => format!("refused: {error:?}"),
    }
}

#[cfg(unix)]
#[test]
fn a_folder_delete_that_does_not_go_through_leaves_the_files_intact() {
    // A folder the user deletes, which also holds a link (e.g. made by another app or a restore).
    let t = TestApp::new();
    let outside = Temp::new("audit-outside");
    std::fs::write(outside.path().join("target.txt"), b"x").unwrap();
    let dir = t.workspace_dir.join("Photos");
    std::fs::create_dir_all(&dir).unwrap();
    let photo = vec![0x5au8; 256 * 1024];
    std::fs::write(dir.join("a.jpg"), &photo).unwrap();
    std::os::unix::fs::symlink(outside.path().join("target.txt"), dir.join("link")).unwrap();

    let phase = delete(&t, Spot { place_id: own(&t), path: "Photos".into() }, true);
    if dir.exists() {
        // The delete did not go through: the user still has the folder, so its files must be as they were.
        let left: Vec<_> = std::fs::read_dir(&dir).unwrap().flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect();
        let intact = std::fs::read(dir.join("a.jpg")).ok() == Some(photo.clone());
        assert!(intact, "the folder was not deleted ({phase}), yet a.jpg was overwritten/renamed: {left:?}");
    }
}

#[test]
fn a_file_delete_refused_by_core_leaves_the_file_intact() {
    // The same request id twice: Core treats the second call as the first one (idempotent),
    // so the second file is NOT deleted. Its bytes must stay untouched.
    let t = TestApp::new();
    let id = own(&t);
    std::fs::write(t.workspace_dir.join("first.txt"), b"first").unwrap();
    let keep = b"second file: must survive a delete that did not happen".to_vec();
    std::fs::write(t.workspace_dir.join("second.txt"), &keep).unwrap();
    let request = App::new_request_id();
    let job = t.app.delete(Spot { place_id: id.clone(), path: "first.txt".into() }, false, request.clone()).unwrap();
    t.finish(job);
    let second = t.app.delete(Spot { place_id: id, path: "second.txt".into() }, false, request);
    let path = t.workspace_dir.join("second.txt");
    let phase = match second { Ok(job) => format!("{:?}", t.finish(job).phase), Err(error) => format!("refused: {error:?}") };
    assert!(path.exists(), "second file unexpectedly removed ({phase})");
    let now = std::fs::read(&path).unwrap();
    assert_eq!(now, keep, "the file was not deleted ({phase}), but its content was destroyed");
}

#[test]
#[ignore = "benchmark: run in release with --ignored --nocapture"]
fn simple_trash_move_is_a_rename() {
    use paranoic_app::{Conflict, TransferMode};
    use std::os::unix::fs::MetadataExt;
    let t = TestApp::new();
    t.put(".pfm-trash/.nomedia", b"");
    for (label, size) in [("3 MiB", 3u64 << 20), ("1 GiB", 1 << 30)] {
        let name = format!("{size}.bin");
        let f = std::fs::File::create(t.docs_dir.join(&name)).unwrap();
        f.set_len(size).unwrap();
        let inode = f.metadata().unwrap().ino();
        let started = Instant::now();
        let job = t.app.transfer(t.at(&name), t.at(".pfm-trash"), name.clone(), TransferMode::Move, Conflict::Refuse, App::new_request_id()).unwrap();
        let mut phase = job.phase;
        while matches!(phase, JobPhase::Queued | JobPhase::Running) {
            std::thread::sleep(std::time::Duration::from_millis(1));
            phase = t.app.job(job.id.clone()).unwrap().unwrap().phase;
        }
        let ms = started.elapsed().as_secs_f64() * 1000.0;
        let same = std::fs::metadata(t.docs_dir.join(".pfm-trash").join(&name)).unwrap().ino() == inode;
        eprintln!("{label}: {phase:?} in {ms:.1} ms, same inode (rename, no copy): {same}");
    }
}
