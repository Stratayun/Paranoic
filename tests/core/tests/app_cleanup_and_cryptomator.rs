use paranoic_app::{App, DuplicateDeleteCandidate, Spot, StartConfig, VaultFormat};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use uuid::Uuid;

struct TempDir(PathBuf);
impl TempDir {
    fn new() -> Self {
        let p = std::env::temp_dir().join(format!("paranoic-audit5-{}", Uuid::new_v4()));
        fs::create_dir_all(&p).unwrap();
        Self(p)
    }
    fn path(&self) -> &Path {
        &self.0
    }
}
impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn open_test_app() -> (TempDir, Arc<App>, String) {
    let dir = TempDir::new();
    let state = dir.path().join("state");
    let workspace = dir.path().join("workspace");
    let drive = dir.path().join("drive");
    fs::create_dir_all(&state).unwrap();
    fs::create_dir_all(&workspace).unwrap();
    fs::create_dir_all(&drive).unwrap();

    let app = App::start(StartConfig {
        state_root: state.to_string_lossy().into_owned(),
        workspace_root: workspace.to_string_lossy().into_owned(),
        pdfium_library: String::new(),
        pdf_worker: String::new(),
    })
    .expect("app start");

    let place = app
        .attach_folder(drive.to_string_lossy().into_owned())
        .expect("attach drive");
    (dir, app, place.id)
}

fn drive_path(dir: &TempDir, rel: &str) -> PathBuf {
    dir.path().join("drive").join(rel)
}

fn write_bytes(path: &Path, data: &[u8]) {
    if let Some(p) = path.parent() {
        fs::create_dir_all(p).unwrap();
    }
    fs::write(path, data).unwrap();
}

#[test]
fn cryptomator_length_unconfirmed_propagates_through_app_vault_list() {
    let (_dir, app, place_id) = open_test_app();
    let root = Spot { place_id: place_id.clone(), path: String::new() };
    let pw = b"Audit5-Test-Passphrase-2026!".to_vec();

    let cm_handle = app
        .vault_create_at(root.clone(), "cm_vault".into(), VaultFormat::Cryptomator, pw.clone())
        .expect("create cryptomator vault");

    // 1. Exact multiple of 32 KiB -> length_unconfirmed MUST be true.
    app.vault_add_bytes(cm_handle.clone(), vec![], "exact_32k.bin".into(), vec![0x42u8; 32 * 1024])
        .expect("add exact_32k");
    // 2. Empty file -> length_unconfirmed MUST be true.
    app.vault_add_bytes(cm_handle.clone(), vec![], "empty.bin".into(), Vec::new())
        .expect("add empty");
    // 3. Non-multiple size -> length_unconfirmed MUST be false.
    app.vault_add_bytes(cm_handle.clone(), vec![], "normal.txt".into(), b"hello cryptomator".to_vec())
        .expect("add normal");

    let listing = app.vault_list(cm_handle.clone(), vec![]).expect("list cryptomator");
    let exact = listing.entries.iter().find(|e| e.name == "exact_32k.bin").expect("exact entry");
    let empty = listing.entries.iter().find(|e| e.name == "empty.bin").expect("empty entry");
    let normal = listing.entries.iter().find(|e| e.name == "normal.txt").expect("normal entry");

    assert!(exact.length_unconfirmed, "32 KiB multiple in Cryptomator must report length_unconfirmed");
    assert!(empty.length_unconfirmed, "empty file in Cryptomator must report length_unconfirmed");
    assert!(!normal.length_unconfirmed, "non-boundary Cryptomator file should have confirmed length");

    // Paranoic vaults authenticate total length explicitly, so even 32 KiB multiples stay confirmed.
    let prn_handle = app
        .vault_create_at(root, "prn_vault".into(), VaultFormat::Paranoic, pw)
        .expect("create paranoic vault");
    app.vault_add_bytes(prn_handle.clone(), vec![], "exact_32k.bin".into(), vec![0x42u8; 32 * 1024])
        .expect("add paranoic 32k");
    let prn_listing = app.vault_list(prn_handle, vec![]).expect("list paranoic");
    let prn_exact = prn_listing.entries.iter().find(|e| e.name == "exact_32k.bin").expect("prn exact");
    assert!(!prn_exact.length_unconfirmed, "Paranoic format always authenticates exact length");
}

