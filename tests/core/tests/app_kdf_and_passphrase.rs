//! Integration tests for Milestone 2:
//! - Curated 1024-word Diceware wordlist invariants (size, uniqueness, sorting, no common leaks)
//! - High-entropy Diceware passphrase & random password generators (OS CSPRNG, always Strong)
//! - Argon2id KdfProfile (Standard / Strong) on Paranoic vaults and `.paranoic` files
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use paranoic_app::{KdfProfile, VaultFormat};
use paranoic_crypto::{
    contains_common, generate_diceware_passphrase, generate_password, password_strength, wordlist::WORDLIST,
    PasswordStrength,
};
use paranoic_formats::{
    paranoic_file as pf,
    paranoic_v1::{self as pv1, KdfParams},
};
use paranoic_tests::TestApp;

#[test]
fn diceware_wordlist_and_generators_meet_security_invariants() {
    // 1. Wordlist must be an exact power of 2 (1024 = 10.0 bits/word), strictly sorted, unique, clean ASCII.
    assert_eq!(WORDLIST.len(), 1024);
    for (idx, word) in WORDLIST.iter().enumerate() {
        assert_eq!(word.len(), 5, "word {word} length");
        assert!(word.bytes().all(|b| b.is_ascii_lowercase()), "word {word} not ascii lowercase");
        assert!(!contains_common(word), "word {word} overlaps common list");
        if idx > 0 {
            assert!(
                WORDLIST[idx - 1] < *word,
                "wordlist not strictly sorted at {idx}: {} >= {word}",
                WORDLIST[idx - 1]
            );
        }
    }

    // 2. Generated 7-word Diceware passphrases are always Strong and distinct across calls.
    let p1 = generate_diceware_passphrase(7, '-').unwrap();
    let p2 = generate_diceware_passphrase(7, '-').unwrap();
    assert_ne!(&*p1, &*p2);
    let parts: Vec<&str> = p1.split('-').collect();
    assert_eq!(parts.len(), 7);
    assert!(parts.iter().all(|w| WORDLIST.binary_search(w).is_ok()));
    assert_eq!(password_strength(&p1), PasswordStrength::Strong, "passphrase `{}` not Strong", &*p1);
    assert_eq!(password_strength(&p2), PasswordStrength::Strong, "passphrase `{}` not Strong", &*p2);

    // 3. Invalid word counts / control separators rejected.
    assert!(generate_diceware_passphrase(4, '-').is_err());
    assert!(generate_diceware_passphrase(13, '-').is_err());
    assert!(generate_diceware_passphrase(7, '\n').is_err());

    // 4. Random 20-char mixed passwords are always Strong and distinct.
    let s1 = generate_password(20).unwrap();
    let s2 = generate_password(20).unwrap();
    assert_ne!(&*s1, &*s2);
    assert_eq!(s1.chars().count(), 20);
    assert_eq!(password_strength(&s1), PasswordStrength::Strong);
}

#[test]
fn app_generate_secret_and_kdf_profiles_work_end_to_end() {
    let t = TestApp::new();

    // App-layer generator produces valid Strong secrets for both modes.
    let phrase = t.app.generate_secret(true).unwrap();
    let random = t.app.generate_secret(false).unwrap();
    assert_eq!(phrase.split('-').count(), 7);
    assert_eq!(random.chars().count(), 20);
    assert_eq!(password_strength(&phrase), PasswordStrength::Strong);
    assert_eq!(password_strength(&random), PasswordStrength::Strong);

    // Create a Paranoic vault with Strong (256 MiB, t=3, p=4) profile and verify header params.
    let handle = t
        .app
        .vault_create_with_profile(
            Some(t.at("")),
            "StrongVault".into(),
            VaultFormat::Paranoic,
            phrase.as_bytes().to_vec(),
            None,
            Some(KdfProfile::Strong),
        )
        .unwrap();
    t.app
        .vault_add_bytes(handle.clone(), vec![], "secret.txt".into(), b"hello kdf".to_vec())
        .unwrap();
    t.app.vault_lock(handle).unwrap();

    // Verify header actually stored Strong KDF params (256 MiB, t=3, p=4) and opens smoothly without nagging.
    let header_path = t.docs_dir.join("StrongVault").join(pv1::VAULT_FILE);
    let header_bytes = std::fs::read(&header_path).unwrap();
    let mem = u32::from_le_bytes(header_bytes[28..32].try_into().unwrap());
    let iters = u32::from_le_bytes(header_bytes[32..36].try_into().unwrap());
    let lanes = u32::from_le_bytes(header_bytes[36..40].try_into().unwrap());
    assert_eq!(KdfParams { memory_kib: mem, iterations: iters, lanes }, KdfParams::STRONG);

    let vault_spot = t.at("StrongVault");
    let info = t.app.vault_info(vault_spot.clone()).unwrap();
    assert!(!info.requires_key);
    assert!(info.cost.is_none(), "Strong profile should open without extra heavy-KDF prompt");

    let reopened = t
        .app
        .vault_open_with_key(vault_spot, VaultFormat::Paranoic, phrase.as_bytes().to_vec(), None, None)
        .unwrap();
    let read_back = t.app.vault_read(reopened.clone(), vec![], "secret.txt".into()).unwrap();
    assert_eq!(read_back, b"hello kdf");
    t.app.vault_lock(reopened).unwrap();

    // Standalone `.paranoic` file with Standard (128 MiB, t=3, p=2) profile.
    std::fs::write(t.docs_dir.join("note.txt"), b"standalone kdf check").unwrap();
    let enc = t
        .app
        .file_encrypt_with_profile(
            t.at("note.txt"),
            random.as_bytes().to_vec(),
            None,
            false,
            Some(KdfProfile::Standard),
        )
        .unwrap();
    let file_header = std::fs::read(t.docs_dir.join(&enc.output_path)).unwrap();
    let file_info = pf::inspect_header(&file_header).unwrap();
    assert_eq!(file_info.kdf, KdfParams::STANDARD);

    let opened = t
        .app
        .file_open(t.at(&enc.output_path), random.as_bytes().to_vec(), None, None)
        .unwrap();
    let data = t.app.vault_read(opened.handle.clone(), vec![], opened.name.clone()).unwrap();
    assert_eq!(data, b"standalone kdf check");
    t.app.vault_lock(opened.handle).unwrap();
}
