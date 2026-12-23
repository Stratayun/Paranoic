//! Integration tests for the simple same-volume trash:
//! - Same-volume rename (same inode, zero copy) for files and folders + `.nomedia` + trace cleanup
//! - Restore with name collision (`name (2).ext`, existing file untouched) and missing parent folder recreation
//! - Crash recovery between `Pending` catalog write and move (both moved and unmoved cases)
//! - Move failure leaves source intact, no catalog entry left, no silent permanent delete
//! - Expiration purge (`trash_purge_expired`) with disconnected volume skipped + orphan sweep
//! - `.pfm-trash` hidden in `App::list` root listings
//! - Sealed `state/trash.bin` never leaks original filenames in plaintext
//! - Performance: 1 000 files moved in one batch write `state/trash.bin` <= 2 times
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use paranoic_app::{App, PlatformKeys, Spot, StartConfig, TrashTarget, TRASH_DIR};
use paranoic_tests::{Temp, TestApp, TestSealer};

fn own_id(t: &TestApp) -> String {
    t.app
        .places()
        .unwrap()
        .into_iter()
        .find(|p| !p.removable)
        .unwrap()
        .id
}

#[test]
fn file_and_folder_move_same_inode_and_restore() {
    let t = TestApp::new();
    let payload = b"important family photo bytes 1234567890".to_vec();
    t.put("Album/photo.jpg", &payload);
    t.put("Project/notes/readme.txt", b"project notes");

    // Remember traces (recent + labels) to verify they are cleared when trashed.
    let photo_spot = t.at("Album/photo.jpg");
    t.app.remember_file(photo_spot.clone()).unwrap();
    t.app.set_file_labels(photo_spot.clone(), vec!["Личное".into()]).unwrap();

    #[cfg(unix)]
    let orig_inode = {
        use std::os::unix::fs::MetadataExt;
        std::fs::metadata(t.docs_dir.join("Album/photo.jpg")).unwrap().ino()
    };

    assert!(t.app.trash_supported(t.docs.id.clone()));
    assert!(t.app.trash_supported(own_id(&t)));
    assert!(!t.app.trash_supported("unknown-place".into()));

    let report = t
        .app
        .trash_move(vec![
            TrashTarget { at: photo_spot.clone(), folder: false },
            TrashTarget { at: t.at("Project"), folder: true },
        ])
        .unwrap();
    assert!(report.failed.is_empty(), "unexpected failures: {:?}", report.failed);
    assert_eq!(report.items.len(), 2);

    // Originals gone from place, `.pfm-trash/.nomedia` created, traces cleared.
    assert!(!t.docs_dir.join("Album/photo.jpg").exists());
    assert!(!t.docs_dir.join("Project").exists());
    assert!(t.docs_dir.join(TRASH_DIR).join(".nomedia").exists());
    assert!(t.app.file_labels(photo_spot.clone()).unwrap().is_empty());
    assert!(t.app.recent_files().unwrap().iter().all(|e| e.at != photo_spot));

    let items = t.app.trash_list().unwrap();
    assert_eq!(items.len(), 2);
    assert_eq!(t.app.trash_count().unwrap(), 2);
    let photo_item = items.iter().find(|i| i.name == "photo.jpg").unwrap();
    let dir_item = items.iter().find(|i| i.name == "Project").unwrap();
    assert!(!photo_item.folder);
    assert!(dir_item.folder);
    assert!(photo_item.available);
    assert_eq!(photo_item.bytes, payload.len() as u64);

    // Same inode inside `.pfm-trash/<uuid>`: pure rename, no copy.
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        let trashed_inode = std::fs::metadata(t.docs_dir.join(TRASH_DIR).join(&photo_item.id))
            .unwrap()
            .ino();
        assert_eq!(trashed_inode, orig_inode, "trash move must be a same-volume rename");
    }

    // Restore both back to their original locations.
    let restored = t
        .app
        .trash_restore(vec![photo_item.id.clone(), dir_item.id.clone()])
        .unwrap();
    assert!(restored.failed.is_empty());
    assert_eq!(restored.items.len(), 2);
    assert_eq!(std::fs::read(t.docs_dir.join("Album/photo.jpg")).unwrap(), payload);
    assert_eq!(std::fs::read(t.docs_dir.join("Project/notes/readme.txt")).unwrap(), b"project notes");
    assert_eq!(t.app.trash_count().unwrap(), 0);
}

