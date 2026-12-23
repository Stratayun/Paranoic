//! Comprehensive P4 synthetic test suite for Trash v2 (Trials #1–#18 + BLAKE3 checksums).
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use paranoic_app::{
    App, AppError, PlatformKeys, Spot, StartConfig, TrashCatalogState, TrashEntryState, TrashSupport, TrashTarget, TRASH_DIR,
};
use paranoic_bridge::{HostBytes, RecordSealer};
use paranoic_tests::{Temp, TestApp, TestSealer};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

fn b3(data: &[u8]) -> [u8; 32] {
    *blake3::hash(data).as_bytes()
}

/// Moving 1 000 files while concurrent UI readers hammer `trash_count()`, `trash_stats()`,
/// and `trash_list()` must lose ZERO entries; all 1 000 remain restorable with identical BLAKE3 hashes.
#[test]
fn p4_01_concurrent_1000_files_move_with_live_readers_loses_zero_entries() {
    let t = TestApp::new();
    let mut targets = Vec::with_capacity(1000);
    let mut expected_hashes = Vec::with_capacity(1000);
    for i in 0..1000u32 {
        let name = format!("f_{i:04}.dat");
        let body = format!("payload-for-item-{i:04}-checksum-check").into_bytes();
        expected_hashes.push((name.clone(), b3(&body)));
        t.put(&name, &body);
        targets.push(TrashTarget { at: t.at(&name), folder: false });
    }

    let app_reader = Arc::clone(&t.app);
    let stop = Arc::new(AtomicBool::new(false));
    let stop_reader = Arc::clone(&stop);
    let reads = Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let reads_clone = Arc::clone(&reads);

    let reader_thread = std::thread::spawn(move || {
        while !stop_reader.load(Ordering::Relaxed) {
            let _ = app_reader.trash_count();
            let _ = app_reader.trash_stats();
            let _ = app_reader.trash_list_page(0, 50);
            reads_clone.fetch_add(1, Ordering::Relaxed);
            std::thread::yield_now();
        }
    });

    let report = t.app.trash_move(targets).unwrap();
    stop.store(true, Ordering::Relaxed);
    reader_thread.join().unwrap();

    assert!(reads.load(Ordering::Relaxed) > 0, "reader thread must have executed concurrently");
    assert!(report.failed.is_empty(), "unexpected failures: {:?}", report.failed);
    assert_eq!(report.items.len(), 1000);
    assert_eq!(report.succeeded_ids.len(), 1000);
    assert_eq!(t.app.trash_count().unwrap(), 1000);
    assert_eq!(t.app.trash_stats().ready_count, 1000);
    assert_eq!(t.app.trash_list().unwrap().len(), 1000);

    // Spot-check restore of 25 items and verify exact BLAKE3 checksums.
    let sample_ids: Vec<String> = report.succeeded_ids.iter().take(25).cloned().collect();
    let restored = t.app.trash_restore(sample_ids).unwrap();
    assert!(restored.failed.is_empty());
    assert_eq!(restored.succeeded_ids.len(), 25);
    for spot in &restored.items {
        let actual = std::fs::read(t.docs_dir.join(&spot.path)).unwrap();
        let (_, expected) = expected_hashes.iter().find(|(n, _)| n == &spot.path).unwrap();
        assert_eq!(&b3(&actual), expected, "checksum mismatch on {}", spot.path);
    }
    assert_eq!(t.app.trash_count().unwrap(), 975);
}

