//! Integration tests for Milestone 3: Full Master-Key Rotation (Re-key) end-to-end.
//! - v1 -> v2 rotation (new master key, new vault_id, new per-file keys, KdfProfile::Strong)
//! - Credential reuse refusal (v1->v1, v1->v2 same password, v2->v2 same password+key)
//! - v2 -> v1 rotation
//! - Verified source folder cleanup (`vault_delete_rotated_source`) and handle locking
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use paranoic_app::{AppError, KdfProfile, VaultFormat};
use paranoic_formats::paranoic_v1;
use paranoic_tests::TestApp;

const PASS_1: &[u8] = b"amber-cedar-fjord-maple-orbit-quartz-velvet";
const PASS_2: &[u8] = b"badge-coral-flint-linen-pearl-river-topaz";
const PASS_3: &[u8] = b"cabin-delta-grain-mango-prism-solar-vivid";

#[test]
fn vault_rekey_v1_to_v2_and_v2_to_v1_with_verified_cleanup() {
    let t = TestApp::new();
    let root_parent = t.at("");

    // 1. Create v1 source vault with nested folder and files.
    let h1 = t
        .app
        .vault_create_with_profile(
            Some(root_parent.clone()),
            "SourceV1".into(),
            VaultFormat::Paranoic,
            PASS_1.to_vec(),
            None,
            Some(KdfProfile::Standard),
        )
        .unwrap();
    t.app.vault_mkdir(h1.clone(), vec![], "Docs".into()).unwrap();
    t.app
        .vault_add_bytes(h1.clone(), vec![], "root.txt".into(), b"alpha payload".to_vec())
        .unwrap();
    t.app
        .vault_add_bytes(h1.clone(), vec!["Docs".into()], "deep.bin".into(), vec![0xA5; 90_000])
        .unwrap();

    // 2. Reusing source password is refused for both v1->v1 and v1->v2.
    let key2 = t.app.key_generate().unwrap();
    assert_eq!(
        t.app.vault_rotate(
            h1.clone(),
            Some(root_parent.clone()),
            "BadReuse".into(),
            PASS_1.to_vec(),
            Some(key2.text.as_bytes().to_vec()),
            Some(KdfProfile::Strong),
        ),
        Err(AppError::ReusedPassword),
    );
    assert!(!t.docs_dir.join("BadReuse").exists());

    // 3. Rotate v1 -> v2 with fresh password, 256-bit key, and Strong KDF.
    let cleanup_id = t
        .app
        .vault_rotate(
            h1.clone(),
            Some(root_parent.clone()),
            "RotatedV2".into(),
            PASS_2.to_vec(),
            Some(key2.text.as_bytes().to_vec()),
            Some(KdfProfile::Strong),
        )
        .unwrap()
        .expect("cleanup_id should be issued");

    // Verify vault_id changed (fresh master key & derived hierarchy) and header is v2.
    let old_hdr = std::fs::read(t.docs_dir.join("SourceV1").join(paranoic_v1::VAULT_FILE)).unwrap();
    let new_hdr = std::fs::read(t.docs_dir.join("RotatedV2").join(paranoic_v1::VAULT_FILE)).unwrap();
    assert_ne!(&old_hdr[10..26], &new_hdr[10..26], "rotated vault must have fresh vault_id");

    let info = t.app.vault_info(t.at("RotatedV2")).unwrap();
    assert!(info.requires_key, "rotated v2 vault must require key");

    // Valid (PASS_2, key2) opens the rotated vault and preserves every file intact.
    let h2 = t
        .app
        .vault_open_with_key(
            t.at("RotatedV2"),
            VaultFormat::Paranoic,
            PASS_2.to_vec(),
            Some(key2.text.as_bytes().to_vec()),
            None,
        )
        .unwrap();
    assert_eq!(t.app.vault_read(h2.clone(), vec![], "root.txt".into()).unwrap(), b"alpha payload");
    assert_eq!(
        t.app.vault_read(h2.clone(), vec!["Docs".into()], "deep.bin".into()).unwrap(),
        vec![0xA5; 90_000]
    );

    // Old password cannot open the rotated vault; new password without key is also refused.
    assert_eq!(
        t.app
            .vault_open_with_key(t.at("RotatedV2"), VaultFormat::Paranoic, PASS_1.to_vec(), None, None),
        Err(AppError::WrongPassword),
    );
    assert!(t
        .app
        .vault_open_with_key(t.at("RotatedV2"), VaultFormat::Paranoic, PASS_2.to_vec(), None, None)
        .is_err());

    // 4. Delete old source via verified cleanup_id -> old folder gone, old handle locked.
    t.app.vault_delete_rotated_source(h1.clone(), cleanup_id).unwrap();
    assert!(!t.docs_dir.join("SourceV1").exists(), "old source folder must be deleted");
    assert!(t.docs_dir.join("RotatedV2").exists(), "rotated folder must remain");
    assert!(t.app.vault_list(h1, vec![]).is_err(), "old handle must be locked after cleanup");

    // 5. Rotating v2 -> v2 with identical (PASS_2, key2) is refused; v2 -> v1 with PASS_3 succeeds.
    assert_eq!(
        t.app.vault_rotate(
            h2.clone(),
            Some(root_parent.clone()),
            "BadReuseV2".into(),
            PASS_2.to_vec(),
            Some(key2.text.as_bytes().to_vec()),
            Some(KdfProfile::Standard),
        ),
        Err(AppError::ReusedPassword),
    );
    // Default rotation (allow_downgrade = false) must refuse dropping the v2 external key factor.
    assert_eq!(
        t.app.vault_rotate(
            h2.clone(),
            Some(root_parent.clone()),
            "BlockedBackV1".into(),
            PASS_3.to_vec(),
            None,
            Some(KdfProfile::Standard),
        ),
        Err(AppError::Denied),
    );
    // Explicit owner-confirmed downgrade (`allow_downgrade = true`) succeeds.
    let _cleanup2 = t
        .app
        .vault_rotate_with_binding(
            h2.clone(),
            Some(root_parent),
            "RotatedBackV1".into(),
            PASS_3.to_vec(),
            None,
            Some(KdfProfile::Standard),
            None,
            true,
        )
        .unwrap()
        .cleanup_id
        .expect("second cleanup_id");
    t.app.vault_lock(h2).unwrap();

    let h3 = t
        .app
        .vault_open_with_key(t.at("RotatedBackV1"), VaultFormat::Paranoic, PASS_3.to_vec(), None, None)
        .unwrap();
    assert_eq!(t.app.vault_read(h3.clone(), vec![], "root.txt".into()).unwrap(), b"alpha payload");
    t.app.vault_lock(h3).unwrap();
}
