//! Deterministic test vectors and security tests for:
//! - Paranoic key file / QR card format (`PRNKEY1:`)
//! - Paranoic folder format v2 (key + password mode, `PRNVLT01` version 2)
//! - Paranoic single-file format v1 (`PRNFIL01`, `.paranoic`, password & key+password modes)
//!
//! Vectors live in `core/docs/format/vectors/v2/` and `core/docs/format/vectors/file-v1/`.
//! Regenerate only on a deliberate format change with `PARANOIC_WRITE_VECTORS=1`.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::{cell::RefCell, io::Write, rc::Rc};

use paranoic_crypto::{CryptoError, StreamSink};
use paranoic_formats::{
    paranoic_file::{self as pf, FILE_HEADER_LEN},
    paranoic_key as pk,
    paranoic_v1::{self as pv1, EntryKind, KdfParams, NewFile, RandomSource},
};

/// Deterministic randomness for vectors ONLY: BLAKE3 XOF of a fixed seed.
struct Seeded(blake3::OutputReader);
impl Seeded {
    fn new(seed: &str) -> Self {
        Self(blake3::Hasher::new().update(seed.as_bytes()).finalize_xof())
    }
}
impl RandomSource for Seeded {
    fn fill(&mut self, out: &mut [u8]) -> paranoic_crypto::Result<()> {
        self.0.fill(out);
        Ok(())
    }
}

const KDF: KdfParams = KdfParams { memory_kib: 65_536, iterations: 1, lanes: 1 };
fn ok() -> paranoic_crypto::Result<()> { Ok(()) }
fn hex(b: &[u8]) -> String { b.iter().map(|x| format!("{x:02x}")).collect() }
fn unhex(s: &str) -> Vec<u8> {
    (0..s.len()).step_by(2).map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap()).collect()
}

#[derive(Default)]
struct Out {
    data: Vec<u8>,
    committed: bool,
    aborted: bool,
}
struct Sink(Rc<RefCell<Out>>, Vec<u8>);
impl Write for Sink {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> {
        self.1.extend_from_slice(b);
        Ok(b.len())
    }
    fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
}
impl StreamSink for Sink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> {
        let mut o = self.0.borrow_mut();
        o.data = self.1.clone();
        o.committed = true;
        Ok(())
    }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> {
        self.0.borrow_mut().aborted = true;
        Ok(())
    }
}

#[test]
fn key_format_roundtrip_and_strict_prefix() {
    let mut rng = Seeded::new("paranoic-key-test");
    let key = pk::generate_key(&mut rng).unwrap();
    let text = pk::format_key_text(&key);
    assert!(text.starts_with(pk::KEY_PREFIX));
    assert_eq!(*pk::parse_key_text(&text).unwrap(), *key);

    // Case, whitespace, dashes and trailing newline are tolerated.
    let messy = format!("  prnkey1: {} \n", text.strip_prefix(pk::KEY_PREFIX).unwrap().to_ascii_uppercase().replace('-', " "));
    assert_eq!(*pk::parse_key_text(&messy).unwrap(), *key);

    // `.key` file bytes roundtrip cleanly.
    let file_bytes = pk::encode_key_file(&key);
    assert_eq!(*pk::parse_key_bytes(&file_bytes).unwrap(), *key);

    // Missing prefix, wrong length, or unrelated QR payloads are rejected.
    assert!(matches!(pk::parse_key_text(text.strip_prefix(pk::KEY_PREFIX).unwrap()), Err(CryptoError::InvalidInput)));
    assert!(matches!(pk::parse_key_text("PRNKEY1:abcd"), Err(CryptoError::InvalidInput)));
    assert!(matches!(pk::parse_key_text("https://example.com"), Err(CryptoError::InvalidInput)));
    assert!(matches!(pk::parse_key_bytes(&[0u8; 32]), Err(CryptoError::InvalidInput)));
}

