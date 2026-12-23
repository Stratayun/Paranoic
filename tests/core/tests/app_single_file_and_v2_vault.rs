//! End-to-end application-layer tests for:
//! - Standalone `.paranoic` file encryption (verify-before-delete original, keep original,
//!   password-only & key+password modes, in-memory reading/streaming, export, Quick Lock).
//! - Paranoic v2 key+password encrypted folders (`vault_info`, `vault_create_with_key`, `vault_open_with_key`).
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use paranoic_app::*;
use paranoic_tests::*;

const PASSWORD: &[u8] = b"correct horse battery staple 42";
const WRONG_PASSWORD: &[u8] = b"wrong horse battery staple 42";
const SECRET: &[u8] = b"Kingfisher top-secret dossier payload 0123456789";

#[test]
fn single_file_password_only_encrypts_verifies_deletes_original_and_reads_in_memory() {
    let t = TestApp::new();
    std::fs::write(t.docs_dir.join("report.txt"), SECRET).unwrap();

    let res = t.app.file_encrypt(t.at("report.txt"), PASSWORD.to_vec(), None, true).unwrap();
    assert!(
        res.output_path.starts_with("pnc-") && res.output_path.ends_with(".paranoic"),
        "default standalone .paranoic must hide external filename, got {}",
        res.output_path
    );
    assert!(res.original_deleted, "original should be deleted after verified copy");
    assert!(!t.docs_dir.join("report.txt").exists(), "original must be gone from disk");
    assert!(t.docs_dir.join(&res.output_path).exists(), "encrypted file must exist");

    // Plaintext and original filename must not leak anywhere on disk (neither in filename nor ciphertext).
    assert_eq!(leaks(&t.docs_dir, SECRET), None, "plaintext leaked on disk");
    assert_eq!(leaks(&t.docs_dir, b"report.txt"), None, "original filename leaked inside ciphertext");

    // Header inspection reports password-only mode without running Argon2id.
    let info = t.app.file_info(t.at(&res.output_path)).unwrap();
    assert!(!info.requires_key);

    // Opening in memory returns original filename & size and streams bytes cleanly.
    let opened = t.app.file_open(t.at(&res.output_path), PASSWORD.to_vec(), None, None).unwrap();
    assert!(opened.handle.starts_with("f:"));
    assert_eq!(opened.name, "report.txt");
    assert_eq!(opened.size, SECRET.len() as u64);
    assert_eq!(t.app.vault_read(opened.handle.clone(), vec![], opened.name.clone()).unwrap(), SECRET);

    // Export writes decrypted copy to chosen folder.
    std::fs::create_dir_all(t.docs_dir.join("out")).unwrap();
    t.app.file_export(opened.handle.clone(), t.at("out"), None).unwrap();
    assert_eq!(t.read("out/report.txt").unwrap(), SECRET);

    // Quick Lock invalidates the open single-file handle immediately.
    t.app.lock_all();
    assert!(t.app.vault_read(opened.handle, vec![], opened.name).is_err());
}

#[test]
fn single_file_key_plus_password_requires_both_factors_and_can_keep_original() {
    let t = TestApp::new();
    std::fs::write(t.docs_dir.join("secret.bin"), SECRET).unwrap();

    let key = t.app.key_generate().unwrap();
    assert!(key.text.starts_with("PRNKEY1:"));
    assert!(key.size >= 21);
    assert_eq!(key.modules.len(), (key.size * key.size) as usize);
    assert!(t.app.key_validate(key.text.as_bytes().to_vec()));
    assert!(!t.app.key_validate(b"not-a-key".to_vec()));

    // Explicit hide_name=false keeps `<name>.paranoic` when the user turns off filename hiding.
    let res = t.app.file_encrypt_with_options(
        t.at("secret.bin"),
        PASSWORD.to_vec(),
        Some(key.text.as_bytes().to_vec()),
        false,
        None,
        false,
    ).unwrap();
    assert_eq!(res.output_path, "secret.bin.paranoic");
    assert!(!res.original_deleted);
    assert!(t.docs_dir.join("secret.bin").exists(), "original must remain when delete_original=false");

    let info = t.app.file_info(t.at(&res.output_path)).unwrap();
    assert!(info.requires_key);

    // Missing key or wrong key or wrong password are all refused.
    assert!(t.app.file_open(t.at(&res.output_path), PASSWORD.to_vec(), None, None).is_err());
    let other_key = t.app.key_generate().unwrap();
    assert!(t.app.file_open(t.at(&res.output_path), PASSWORD.to_vec(), Some(other_key.text.as_bytes().to_vec()), None).is_err());
    assert!(t.app.file_open(t.at(&res.output_path), WRONG_PASSWORD.to_vec(), Some(key.text.as_bytes().to_vec()), None).is_err());

    // Wait out any password gate backoff after the failed attempts and open with both factors.
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(40);
    let opened = loop {
        match t.app.file_open(t.at(&res.output_path), PASSWORD.to_vec(), Some(key.text.as_bytes().to_vec()), None) {
            Ok(o) => break o,
            Err(AppError::RateLimited) if std::time::Instant::now() < deadline => std::thread::sleep(std::time::Duration::from_millis(200)),
            Err(e) => panic!("expected open with valid key+password, got {e:?}"),
        }
    };
    assert_eq!(opened.name, "secret.bin");
    assert_eq!(t.app.vault_read(opened.handle.clone(), vec![], opened.name).unwrap(), SECRET);
    t.app.vault_lock(opened.handle).unwrap();
}

#[test]
fn v2_vault_with_key_plus_password_works_end_to_end() {
    let t = TestApp::new();
    let key = t.app.key_generate().unwrap();
    let handle = t.app.vault_create_with_key(
        Some(t.at("")),
        "KeyVault".into(),
        VaultFormat::Paranoic,
        PASSWORD.to_vec(),
        Some(key.text.as_bytes().to_vec()),
    ).unwrap();
    t.app.vault_add_bytes(handle.clone(), vec![], "doc.txt".into(), SECRET.to_vec()).unwrap();
    t.app.vault_lock(handle).unwrap();

    // Header inspection detects key requirement.
    let info = t.app.vault_info(t.at("KeyVault")).unwrap();
    assert!(info.requires_key);

    // Password alone is refused.
    assert!(t.app.vault_open_with_key(t.at("KeyVault"), VaultFormat::Paranoic, PASSWORD.to_vec(), None, None).is_err());

    // Both factors open after rate-limit window.
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(40);
    let reopened = loop {
        match t.app.vault_open_with_key(
            t.at("KeyVault"),
            VaultFormat::Paranoic,
            PASSWORD.to_vec(),
            Some(key.text.as_bytes().to_vec()),
            None,
        ) {
            Ok(h) => break h,
            Err(AppError::RateLimited) if std::time::Instant::now() < deadline => std::thread::sleep(std::time::Duration::from_millis(200)),
            Err(e) => panic!("v2 vault open failed: {e:?}"),
        }
    };
    assert_eq!(t.app.vault_read(reopened.clone(), vec![], "doc.txt".into()).unwrap(), SECRET);
    t.app.vault_lock(reopened).unwrap();
}
