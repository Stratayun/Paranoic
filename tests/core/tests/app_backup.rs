//! Integration test for encrypted internal-memory backup and non-overwriting restore.

use paranoic_app::{AppError, Spot};
use paranoic_tests::{Temp, TestApp};

#[test]
fn internal_backup_encrypts_verifies_and_restores_without_overwriting() {
    let t = TestApp::new();
    let places = t.app.places().expect("places");
    let own_id = places.iter().find(|p| !p.removable).expect("own place").id.clone();

    // Populate internal memory («В приложении»): root file, nested file, and empty folder.
    let ws = &t.workspace_dir;
    std::fs::write(ws.join("notes.txt"), b"original secret note").expect("write notes");
    std::fs::create_dir_all(ws.join("Docs/Scans")).expect("create Docs/Scans");
    std::fs::write(ws.join("Docs/Scans/passport.txt"), b"scan payload 12345").expect("write scan");
    std::fs::create_dir_all(ws.join("EmptyFolder")).expect("create EmptyFolder");

    // External destination folder (simulating phone storage / USB / SD).
    let ext = Temp::new("backup-dest");
    let ext_place = t.app.attach_folder(ext.path().display().to_string()).expect("attach dest");
    let ext_root = Spot { place_id: ext_place.id.clone(), path: String::new() };
    let own_root = Spot { place_id: own_id.clone(), path: String::new() };

    // 1. Refuse backing up internal memory into itself and refuse short passwords.
    let err_self = t.app.create_internal_backup(own_root, "backup".into(), b"strong-pass-123".to_vec());
    assert!(matches!(err_self, Err(AppError::Invalid)));
    let err_short = t.app.create_internal_backup(ext_root.clone(), "backup".into(), b"short".to_vec());
    assert!(matches!(err_short, Err(AppError::WeakPassword)));

    // 2. Create encrypted backup into external folder.
    let res = t.app
        .create_internal_backup(ext_root.clone(), "my-backup-2026".into(), b"strong-pass-123".to_vec())
        .expect("create backup");
    assert_eq!(res.output_name, "my-backup-2026.paranoic");
    assert_eq!(res.files_count, 2);
    assert_eq!(res.dirs_count, 3); // Docs, Docs/Scans, EmptyFolder
    assert!(res.bytes > 0);

    let backup_path = ext.path().join(&res.output_name);
    let raw_cipher = std::fs::read(&backup_path).expect("read ciphertext");
    assert_eq!(&raw_cipher[..8], b"PRNFIL01");
    assert!(!raw_cipher.windows(b"original secret note".len()).any(|w| w == b"original secret note"));
    assert!(!raw_cipher.windows(b"scan payload 12345".len()).any(|w| w == b"scan payload 12345"));

    // 3. Second backup with the same name must not overwrite existing backup.
    let res2 = t.app
        .create_internal_backup(ext_root.clone(), "my-backup-2026".into(), b"strong-pass-123".to_vec())
        .expect("create second backup");
    assert_eq!(res2.output_name, "my-backup-2026 (2).paranoic");

    let backup_spot = Spot { place_id: ext_place.id.clone(), path: res.output_name.clone() };

    // 4. Wrong password is rejected cleanly.
    let wrong = t.app.restore_internal_backup(backup_spot.clone(), b"wrong-pass-999".to_vec());
    assert!(matches!(wrong, Err(AppError::WrongPassword)));

    // 5. Simulate partial loss + local edit: delete scan & EmptyFolder, edit notes.txt.
    std::fs::remove_file(ws.join("Docs/Scans/passport.txt")).expect("remove scan");
    std::fs::remove_dir(ws.join("EmptyFolder")).expect("remove EmptyFolder");
    std::fs::write(ws.join("notes.txt"), b"edited locally after backup").expect("edit notes");

    // 6. Restore: deleted file & empty folder return; edited file is NOT overwritten (saved side-by-side).
    let restored = t.app
        .restore_internal_backup(backup_spot.clone(), b"strong-pass-123".to_vec())
        .expect("restore backup");
    assert_eq!(restored.restored_files, 2); // passport.txt + notes (restored).txt
    assert_eq!(restored.restored_dirs, 1);  // EmptyFolder
    assert_eq!(restored.skipped_existing, 0);

    assert_eq!(std::fs::read(ws.join("Docs/Scans/passport.txt")).expect("restored scan"), b"scan payload 12345");
    assert!(ws.join("EmptyFolder").is_dir());
    assert_eq!(std::fs::read(ws.join("notes.txt")).expect("local notes kept"), b"edited locally after backup");
    assert_eq!(
        std::fs::read(ws.join("notes (restored).txt")).expect("side-by-side restored notes"),
        b"original secret note"
    );

    // 7. Repeating restore while `notes.txt` STILL differs MUST NOT create `notes (restored 2).txt`
    // because `notes (restored).txt` already matches the backup hash.
    let repeated_conflict = t.app
        .restore_internal_backup(backup_spot.clone(), b"strong-pass-123".to_vec())
        .expect("repeat restore with side-by-side copy");
    assert_eq!(repeated_conflict.restored_files, 0);
    assert_eq!(repeated_conflict.skipped_existing, 2);
    assert!(!ws.join("notes (restored 2).txt").exists(), "duplicate restored copy must not be created");

    // 8. Restoring into an identical state skips byte-identical files cleanly.
    std::fs::write(ws.join("notes.txt"), b"original secret note").expect("align notes");
    let restored_again = t.app
        .restore_internal_backup(backup_spot, b"strong-pass-123".to_vec())
        .expect("restore identical");
    assert_eq!(restored_again.restored_files, 0);
    assert_eq!(restored_again.skipped_existing, 2);
}

