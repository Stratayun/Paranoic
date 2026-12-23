//! Regression tests for the application layer.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use paranoic_app::{AppError, AppLockState, TrashTarget, TRASH_DIR};
use paranoic_tests::{Temp, TestApp};
use std::time::{SystemTime, UNIX_EPOCH};

const DAY: u64 = 86_400_000;
fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64
}

/// 7-day retention, the app simply not opened for 6 days. Nobody touched the clock.
#[test]
fn t1_a_normal_week_away_does_not_pause_auto_purge() {
    let t = TestApp::new();
    let base = now();
    t.put("old.txt", b"x");
    t.app
        .trash_move_at_for_test(vec![TrashTarget { at: t.at("old.txt"), folder: false }], base)
        .unwrap();
    assert_eq!(t.app.trash_purge_expired_at_for_test(7, base + 2 * DAY, false).unwrap(), 0);
    let purged = t.app.trash_purge_expired_at_for_test(7, base + 8 * DAY, false).unwrap();
    let paused = t.app.trash_stats().clock_jump_paused;
    assert!(
        purged == 1 && !paused,
        "a normal 6-day absence must not be treated as a clock jump: purged {purged}, paused {paused}"
    );
}

/// Damaged `.volume-id`; the next trash operation MUST heal from verified physical
/// payloads instead of writing a fresh id over it and stranding earlier items.
#[test]
fn t2_a_damaged_volume_id_does_not_strand_earlier_items() {
    let t = TestApp::new();
    t.put("a.txt", b"first");
    let first = t.app.trash_move(vec![TrashTarget { at: t.at("a.txt"), folder: false }]).unwrap();
    let id = first.succeeded_ids[0].clone();
    std::fs::write(t.docs_dir.join(TRASH_DIR).join(".volume-id"), b"").unwrap();
    t.put("b.txt", b"second");
    t.app.trash_move(vec![TrashTarget { at: t.at("b.txt"), folder: false }]).unwrap();
    let restored = t.app.trash_restore(vec![id]).unwrap();
    assert!(
        t.read("a.txt").is_some(),
        "a.txt must still be restorable after damaged .volume-id: {:?}",
        restored.failed
    );
}

/// A damaged `.volume-id` with NO matching payloads refuses to overwrite silently,
/// and manual `trash_rebind_volume` rebinds only entries whose payloads physically exist on disk.
#[test]
fn t2b_manual_volume_rebind_and_no_silent_clobber() {
    let t = TestApp::new();
    t.put("keep.txt", b"payload");
    let first = t.app.trash_move(vec![TrashTarget { at: t.at("keep.txt"), folder: false }]).unwrap();
    let id = first.succeeded_ids[0].clone();

    // Simulate a different valid `.volume-id` on disk: entry becomes unavailable until explicit rebind.
    std::fs::write(t.docs_dir.join(TRASH_DIR).join(".volume-id"), b"replaced-volume-id").unwrap();
    let blocked = t.app.trash_restore(vec![id.clone()]).unwrap();
    assert_eq!(blocked.succeeded_ids.len(), 0);

    // Explicit user action rebinds only physically present payloads.
    let rebound = t.app.trash_rebind_volume(&t.docs.id).unwrap();
    assert_eq!(rebound, 1);
    let ok = t.app.trash_restore(vec![id]).unwrap();
    assert_eq!(ok.succeeded_ids.len(), 1);
    assert_eq!(t.read("keep.txt").as_deref(), Some(b"payload".as_slice()));

    // Now trash is empty; corrupt `.volume-id` to empty bytes: must refuse to silently overwrite.
    std::fs::write(t.docs_dir.join(TRASH_DIR).join(".volume-id"), b"").unwrap();
    t.put("c.txt", b"nope");
    let res = t.app.trash_move(vec![TrashTarget { at: t.at("c.txt"), folder: false }]).unwrap();
    assert_eq!(res.succeeded_ids.len(), 0);
    assert_eq!(res.failed.len(), 1);
    assert_eq!(res.failed[0].error, AppError::Unavailable);
    assert_eq!(std::fs::read(t.docs_dir.join(TRASH_DIR).join(".volume-id")).unwrap(), b"");
}

/// Restore MUST NOT create missing parent folders outside the place through a symlink.
#[cfg(unix)]
#[test]
fn t3_restore_never_creates_folders_outside_place_through_symlink() {
    let t = TestApp::new();
    let outside = Temp::new("audit-outside");
    t.put("A/B/c.txt", b"secret");
    let moved = t.app.trash_move(vec![TrashTarget { at: t.at("A/B/c.txt"), folder: false }]).unwrap();
    std::fs::remove_dir_all(t.docs_dir.join("A")).unwrap();
    std::os::unix::fs::symlink(outside.path(), t.docs_dir.join("A")).unwrap();

    let res = t.app.trash_restore(moved.succeeded_ids.clone()).unwrap();
    assert_eq!(res.succeeded_ids.len(), 0);
    assert!(!outside.path().join("B").exists(), "restore created a folder outside the place through a link");

    // Same guarantee for `trash_restore_to`.
    let err = t.app.trash_restore_to(
        moved.succeeded_ids[0].clone(),
        t.at("A/C/D"),
        Some("escaped.txt".into()),
    );
    assert!(matches!(err, Err(AppError::Denied)));
    assert!(!outside.path().join("C").exists(), "trash_restore_to created a folder outside the place");
}

/// A regular folder containing a nested encrypted vault MUST NOT be silently moved to Trash.
#[test]
fn t4_nested_encrypted_vault_inside_folder_is_refused_by_trash() {
    let t = TestApp::new();
    t.put("Docs/notes.txt", b"hello");
    t.put("Docs/Sub/MyVault/paranoic.vault", b"PRNVLT01fakeheader");

    let res = t.app.trash_move(vec![TrashTarget { at: t.at("Docs"), folder: true }]).unwrap();
    assert_eq!(res.succeeded_ids.len(), 0);
    assert_eq!(res.failed.len(), 1);
    assert_eq!(res.failed[0].error, AppError::Unsupported);
    assert!(t.docs_dir.join("Docs/Sub/MyVault/paranoic.vault").exists());
    assert_eq!(t.app.trash_count().unwrap(), 0);
}

/// Biometric app unlock requires a genuine one-shot JNI token from `bio_handoff`.
#[test]
fn t5_app_lock_biometric_unlock_requires_valid_one_shot_token() {
    let t = TestApp::new();
    t.app.app_lock_set(vec![], b"Secret-Pass-123".to_vec()).unwrap();
    t.app.lock_all();
    assert_eq!(t.app.app_lock_status().unwrap().state, AppLockState::Locked);

    // Empty or forged token MUST be refused.
    assert!(matches!(t.app.app_lock_mark_biometric_unlocked(""), Err(AppError::Denied)));
    assert!(matches!(t.app.app_lock_mark_biometric_unlocked("forged-token"), Err(AppError::Denied)));
    assert_eq!(t.app.app_lock_status().unwrap().state, AppLockState::Locked);

    // Genuine one-shot token unlocks once and cannot be replayed.
    let token = paranoic_bridge::bio_handoff::stash_app_lock_token().unwrap();
    t.app.app_lock_mark_biometric_unlocked(&token).unwrap();
    assert_eq!(t.app.app_lock_status().unwrap().state, AppLockState::Unlocked);

    t.app.lock_all();
    assert!(matches!(t.app.app_lock_mark_biometric_unlocked(&token), Err(AppError::Denied)));
    assert_eq!(t.app.app_lock_status().unwrap().state, AppLockState::Locked);
}