fn v2_vault_vectors() -> serde_json::Value {
    let mut cases = Vec::new();
    for padding in [false, true] {
        let mut rng = Seeded::new(if padding { "paranoic-v2-key-padded" } else { "paranoic-v2-key" });
        let key = pk::generate_key(&mut rng).unwrap();
        let (header, keys) = pv1::create_vault_with_key(b"vault key password", &key, KDF, padding, &mut rng, &mut ok).unwrap();
        let (header_with_rec, recovery) = pv1::set_recovery(&header, &keys, &mut rng).unwrap();
        let root = keys.vault_id;
        let data = b"classified payload inside v2 key+password vault";
        let mut sealed = Vec::new();
        keys.encrypt_file(&root, NewFile { name: "note.txt", modified_ms: 1_700_000_000_000, size: data.len() as u64 },
            data.as_slice(), &mut sealed, &mut rng, &mut |_| Ok(())).unwrap();
        cases.push(serde_json::json!({
            "padding": padding,
            "password": "vault key password",
            "key_text": pk::format_key_text(&key).as_str(),
            "key_hex": hex(key.as_ref()),
            "recovery_text": pv1::recovery_text(&recovery).as_str(),
            "kdf": { "memory_kib": KDF.memory_kib, "iterations": KDF.iterations, "lanes": KDF.lanes },
            "header": hex(&header_with_rec),
            "object": keys.entry_name(&root, "note.txt", EntryKind::File).unwrap(),
            "plaintext_blake3": hex(blake3::hash(data).as_bytes()),
            "ciphertext": hex(&sealed),
        }));
    }
    serde_json::json!({
        "format": "paranoic-v2-key-password",
        "note": "seeded randomness (BLAKE3 XOF); production uses the OS RNG",
        "cases": cases,
    })
}

#[test]
fn v2_vault_vectors_are_stable_and_enforce_both_factors() {
    let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../core/docs/format/vectors/v2/vault-key-vectors.json");
    let computed = v2_vault_vectors();
    if std::env::var("PARANOIC_WRITE_VECTORS").is_ok() {
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, serde_json::to_string_pretty(&computed).unwrap() + "\n").unwrap();
    }
    let stored: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(&path).expect("v2 vectors file")).unwrap();
    assert_eq!(stored, computed, "v2 vault format output changed: vectors no longer match");

    for case in stored["cases"].as_array().unwrap() {
        let header = unhex(case["header"].as_str().unwrap());
        let key = pk::parse_key_text(case["key_text"].as_str().unwrap()).unwrap();
        assert!(pv1::header_requires_key(&header).unwrap());

        // Password alone or wrong key or wrong password are all refused.
        assert!(matches!(pv1::unlock(&header, b"vault key password", &mut ok), Err(CryptoError::Authentication)));
        let mut wrong_key = *key;
        wrong_key[0] ^= 0x01;
        assert!(matches!(pv1::unlock_with_key(&header, b"vault key password", Some(&wrong_key), &mut ok), Err(CryptoError::Authentication)));
        assert!(matches!(pv1::unlock_with_key(&header, b"wrong password", Some(&key), &mut ok), Err(CryptoError::Authentication)));

        // Both factors open cleanly and decrypt the file.
        let keys = pv1::unlock_with_key(&header, b"vault key password", Some(&key), &mut ok).unwrap();
        assert!(keys.requires_key);
        let out = Rc::new(RefCell::new(Out::default()));
        keys.decrypt_file(&keys.vault_id, case["object"].as_str().unwrap(), unhex(case["ciphertext"].as_str().unwrap()).as_slice(),
            Box::new(Sink(out.clone(), Vec::new())), u64::MAX, &mut |_| Ok(())).unwrap();
        assert_eq!(hex(blake3::hash(&out.borrow().data).as_bytes()), case["plaintext_blake3"].as_str().unwrap());

        // Recovery key still opens a v2 vault.
        let rec = pv1::parse_recovery_text(case["recovery_text"].as_str().unwrap()).unwrap();
        let recovered = pv1::unlock_recovery(&header, &rec).unwrap();
        assert_eq!(recovered.vault_id, keys.vault_id);

        // Passing a key to a v1 header is refused, and v1 header_requires_key is false.
        let mut rng = Seeded::new("v1-compat-check");
        let (v1_header, _) = pv1::create_vault(b"v1 password", KDF, true, &mut rng, &mut ok).unwrap();
        assert!(!pv1::header_requires_key(&v1_header).unwrap());
        assert!(matches!(pv1::unlock_with_key(&v1_header, b"v1 password", Some(&key), &mut ok), Err(CryptoError::Authentication)));
    }
}