/// Multi-page (> 64 KiB) ephemeral encrypted temp ZIP and 150-file
/// backup via DeferredArchiveSource round-trip byte-identically without holding descriptors open.
#[test]
fn backup_large_collection_and_multipage_ephemeral_temp_roundtrip() {
    let t = TestApp::new();
    let ws = &t.workspace_dir;
    std::fs::create_dir_all(ws.join("Many")).expect("create Many");

    // 150 files + one 200 KiB incompressible-like file spanning multiple 64 KiB encrypted temp pages.
    let big: Vec<u8> = (0..(200 * 1024)).map(|i| ((i * 73 + 19) ^ (i >> 3)) as u8).collect();
    std::fs::write(ws.join("big_payload.bin"), &big).expect("write big");
    for i in 0..150u32 {
        std::fs::write(ws.join(format!("Many/f_{i:03}.txt")), format!("entry-{i}-payload")).expect("write small");
    }

    let ext = Temp::new("backup-large-dest");
    let ext_place = t.app.attach_folder(ext.path().display().to_string()).expect("attach dest");
    let ext_root = Spot { place_id: ext_place.id.clone(), path: String::new() };

    let created = t.app
        .create_internal_backup(ext_root, "large-collection".into(), b"strong-pass-123".to_vec())
        .expect("create large backup");
    assert_eq!(created.files_count, 151);

    // Wipe internal data and restore from scratch.
    std::fs::remove_file(ws.join("big_payload.bin")).expect("remove big");
    std::fs::remove_dir_all(ws.join("Many")).expect("remove Many");

    let backup_spot = Spot { place_id: ext_place.id.clone(), path: created.output_name };
    let restored = t.app
        .restore_internal_backup(backup_spot, b"strong-pass-123".to_vec())
        .expect("restore large backup");
    assert_eq!(restored.restored_files, 151);
    assert_eq!(restored.skipped_existing, 0);
    assert_eq!(std::fs::read(ws.join("big_payload.bin")).expect("read big"), big);
    assert_eq!(std::fs::read_to_string(ws.join("Many/f_149.txt")).expect("read last"), "entry-149-payload");
}
