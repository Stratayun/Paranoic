//! Encryption through the application layer: Paranoic and Cryptomator vaults in an ordinary folder,
//! checked through the application layer.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
use paranoic_app::*;
use paranoic_tests::*;

const PASSWORD: &[u8] = b"correct horse battery staple 42";
const SECRET: &[u8] = b"Kingfisher passport number 7781 secret body";

fn open_after_delay(t: &TestApp, format: VaultFormat) -> String {
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(40);
    loop {
        match t.app.vault_open_at(t.at("Vault"), format, PASSWORD.to_vec()) {
            Ok(handle) => return handle,
            Err(AppError::RateLimited) if std::time::Instant::now() < deadline => std::thread::sleep(std::time::Duration::from_millis(200)),
            Err(other) => panic!("{format:?}: right password refused: {other:?}"),
        }
    }
}

fn vault_cycle(format: VaultFormat) {
    let t = TestApp::new();
    let handle = t.app.vault_create_at(t.at(""), "Vault".into(), format, PASSWORD.to_vec()).unwrap();
    t.app.vault_mkdir(handle.clone(), vec![], "Kingfisher folder".into()).unwrap();
    t.app.vault_add_bytes(handle.clone(), vec!["Kingfisher folder".into()], "Kingfisher passport.txt".into(), SECRET.to_vec()).unwrap();
    let listing = t.app.vault_list(handle.clone(), vec!["Kingfisher folder".into()]).unwrap();
    assert_eq!(listing.entries.iter().map(|e| e.name.as_str()).collect::<Vec<_>>(), ["Kingfisher passport.txt"]);
    assert_eq!(t.app.vault_read(handle.clone(), vec!["Kingfisher folder".into()], "Kingfisher passport.txt".into()).unwrap(), SECRET);
    // Nothing readable on disk: neither the content nor the names.
    for needle in [SECRET, b"Kingfisher".as_slice()] {
        assert_eq!(leaks(&t.docs_dir, needle), None, "{format:?}: {} in the clear on disk", String::from_utf8_lossy(needle));
    }
    // Found by probing the folder, in the right format.
    let found = t.app.vault_probe(t.at("")).unwrap();
    assert!(found.iter().any(|v| v.format == format && v.root.path == "Vault"), "{format:?} not found: {found:?}");
    // Locked: the handle stops working; a wrong password opens nothing.
    t.app.vault_lock(handle.clone()).unwrap();
    assert!(t.app.vault_read(handle, vec!["Kingfisher folder".into()], "Kingfisher passport.txt".into()).is_err(), "{format:?}: read after lock");
    assert!(t.app.vault_open_at(t.at("Vault"), format, b"wrong horse battery staple 42".to_vec()).is_err(), "{format:?}: wrong password opened");
    // A wrong password starts a delay against guessing; the right one works once it passes.
    let handle = open_after_delay(&t, format);
    assert_eq!(t.app.vault_read(handle.clone(), vec!["Kingfisher folder".into()], "Kingfisher passport.txt".into()).unwrap(), SECRET);
    // Export makes a plain copy only where asked.
    t.app.vault_export(handle.clone(), vec!["Kingfisher folder".into()], "Kingfisher passport.txt".into(), t.at("")).unwrap();
    assert_eq!(t.read("Kingfisher passport.txt").unwrap(), SECRET);
    // A changed byte in any encrypted file of the vault is never read as content.
    let vault_dir = t.docs_dir.join("Vault");
    let mut tampered = 0;
    for (path, bytes) in files_under(&vault_dir) {
        if bytes.len() < 64 { continue; }
        let mut changed = bytes.clone(); let i = changed.len() - 20; changed[i] ^= 1;
        std::fs::write(&path, &changed).unwrap();
        let read = t.app.vault_read(handle.clone(), vec!["Kingfisher folder".into()], "Kingfisher passport.txt".into());
        assert!(read.as_deref().map_or(true, |r| r == SECRET), "{format:?}: tampered {path:?} produced other content");
        std::fs::write(&path, &bytes).unwrap();
        tampered += 1;
    }
    assert!(tampered >= 2, "{format:?}: nothing to tamper with");
}

#[test] fn paranoic_vault_in_a_folder() { vault_cycle(VaultFormat::Paranoic); }
#[test] fn cryptomator_vault_in_a_folder() { vault_cycle(VaultFormat::Cryptomator); }

#[test] fn a_vault_can_not_be_created_over_an_existing_name() {
    let t = TestApp::new();
    t.put("Vault/keep.txt", b"mine");
    for format in [VaultFormat::Paranoic, VaultFormat::Cryptomator] {
        assert!(t.app.vault_create_at(t.at(""), "Vault".into(), format, PASSWORD.to_vec()).is_err(), "{format:?} created over a folder");
    }
    assert_eq!(t.read("Vault/keep.txt").unwrap(), b"mine");
}