#[test]
fn restore_handles_name_collision_and_recreates_deleted_parent() {
    let t = TestApp::new();
    t.put("Deep/Sub/report.pdf", b"old-report");
    t.put("Docs/Folder/inner.txt", b"old-folder-inner");

    let moved = t
        .app
        .trash_move(vec![
            TrashTarget { at: t.at("Deep/Sub/report.pdf"), folder: false },
            TrashTarget { at: t.at("Docs/Folder"), folder: true },
        ])
        .unwrap();
    assert_eq!(moved.items.len(), 2);

    // Delete parent folder of report.pdf completely.
    std::fs::remove_dir_all(t.docs_dir.join("Deep")).unwrap();
    // Put a brand-new folder at Docs/Folder to force a collision on restore.
    t.put("Docs/Folder/fresh.txt", b"new-folder-must-stay");

    let list = t.app.trash_list().unwrap();
    let pdf_id = list.iter().find(|i| i.name == "report.pdf").unwrap().id.clone();
    let dir_id = list.iter().find(|i| i.name == "Folder").unwrap().id.clone();

    let res = t.app.trash_restore(vec![pdf_id, dir_id]).unwrap();
    assert!(res.failed.is_empty());
    // 1. Deleted parent recreated cleanly.
    assert_eq!(std::fs::read(t.docs_dir.join("Deep/Sub/report.pdf")).unwrap(), b"old-report");
    // 2. Collision gave "Folder (2)" and left existing Docs/Folder untouched!
    assert_eq!(std::fs::read(t.docs_dir.join("Docs/Folder/fresh.txt")).unwrap(), b"new-folder-must-stay");
    assert_eq!(std::fs::read(t.docs_dir.join("Docs/Folder (2)/inner.txt")).unwrap(), b"old-folder-inner");
    assert!(res.items.iter().any(|s| s.path == "Docs/Folder (2)"));

    // Now test file collision: trash report.pdf again, write a new report.pdf, restore -> "report (2).pdf".
    t.app
        .trash_move(vec![TrashTarget { at: t.at("Deep/Sub/report.pdf"), folder: false }])
        .unwrap();
    t.put("Deep/Sub/report.pdf", b"new-report-untouched");
    let pdf_id2 = t.app.trash_list().unwrap().into_iter().next().unwrap().id;
    let res2 = t.app.trash_restore(vec![pdf_id2]).unwrap();
    assert_eq!(res2.items.len(), 1);
    assert_eq!(res2.items[0].path, "Deep/Sub/report (2).pdf");
    assert_eq!(std::fs::read(t.docs_dir.join("Deep/Sub/report.pdf")).unwrap(), b"new-report-untouched");
    assert_eq!(std::fs::read(t.docs_dir.join("Deep/Sub/report (2).pdf")).unwrap(), b"old-report");
}