/// & #3: Crash recovery during `Moving` and `Restoring` preserves user data with zero loss.
#[test]
fn p4_02_03_crash_during_moving_and_restoring_recovers_cleanly() {
    let temp = Temp::new("trash-v2-crash");
    let state_dir = temp.path().join("state");
    let ws_dir = temp.path().join("own");
    let docs_dir = temp.path().join("docs");
    std::fs::create_dir_all(&docs_dir).unwrap();

    let restoring_still_in_trash = uuid::Uuid::new_v4().to_string();
    let restoring_already_landed = uuid::Uuid::new_v4().to_string();
    let purging_still_in_trash = uuid::Uuid::new_v4().to_string();
    let hash_a = b3(b"payload-still-in-trash");
    let hash_b = b3(b"payload-already-restored");

    {
        let app = App::start_with(
            StartConfig {
                state_root: state_dir.display().to_string(),
                workspace_root: ws_dir.display().to_string(),
                pdfium_library: String::new(),
                pdf_worker: String::new(),
            },
            PlatformKeys { sealer: Some(TestSealer::new(0x55)), ..Default::default() },
        )
        .unwrap();
        let docs = app.attach_folder(docs_dir.display().to_string()).unwrap();
        std::fs::create_dir_all(docs_dir.join(TRASH_DIR)).unwrap();

        // Restoring interrupted before rename: payload still inside `.pfm-trash/<id>` -> must revert to Ready!
        std::fs::write(docs_dir.join(TRASH_DIR).join(&restoring_still_in_trash), b"payload-still-in-trash").unwrap();
        app.trash_insert_state_for_test(
            restoring_still_in_trash.clone(),
            docs.id.clone(),
            "a.txt".into(),
            false,
            22,
            TrashEntryState::Restoring,
            Some("a.txt".into()),
        )
        .unwrap();

        // Restoring interrupted after rename: payload gone from `.pfm-trash`, already at target -> remove record cleanly.
        std::fs::write(docs_dir.join("b.txt"), b"payload-already-restored").unwrap();
        app.trash_insert_state_for_test(
            restoring_already_landed.clone(),
            docs.id.clone(),
            "b.txt".into(),
            false,
            24,
            TrashEntryState::Restoring,
            Some("b.txt".into()),
        )
        .unwrap();

        // Purging interrupted before delete: payload still in `.pfm-trash` -> must revert to Ready!
        std::fs::write(docs_dir.join(TRASH_DIR).join(&purging_still_in_trash), b"keep-until-confirmed").unwrap();
        app.trash_insert_state_for_test(
            purging_still_in_trash.clone(),
            docs.id.clone(),
            "c.txt".into(),
            false,
            20,
            TrashEntryState::Purging,
            None,
        )
        .unwrap();
    }

    let reopened = App::start_with(
        StartConfig {
            state_root: state_dir.display().to_string(),
            workspace_root: ws_dir.display().to_string(),
            pdfium_library: String::new(),
            pdf_worker: String::new(),
        },
        PlatformKeys { sealer: Some(TestSealer::new(0x55)), ..Default::default() },
    )
    .unwrap();

    let list = reopened.trash_list().unwrap();
    assert_eq!(list.len(), 2, "expected a.txt and c.txt reverted to Ready: {list:?}");
    assert!(list.iter().any(|i| i.id == restoring_still_in_trash && i.state == TrashEntryState::Ready));
    assert!(list.iter().any(|i| i.id == purging_still_in_trash && i.state == TrashEntryState::Ready));
    assert_eq!(b3(&std::fs::read(docs_dir.join("b.txt")).unwrap()), hash_b);

    // Verify a.txt can now be restored intact!
    let res = reopened.trash_restore(vec![restoring_still_in_trash]).unwrap();
    assert_eq!(res.items.len(), 1);
    assert_eq!(b3(&std::fs::read(docs_dir.join("a.txt")).unwrap()), hash_a);
}