fn single_file_vectors() -> serde_json::Value {
    let mut cases = Vec::new();
    for (with_key, padding) in [(false, false), (false, true), (true, false), (true, true)] {
        let seed = format!("paranoic-file-v1-key{with_key}-pad{padding}");
        let mut rng = Seeded::new(&seed);
        let key = if with_key { Some(pk::generate_key(&mut rng).unwrap()) } else { None };
        let mut files = Vec::new();
        for (name, size) in [("empty.txt", 0usize), ("one.bin", 1), ("chunk.bin", 65_536), ("chunk+1.bin", 65_537), ("Café NFC.pdf", 19)] {
            let data: Vec<u8> = (0..size).map(|i| ((i * 31 + 7) % 256) as u8).collect();
            let mut out = Vec::new();
            pf::encrypt_file(
                NewFile { name, modified_ms: 1_700_000_000_000, size: size as u64 },
                b"single file password",
                key.as_deref(),
                KDF,
                padding,
                data.as_slice(),
                &mut out,
                &mut rng,
                &mut |_| Ok(()),
            ).unwrap();
            files.push(serde_json::json!({
                "name": name,
                "size": size,
                "plaintext_blake3": hex(blake3::hash(&data).as_bytes()),
                "ciphertext": hex(&out),
            }));
        }
        cases.push(serde_json::json!({
            "requires_key": with_key,
            "padding": padding,
            "password": "single file password",
            "key_text": key.as_ref().map(|k| pk::format_key_text(k).to_string()),
            "kdf": { "memory_kib": KDF.memory_kib, "iterations": KDF.iterations, "lanes": KDF.lanes },
            "files": files,
        }));
    }
    serde_json::json!({
        "format": "paranoic-file-v1",
        "note": "seeded randomness (BLAKE3 XOF); production uses the OS RNG",
        "cases": cases,
    })
}

