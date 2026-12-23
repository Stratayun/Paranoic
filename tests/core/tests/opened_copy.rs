//! The hidden folder for files opened from other apps: usable, and never part of an internal backup.
#![cfg(target_os = "linux")]
#![allow(clippy::unwrap_used, clippy::expect_used)]
use paranoic_app::{App, Conflict, JobPhase, Spot, StartConfig, TransferMode};
use std::{fs, time::Duration};
use uuid::Uuid;

const HIDDEN: &str = ".pfm-opened";

#[test]
fn an_opened_copy_is_taken_in_and_stays_out_of_the_backup() {
    let root = std::env::temp_dir().join(format!("pfm-opened-{}", Uuid::new_v4()));
    for dir in ["state", "workspace", "drive"] { fs::create_dir_all(root.join(dir)).unwrap(); }
    let app = App::start(StartConfig {
        state_root: root.join("state").to_string_lossy().into_owned(),
        workspace_root: root.join("workspace").to_string_lossy().into_owned(),
        pdfium_library: String::new(), pdf_worker: String::new(),
    }).unwrap();
    let own = app.places().unwrap().into_iter().find(|p| !p.removable).unwrap().id;
    let drive = app.attach_folder(root.join("drive").to_string_lossy().into_owned()).unwrap().id;
    let at = |place: &str, path: &str| Spot { place_id: place.into(), path: path.into() };

    let done = |mut job: paranoic_app::Job| {
        for _ in 0..500 {
            if !matches!(job.phase, JobPhase::Queued | JobPhase::Running) { break; }
            std::thread::sleep(Duration::from_millis(10));
            job = app.job(job.id.clone()).unwrap().unwrap_or(job);
        }
        assert_eq!(job.phase, JobPhase::Done);
    };
    let names = |path: &str| app.list(at(&own, path)).unwrap().entries.into_iter().map(|e| e.at.path).collect::<Vec<_>>();
    done(app.create_folder(at(&own, ""), HIDDEN.into(), App::new_request_id()).unwrap());
    let staged = root.join("staged.tmp");
    // Taking a file in uses up the staged one.
    let take = |folder: &str, name: &str| {
        fs::write(&staged, b"plain words").unwrap();
        app.import_incoming_file(staged.to_string_lossy().into_owned(), at(&own, folder), name.into()).unwrap()
    };
    assert_eq!(take(HIDDEN, "note.txt"), "note.txt", "the core answers with the free name");
    assert_eq!(names(HIDDEN), [format!("{HIDDEN}/note.txt")]);
    assert_eq!(names(""), [HIDDEN], "the screen looks for the folder here");

    // «Сохранить»: out of the hidden folder; «Вернуться»: the copy goes.
    done(app.transfer(at(&own, &format!("{HIDDEN}/note.txt")), at(&own, ""), "kept.txt".into(), TransferMode::Move, Conflict::Refuse, App::new_request_id()).unwrap());
    take(HIDDEN, "gone.txt");
    done(app.delete(at(&own, &format!("{HIDDEN}/gone.txt")), false, App::new_request_id()).unwrap());
    assert!(names(HIDDEN).is_empty());
    take(HIDDEN, "open.txt");

    let backup = app.create_internal_backup(at(&drive, ""), "copy.paranoic".into(), b"Zq7-vault+Mirage-91!xkT".to_vec()).unwrap();
    assert_eq!(backup.files_count, 1);
    let _ = fs::remove_dir_all(root);
}