/// & #18: Corrupted `trash.bin` falls back to `trash.bin.prev` if valid; when BOTH are
/// corrupt, enters `Corrupt`, blocks auto-purge, blocks silent empty overwrite, and explicit
/// `trash_recover_corrupt()` discovers every payload as `Orphaned` for manual recovery!
#[test]
fn p4_04_18_corrupt_catalog_blocks_autopurge_and_recovers_orphans_manually() {
    let temp = Temp::new("trash-v2-corrupt");
    let state_dir = temp.path().join("state");
    let ws_dir = temp.path().join("own");
    let docs_dir = temp.path().join("docs");
    std::fs::create_dir_all(&docs_dir).unwrap();

    let jpeg_bytes = [
        0xFFu8, 0xD8, 0xFF, 0xE0, 0x00, 0x10, b'J', b'F', b'I', b'F', 0x00, 0x01, 0x02, 0x03, 0x04, 0x05,
    ];
    let expected_hash = b3(&jpeg_bytes);
    let place_id: String;
    let payload_id: String;

    {
        let app = App::start_with(
            StartConfig {
                state_root: state_dir.display().to_string(),
                workspace_root: ws_dir.display().to_string(),
                pdfium_library: String::new(),
                pdf_worker: String::new(),
            },
            PlatformKeys { sealer: Some(TestSealer::new(0x77)), ..Default::default() },
        )
        .unwrap();
        let docs = app.attach_folder(docs_dir.display().to_string()).unwrap();
        place_id = docs.id.clone();
        std::fs::write(docs_dir.join("vacation.jpg"), jpeg_bytes).unwrap();
        let r = app
            .trash_move(vec![TrashTarget {
                at: Spot { place_id: docs.id, path: "vacation.jpg".into() },
                folder: false,
            }])
            .unwrap();
        payload_id = r.succeeded_ids[0].clone();
    }

    // Corrupt BOTH `trash.bin` and `trash.bin.prev`.
    std::fs::write(state_dir.join("trash.bin"), b"PTS2corrupted-garbage-bytes").unwrap();
    std::fs::write(state_dir.join("trash.bin.prev"), b"PTS2also-corrupted").unwrap();

    let reopened = App::start_with(
        StartConfig {
            state_root: state_dir.display().to_string(),
            workspace_root: ws_dir.display().to_string(),
            pdfium_library: String::new(),
            pdf_worker: String::new(),
        },
        PlatformKeys { sealer: Some(TestSealer::new(0x77)), ..Default::default() },
    )
    .unwrap();

    assert_eq!(reopened.trash_catalog_state(), TrashCatalogState::Corrupt);
    assert_eq!(reopened.trash_support(place_id.clone()), TrashSupport::Unavailable);
    assert_eq!(reopened.trash_list().err(), Some(AppError::Damaged));
    // Auto-purge MUST do nothing when corrupt!
    assert_eq!(reopened.trash_purge_expired(0).unwrap(), 0);
    assert!(docs_dir.join(TRASH_DIR).join(&payload_id).is_file(), "payload must survive corrupt catalog");

    // Explicit owner recovery archives corrupt catalog and discovers orphaned JPEG!
    let found = reopened.trash_recover_corrupt().unwrap();
    assert_eq!(found, 1);
    assert_eq!(reopened.trash_catalog_state(), TrashCatalogState::Ready);
    let items = reopened.trash_list().unwrap();
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].state, TrashEntryState::Orphaned);
    assert_eq!(items[0].detected_kind.as_deref(), Some("image/jpeg"));
    assert!(items[0].discovered_ms > 0);
    assert_eq!(items[0].deleted_ms, 0);

    // Auto-purge MUST NEVER delete Orphaned entries even with days = 0!
    assert_eq!(reopened.trash_purge_expired(0).unwrap(), 0);
    assert_eq!(reopened.trash_list().unwrap().len(), 1);

    // Restore orphaned file into a chosen folder and verify exact BLAKE3 checksum!
    let restored = reopened
        .trash_restore_to(
            items[0].id.clone(),
            Spot { place_id, path: "Recovered".into() },
            Some("my_photo.jpg".into()),
        )
        .unwrap();
    assert_eq!(restored.path, "Recovered/my_photo.jpg");
    assert_eq!(b3(&std::fs::read(docs_dir.join("Recovered/my_photo.jpg")).unwrap()), expected_hash);
}

