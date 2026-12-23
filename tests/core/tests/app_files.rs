//! Files through the application layer (`paranoic-app`): place boundaries, no silent overwrite,
//! the trash, text versions, and that private state never holds names in the clear.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
use paranoic_app::*;
use paranoic_tests::*;

#[test] fn local_path_refuses_every_way_out_of_the_place() {
    let t = TestApp::new();
    t.put("a/note.txt", b"x");
    assert!(t.app.local_path(t.at("a/note.txt")).unwrap().ends_with("a/note.txt"));
    for bad in ["..", "../outside", "a/../../outside", "/etc/passwd", "a\\..\\b", ".", "a/./note.txt"] {
        assert!(t.app.local_path(t.at(bad)).is_err(), "path {bad:?} accepted");
    }
    assert!(t.app.local_path(t.at("missing.txt")).is_err(), "a missing file got a path");
}

/// A link inside the place that points outside must never become a way out: the core opens nothing
/// through it, and the path handed to other programs must not lead there either.
#[cfg(unix)]
#[test]
fn a_link_pointing_outside_the_place_leads_nowhere() {
    let t = TestApp::new();
    let outside = Temp::new("outside");
    std::fs::write(outside.0.join("secret.txt"), b"outside secret").unwrap();
    std::os::unix::fs::symlink(outside.0.join("secret.txt"), t.docs_dir.join("link.txt")).unwrap();
    std::os::unix::fs::symlink(&outside.0, t.docs_dir.join("linkdir")).unwrap();
    assert!(t.app.stream_open(t.at("link.txt")).is_err(), "the core read a file through a link out of the place");
    assert!(t.app.list(t.at("linkdir")).is_err(), "the core listed a folder through a link out of the place");
    assert!(t.app.stream_open(t.at("linkdir/secret.txt")).is_err(), "the core read through a linked folder");
    assert!(t.app.local_path(t.at("link.txt")).is_err(), "a path through a link out of the place was handed out");
    assert!(t.app.local_path(t.at("linkdir/secret.txt")).is_err(), "a path through a linked folder was handed out");
    // What stays allowed: the place itself, its own files and folders, and a link that points inside it.
    t.put("inside/photo.jpg", b"jpeg");
    std::os::unix::fs::symlink(t.docs_dir.join("inside/photo.jpg"), t.docs_dir.join("shortcut.jpg")).unwrap();
    for ok in ["", "inside", "inside/photo.jpg", "shortcut.jpg"] {
        assert!(t.app.local_path(t.at(ok)).is_ok(), "{ok:?} inside the place was refused");
    }
    assert!(t.app.local_path(t.at("missing.jpg")).is_err());
    // The media scan (gallery) lists real photos only, never links.
    std::os::unix::fs::symlink(outside.0.join("secret.txt"), t.docs_dir.join("away.jpg")).unwrap();
    let media: Vec<String> = t.app.media_scan(t.docs.id.clone(), 100).unwrap().into_iter().map(|e| e.at.path).collect();
    assert!(media.contains(&"inside/photo.jpg".to_owned()), "a real photo is missing from the media scan: {media:?}");
    assert!(!media.iter().any(|p| p == "away.jpg" || p == "shortcut.jpg"), "a link reached the gallery: {media:?}");
}

#[test] fn copy_move_and_rename_never_replace_silently() {
    let t = TestApp::new();
    t.put("src.txt", b"new");
    t.put("dst/src.txt", b"old");
    let id = App::new_request_id;
    let job = t.finish(t.app.transfer(t.at("src.txt"), t.at("dst"), "src.txt".into(), TransferMode::Copy, Conflict::Refuse, id()).unwrap());
    assert_ne!(job.phase, JobPhase::Done, "copy onto an existing name reported success");
    assert_eq!(t.read("dst/src.txt").unwrap(), b"old", "copy replaced an existing file");
    let job = t.finish(t.app.transfer(t.at("src.txt"), t.at("dst"), "src.txt".into(), TransferMode::Move, Conflict::Refuse, id()).unwrap());
    assert_ne!(job.phase, JobPhase::Done);
    assert_eq!(t.read("src.txt").unwrap(), b"new", "a refused move lost the source");
    assert_eq!(t.read("dst/src.txt").unwrap(), b"old");
    let job = t.finish(t.app.transfer(t.at("src.txt"), t.at("dst"), "src.txt".into(), TransferMode::Copy, Conflict::KeepBoth, id()).unwrap());
    assert_eq!(job.phase, JobPhase::Done);
    assert_eq!(t.read("dst/src.txt").unwrap(), b"old", "keep-both replaced the existing file");
    let names: Vec<String> = t.app.list(t.at("dst")).unwrap().entries.into_iter().map(|e| e.name).collect();
    assert_eq!(names.len(), 2, "keep-both did not create a second file: {names:?}");
    t.put("other.txt", b"other");
    let renamed = t.app.rename(t.at("other.txt"), "src.txt".into(), id());
    if let Ok(job) = renamed { assert_ne!(t.finish(job).phase, JobPhase::Done, "rename onto an existing name succeeded"); }
    assert_eq!(t.read("src.txt").unwrap(), b"new", "rename replaced an existing file");
    assert_eq!(t.read("other.txt").unwrap(), b"other");
}

