//! Integration tests for Milestone 4: Optional Hardware Device-Binding (`FLAG_DEVICE_BOUND = 0x04`)
//! + mandatory Recovery Key on Paranoic vaults (v1 and v2).
//!
//! Covers:
//! - Honest unavailability refusal when no hardware binder exists
//! - Same-device creation (with automatic mandatory recovery key) & unlock (v1 and v2)
//! - Password change preserving `FLAG_DEVICE_BOUND` on the same device
//! - Tampering with `FLAG_DEVICE_BOUND` bit rejected by header HMAC-SHA256
//! - Cross-device refusal (different chip key -> WrongPassword; missing binder -> DeviceKey)
//! - Mandatory Recovery Key unlocking on a replacement device (v1 & v2), clearing `FLAG_DEVICE_BOUND`
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::sync::Arc;

use paranoic_app::{App, AppError, KdfProfile, PlatformKeys, Spot, StartConfig, VaultDeviceBinder, VaultFormat};
use paranoic_formats::paranoic_v1::{self as pv1, FLAG_DEVICE_BOUND};
use paranoic_tests::Temp;

struct MockVaultBinder {
    chip_secret: [u8; 32],
}

impl VaultDeviceBinder for MockVaultBinder {
    fn available(&self) -> bool { true }
    fn derive_secret(&self, vault_id: &[u8; 16], _create: bool) -> Option<[u8; 32]> {
        let mut h = blake3::Hasher::new_keyed(&self.chip_secret);
        h.update(b"paranoic/vault/device-bind/v1");
        h.update(vault_id);
        Some(*h.finalize().as_bytes())
    }
}

fn start_device(state: &std::path::Path, workspace: &std::path::Path, chip: Option<[u8; 32]>) -> (Arc<App>, String) {
    let keys = PlatformKeys {
        vault_binder: chip.map(|c| Arc::new(MockVaultBinder { chip_secret: c }) as Arc<dyn VaultDeviceBinder>),
        ..PlatformKeys::default()
    };
    let app = App::start_with(
        StartConfig {
            state_root: state.to_string_lossy().into_owned(),
            workspace_root: workspace.to_string_lossy().into_owned(),
            pdfium_library: String::new(),
            pdf_worker: String::new(),
        },
        keys,
    )
    .unwrap();
    let own = app.places().unwrap().into_iter().find(|p| !p.removable).unwrap().id;
    (app, own)
}