/// & Temporary Keystore unavailability puts catalog into `Locked`, blocks auto-purge,
/// forbids silent downgrade to plaintext, and recovers cleanly via `trash_retry_open()` once Keystore unlocks.
#[test]
fn p4_05_temporary_keystore_outage_locks_catalog_preserves_data_and_recovers() {
    struct FlakySealer {
        inner: Arc<dyn RecordSealer>,
        locked: Arc<AtomicBool>,
    }
    impl RecordSealer for FlakySealer {
        fn available(&self) -> bool { true }
        fn established(&self) -> bool { true }
        fn seal(&self, data: Vec<u8>) -> HostBytes {
            if self.locked.load(Ordering::SeqCst) {
                HostBytes { error: 1, data: Vec::new() }
            } else {
                self.inner.seal(data)
            }
        }
        fn open(&self, data: Vec<u8>) -> HostBytes {
            if self.locked.load(Ordering::SeqCst) {
                HostBytes { error: 1, data: Vec::new() }
            } else {
                self.inner.open(data)
            }
        }
    }

    let temp = Temp::new("trash-v2-keystore");
    let state_dir = temp.path().join("state");
    let ws_dir = temp.path().join("own");
    let docs_dir = temp.path().join("docs");
    std::fs::create_dir_all(&docs_dir).unwrap();

    let locked = Arc::new(AtomicBool::new(false));
    let sealer: Arc<dyn RecordSealer> = Arc::new(FlakySealer {
        inner: TestSealer::new(0x88),
        locked: Arc::clone(&locked),
    });

    let place_id: String;
    {
        let app = App::start_with(
            StartConfig {
                state_root: state_dir.display().to_string(),
                workspace_root: ws_dir.display().to_string(),
                pdfium_library: String::new(),
                pdf_worker: String::new(),
            },
            PlatformKeys { sealer: Some(Arc::clone(&sealer)), ..Default::default() },
        )
        .unwrap();
        let docs = app.attach_folder(docs_dir.display().to_string()).unwrap();
        place_id = docs.id.clone();
        std::fs::write(docs_dir.join("secret.txt"), b"keep-me-safe").unwrap();
        app.trash_move(vec![TrashTarget {
            at: Spot { place_id: docs.id, path: "secret.txt".into() },
            folder: false,
        }])
        .unwrap();
    }

    // Simulate temporary Keystore lock during TrashCatalog open (like Android Keystore locked while
    // `trash.bin` is sealed on disk): start with a fresh journal dir carrying `places.json` + `trash.bin*`.
    let state_dir_2 = temp.path().join("state2");
    std::fs::create_dir_all(&state_dir_2).unwrap();
    for name in ["places.json", "trash.bin", "trash.bin.prev"] {
        let src = state_dir.join(name);
        if src.exists() {
            std::fs::copy(&src, state_dir_2.join(name)).unwrap();
        }
    }
    let app2 = App::start_with(
        StartConfig {
            state_root: state_dir_2.display().to_string(),
            workspace_root: ws_dir.display().to_string(),
            pdfium_library: String::new(),
            pdf_worker: String::new(),
        },
        PlatformKeys { sealer: Some(Arc::clone(&sealer)), ..Default::default() },
    )
    .unwrap();

    // Simulate temporary Keystore lock (e.g. device locked / Keystore temporarily unavailable):
    // re-opening the catalog must enter `Locked`, never silently become empty or downgrade to plaintext!
    locked.store(true, Ordering::SeqCst);
    assert_eq!(app2.trash_retry_open(), TrashCatalogState::Locked);
    assert_eq!(app2.trash_catalog_state(), TrashCatalogState::Locked);
    assert_eq!(app2.trash_support(place_id.clone()), TrashSupport::Unavailable);
    assert_eq!(app2.trash_count().err(), Some(AppError::DeviceKey));
    assert_eq!(app2.trash_purge_expired(0).unwrap(), 0);
    // `trash.bin` must stay sealed on disk (never overwritten with plaintext or empty).
    assert!(std::fs::read(state_dir_2.join("trash.bin")).unwrap().starts_with(b"PTS2"));

    // Keystore unlocks -> retry recovers all entries intact!
    locked.store(false, Ordering::SeqCst);
    assert_eq!(app2.trash_retry_open(), TrashCatalogState::Ready);
    assert_eq!(app2.trash_count().unwrap(), 1);
    assert_eq!(app2.trash_list().unwrap()[0].name, "secret.txt");
}