#[test] fn text_saves_only_over_the_version_it_opened() {
    let t = TestApp::new();
    t.put("n.md", b"first");
    let opened = t.app.text_open(t.at("n.md")).unwrap();
    assert_eq!(opened.text, "first");
    t.put("n.md", b"changed by another program");
    assert!(t.app.text_save(t.at("n.md"), opened.version.clone(), "mine".into()).is_err(), "saved over a newer version");
    assert_eq!(t.read("n.md").unwrap(), b"changed by another program");
    assert!(t.app.text_save_as(t.at(""), "n.md".into(), "mine".into()).is_err(), "save-as replaced an existing file");
    let fresh = t.app.text_open(t.at("n.md")).unwrap();
    t.app.text_save(t.at("n.md"), fresh.version, "mine".into()).unwrap();
    assert_eq!(t.read("n.md").unwrap(), b"mine");
}

/// Recent files and labels are private: neither file names nor label words appear in the clear
/// anywhere in the app's state.
#[test] fn recent_files_and_labels_are_sealed_on_disk() {
    let t = TestApp::new();
    t.put("ZebraPassportScan.pdf", b"%PDF-1.4 sample");
    t.app.remember_file(t.at("ZebraPassportScan.pdf")).unwrap();
    t.app.set_file_labels(t.at("ZebraPassportScan.pdf"), vec!["QuokkaLabel".into()]).unwrap();
    assert_eq!(t.app.labelled_files("QuokkaLabel".into()).unwrap().len(), 1);
    assert!(t.app.recent_files().unwrap().iter().any(|e| e.name == "ZebraPassportScan.pdf"));
    for needle in [b"ZebraPassportScan".as_slice(), b"QuokkaLabel"] {
        assert_eq!(leaks(&t.state_dir, needle), None, "{} in the clear in the app state", String::from_utf8_lossy(needle));
    }
    // Labels follow a rename.
    let job = t.finish(t.app.rename(t.at("ZebraPassportScan.pdf"), "Renamed.pdf".into(), App::new_request_id()).unwrap());
    assert_eq!(job.phase, JobPhase::Done);
    // Labels move when the finished job is published (the event thread polls every 250 ms).
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    let names = loop {
        let names: Vec<String> = t.app.labelled_files("QuokkaLabel".into()).unwrap().into_iter().map(|e| e.name).collect();
        if !names.is_empty() || std::time::Instant::now() > deadline { break names; }
        std::thread::sleep(std::time::Duration::from_millis(50));
    };
    assert_eq!(names, ["Renamed.pdf"], "label lost on rename");
}

/// File operations go through the journal; the journal is sealed with the device key, so the
/// names of the files a user copies are not readable from the state folder.
#[test] fn the_journal_does_not_keep_file_names_in_the_clear() {
    let t = TestApp::new();
    t.put("OkapiContract.docx", b"PK..");
    let job = t.finish(t.app.transfer(t.at("OkapiContract.docx"), t.at(""), "OkapiCopy.docx".into(), TransferMode::Copy,
        Conflict::Refuse, App::new_request_id()).unwrap());
    assert_eq!(job.phase, JobPhase::Done);
    for needle in [b"OkapiContract".as_slice(), b"OkapiCopy"] {
        assert_eq!(leaks(&t.state_dir, needle), None, "{} in the clear in the journal", String::from_utf8_lossy(needle));
    }
}