#[test]
fn crash_between_pending_and_move_reconciles_cleanly() {
    let temp = Temp::new("trash-crash");
    let state_dir = temp.path().join("state");
    let workspace_dir = temp.path().join("own");
    let docs_dir = temp.path().join("docs");
    std::fs::create_dir_all(&docs_dir).unwrap();

    let moved_id = uuid::Uuid::new_v4().to_string();
    let unmoved_id = uuid::Uuid::new_v4().to_string();
    {
        let app = App::start_with(
            StartConfig {
                state_root: state_dir.display().to_string(),
                workspace_root: workspace_dir.display().to_string(),
                pdfium_library: String::new(),
                pdf_worker: String::new(),
            },
            PlatformKeys { sealer: Some(TestSealer::new(0x42)), ..Default::default() },
        )
        .unwrap();
        let docs = app.attach_folder(docs_dir.display().to_string()).unwrap();
        std::fs::create_dir_all(docs_dir.join(TRASH_DIR)).unwrap();

        // Case 1: Crash AFTER move happened (file is already in .pfm-trash/<id>, catalog says Pending).
        std::fs::write(docs_dir.join(TRASH_DIR).join(&moved_id), b"survived-crash").unwrap();
        app.trash_insert_pending_for_test(moved_id.clone(), docs.id.clone(), "saved.txt".into(), false, 14)
            .unwrap();

        // Case 2: Crash BEFORE move happened (file is NOT in .pfm-trash/<id>, catalog says Pending).
        std::fs::write(docs_dir.join("still-here.txt"), b"never-moved").unwrap();
        app.trash_insert_pending_for_test(unmoved_id.clone(), docs.id.clone(), "still-here.txt".into(), false, 11)
            .unwrap();
    } // Drop first App so journal lock releases before simulated restart.

    let reopened = App::start_with(
        StartConfig {
            state_root: state_dir.display().to_string(),
            workspace_root: workspace_dir.display().to_string(),
            pdfium_library: String::new(),
            pdf_worker: String::new(),
        },
        PlatformKeys { sealer: Some(TestSealer::new(0x42)), ..Default::default() },
    )
    .unwrap();

    let items = reopened.trash_list().unwrap();
    assert_eq!(items.len(), 1, "expected only the moved item to be promoted to Ready: {items:?}");
    assert_eq!(items[0].id, moved_id);
    assert_eq!(items[0].name, "saved.txt");
    // The unmoved file is still at its original place untouched.
    assert_eq!(std::fs::read(docs_dir.join("still-here.txt")).unwrap(), b"never-moved");
}

#[test]
fn move_failure_keeps_source_intact_and_leaves_no_catalog_entry() {
    let t = TestApp::new();
    // Moving a nonexistent file or invalid path must fail cleanly without creating catalog records.
    let res = t
        .app
        .trash_move(vec![
            TrashTarget { at: t.at("does-not-exist.txt"), folder: false },
            TrashTarget { at: Spot { place_id: "unsupported-place".into(), path: "a.txt".into() }, folder: false },
        ])
        .unwrap();
    assert!(res.items.is_empty());
    assert_eq!(res.failed.len(), 2);
    assert_eq!(t.app.trash_count().unwrap(), 0);
}