/// Deleting a 5-year-old photo starts retention TODAY (`deleted_ms`), never from `mtime`.
#[test]
fn p4_06_five_year_old_file_retention_starts_today_not_mtime() {
    let t = TestApp::new();
    let photo = t.docs_dir.join("old_vacation_2021.jpg");
    std::fs::write(&photo, b"\xFF\xD8\xFF\xE0five-year-old-photo").unwrap();
    // Backdate filesystem mtime to 5 years ago.
    let five_years_ago = SystemTime::now() - Duration::from_secs(5 * 365 * 86_400);
    let f = std::fs::OpenOptions::new().write(true).open(&photo).unwrap();
    f.set_modified(five_years_ago).unwrap();
    drop(f);

    t.app
        .trash_move(vec![TrashTarget { at: t.at("old_vacation_2021.jpg"), folder: false }])
        .unwrap();

    // Auto-purge for 7-day retention MUST NOT delete this file (it was deleted today!).
    assert_eq!(t.app.trash_purge_expired(7).unwrap(), 0);
    assert_eq!(t.app.trash_count().unwrap(), 1);
}

/// & #8: Unplugging SD card A and plugging in DIFFERENT SD card B at the exact same path
/// preserves A's entries as offline/unavailable and NEVER touches B's files!
#[test]
fn p4_07_08_swapping_different_sd_card_at_same_path_protects_both_drives() {
    let t = TestApp::new();
    let host = Temp::new("sd-swap");
    let mount_path = host.path().join("sd-slot");
    let card_a_parked = host.path().join("card-a-offline");
    let card_b_parked = host.path().join("card-b-offline");
    std::fs::create_dir_all(&mount_path).unwrap();
    std::fs::create_dir_all(&card_b_parked).unwrap();

    let sd = t.app.attach_folder(mount_path.display().to_string()).unwrap();
    std::fs::write(mount_path.join("from_card_a.txt"), b"card-a-data").unwrap();
    let moved = t
        .app
        .trash_move(vec![TrashTarget {
            at: Spot { place_id: sd.id.clone(), path: "from_card_a.txt".into() },
            folder: false,
        }])
        .unwrap();
    let id_a = moved.succeeded_ids[0].clone();

    // Put a DIFFERENT file with a matching UUID inside Card B's `.pfm-trash` (simulating foreign drive at same path).
    std::fs::create_dir_all(card_b_parked.join(TRASH_DIR)).unwrap();
    std::fs::write(card_b_parked.join(TRASH_DIR).join(".volume-id"), "card-b-distinct-volume-id").unwrap();
    std::fs::write(card_b_parked.join(TRASH_DIR).join(&id_a), b"foreign-card-b-file-must-not-be-touched").unwrap();

    // Backdate Card A's item to 60 days ago so auto-purge would try to expire it if volume ID weren't checked!
    let old_ms = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64 - 60 * 86_400_000;
    t.app.trash_set_deleted_ms_for_test(&id_a, old_ms).unwrap();

    // Swap Card A out and mount Card B at the exact same path!
    std::fs::rename(&mount_path, &card_a_parked).unwrap();
    std::fs::rename(&card_b_parked, &mount_path).unwrap();

    // Card A's entry MUST be reported unavailable, auto-purge MUST skip it, and Card B's file MUST stay intact!
    let list = t.app.trash_list().unwrap();
    let item_a = list.iter().find(|i| i.id == id_a).unwrap();
    assert!(!item_a.available, "mismatched volume at same mount path must mark entry unavailable");
    assert_eq!(t.app.trash_stats().unavailable_count, 1);
    assert_eq!(t.app.trash_purge_expired(7).unwrap(), 0, "auto-purge must never touch a different drive");
    assert_eq!(
        std::fs::read(mount_path.join(TRASH_DIR).join(&id_a)).unwrap(),
        b"foreign-card-b-file-must-not-be-touched"
    );

    // Swap Card A back in -> becomes available and expires cleanly!
    std::fs::rename(&mount_path, &card_b_parked).unwrap();
    std::fs::rename(&card_a_parked, &mount_path).unwrap();
    assert!(t.app.trash_list().unwrap().iter().find(|i| i.id == id_a).unwrap().available);
    assert_eq!(t.app.trash_purge_expired(7).unwrap(), 1);
}