#[test]
fn verified_duplicate_delete_trashes_verified_copy_and_preserves_keeper() {
    let (dir, app, place_id) = open_test_app();
    let payload = vec![0x5Au8; 64 * 1024 + 13];
    write_bytes(&drive_path(&dir, "keep.bin"), &payload);
    write_bytes(&drive_path(&dir, "dup.bin"), &payload);

    let report = app.cleanup_scan(place_id.clone()).expect("cleanup scan");
    assert_eq!(report.duplicates.len(), 1);
    assert_eq!(report.duplicate_hashes.len(), 1);
    assert_eq!(report.reclaimable_bytes, payload.len() as u64);

    let hash = report.duplicate_hashes[0].clone();
    let group = &report.duplicates[0];
    let keeper = group[0].at.clone();
    let target = group[1].at.clone();

    let res = app
        .cleanup_delete_verified_duplicates(
            vec![DuplicateDeleteCandidate {
                target: target.clone(),
                keeper: keeper.clone(),
                expected_size: payload.len() as u64,
                expected_hash: hash,
                hash_kind: "blake3".into(),
            }],
            false,
        )
        .expect("verified duplicate trash");

    assert_eq!(res.trashed, vec![target.clone()]);
    assert!(res.deleted_permanently.is_empty());
    assert!(res.skipped_changed.is_empty());
    assert!(res.failed.is_empty());
    assert_eq!(res.trashed_bytes, payload.len() as u64);
    assert_eq!(res.freed_bytes, 0);

    assert!(drive_path(&dir, &keeper.path).is_file(), "keeper must remain untouched");
    assert!(!drive_path(&dir, &target.path).exists(), "verified duplicate must be moved to trash");
}

#[test]
fn verified_duplicate_delete_refuses_modified_target_and_missing_keeper() {
    let (dir, app, place_id) = open_test_app();
    let payload = vec![0x33u8; 40_960];
    write_bytes(&drive_path(&dir, "a.bin"), &payload);
    write_bytes(&drive_path(&dir, "b.bin"), &payload);

    let report = app.cleanup_scan(place_id.clone()).expect("scan");
    let hash = report.duplicate_hashes[0].clone();
    let keeper = Spot { place_id: place_id.clone(), path: "a.bin".into() };
    let target = Spot { place_id: place_id.clone(), path: "b.bin".into() };

    // Case 1: Target modified in-place with SAME size, different bytes after scan.
    let mut modified = payload.clone();
    modified[100] ^= 0xFF;
    write_bytes(&drive_path(&dir, "b.bin"), &modified);

    let res1 = app
        .cleanup_delete_verified_duplicates(
            vec![DuplicateDeleteCandidate {
                target: target.clone(),
                keeper: keeper.clone(),
                expected_size: payload.len() as u64,
                expected_hash: hash.clone(),
                hash_kind: "blake3".into(),
            }],
            false,
        )
        .expect("call succeeds cleanly");

    assert!(res1.trashed.is_empty(), "modified target must NOT be deleted");
    assert_eq!(res1.skipped_changed, vec![target.clone()]);
    assert_eq!(fs::read(drive_path(&dir, "b.bin")).unwrap(), modified);

    // Case 2: Restore target, then remove keeper before deletion.
    write_bytes(&drive_path(&dir, "b.bin"), &payload);
    fs::remove_file(drive_path(&dir, "a.bin")).unwrap();

    let res2 = app
        .cleanup_delete_verified_duplicates(
            vec![DuplicateDeleteCandidate {
                target: target.clone(),
                keeper: keeper.clone(),
                expected_size: payload.len() as u64,
                expected_hash: hash,
                hash_kind: "blake3".into(),
            }],
            false,
        )
        .expect("call succeeds cleanly");

    assert!(res2.trashed.is_empty(), "must refuse deletion when keeper disappeared");
    assert_eq!(res2.skipped_changed, vec![target.clone()]);
    assert!(drive_path(&dir, "b.bin").is_file(), "last surviving copy must remain on disk");
}

