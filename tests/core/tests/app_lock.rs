//! The app lock: password to enter the app, stored only as a check value (optionally bound to a
//! device hardware key), with growing waits.
use std::sync::{Arc, Mutex};

use paranoic_app::{App, AppError, LockBinder, PlatformKeys, StartConfig};
use paranoic_tests::{leaks, Temp, TestApp};

const PASSWORD: &[u8] = b"Kingfisher-9071";

/// Simulated hardware chip key (like Android Keystore StrongBox/TEE HMAC).
struct TestChip {
    key: Mutex<Option<[u8; 32]>>,
    seed: u8,
    erased: Mutex<u32>,
}

impl TestChip {
    fn new(seed: u8) -> Arc<Self> {
        Arc::new(Self { key: Mutex::new(None), seed, erased: Mutex::new(0) })
    }
    fn with_existing_key(seed: u8) -> Arc<Self> {
        Arc::new(Self { key: Mutex::new(Some([seed; 32])), seed, erased: Mutex::new(0) })
    }
    fn has_key(&self) -> bool { self.key.lock().unwrap().is_some() }
    fn erase_count(&self) -> u32 { *self.erased.lock().unwrap() }
}

impl LockBinder for TestChip {
    fn available(&self) -> bool { true }
    fn mix(&self, input: &[u8], create: bool) -> Option<[u8; 32]> {
        let mut slot = self.key.lock().unwrap();
        let key = match *slot {
            Some(k) => k,
            None if create => {
                let k = [self.seed; 32];
                *slot = Some(k);
                k
            }
            None => return None,
        };
        Some(*blake3::keyed_hash(&key, input).as_bytes())
    }
    fn erase(&self) {
        *self.key.lock().unwrap() = None;
        *self.erased.lock().unwrap() += 1;
    }
}

fn open_app(state: &std::path::Path, workspace: &std::path::Path, chip: Option<Arc<TestChip>>) -> Arc<App> {
    let keys = PlatformKeys {
        lock_binder: chip.map(|c| c as Arc<dyn LockBinder>),
        ..Default::default()
    };
    App::start_with(StartConfig {
        state_root: state.display().to_string(),
        workspace_root: workspace.display().to_string(),
        pdfium_library: String::new(),
        pdf_worker: String::new(),
    }, keys).unwrap()
}

#[test]
fn set_verify_change_and_remove() {
    let t = TestApp::new();
    assert!(!t.app.app_lock_status().unwrap().set);
    assert!(matches!(t.app.app_lock_verify(PASSWORD.to_vec()), Err(AppError::NotSetUp)));
    assert!(matches!(t.app.app_lock_set(vec![], b"12345".to_vec()), Err(AppError::WeakPassword)), "a password under 6 characters was set");
    t.app.app_lock_set(vec![], PASSWORD.to_vec()).unwrap();
    assert!(t.app.app_lock_status().unwrap().set);
    t.app.app_lock_verify(PASSWORD.to_vec()).unwrap();
    assert!(matches!(t.app.app_lock_verify(b"Kingfisher-9072".to_vec()), Err(AppError::WrongPassword)));
    // Changing or removing needs the current password.
    assert!(t.app.app_lock_set(b"not the password".to_vec(), b"another-one-42".to_vec()).is_err());
    assert!(t.app.app_lock_remove(b"not the password".to_vec()).is_err());
    t.app.app_lock_set(PASSWORD.to_vec(), b"another-one-42".to_vec()).unwrap();
    assert!(matches!(t.app.app_lock_verify(PASSWORD.to_vec()), Err(AppError::WrongPassword)), "the old password still opens");
    t.app.app_lock_verify(b"another-one-42".to_vec()).unwrap();
    t.app.app_lock_remove(b"another-one-42".to_vec()).unwrap();
    assert!(!t.app.app_lock_status().unwrap().set);
}