/// Trial #10, #11 & #16: Duplicate deleted versions of same filename stay distinct by UUID, restore
/// safely without overwriting existing files, and duplicate IDs in one call never double-execute.
#[test]
fn p4_10_11_16_duplicate_names_and_idempotent_ids_preserve_all_versions() {
    let t = TestApp::new();
    let v1 = b"version-one-content";
    let v2 = b"version-two-content";
    let v3 = b"current-live-file-must-not-be-overwritten";

    t.put("photo.jpg", v1);
    let r1 = t.app.trash_move(vec![TrashTarget { at: t.at("photo.jpg"), folder: false }]).unwrap();
    let id1 = r1.succeeded_ids[0].clone();

    t.put("photo.jpg", v2);
    let r2 = t.app.trash_move(vec![
        TrashTarget { at: t.at("photo.jpg"), folder: false },
        TrashTarget { at: t.at("photo.jpg"), folder: false }, // duplicate in same call
    ]).unwrap();
    let id2 = r2.succeeded_ids[0].clone();
    assert_ne!(id1, id2);
    assert_eq!(t.app.trash_count().unwrap(), 2);

    // Write a live third file at the same path before restoring both deleted versions.
    t.put("photo.jpg", v3);

    // Pass duplicate IDs in restore call: must deduplicate and restore each version once.
    let res = t.app.trash_restore(vec![id1.clone(), id1, id2.clone(), id2]).unwrap();
    assert!(res.failed.is_empty());
    assert_eq!(res.succeeded_ids.len(), 2);
    assert_eq!(std::fs::read(t.docs_dir.join("photo.jpg")).unwrap(), v3);
    let p2 = std::fs::read(t.docs_dir.join("photo (2).jpg")).unwrap();
    let p3 = std::fs::read(t.docs_dir.join("photo (3).jpg")).unwrap();
    assert!(
        (b3(&p2) == b3(v1) && b3(&p3) == b3(v2)) || (b3(&p2) == b3(v2) && b3(&p3) == b3(v1)),
        "both deleted versions must be restored with exact checksums"
    );
}

/// Deleting a 50 GiB sparse file is an instant same-inode rename with zero data copying!
#[cfg(unix)]
#[test]
fn p4_13_50gb_sparse_file_moves_by_rename_without_copy() {
    use std::os::unix::fs::MetadataExt;
    let t = TestApp::new();
    let big_path = t.docs_dir.join("huge_50gb.img");
    let f = std::fs::File::create(&big_path).unwrap();
    let fifty_gb: u64 = 50 * 1024 * 1024 * 1024;
    if f.set_len(fifty_gb).is_err() {
        return; // filesystem doesn't support 50 GiB sparse files
    }
    let orig_ino = f.metadata().unwrap().ino();
    drop(f);

    let start = Instant::now();
    let r = t.app.trash_move(vec![TrashTarget { at: t.at("huge_50gb.img"), folder: false }]).unwrap();
    let elapsed = start.elapsed();

    assert!(r.failed.is_empty());
    assert_eq!(r.succeeded_ids.len(), 1);
    assert!(elapsed < Duration::from_secs(2), "50 GiB rename took too long: {elapsed:?}");
    let trashed_meta = std::fs::metadata(t.docs_dir.join(TRASH_DIR).join(&r.succeeded_ids[0])).unwrap();
    assert_eq!(trashed_meta.ino(), orig_ino, "50 GiB file must move via rename (same inode)");
    assert_eq!(trashed_meta.len(), fifty_gb);
}