#[test]
fn verified_duplicate_delete_refuses_deleting_keeper_or_entire_group() {
    let (dir, app, place_id) = open_test_app();
    let payload = vec![0x77u8; 32_768];
    write_bytes(&drive_path(&dir, "one.bin"), &payload);
    write_bytes(&drive_path(&dir, "two.bin"), &payload);

    let report = app.cleanup_scan(place_id.clone()).expect("scan");
    let hash = report.duplicate_hashes[0].clone();
    let one = Spot { place_id: place_id.clone(), path: "one.bin".into() };
    let two = Spot { place_id: place_id.clone(), path: "two.bin".into() };

    // Attempt to delete BOTH copies in one batch (each referencing the other as keeper).
    let res = app
        .cleanup_delete_verified_duplicates(
            vec![
                DuplicateDeleteCandidate {
                    target: one.clone(),
                    keeper: two.clone(),
                    expected_size: payload.len() as u64,
                    expected_hash: hash.clone(),
                    hash_kind: "blake3".into(),
                },
                DuplicateDeleteCandidate {
                    target: two.clone(),
                    keeper: one.clone(),
                    expected_size: payload.len() as u64,
                    expected_hash: hash.clone(),
                    hash_kind: "blake3".into(),
                },
            ],
            true,
        )
        .expect("call succeeds cleanly");

    assert!(res.trashed.is_empty());
    assert!(res.deleted_permanently.is_empty());
    assert_eq!(res.skipped_changed.len(), 2);
    assert!(drive_path(&dir, "one.bin").is_file());
    assert!(drive_path(&dir, "two.bin").is_file());

    // Attempt to delete keeper == target.
    let self_res = app
        .cleanup_delete_verified_duplicates(
            vec![DuplicateDeleteCandidate {
                target: one.clone(),
                keeper: one.clone(),
                expected_size: payload.len() as u64,
                expected_hash: hash,
                hash_kind: "blake3".into(),
            }],
            true,
        )
        .expect("call succeeds cleanly");

    assert!(self_res.deleted_permanently.is_empty());
    assert_eq!(self_res.skipped_changed, vec![one]);
    assert!(drive_path(&dir, "one.bin").is_file());
}

#[test]
fn verified_duplicate_delete_supports_sha256_permanent_and_deep_scan() {
    let (dir, app, place_id) = open_test_app();
    let payload = vec![0x99u8; 48_000];
    write_bytes(&drive_path(&dir, "k.dat"), &payload);
    write_bytes(&drive_path(&dir, "c1.dat"), &payload);
    write_bytes(&drive_path(&dir, "c2.dat"), &payload);

    let deep = app.cleanup_scan_with_mode(place_id.clone(), true).expect("deep scan");
    assert!(deep.deep);
    assert_eq!(deep.scanned_files, 3);
    assert_eq!(deep.duplicates.len(), 1);
    assert_eq!(deep.reclaimable_bytes, 2 * payload.len() as u64);

    let sha256 = app
        .file_hash(Spot { place_id: place_id.clone(), path: "k.dat".into() })
        .expect("sha256");

    let res = app
        .cleanup_delete_verified_duplicates(
            vec![DuplicateDeleteCandidate {
                target: Spot { place_id: place_id.clone(), path: "c1.dat".into() },
                keeper: Spot { place_id: place_id.clone(), path: "k.dat".into() },
                expected_size: payload.len() as u64,
                expected_hash: sha256,
                hash_kind: "sha256".into(),
            }],
            true,
        )
        .expect("permanent verified delete");

    assert_eq!(res.deleted_permanently.len(), 1);
    assert_eq!(res.freed_bytes, payload.len() as u64);
    assert_eq!(res.trashed_bytes, 0);
    assert!(drive_path(&dir, "k.dat").is_file());
    assert!(!drive_path(&dir, "c1.dat").exists());
    assert!(drive_path(&dir, "c2.dat").is_file());
}