#[test]
fn wrong_passwords_make_it_wait_and_the_right_one_resets() {
    let t = TestApp::new();
    t.app.app_lock_set(vec![], PASSWORD.to_vec()).unwrap();
    for _ in 0..4 { assert!(matches!(t.app.app_lock_verify(b"wrong-wrong".to_vec()), Err(AppError::WrongPassword))); }
    assert_eq!(t.app.app_lock_status().unwrap().retry_after_ms, 0, "a wait before the fifth mistake");
    assert!(matches!(t.app.app_lock_verify(b"wrong-wrong".to_vec()), Err(AppError::WrongPassword)));
    let wait = t.app.app_lock_status().unwrap().retry_after_ms;
    assert!(wait > 20_000, "no wait after five mistakes: {wait} ms");
    // While waiting even the right password is not checked.
    assert!(matches!(t.app.app_lock_verify(PASSWORD.to_vec()), Err(AppError::RateLimited)));
}

#[test]
fn the_password_is_never_stored() {
    let t = TestApp::new();
    t.app.app_lock_set(vec![], PASSWORD.to_vec()).unwrap();
    t.app.app_lock_verify(PASSWORD.to_vec()).unwrap();
    assert_eq!(leaks(&t.state_dir, PASSWORD), None, "the app password is in the app's state");
}

#[test]
fn hardware_bound_verifier_cannot_be_verified_without_the_same_chip() {
    let temp = Temp::new("app-lock-hw");
    let (state, own) = (temp.path().join("state"), temp.path().join("own"));
    let chip_a = TestChip::new(0xA1);

    let app_a = open_app(&state, &own, Some(Arc::clone(&chip_a)));
    app_a.app_lock_set(vec![], PASSWORD.to_vec()).unwrap();
    assert!(chip_a.has_key(), "hardware key was not created on password setup");
    app_a.app_lock_verify(PASSWORD.to_vec()).unwrap();
    assert!(matches!(app_a.app_lock_verify(b"wrong-pass".to_vec()), Err(AppError::WrongPassword)));
    drop(app_a);

    // Even if app-lock.bin is unsealed, the stored verifier must NOT equal raw Argon2id(password, salt).
    let raw = std::fs::read(state.join("app-lock.bin")).unwrap();
    let lock: serde_json::Value = serde_json::from_slice(&raw[4..]).unwrap();
    assert_eq!(lock["bound"], serde_json::json!(true));
    let salt_hex = lock["salt"].as_str().unwrap();
    let mut salt = [0u8; 16];
    for (i, chunk) in salt_hex.as_bytes().chunks(2).enumerate() {
        salt[i] = u8::from_str_radix(std::str::from_utf8(chunk).unwrap(), 16).unwrap();
    }
    let raw_argon = paranoic_crypto::password_verifier(PASSWORD, &salt).unwrap();
    let raw_argon_hex: String = raw_argon.iter().map(|b| format!("{b:02x}")).collect();
    assert_ne!(lock["verifier"].as_str().unwrap(), raw_argon_hex, "verifier leaks raw Argon2id digest");

    // Copied to another phone with a different chip key: even the right password is refused.
    let chip_b = TestChip::with_existing_key(0xB2);
    let app_b = open_app(&state, &own, Some(chip_b));
    assert!(matches!(app_b.app_lock_verify(PASSWORD.to_vec()), Err(AppError::WrongPassword)));
    drop(app_b);

    // Copied to a phone whose chip never created a key: refused as DeviceKey, no orphan key created.
    let empty_chip = TestChip::new(0xC3);
    let app_empty = open_app(&state, &own, Some(Arc::clone(&empty_chip)));
    assert!(matches!(app_empty.app_lock_verify(PASSWORD.to_vec()), Err(AppError::DeviceKey)));
    assert!(!empty_chip.has_key(), "verify must never auto-create a missing hardware key");
    drop(app_empty);

    // Copied to a host without any hardware binder: refused as DeviceKey.
    let app_none = open_app(&state, &own, None);
    assert!(matches!(app_none.app_lock_verify(PASSWORD.to_vec()), Err(AppError::DeviceKey)));
    drop(app_none);

    // Back on the original phone: right password still opens and removal erases the chip key.
    let app_a2 = open_app(&state, &own, Some(Arc::clone(&chip_a)));
    app_a2.app_lock_verify(PASSWORD.to_vec()).unwrap();
    app_a2.app_lock_remove(PASSWORD.to_vec()).unwrap();
    assert!(!chip_a.has_key(), "removing the app password must erase the hardware key");
    assert_eq!(chip_a.erase_count(), 1);
}