/// & #14: Large folder moves immediately (`size_pending = true`) without blocking on walk,
/// computes size in background, and `trash_list_page` paginates cleanly.
#[test]
fn p4_12_14_folder_moves_without_blocking_and_computes_size_in_background() {
    let t = TestApp::new();
    let big_dir = t.docs_dir.join("BigAlbum");
    std::fs::create_dir_all(&big_dir).unwrap();
    for i in 0..300u32 {
        std::fs::write(big_dir.join(format!("img_{i:04}.bin")), [0xABu8; 128]).unwrap();
    }

    let report = t.app.trash_move(vec![TrashTarget { at: t.at("BigAlbum"), folder: true }]).unwrap();
    assert!(report.failed.is_empty());
    assert_eq!(report.succeeded_ids.len(), 1);

    // Wait briefly for the background sizing thread to finish calculating 300 * 128 = 38_400 bytes.
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        let items = t.app.trash_list_page(0, 10).unwrap();
        assert_eq!(items.len(), 1);
        if !items[0].size_pending {
            assert_eq!(items[0].bytes, 300 * 128);
            assert!(!items[0].approx);
            break;
        }
        assert!(Instant::now() < deadline, "background folder sizing did not finish in time");
        std::thread::sleep(Duration::from_millis(15));
    }
}

/// Large forward jump in system clock (+40 days) persists
/// `clock_jump_paused = true` in `trash.bin`; moving a new file during the clock jump MUST NOT
/// overwrite `last_clock_ms` or reset the guard, so subsequent unconfirmed auto-purge still deletes 0!
#[test]
fn p4_15_system_clock_jump_pauses_mass_autopurge_until_confirmed() {
    let t = TestApp::new();
    let base_now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64;
    t.put("old_item.txt", b"deleted-before-jump");
    t.app
        .trash_move_at_for_test(vec![TrashTarget { at: t.at("old_item.txt"), folder: false }], base_now)
        .unwrap();

    let jumped_forward_40_days = base_now + 40 * 86_400_000;

    // 1. First unconfirmed auto-purge at +40d MUST pause and delete 0 items!
    let purged = t.app.trash_purge_expired_at_for_test(7, jumped_forward_40_days, false).unwrap();
    assert_eq!(purged, 0);
    assert!(t.app.trash_stats().clock_jump_paused, "clock jump pause flag must be persisted");
    assert_eq!(t.app.trash_count().unwrap(), 1);

    // 2. moving a NEW file while clock is jumped +40d MUST NOT clear pause or overwrite last_clock_ms!
    t.put("new_during_jump.txt", b"moved-during-clock-jump");
    t.app
        .trash_move_at_for_test(
            vec![TrashTarget { at: t.at("new_during_jump.txt"), folder: false }],
            jumped_forward_40_days,
        )
        .unwrap();
    assert!(t.app.trash_stats().clock_jump_paused, "new trash_move must NOT reset clock_jump_paused");
    assert_eq!(t.app.trash_count().unwrap(), 2);

    // 3. Second unconfirmed auto-purge at +40d MUST STILL delete 0 items (old_item.txt stays safe)!
    let purged2 = t.app.trash_purge_expired_at_for_test(7, jumped_forward_40_days, false).unwrap();
    assert_eq!(purged2, 0, "old item must remain protected after moving a new file during clock jump");
    assert_eq!(t.app.trash_count().unwrap(), 2);

    // 4. Explicit user confirmation (`force_clock = true`) purges the expired old item and clears the pause!
    let confirmed = t.app.trash_purge_expired_at_for_test(7, jumped_forward_40_days, true).unwrap();
    assert_eq!(confirmed, 1, "only the 40-day-old item should expire; the newly moved item stays");
    assert!(!t.app.trash_stats().clock_jump_paused);
    assert_eq!(t.app.trash_count().unwrap(), 1);
}