#[test]
fn device_bound_vault_requires_chip_on_same_device_and_recovers_on_new_device() {
    let tmp = Temp::new("vault-device-bind");
    let shared_workspace = tmp.path().join("shared_ws");
    std::fs::create_dir_all(&shared_workspace).unwrap();

    // 1. Device without hardware binder refuses device-bound creation honestly.
    let (no_chip, own_no_chip) = start_device(&tmp.path().join("state_no_chip"), &shared_workspace, None);
    assert!(!no_chip.vault_device_binding_available());
    assert_eq!(
        no_chip.vault_create_with_binding(
            Some(Spot { place_id: own_no_chip.clone(), path: String::new() }),
            "Refused".into(),
            VaultFormat::Paranoic,
            b"amber-cedar-fjord-maple-orbit-quartz-velvet".to_vec(),
            None,
            Some(KdfProfile::Standard),
            true,
        ),
        Err(AppError::DeviceKey),
    );
    drop(no_chip);

    // 2. Device A (chip A) creates a v1 device-bound vault and a v2 device-bound vault.
    let (dev_a, own_a) = start_device(&tmp.path().join("state_a"), &shared_workspace, Some([0x11; 32]));
    assert!(dev_a.vault_device_binding_available());

    let pass_v1 = b"amber-cedar-fjord-maple-orbit-quartz-velvet";
    let pass_v1_next = b"badge-coral-flint-linen-pearl-river-topaz";
    let created_v1 = dev_a
        .vault_create_with_binding(
            Some(Spot { place_id: own_a.clone(), path: String::new() }),
            "BoundV1".into(),
            VaultFormat::Paranoic,
            pass_v1.to_vec(),
            None,
            Some(KdfProfile::Standard),
            true,
        )
        .unwrap();
    let recovery_v1 = created_v1.recovery_key.expect("mandatory recovery key must be issued for device-bound vault");
    dev_a
        .vault_add_bytes(created_v1.handle.clone(), vec![], "doc.txt".into(), b"bound v1 data".to_vec())
        .unwrap();
    // Password change on the same device preserves FLAG_DEVICE_BOUND.
    dev_a
        .vault_change_password(created_v1.handle.clone(), pass_v1.to_vec(), pass_v1_next.to_vec())
        .unwrap();
    dev_a.vault_lock(created_v1.handle).unwrap();

    // Header reports device_bound = true and opens on Device A with the new password.
    let spot_v1 = Spot { place_id: own_a.clone(), path: "BoundV1".into() };
    let info_v1 = dev_a.vault_info(spot_v1.clone()).unwrap();
    assert!(!info_v1.requires_key);
    assert!(info_v1.device_bound);
    let reopened_a = dev_a
        .vault_open_with_key(spot_v1.clone(), VaultFormat::Paranoic, pass_v1_next.to_vec(), None, None)
        .unwrap();
    assert_eq!(dev_a.vault_read(reopened_a.clone(), vec![], "doc.txt".into()).unwrap(), b"bound v1 data");
    dev_a.vault_lock(reopened_a).unwrap();

    // Also create a v2 (key+password) device-bound vault on Device A.
    let key_v2 = dev_a.key_generate().unwrap();
    let pass_v2 = b"cabin-delta-grain-mango-prism-solar-vivid";
    let created_v2 = dev_a
        .vault_create_with_binding(
            Some(Spot { place_id: own_a.clone(), path: String::new() }),
            "BoundV2".into(),
            VaultFormat::Paranoic,
            pass_v2.to_vec(),
            Some(key_v2.text.as_bytes().to_vec()),
            Some(KdfProfile::Standard),
            true,
        )
        .unwrap();
    let recovery_v2 = created_v2.recovery_key.expect("mandatory recovery key must be issued for v2 device-bound vault");
    dev_a
        .vault_add_bytes(created_v2.handle.clone(), vec![], "v2.txt".into(), b"bound v2 data".to_vec())
        .unwrap();
    dev_a.vault_lock(created_v2.handle).unwrap();

    let spot_v2 = Spot { place_id: own_a, path: "BoundV2".into() };
    let info_v2 = dev_a.vault_info(spot_v2.clone()).unwrap();
    assert!(info_v2.requires_key);
    assert!(info_v2.device_bound);
    let reopened_v2 = dev_a
        .vault_open_with_key(
            spot_v2,
            VaultFormat::Paranoic,
            pass_v2.to_vec(),
            Some(key_v2.text.as_bytes().to_vec()),
            None,
        )
        .unwrap();
    assert_eq!(dev_a.vault_read(reopened_v2.clone(), vec![], "v2.txt".into()).unwrap(), b"bound v2 data");
    dev_a.vault_lock(reopened_v2).unwrap();

    // 3. Tampering with FLAG_DEVICE_BOUND bit in header bytes must fail HMAC authentication.
    let hdr_path = shared_workspace.join("BoundV1").join(pv1::VAULT_FILE);
    let orig_hdr = std::fs::read(&hdr_path).unwrap();
    let mut tampered = orig_hdr.clone();
    let orig_flags = u16::from_le_bytes([tampered[26], tampered[27]]);
    assert_ne!(orig_flags & FLAG_DEVICE_BOUND, 0);
    let cleared = (orig_flags & !FLAG_DEVICE_BOUND).to_le_bytes();
    tampered[26] = cleared[0];
    tampered[27] = cleared[1];
    assert!(pv1::unlock(&tampered, pass_v1_next, &mut || Ok(())).is_err());
    assert!(pv1::unlock_recovery(&tampered, &pv1::parse_recovery_text(&recovery_v1).unwrap()).is_err());
    drop(dev_a);

    // 4. Device B (different chip B) cannot open BoundV1 with password alone.
    let (dev_b, own_b) = start_device(&tmp.path().join("state_b"), &shared_workspace, Some([0x22; 32]));
    let spot_b_v1 = Spot { place_id: own_b.clone(), path: "BoundV1".into() };
    assert_eq!(
        dev_b.vault_open_with_key(spot_b_v1.clone(), VaultFormat::Paranoic, pass_v1_next.to_vec(), None, None),
        Err(AppError::WrongPassword),
    );
    drop(dev_b);

    // 5. Replacement device with NO hardware binder gets AppError::DeviceKey on password open,
    //    then recovers BOTH BoundV1 and BoundV2 cleanly using their mandatory recovery keys!
    let (dev_c, own_c) = start_device(&tmp.path().join("state_c"), &shared_workspace, None);
    let spot_c_v1 = Spot { place_id: own_c.clone(), path: "BoundV1".into() };
    let spot_c_v2 = Spot { place_id: own_c, path: "BoundV2".into() };

    assert_eq!(
        dev_c.vault_open_with_key(spot_c_v1.clone(), VaultFormat::Paranoic, pass_v1_next.to_vec(), None, None),
        Err(AppError::DeviceKey),
    );

    let recovered_pass = b"eagle-frost-harbor-ivory-joker-lemon-noble";
    let rec_h1 = dev_c
        .vault_recover_at(spot_c_v1.clone(), recovery_v1.as_bytes().to_vec(), recovered_pass.to_vec())
        .unwrap();
    assert_eq!(dev_c.vault_read(rec_h1.clone(), vec![], "doc.txt".into()).unwrap(), b"bound v1 data");
    dev_c.vault_lock(rec_h1).unwrap();
    // Recovery cleared FLAG_DEVICE_BOUND so the new password works directly on Device C.
    assert!(!dev_c.vault_info(spot_c_v1.clone()).unwrap().device_bound);
    let open_after_rec1 = dev_c
        .vault_open_with_key(spot_c_v1, VaultFormat::Paranoic, recovered_pass.to_vec(), None, None)
        .unwrap();
    assert_eq!(dev_c.vault_read(open_after_rec1.clone(), vec![], "doc.txt".into()).unwrap(), b"bound v1 data");
    dev_c.vault_lock(open_after_rec1).unwrap();

    // Also recover v2 device-bound vault cleanly using its mandatory recovery key!
    let rec_h2 = dev_c
        .vault_recover_at(spot_c_v2.clone(), recovery_v2.as_bytes().to_vec(), recovered_pass.to_vec())
        .unwrap();
    assert_eq!(dev_c.vault_read(rec_h2.clone(), vec![], "v2.txt".into()).unwrap(), b"bound v2 data");
    dev_c.vault_lock(rec_h2).unwrap();
    let info_after_rec2 = dev_c.vault_info(spot_c_v2.clone()).unwrap();
    assert!(!info_after_rec2.device_bound);
    assert!(!info_after_rec2.requires_key);
    let open_after_rec2 = dev_c
        .vault_open_with_key(spot_c_v2, VaultFormat::Paranoic, recovered_pass.to_vec(), None, None)
        .unwrap();
    assert_eq!(dev_c.vault_read(open_after_rec2.clone(), vec![], "v2.txt".into()).unwrap(), b"bound v2 data");
    dev_c.vault_lock(open_after_rec2).unwrap();
}