#[test]
fn single_file_vectors_are_stable_and_verify_random_access_and_tampering() {
    let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../core/docs/format/vectors/file-v1/vectors.json");
    let computed = single_file_vectors();
    if std::env::var("PARANOIC_WRITE_VECTORS").is_ok() {
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, serde_json::to_string_pretty(&computed).unwrap() + "\n").unwrap();
    }
    let stored: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(&path).expect("file-v1 vectors")).unwrap();
    assert_eq!(stored, computed, "single-file format output changed: vectors no longer match");

    for case in stored["cases"].as_array().unwrap() {
        let requires_key = case["requires_key"].as_bool().unwrap();
        let key = case["key_text"].as_str().map(|s| pk::parse_key_text(s).unwrap());
        for file in case["files"].as_array().unwrap() {
            let ct = unhex(file["ciphertext"].as_str().unwrap());
            let info = pf::inspect_header(&ct).unwrap();
            assert_eq!(info.requires_key, requires_key);

            // Full streaming decrypt matches BLAKE3 and original filename.
            let out = Rc::new(RefCell::new(Out::default()));
            let meta = pf::decrypt_file(
                ct.as_slice(),
                b"single file password",
                key.as_deref(),
                None,
                KdfParams::DESKTOP,
                None,
                Box::new(Sink(out.clone(), Vec::new())),
                u64::MAX,
                &mut |_| Ok(()),
            ).unwrap();
            assert!(out.borrow().committed);
            assert_eq!(meta.name, file["name"].as_str().unwrap());
            assert_eq!(meta.size, file["size"].as_u64().unwrap());
            assert_eq!(hex(blake3::hash(&out.borrow().data).as_bytes()), file["plaintext_blake3"].as_str().unwrap());

            // Random-access SingleFileCipher decrypts every chunk identically.
            let (_, cipher) = pf::open_header(&ct[..FILE_HEADER_LEN], b"single file password", key.as_deref(),
                None, KdfParams::DESKTOP, None, &mut ok).unwrap();
            assert_eq!(cipher.object_len() as usize, ct.len());
            let mut reassembled = Vec::new();
            for idx in 0..cipher.chunks() {
                let (off, len) = cipher.chunk_range(idx);
                let chunk = cipher.open_chunk(idx, &ct[off as usize..off as usize + len]).unwrap();
                reassembled.extend_from_slice(&chunk);
            }
            assert_eq!(reassembled, out.borrow().data);
        }
    }

    // Tampering, truncation, trailing bytes, wrong password, missing/wrong key must all fail and abort sink.
    let sample = &stored["cases"][3]["files"][3]; // key+password, padded, chunk+1
    let ct = unhex(sample["ciphertext"].as_str().unwrap());
    let key = pk::parse_key_text(stored["cases"][3]["key_text"].as_str().unwrap()).unwrap();

    for offset in [0, 12, 26, 40, 80, 200, FILE_HEADER_LEN - 1, FILE_HEADER_LEN, ct.len() - 1] {
        let mut bad = ct.clone();
        bad[offset] ^= 0x80;
        let out = Rc::new(RefCell::new(Out::default()));
        let err = pf::decrypt_file(bad.as_slice(), b"single file password", Some(&key), None, KdfParams::DESKTOP, None,
            Box::new(Sink(out.clone(), Vec::new())), u64::MAX, &mut |_| Ok(())).unwrap_err();
        assert!(matches!(err, CryptoError::Authentication | CryptoError::InvalidInput | CryptoError::Unsupported));
        assert!(out.borrow().aborted && !out.borrow().committed);
    }

    // Trailing extra byte rejected.
    let mut extended = ct.clone();
    extended.push(0);
    let out = Rc::new(RefCell::new(Out::default()));
    assert!(matches!(
        pf::decrypt_file(extended.as_slice(), b"single file password", Some(&key), None, KdfParams::DESKTOP, None,
            Box::new(Sink(out.clone(), Vec::new())), u64::MAX, &mut |_| Ok(())),
        Err(CryptoError::Authentication),
    ));
    assert!(out.borrow().aborted);

    // Missing key or wrong password rejected.
    let out = Rc::new(RefCell::new(Out::default()));
    assert!(matches!(
        pf::decrypt_file(ct.as_slice(), b"single file password", None, None, KdfParams::DESKTOP, None,
            Box::new(Sink(out.clone(), Vec::new())), u64::MAX, &mut |_| Ok(())),
        Err(CryptoError::Authentication),
    ));
    assert!(matches!(
        pf::decrypt_file(ct.as_slice(), b"wrong password", Some(&key), None, KdfParams::DESKTOP, None,
            Box::new(Sink(Rc::new(RefCell::new(Out::default())), Vec::new())), u64::MAX, &mut |_| Ok(())),
        Err(CryptoError::Authentication),
    ));

    // High KDF cost gating: DESKTOP header inspected under PHONE max_auto requires confirmed header_hash.
    let mut rng = Seeded::new("heavy-file-kdf");
    let mut heavy = Vec::new();
    pf::encrypt_file(
        NewFile { name: "heavy.txt", modified_ms: 1, size: 5 },
        b"heavy password",
        None,
        KdfParams::DESKTOP,
        true,
        b"hello".as_slice(),
        &mut heavy,
        &mut rng,
        &mut |_| Ok(()),
    ).unwrap();
    let (info, high) = pf::inspect_kdf_cost(&heavy[..FILE_HEADER_LEN], Some(KdfParams::PHONE), KdfParams::PHONE).unwrap();
    assert!(high.is_some());
    assert!(matches!(
        pf::open_header(&heavy[..FILE_HEADER_LEN], b"heavy password", None, Some(KdfParams::PHONE), KdfParams::PHONE, None, &mut ok),
        Err(CryptoError::LimitExceeded),
    ));
    // Confirmed with exact header hash opens cleanly; wrong hash fails.
    assert!(pf::open_header(&heavy[..FILE_HEADER_LEN], b"heavy password", None, Some(KdfParams::PHONE), KdfParams::PHONE, Some(&info.header_hash), &mut ok).is_ok());
    let mut wrong_hash = info.header_hash;
    wrong_hash[0] ^= 1;
    assert!(matches!(
        pf::open_header(&heavy[..FILE_HEADER_LEN], b"heavy password", None, Some(KdfParams::PHONE), KdfParams::PHONE, Some(&wrong_hash), &mut ok),
        Err(CryptoError::Authentication),
    ));
}