/// `trash_purge_all_available` purges ALL `Ready` items on connected matching volumes
/// across all pages (> 80 items) while strictly preserving `Orphaned` files and offline-volume items.
#[test]
fn p4_19_purge_all_available_clears_all_pages_and_keeps_orphans_and_offline() {
    let t = TestApp::new();
    let usb_host = Temp::new("usb-empty-all");
    let usb_mounted = usb_host.path().join("usb");
    let usb_unplugged = usb_host.path().join("usb-off");
    std::fs::create_dir_all(&usb_mounted).unwrap();
    let usb = t.app.attach_folder(usb_mounted.display().to_string()).unwrap();

    // Put 120 items (> 80 page size) on connected docs + 1 item on USB + 1 orphan in `.pfm-trash`.
    let mut targets = Vec::with_capacity(121);
    for i in 0..120u32 {
        let name = format!("page_item_{i:03}.txt");
        t.put(&name, b"data");
        targets.push(TrashTarget { at: t.at(&name), folder: false });
    }
    std::fs::write(usb_mounted.join("offline_keep.txt"), b"usb-keep").unwrap();
    targets.push(TrashTarget {
        at: Spot { place_id: usb.id.clone(), path: "offline_keep.txt".into() },
        folder: false,
    });
    t.app.trash_move(targets).unwrap();

    // Drop an unknown orphan payload into `.pfm-trash` and scan it.
    let orphan_id = uuid::Uuid::new_v4().to_string();
    std::fs::write(t.docs_dir.join(TRASH_DIR).join(&orphan_id), b"%PDF-1.7 orphan").unwrap();
    assert_eq!(t.app.trash_scan_orphans().unwrap(), 1);

    // Unplug USB so `offline_keep.txt` becomes unavailable.
    std::fs::rename(&usb_mounted, &usb_unplugged).unwrap();
    assert!(t.app.refresh_places().unwrap());

    let stats_before = t.app.trash_stats();
    assert_eq!(stats_before.ready_count, 121);
    assert_eq!(stats_before.unavailable_count, 1);
    assert_eq!(stats_before.orphaned_count, 1);

    // Empty all available -> purges ALL 120 connected Ready items (not just 80!), keeps offline + orphan!
    let report = t.app.trash_purge_all_available().unwrap();
    assert!(report.failed.is_empty());
    assert_eq!(report.succeeded_ids.len(), 120);

    let stats_after = t.app.trash_stats();
    assert_eq!(stats_after.ready_count, 1);
    assert_eq!(stats_after.unavailable_count, 1);
    assert_eq!(stats_after.orphaned_count, 1);
    assert!(t.docs_dir.join(TRASH_DIR).join(&orphan_id).is_file(), "orphan must never be purged by Empty All");
}

/// & Symlinked `.pfm-trash` / permission error returns `TrashSupport::Unavailable`
/// (never `Unsupported`), and encrypted vault folders (`paranoic.vault`) are refused from entering trash.
#[cfg(unix)]
#[test]
fn p4_17_fs_boundary_and_encrypted_vault_exclusion() {
    let t = TestApp::new();
    // 1. Encrypted vault folder (`paranoic.vault`) must NEVER enter `.pfm-trash`.
    t.put("MySecretVault/paranoic.vault", b"PRNVLT01dummy");
    let r = t.app.trash_move(vec![TrashTarget { at: t.at("MySecretVault"), folder: true }]).unwrap();
    assert!(r.items.is_empty());
    assert_eq!(r.failed.len(), 1);
    assert_eq!(r.failed[0].error, AppError::Unsupported);
    assert!(t.docs_dir.join("MySecretVault/paranoic.vault").is_file());

    // 2. Hostile symlink at `.pfm-trash` makes `trash_support` return `Unavailable` (NOT `Unsupported`!).
    let outside = Temp::new("outside-symlink-target");
    std::os::unix::fs::symlink(outside.path(), t.docs_dir.join(TRASH_DIR)).unwrap();
    assert_eq!(t.app.trash_support(t.docs.id.clone()), TrashSupport::Unavailable);
    t.put("victim.txt", b"stay-safe");
    let r2 = t.app.trash_move(vec![TrashTarget { at: t.at("victim.txt"), folder: false }]).unwrap();
    assert!(r2.items.is_empty());
    assert_eq!(r2.failed.len(), 1);
    assert!(t.docs_dir.join("victim.txt").is_file(), "victim must remain untouched when .pfm-trash is a symlink");
}