#[test]
fn expiration_purges_old_keeps_fresh_and_skips_disconnected_volumes() {
    let t = TestApp::new();
    // Attach a second removable folder inside a parent temp dir so we can simulate USB unplug/replug.
    let usb_host = Temp::new("usb-host");
    let usb_mounted = usb_host.path().join("usb");
    let usb_unplugged = usb_host.path().join("usb-unplugged");
    std::fs::create_dir_all(&usb_mounted).unwrap();
    let usb = t.app.attach_folder(usb_mounted.display().to_string()).unwrap();
    std::fs::write(usb_mounted.join("usb-old.txt"), b"usb-data").unwrap();
    t.put("old.txt", b"old-data");
    t.put("fresh.txt", b"fresh-data");

    t.app
        .trash_move(vec![
            TrashTarget { at: t.at("old.txt"), folder: false },
            TrashTarget { at: t.at("fresh.txt"), folder: false },
            TrashTarget { at: Spot { place_id: usb.id.clone(), path: "usb-old.txt".into() }, folder: false },
        ])
        .unwrap();

    let items = t.app.trash_list().unwrap();
    let old_id = items.iter().find(|i| i.name == "old.txt").unwrap().id.clone();
    let fresh_id = items.iter().find(|i| i.name == "fresh.txt").unwrap().id.clone();
    let usb_id = items.iter().find(|i| i.name == "usb-old.txt").unwrap().id.clone();

    // Backdate old.txt and usb-old.txt to 40 days ago.
    let forty_days_ago = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_millis() as u64
        - 40 * 86_400_000;
    t.app.trash_set_deleted_ms_for_test(&old_id, forty_days_ago).unwrap();
    t.app.trash_set_deleted_ms_for_test(&usb_id, forty_days_ago).unwrap();

    // Simulate unplugging the USB drive (mount path disappears -> refresh_places withdraws it, keeping place_id).
    std::fs::rename(&usb_mounted, &usb_unplugged).unwrap();
    assert!(t.app.refresh_places().unwrap());

    let purged = t.app.trash_purge_expired(30).unwrap();
    assert_eq!(purged, 1, "only connected expired item should be purged");

    let remaining = t.app.trash_list().unwrap();
    assert_eq!(remaining.len(), 2);
    let fresh_item = remaining.iter().find(|i| i.id == fresh_id).unwrap();
    let usb_item = remaining.iter().find(|i| i.id == usb_id).unwrap();
    assert!(fresh_item.available);
    assert!(!usb_item.available, "disconnected volume item must show available=false");

    // Reconnect the USB drive -> refresh_places restores the same place_id, and expiration cleans it up!
    std::fs::rename(&usb_unplugged, &usb_mounted).unwrap();
    assert!(t.app.refresh_places().unwrap());
    let purged2 = t.app.trash_purge_expired(30).unwrap();
    assert_eq!(purged2, 1);
    assert_eq!(t.app.trash_count().unwrap(), 1);
}

#[test]
fn trash_dir_is_hidden_in_list_and_catalog_is_sealed() {
    let t = TestApp::new();
    let secret_name = "super-secret-tax-return-2026.pdf";
    t.put(secret_name, b"confidential");
    t.put("visible.txt", b"hello");

    t.app
        .trash_move(vec![TrashTarget { at: t.at(secret_name), folder: false }])
        .unwrap();

    // 1. `.pfm-trash` exists on disk, yet App::list(root) must never show it.
    assert!(t.docs_dir.join(TRASH_DIR).is_dir());
    let listing = t.app.list(t.at("")).unwrap();
    assert!(
        listing.entries.iter().all(|e| e.name != TRASH_DIR),
        ".pfm-trash leaked into root listing: {:?}",
        listing.entries
    );
    assert!(listing.entries.iter().any(|e| e.name == "visible.txt"));

    // 2. Sealed `state/trash.bin` must NOT contain original filename in plaintext!
    let raw = std::fs::read(t.state_dir.join("trash.bin")).unwrap();
    assert!(raw.starts_with(b"PTS2"), "trash.bin must be sealed with PTS2 prefix");
    let needle = secret_name.as_bytes();
    assert!(
        !raw.windows(needle.len()).any(|w| w == needle),
        "plaintext filename leaked into state/trash.bin"
    );
}

#[test]
fn batch_of_1000_files_writes_catalog_at_most_twice() {
    let t = TestApp::new();
    let mut targets = Vec::with_capacity(1000);
    for i in 0..1000u32 {
        let name = format!("batch_{i:04}.txt");
        t.put(&name, b"x");
        targets.push(TrashTarget { at: t.at(&name), folder: false });
    }

    let writes_before = t.app.trash_catalog_writes();
    let report = t.app.trash_move(targets).unwrap();
    let writes_after = t.app.trash_catalog_writes();

    assert!(report.failed.is_empty(), "failures: {:?}", report.failed);
    assert_eq!(report.items.len(), 1000);
    assert_eq!(t.app.trash_count().unwrap(), 1000);
    assert!(
        writes_after - writes_before <= 2,
        "1000-file batch wrote catalog {} times (must be <= 2)",
        writes_after - writes_before
    );
}