#[test]
fn cleanup_scan_respects_expired_and_cancelled_operation_budget_during_walk() {
    let (dir, app, place_id) = open_test_app();
    for i in 0..10 {
        write_bytes(&drive_path(&dir, &format!("sub/file_{i}.bin")), &[i as u8; 4096]);
    }

    // 1. Pre-expired deadline stops walk immediately with partial = true.
    let expired = paranoic_app::OperationBudget {
        deadline: std::time::Instant::now() - std::time::Duration::from_secs(1),
        max_bytes: 64 << 20,
        max_entries: 1000,
        max_folders: 1000,
        cancelled: std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false)),
    };
    let report = app
        .cleanup_scan_with_budget(place_id.clone(), false, &expired)
        .expect("expired budget scan");
    assert!(report.partial, "expired budget must report partial = true");
    assert_eq!(report.scanned_files, 0, "expired budget must stop before walking files");

    // 2. Cancelled token stops walk immediately with partial = true.
    let cancelled = paranoic_app::OperationBudget::new(
        std::time::Duration::from_secs(30),
        64 << 20,
        1000,
        1000,
    );
    cancelled.cancelled.store(true, std::sync::atomic::Ordering::Release);
    let report2 = app
        .cleanup_scan_with_budget(place_id, false, &cancelled)
        .expect("cancelled budget scan");
    assert!(report2.partial, "cancelled budget must report partial = true");
    assert_eq!(report2.scanned_files, 0);
}

#[cfg(unix)]
#[test]
fn verified_duplicate_delete_refuses_hardlink_same_inode() {
    let (dir, app, place_id) = open_test_app();
    let payload = vec![0xABu8; 32_768];
    let orig = drive_path(&dir, "orig.bin");
    let link = drive_path(&dir, "hardlink.bin");
    write_bytes(&orig, &payload);
    fs::hard_link(&orig, &link).expect("create hardlink");

    let report = app.cleanup_scan(place_id.clone()).expect("scan");
    assert_eq!(report.duplicates.len(), 1);
    let hash = report.duplicate_hashes[0].clone();

    let res = app
        .cleanup_delete_verified_duplicates(
            vec![DuplicateDeleteCandidate {
                target: Spot { place_id: place_id.clone(), path: "hardlink.bin".into() },
                keeper: Spot { place_id: place_id.clone(), path: "orig.bin".into() },
                expected_size: payload.len() as u64,
                expected_hash: hash,
                hash_kind: "blake3".into(),
            }],
            false,
        )
        .expect("verified duplicate check");

    assert!(res.trashed.is_empty(), "same-inode hardlink must not be treated as separate duplicate");
    assert_eq!(res.skipped_changed.len(), 1);
    assert!(orig.is_file());
    assert!(link.is_file());
}

#[test]
fn vault_text_open_and_save_roundtrip_for_paranoic_and_cryptomator() {
    let (_dir, app, place_id) = open_test_app();
    let pw = b"correct-horse-battery-staple".to_vec();

    for (name, format) in [
        ("notes-paranoic", VaultFormat::Paranoic),
        ("notes-cryptomator", VaultFormat::Cryptomator),
    ] {
        let handle = app
            .vault_create_at(
                Spot { place_id: place_id.clone(), path: String::new() },
                name.into(),
                format,
                pw.clone(),
            )
            .expect("create vault");
        app.vault_add_bytes(handle.clone(), vec![], "secret.md".into(), b"# Initial\nLine 1\n".to_vec())
            .expect("add initial markdown");

        let opened = app
            .vault_text_open(handle.clone(), vec![], "secret.md".into())
            .expect("open text in vault");
        assert_eq!(opened.text, "# Initial\nLine 1\n");

        // First in-place save returns a fresh version token.
        let v2 = app
            .vault_text_save(
                handle.clone(),
                vec![],
                "secret.md".into(),
                opened.version.clone(),
                "# Updated\nLine 2\n".into(),
            )
            .expect("first vault text save");
        assert_ne!(v2, opened.version);

        // Stale version token must be refused with AppError::Changed (nothing overwritten).
        let stale = app.vault_text_save(
            handle.clone(),
            vec![],
            "secret.md".into(),
            opened.version,
            "should fail".into(),
        );
        assert!(matches!(stale, Err(paranoic_app::AppError::Changed)));

        // Second consecutive save using the updated version token succeeds.
        let _v3 = app
            .vault_text_save(
                handle.clone(),
                vec![],
                "secret.md".into(),
                v2,
                "# Final\nLine 3\n".into(),
            )
            .expect("second vault text save");

        let reread = app
            .vault_text_open(handle.clone(), vec![], "secret.md".into())
            .expect("reread final text");
        assert_eq!(reread.text, "# Final\nLine 3\n");
        let _ = app.vault_lock(handle);
    }
}