#[test]
fn legacy_unbound_record_upgrades_to_hardware_bound_on_login() {
    let temp = Temp::new("app-lock-upgrade");
    let (state, own) = (temp.path().join("state"), temp.path().join("own"));

    // Legacy v1 install without hardware binder creates an unbound record.
    let old_app = open_app(&state, &own, None);
    old_app.app_lock_set(vec![], PASSWORD.to_vec()).unwrap();
    drop(old_app);

    // After upgrade to a build with hardware binder, first valid login opens AND binds the record.
    let chip = TestChip::new(0xD4);
    let upgraded = open_app(&state, &own, Some(Arc::clone(&chip)));
    upgraded.app_lock_verify(PASSWORD.to_vec()).unwrap();
    assert!(chip.has_key(), "upgrade on verify must bind to the hardware chip");
    drop(upgraded);

    // Now the upgraded state cannot be verified without the chip.
    let without_chip = open_app(&state, &own, None);
    assert!(matches!(without_chip.app_lock_verify(PASSWORD.to_vec()), Err(AppError::DeviceKey)));
    drop(without_chip);

    // With the original chip it keeps working.
    let again = open_app(&state, &own, Some(chip));
    again.app_lock_verify(PASSWORD.to_vec()).unwrap();
}

/// Toggleable authenticated sealer simulating Android Keystore outages.
struct FlakySealer {
    locked: std::sync::atomic::AtomicBool,
    key: [u8; 32],
}

impl FlakySealer {
    fn new(seed: u8) -> Arc<Self> {
        Arc::new(Self {
            locked: std::sync::atomic::AtomicBool::new(false),
            key: [seed; 32],
        })
    }
    fn set_locked(&self, v: bool) {
        self.locked.store(v, std::sync::atomic::Ordering::SeqCst);
    }
}

impl paranoic_bridge::RecordSealer for FlakySealer {
    fn available(&self) -> bool { true }
    fn established(&self) -> bool { true }
    fn seal(&self, data: Vec<u8>) -> paranoic_bridge::HostBytes {
        if self.locked.load(std::sync::atomic::Ordering::SeqCst) {
            return paranoic_bridge::HostBytes { error: 1, data: Vec::new() };
        }
        let tag = blake3::keyed_hash(&self.key, &data);
        let mut out = Vec::with_capacity(32 + data.len());
        out.extend_from_slice(tag.as_bytes());
        out.extend_from_slice(&data);
        paranoic_bridge::HostBytes { error: 0, data: out }
    }
    fn open(&self, data: Vec<u8>) -> paranoic_bridge::HostBytes {
        if self.locked.load(std::sync::atomic::Ordering::SeqCst) {
            return paranoic_bridge::HostBytes { error: 1, data: Vec::new() };
        }
        if data.len() < 32 {
            return paranoic_bridge::HostBytes { error: 1, data: Vec::new() };
        }
        let (tag, body) = data.split_at(32);
        let expected = blake3::keyed_hash(&self.key, body);
        if expected.as_bytes() != tag {
            return paranoic_bridge::HostBytes { error: 1, data: Vec::new() };
        }
        paranoic_bridge::HostBytes { error: 0, data: body.to_vec() }
    }
}

fn open_app_sealed(state: &std::path::Path, workspace: &std::path::Path, sealer: Arc<FlakySealer>) -> Arc<App> {
    let keys = PlatformKeys {
        sealer: Some(sealer),
        ..Default::default()
    };
    App::start_with(StartConfig {
        state_root: state.display().to_string(),
        workspace_root: workspace.display().to_string(),
        pdfium_library: String::new(),
        pdf_worker: String::new(),
    }, keys).unwrap()
}