/// Full master-key rotation (Re-key) of device-bound vaults (both v1+device and
/// v2+key+device) MUST preserve `FLAG_DEVICE_BOUND` by default, issue a fresh mandatory recovery
/// key for the rotated vault, reject password reuse, and allow unbinding only via explicit opt-out.
#[test]
fn device_bound_rekey_preserves_binding_issues_recovery_and_refuses_downgrade() {
    let tmp = Temp::new("vault-rekey-device-bind");
    let shared_workspace = tmp.path().join("shared_ws");
    std::fs::create_dir_all(&shared_workspace).unwrap();

    let (dev_a, own_a) = start_device(&tmp.path().join("state_a"), &shared_workspace, Some([0x33; 32]));
    let root = Spot { place_id: own_a.clone(), path: String::new() };

    // 1. Create v1 device-bound vault and rotate with default `device_bind: None`.
    let pass1 = b"alpha-bravo-charlie-delta-echo-foxtrot-golf";
    let pass2 = b"hotel-india-juliet-kilo-lima-mango-november";
    let created_v1 = dev_a
        .vault_create_with_binding(
            Some(root.clone()),
            "RekeyDevV1".into(),
            VaultFormat::Paranoic,
            pass1.to_vec(),
            None,
            Some(KdfProfile::Standard),
            true,
        )
        .unwrap();
    dev_a.vault_add_bytes(created_v1.handle.clone(), vec![], "secret.txt".into(), b"v1-payload".to_vec()).unwrap();

    // Reusing the exact same password on a device-bound vault must be refused!
    assert_eq!(
        dev_a.vault_rotate_with_binding(
            created_v1.handle.clone(),
            Some(root.clone()),
            "RekeyDevV1_Dup".into(),
            pass1.to_vec(),
            None,
            Some(KdfProfile::Standard),
            None,
            false,
        ),
        Err(AppError::ReusedPassword)
    );

    // Default rotation (device_bind = None) MUST preserve device binding and issue a fresh recovery key!
    let rot_v1 = dev_a
        .vault_rotate_with_binding(
            created_v1.handle.clone(),
            Some(root.clone()),
            "RekeyDevV1_Rot".into(),
            pass2.to_vec(),
            None,
            Some(KdfProfile::Standard),
            None,
            false,
        )
        .unwrap();
    assert!(rot_v1.device_bound, "v1 device-bound vault lost device_bound after default Re-key!");
    let new_rec_v1 = rot_v1.recovery_key.expect("rotated device-bound vault must issue a fresh mandatory recovery key");
    assert_ne!(Some(new_rec_v1.clone()), created_v1.recovery_key);

    // Verify rotated header & content on Device A.
    let rot_v1_spot = Spot { place_id: own_a.clone(), path: "RekeyDevV1_Rot".into() };
    let rot_v1_info = dev_a.vault_info(rot_v1_spot.clone()).unwrap();
    assert!(rot_v1_info.device_bound, "encoded header must keep FLAG_DEVICE_BOUND");
    assert!(!rot_v1_info.requires_key);
    let open_rot_v1 = dev_a
        .vault_open_with_key(rot_v1_spot.clone(), VaultFormat::Paranoic, pass2.to_vec(), None, None)
        .unwrap();
    assert_eq!(dev_a.vault_read(open_rot_v1.clone(), vec![], "secret.txt".into()).unwrap(), b"v1-payload");
    dev_a.vault_lock(open_rot_v1).unwrap();

    // Unbinding WITHOUT explicit allow_downgrade must be refused by the Rust API!
    assert_eq!(
        dev_a.vault_rotate_with_binding(
            created_v1.handle.clone(),
            Some(root.clone()),
            "RekeyDevV1_UnboundDenied".into(),
            pass2.to_vec(),
            None,
            Some(KdfProfile::Standard),
            Some(false),
            false,
        ),
        Err(AppError::Denied)
    );

    // Explicit opt-out (`device_bind: Some(false), allow_downgrade: true`) unbinds cleanly only when consciously confirmed.
    let rot_unbound = dev_a
        .vault_rotate_with_binding(
            created_v1.handle.clone(),
            Some(root.clone()),
            "RekeyDevV1_Unbound".into(),
            pass2.to_vec(),
            None,
            Some(KdfProfile::Standard),
            Some(false),
            true,
        )
        .unwrap();
    assert!(!rot_unbound.device_bound);
    assert!(rot_unbound.recovery_key.is_none());
    assert!(!dev_a.vault_info(Spot { place_id: own_a.clone(), path: "RekeyDevV1_Unbound".into() }).unwrap().device_bound);
    dev_a.vault_lock(created_v1.handle).unwrap();

    // 2. Create v2 (key+password+device) vault and rotate -> refuses silent key drop, preserves BOTH key AND device binding!
    let key1 = dev_a.key_generate().unwrap();
    let key2 = dev_a.key_generate().unwrap();
    let created_v2 = dev_a
        .vault_create_with_binding(
            Some(root.clone()),
            "RekeyDevV2".into(),
            VaultFormat::Paranoic,
            pass1.to_vec(),
            Some(key1.text.as_bytes().to_vec()),
            Some(KdfProfile::Standard),
            true,
        )
        .unwrap();
    dev_a.vault_add_bytes(created_v2.handle.clone(), vec![], "v2.bin".into(), b"v2-payload".to_vec()).unwrap();

    // Dropping the external key without allow_downgrade must be refused by the Rust API!
    assert_eq!(
        dev_a.vault_rotate_with_binding(
            created_v2.handle.clone(),
            Some(root.clone()),
            "RekeyDevV2_DropKeyDenied".into(),
            pass2.to_vec(),
            None,
            Some(KdfProfile::Standard),
            None,
            false,
        ),
        Err(AppError::Denied)
    );

    let rot_v2 = dev_a
        .vault_rotate_with_binding(
            created_v2.handle.clone(),
            Some(root),
            "RekeyDevV2_Rot".into(),
            pass2.to_vec(),
            Some(key2.text.as_bytes().to_vec()),
            Some(KdfProfile::Standard),
            None,
            false,
        )
        .unwrap();
    assert!(rot_v2.device_bound, "v2+key+device vault lost device_bound after Re-key!");
    assert!(rot_v2.recovery_key.is_some());
    dev_a.vault_lock(created_v2.handle).unwrap();

    let rot_v2_spot = Spot { place_id: own_a, path: "RekeyDevV2_Rot".into() };
    let rot_v2_info = dev_a.vault_info(rot_v2_spot.clone()).unwrap();
    assert!(rot_v2_info.requires_key && rot_v2_info.device_bound);
    let open_rot_v2 = dev_a
        .vault_open_with_key(
            rot_v2_spot,
            VaultFormat::Paranoic,
            pass2.to_vec(),
            Some(key2.text.as_bytes().to_vec()),
            None,
        )
        .unwrap();
    assert_eq!(dev_a.vault_read(open_rot_v2.clone(), vec![], "v2.bin".into()).unwrap(), b"v2-payload");
    dev_a.vault_lock(open_rot_v2).unwrap();
    drop(dev_a);

    // 3. Another device without chip cannot open the rotated device-bound vault with password alone,
    //    but CAN recover it with the newly issued mandatory recovery key!
    let (dev_b, own_b) = start_device(&tmp.path().join("state_b"), &shared_workspace, None);
    let b_spot = Spot { place_id: own_b, path: "RekeyDevV1_Rot".into() };
    assert_eq!(
        dev_b.vault_open_with_key(b_spot.clone(), VaultFormat::Paranoic, pass2.to_vec(), None, None),
        Err(AppError::DeviceKey)
    );
    let rec_pass = b"oscar-papa-quebec-romeo-sierra-tango-uniform";
    let rec_handle = dev_b.vault_recover_at(b_spot, new_rec_v1.as_bytes().to_vec(), rec_pass.to_vec()).unwrap();
    assert_eq!(dev_b.vault_read(rec_handle.clone(), vec![], "secret.txt".into()).unwrap(), b"v1-payload");
    dev_b.vault_lock(rec_handle).unwrap();
}

