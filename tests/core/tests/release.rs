//! Behaviour fixed before 1.0: deleting deep folders, encrypted folders inside ordinary ones, stopping a long add.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
use paranoic_app::{AppError, NestedVault, TrashTarget, VaultFormat};
use std::time::{Duration, Instant};
use paranoic_tests::TestApp;

fn folder(t: &TestApp, path: &str) -> Vec<TrashTarget> { vec![TrashTarget { at: t.at(path), folder: true }] }

#[test]
fn deep_and_wide_ordinary_folders_go_to_the_trash() {
    let t = TestApp::new();
    t.put(&format!("Deep/{}/a.txt", vec!["d"; 40].join("/")), b"x");
    for i in 0..5_200 { std::fs::create_dir_all(t.docs_dir.join(format!("Wide/{i}"))).unwrap(); }
    for name in ["Deep", "Wide"] {
        assert_eq!(t.app.nested_vault(t.at(name)), NestedVault::None);
        let report = t.app.trash_move(folder(&t, name)).unwrap();
        assert!(report.failed.is_empty(), "{name}: {:?}", report.failed);
        assert!(!t.docs_dir.join(name).exists());
    }
}

#[test]
fn an_encrypted_folder_inside_is_named_and_never_trashed() {
    let t = TestApp::new();
    let deep = format!("Docs/{}/Secret", vec!["d"; 40].join("/"));
    t.put(&format!("{deep}/paranoic.vault"), b"PRNVLT01x");
    t.put("Cm/Inner/vault.cryptomator", b"x");
    assert_eq!(t.app.nested_vault(t.at("Docs")), NestedVault::Found(deep));
    assert_eq!(t.app.nested_vault(t.at("Cm")), NestedVault::Found("Cm/Inner".into()));
    assert_eq!(t.app.nested_vault(t.at("Cm/Inner")), NestedVault::Found("Cm/Inner".into()));
    // Agreeing to an unchecked folder does not let a found one through.
    for report in [t.app.trash_move(folder(&t, "Docs")).unwrap(), t.app.trash_move_unchecked(folder(&t, "Docs")).unwrap()] {
        assert_eq!(report.failed[0].error, AppError::Unsupported);
    }
    assert!(t.docs_dir.join("Docs").exists());
}

/// Stopping keeps whole files only, and the vault stays open and usable.
#[test]
fn a_long_add_can_be_stopped_and_shows_its_progress() {
    let t = TestApp::new();
    let password = b"Kx7#Release-Review-2026".to_vec();
    for (name, format) in [("P", VaultFormat::Paranoic), ("C", VaultFormat::Cryptomator)] {
        let h = t.app.vault_create_at(t.at(""), name.into(), format, password.clone()).unwrap();
        let big = std::fs::File::create(t.docs_dir.join("big.bin")).unwrap();
        big.set_len(3 << 30).unwrap(); // sparse: far longer than the test needs
        t.put("small.txt", b"small");
        assert_eq!(t.app.vault_work(h.clone()), None);
        let (app, handle, source) = (t.app.clone(), h.clone(), t.at("big.bin"));
        let worker = std::thread::spawn(move || app.vault_add_batch(handle, vec![], vec![source]));
        let until = Instant::now() + Duration::from_secs(20);
        loop {
            if let Some((done, total)) = t.app.vault_work(h.clone()) {
                assert_eq!(total, 3 << 30);
                if done > 0 { break; }
            }
            assert!(Instant::now() < until, "{name}: no progress");
            std::thread::sleep(Duration::from_millis(5));
        }
        t.app.vault_work_stop(h.clone());
        assert_eq!(worker.join().unwrap().unwrap_err(), AppError::Cancelled, "{name}");
        assert_eq!(t.app.vault_work(h.clone()), None);
        assert!(t.app.vault_list(h.clone(), vec![]).unwrap().entries.is_empty(), "{name}: an unfinished file is listed");
        t.app.vault_add_batch(h.clone(), vec![], vec![t.at("small.txt")]).unwrap();
        assert_eq!(t.app.vault_list(h, vec![]).unwrap().entries.len(), 1, "{name}");
        assert!(t.docs_dir.join("big.bin").exists());
    }
}

/// Auto-lock lets a running add finish, but closes every other folder at once; Quick Lock never waits.
#[test]
fn auto_lock_keeps_only_the_folder_being_written() {
    let t = TestApp::new();
    let password = b"Kx7#Release-Review-2026".to_vec();
    for format in [VaultFormat::Paranoic, VaultFormat::Cryptomator] {
        let name = format!("{format:?}");
        let busy = t.app.vault_create_at(t.at(""), format!("{name}Busy"), format, password.clone()).unwrap();
        let idle = t.app.vault_create_at(t.at(""), format!("{name}Idle"), format, password.clone()).unwrap();
        for i in 0..60 { t.put(&format!("{name}/{i}.bin"), &vec![7; 256 * 1024]); }
        let sources: Vec<_> = (0..60).map(|i| t.at(&format!("{name}/{i}.bin"))).collect();
        let (app, handle) = (t.app.clone(), busy.clone());
        let worker = std::thread::spawn(move || app.vault_add_batch(handle, vec![], sources));
        let until = Instant::now() + Duration::from_secs(20);
        while t.app.vault_work(busy.clone()).is_none() { assert!(Instant::now() < until); std::thread::sleep(Duration::from_millis(1)); }
        t.app.lock_all_except(vec![busy.clone()]);
        assert!(t.app.vault_list(idle, vec![]).is_err(), "{name}: an idle folder stayed open");
        assert_eq!(worker.join().unwrap().unwrap(), 60, "{name}");
        t.app.lock_all();
        assert!(t.app.vault_list(busy, vec![]).is_err(), "{name}: Quick Lock left it open");
        let again = t.app.vault_open_at(t.at(&format!("{name}Busy")), format, password.clone()).unwrap();
        assert_eq!(t.app.vault_list(again, vec![]).unwrap().entries.len(), 60, "{name}");
    }
}