#[test]
fn device_key_outage_fails_closed_preserves_record_and_recovers() {
    let temp = Temp::new("app-lock-outage");
    let (state, own) = (temp.path().join("state"), temp.path().join("own"));
    let sealer = FlakySealer::new(0x55);

    let app1 = open_app_sealed(&state, &own, Arc::clone(&sealer));
    assert_eq!(app1.app_lock_status().unwrap().state, paranoic_app::AppLockState::NotConfigured);
    app1.app_lock_set(vec![], PASSWORD.to_vec()).unwrap();
    assert!(state.join("app-lock.bin").is_file(), "app lock must live in dedicated state/app-lock.bin");
    drop(app1);

    // Simulate temporary Keystore outage: state MUST be DeviceKeyUnavailable (NEVER NotConfigured!).
    // Start app2 cleanly so the journal initializes, then lock Keystore and reload app-lock.bin.
    let (state2, own2) = (temp.path().join("state2"), temp.path().join("own2"));
    let app2 = open_app_sealed(&state2, &own2, Arc::clone(&sealer));
    std::fs::copy(state.join("app-lock.bin"), state2.join("app-lock.bin")).unwrap();
    sealer.set_locked(true);
    let st = app2.app_lock_retry_open().unwrap();
    assert_eq!(st.state, paranoic_app::AppLockState::DeviceKeyUnavailable);
    assert!(st.set, "unreadable lock must never report set=false");
    // All bypass/overwrite attempts must be refused while Keystore is unavailable.
    assert!(matches!(app2.app_lock_verify(PASSWORD.to_vec()), Err(AppError::DeviceKey)));
    assert!(matches!(app2.app_lock_set(vec![], b"new-pass-99".to_vec()), Err(AppError::DeviceKey)));
    assert!(matches!(app2.app_lock_remove(PASSWORD.to_vec()), Err(AppError::DeviceKey)));
    assert!(matches!(app2.app_lock_mark_biometric_unlocked("any-token"), Err(AppError::DeviceKey)));

    // Keystore recovers: retry_open transitions cleanly to Locked and password works.
    sealer.set_locked(false);
    let recovered = app2.app_lock_retry_open().unwrap();
    assert_eq!(recovered.state, paranoic_app::AppLockState::Locked);
    assert!(recovered.set);
    app2.app_lock_verify(PASSWORD.to_vec()).unwrap();
    assert_eq!(app2.app_lock_status().unwrap().state, paranoic_app::AppLockState::Unlocked);
    // Quick Lock transitions Unlocked -> Locked cleanly.
    app2.lock_all();
    assert_eq!(app2.app_lock_status().unwrap().state, paranoic_app::AppLockState::Locked);
}

#[test]
fn corrupt_lock_recovers_from_prev_and_fails_closed_when_both_corrupt() {
    let temp = Temp::new("app-lock-corrupt");
    let (state, own) = (temp.path().join("state"), temp.path().join("own"));
    let sealer = FlakySealer::new(0x77);

    let app1 = open_app_sealed(&state, &own, Arc::clone(&sealer));
    app1.app_lock_set(vec![], PASSWORD.to_vec()).unwrap();
    // Second write creates app-lock.bin.prev backup.
    app1.app_lock_set(PASSWORD.to_vec(), b"Second-Pass-42".to_vec()).unwrap();
    assert!(state.join("app-lock.bin.prev").is_file());
    drop(app1);

    // Corrupt primary app-lock.bin: must recover from .prev into Locked.
    std::fs::write(state.join("app-lock.bin"), b"PAL1corrupted-garbage-bytes-000000000000").unwrap();
    let app2 = open_app_sealed(&state, &own, Arc::clone(&sealer));
    assert_eq!(app2.app_lock_status().unwrap().state, paranoic_app::AppLockState::Locked);
    app2.app_lock_verify(PASSWORD.to_vec()).unwrap();
    drop(app2);

    // Corrupt BOTH primary and .prev: MUST fail closed as Corrupt (never NotConfigured!).
    std::fs::write(state.join("app-lock.bin"), b"PAL1corrupted-primary-000000000000000000").unwrap();
    std::fs::write(state.join("app-lock.bin.prev"), b"PAL1corrupted-prev-00000000000000000000").unwrap();
    let app3 = open_app_sealed(&state, &own, Arc::clone(&sealer));
    let st = app3.app_lock_status().unwrap();
    assert_eq!(st.state, paranoic_app::AppLockState::Corrupt);
    assert!(st.set, "corrupt lock must never report set=false");
    assert!(matches!(app3.app_lock_verify(PASSWORD.to_vec()), Err(AppError::Damaged)));
    assert!(matches!(app3.app_lock_set(vec![], b"bypass-pass".to_vec()), Err(AppError::Damaged)));
    assert!(matches!(app3.app_lock_remove(PASSWORD.to_vec()), Err(AppError::Damaged)));
    assert!(matches!(app3.app_lock_mark_biometric_unlocked("any-token"), Err(AppError::Damaged)));
}