/// Hardware-backed creation policy: if Keystore reports software-only (`available() == false`),
/// creating a NEW device-bound vault must be refused, while an ALREADY existing vault on that
/// device remains openable (`create == false`).
#[test]
fn software_only_keystore_blocks_new_binding_but_keeps_existing_vault_openable() {
    use std::sync::atomic::{AtomicBool, Ordering};

    struct ToggleHardwareBinder {
        chip_key: [u8; 32],
        hw_backed: Arc<AtomicBool>,
    }
    impl VaultDeviceBinder for ToggleHardwareBinder {
        fn available(&self) -> bool { self.hw_backed.load(Ordering::SeqCst) }
        fn derive_secret(&self, vault_id: &[u8; 16], create: bool) -> Option<[u8; 32]> {
            if create && !self.hw_backed.load(Ordering::SeqCst) {
                return None;
            }
            let mut h = blake3::Hasher::new_keyed(&self.chip_key);
            h.update(b"paranoic/vault/device-bind/v1");
            h.update(vault_id);
            Some(*h.finalize().as_bytes())
        }
    }

    let tmp = Temp::new("vault-hw-policy");
    let state = tmp.path().join("state");
    let ws = tmp.path().join("ws");
    std::fs::create_dir_all(&state).unwrap();
    std::fs::create_dir_all(&ws).unwrap();
    let hw_flag = Arc::new(AtomicBool::new(true));
    let binder: Arc<dyn VaultDeviceBinder> = Arc::new(ToggleHardwareBinder {
        chip_key: [0x77; 32],
        hw_backed: Arc::clone(&hw_flag),
    });
    let app = App::start_with(
        StartConfig {
            state_root: state.to_string_lossy().into_owned(),
            workspace_root: ws.to_string_lossy().into_owned(),
            pdfium_library: String::new(),
            pdf_worker: String::new(),
        },
        PlatformKeys { vault_binder: Some(binder), ..PlatformKeys::default() },
    )
    .unwrap();
    let own = app.places().unwrap().into_iter().find(|p| !p.removable).unwrap().id;
    let root = Spot { place_id: own.clone(), path: String::new() };
    let pass = b"alpha-bravo-charlie-delta-echo-foxtrot-golf";

    assert!(app.vault_device_binding_available());
    let created = app
        .vault_create_with_binding(Some(root.clone()), "ExistingBound".into(), VaultFormat::Paranoic, pass.to_vec(), None, Some(KdfProfile::Standard), true)
        .unwrap();
    app.vault_add_bytes(created.handle.clone(), vec![], "doc.txt".into(), b"keep-accessible".to_vec()).unwrap();
    app.vault_lock(created.handle).unwrap();

    // Flip to software-only policy: creating NEW device-bound vault must fail, but existing one still opens!
    hw_flag.store(false, Ordering::SeqCst);
    assert!(!app.vault_device_binding_available());
    assert_eq!(
        app.vault_create_with_binding(Some(root), "NewBoundBlocked".into(), VaultFormat::Paranoic, pass.to_vec(), None, Some(KdfProfile::Standard), true),
        Err(AppError::DeviceKey)
    );
    let opened = app
        .vault_open_with_key(Spot { place_id: own, path: "ExistingBound".into() }, VaultFormat::Paranoic, pass.to_vec(), None, None)
        .unwrap();
    assert_eq!(app.vault_read(opened.clone(), vec![], "doc.txt".into()).unwrap(), b"keep-accessible");
    app.vault_lock(opened).unwrap();
}