#[test]
fn legacy_private_bin_migrates_and_unreadable_private_bin_fails_closed() {
    let temp = Temp::new("app-lock-legacy-mig");
    let (state, own) = (temp.path().join("state"), temp.path().join("own"));
    std::fs::create_dir_all(&state).unwrap();

    // Craft a legacy private.bin containing an app_lock record (no app-lock.bin yet).
    let salt = [0x11u8; 16];
    let digest = paranoic_crypto::password_verifier(PASSWORD, &salt).unwrap();
    let hex_of = |b: &[u8]| b.iter().map(|x| format!("{x:02x}")).collect::<String>();
    let legacy_json = serde_json::json!({
        "app_lock": {
            "salt": hex_of(&salt),
            "verifier": hex_of(&digest[..]),
            "bound": false,
            "failed": 0,
            "until_ms": 0
        }
    });
    let mut legacy_bytes = b"PPJ1".to_vec();
    legacy_bytes.extend_from_slice(&serde_json::to_vec(&legacy_json).unwrap());
    std::fs::write(state.join("private.bin"), &legacy_bytes).unwrap();

    let app = open_app(&state, &own, None);
    assert_eq!(app.app_lock_status().unwrap().state, paranoic_app::AppLockState::Locked);
    assert!(state.join("app-lock.bin").is_file(), "legacy app_lock must migrate into app-lock.bin");
    app.app_lock_verify(PASSWORD.to_vec()).unwrap();
    // Legacy key removed from private.bin.
    let updated_private = std::fs::read(state.join("private.bin")).unwrap();
    let updated_json: serde_json::Value = serde_json::from_slice(&updated_private[4..]).unwrap();
    assert!(updated_json.get("app_lock").is_none());
    drop(app);

    // Unreadable legacy private.bin without app-lock.bin must fail closed as Corrupt!
    let (state_bad, own_bad) = (temp.path().join("state-bad"), temp.path().join("own-bad"));
    std::fs::create_dir_all(&state_bad).unwrap();
    std::fs::write(state_bad.join("private.bin"), b"PPS1corrupt-legacy-private-data-1234567890").unwrap();
    let app_bad = open_app(&state_bad, &own_bad, None);
    let st_bad = app_bad.app_lock_status().unwrap();
    assert_ne!(st_bad.state, paranoic_app::AppLockState::NotConfigured);
    assert!(st_bad.set);
}

#[test]
fn concurrent_attempts_serialize_and_lockout_survives_restart() {
    let temp = Temp::new("app-lock-serial");
    let (state, own) = (temp.path().join("state"), temp.path().join("own"));
    let app = open_app(&state, &own, None);
    app.app_lock_set(vec![], PASSWORD.to_vec()).unwrap();

    // 6 concurrent wrong password attempts must serialize cleanly and trigger lockout after 5th.
    let mut handles = Vec::new();
    for _ in 0..6 {
        let a = Arc::clone(&app);
        handles.push(std::thread::spawn(move || a.app_lock_verify(b"wrong-password-1".to_vec())));
    }
    let mut wrong_count = 0usize;
    let mut rate_limited_count = 0usize;
    for h in handles {
        match h.join().unwrap() {
            Err(AppError::WrongPassword) => wrong_count += 1,
            Err(AppError::RateLimited) => rate_limited_count += 1,
            other => panic!("unexpected result from concurrent verify: {other:?}"),
        }
    }
    assert_eq!(wrong_count, 5, "exactly 5 wrong attempts must be processed before lockout");
    assert_eq!(rate_limited_count, 1, "6th concurrent attempt must hit RateLimited");
    assert!(app.app_lock_status().unwrap().retry_after_ms > 20_000);
    drop(app);

    // Restart from disk: persisted failure counter & lockout wait must remain active!
    let app_restarted = open_app(&state, &own, None);
    let st = app_restarted.app_lock_status().unwrap();
    assert_eq!(st.state, paranoic_app::AppLockState::Locked);
    assert!(st.retry_after_ms > 15_000, "lockout wait must survive process restart");
    assert!(matches!(app_restarted.app_lock_verify(PASSWORD.to_vec()), Err(AppError::RateLimited)));
}
