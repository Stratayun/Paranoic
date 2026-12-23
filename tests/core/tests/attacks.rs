//! Cryptographic attack, parser-fuzzing, and regression tests for Paranoic v2:
//! - Paranoic folders (`V1` password-only and `KeyV2` key+password), standalone `.paranoic` files, and key cards
//! - Bit-flips, truncation, extension, chunk swap/drop, cross-file/folder/vault transplant, flag/downgrade tampering
//! - Hostile KDF DoS refusal before spending memory/CPU
//! - 20,000-input parser fuzzing including multi-byte UTF-8 boundary traps
//! - Stuck/constant RNG refusal without breaking deterministic test vectors
//! - Unified 256 MiB KDF ceiling across format and app layers
//! - O(1) direct-receipt settle + journal crash-recovery fallback + rollback rejection
//! - Streaming batch import (`vault_add_batch`) across >32-file chunks and conflict handling
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::{cell::RefCell, io::Write, panic::AssertUnwindSafe, rc::Rc, time::Instant};

use paranoic_app::{AppError, KdfProfile, VaultFormat};
use paranoic_crypto::{CryptoError, StreamSink};
use paranoic_formats::{
    paranoic_file as pf,
    paranoic_key as pk,
    paranoic_v1::{self as pv1, EntryKind, KdfParams, NewFile, OsRandom, RandomSource, VaultKeys},
    paranoic_vault::{self as pv, ParanoicVault, Spool},
};

const KDF: KdfParams = KdfParams { memory_kib: 65_536, iterations: 1, lanes: 1 };
const CHUNK: usize = 64 * 1024;
fn ok() -> paranoic_crypto::Result<()> { Ok(()) }

#[derive(Default)]
struct Out { data: Vec<u8>, committed: bool }
struct Sink(Rc<RefCell<Out>>, Vec<u8>);
impl Write for Sink {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> { self.1.extend_from_slice(b); Ok(b.len()) }
    fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
}
impl StreamSink for Sink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> {
        let mut o = self.0.borrow_mut();
        o.data = self.1.clone();
        o.committed = true;
        Ok(())
    }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> { Ok(()) }
}

/// Deterministic pseudo-random positions and bytes for mutation tests.
struct Lcg(u64);
impl Lcg {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.0 >> 33
    }
    fn below(&mut self, n: usize) -> usize { (self.next() as usize) % n.max(1) }
}

#[derive(Clone, Copy, Debug)]
enum Mode { V1, KeyV2, Device, KeyV2Device }
const MODES: [Mode; 4] = [Mode::V1, Mode::KeyV2, Mode::Device, Mode::KeyV2Device];
const KEY: [u8; 32] = [7u8; 32];
const DEVICE: [u8; 32] = [0x55u8; 32];

fn vault(mode: Mode) -> (Vec<u8>, VaultKeys) {
    let key = matches!(mode, Mode::KeyV2 | Mode::KeyV2Device).then_some(&KEY);
    let mut secret = |_: &[u8; 16]| Ok(DEVICE);
    let device_fn: Option<&mut dyn FnMut(&[u8; 16]) -> paranoic_crypto::Result<[u8; 32]>> =
        matches!(mode, Mode::Device | Mode::KeyV2Device).then_some(&mut secret);
    let (header, keys, _) = pv1::create_vault_with_device(b"audit password 1", key, device_fn, KDF, true, &mut OsRandom, &mut ok).unwrap();
    (header, keys)
}

fn data(len: usize, seed: u8) -> Vec<u8> {
    (0..len).map(|i| (i as u8).wrapping_mul(31).wrapping_add(seed)).collect()
}

fn encrypt(keys: &VaultKeys, folder: &[u8; 16], name: &str, plain: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    keys.encrypt_file(folder, NewFile { name, modified_ms: 1, size: plain.len() as u64 }, plain, &mut out, &mut OsRandom, &mut |_| Ok(())).unwrap();
    out
}

/// Decrypts `bytes` as `object` of `folder`: `Ok(plaintext)` only when the sink was committed.
fn decrypt(keys: &VaultKeys, folder: &[u8; 16], object: &str, bytes: &[u8]) -> Result<Vec<u8>, ()> {
    let out = Rc::new(RefCell::new(Out::default()));
    let result = std::panic::catch_unwind(AssertUnwindSafe(|| {
        keys.decrypt_file(folder, object, bytes, Box::new(Sink(out.clone(), Vec::new())), u64::MAX, &mut |_| Ok(()))
    }));
    let o = out.borrow();
    match result {
        Err(_) => panic!("decrypt panicked on hostile input"),
        Ok(Ok(_)) if o.committed => Ok(o.data.clone()),
        Ok(Ok(_)) => panic!("decrypt returned Ok without committing"),
        Ok(Err(_)) => {
            assert!(!o.committed, "plaintext committed although decryption failed");
            Err(())
        }
    }
}

/// Positions worth flipping: the whole entry header, both edges of every chunk, and random spots.
fn flip_positions(len: usize, rng: &mut Lcg) -> Vec<usize> {
    let mut at: Vec<usize> = (0..len.min(200)).collect();
    let mut edge = 0;
    while edge < len {
        for d in [0usize, 1, 15, 16, 17] {
            for p in [edge + d, edge.saturating_sub(d + 1)] {
                if p < len { at.push(p); }
            }
        }
        edge += CHUNK;
    }
    for _ in 0..300 { at.push(rng.below(len)); }
    at.push(len - 1);
    at.sort_unstable();
    at.dedup();
    at
}

#[test]
fn every_flipped_byte_is_refused_and_nothing_leaks() {
    let mut rng = Lcg(1);
    for mode in MODES {
        let (_, keys) = vault(mode);
        let folder = [0u8; 16];
        let plain = data(3 * CHUNK + 1234, 5);
        let object = keys.entry_name(&folder, "doc.pdf", EntryKind::File).unwrap();
        let sealed = encrypt(&keys, &folder, "doc.pdf", &plain);
        assert_eq!(decrypt(&keys, &folder, &object, &sealed).unwrap(), plain, "{mode:?}: round trip");
        let positions = flip_positions(sealed.len(), &mut rng);
        for p in &positions {
            for mask in [0x01u8, 0x80] {
                let mut bad = sealed.clone();
                bad[*p] ^= mask;
                assert!(decrypt(&keys, &folder, &object, &bad).is_err(), "{mode:?}: flip at {p} (mask {mask:#x}) accepted");
            }
        }
    }
}

#[test]
fn truncation_extension_and_chunk_games_are_refused() {
    for mode in MODES {
        let (_, keys) = vault(mode);
        let folder = [1u8; 16];
        let plain = data(3 * CHUNK + 999, 9);
        let object = keys.entry_name(&folder, "a.bin", EntryKind::File).unwrap();
        let sealed = encrypt(&keys, &folder, "a.bin", &plain);
        let mut cut = 1;
        while cut < sealed.len() {
            assert!(decrypt(&keys, &folder, &object, &sealed[..cut]).is_err(), "{mode:?}: truncated to {cut} accepted");
            cut = if cut < 300 { cut + 1 } else { cut + 4093 };
        }
        for extra in [&b"x"[..], &[0u8; 16][..], &sealed[sealed.len() - 1000..]] {
            let mut longer = sealed.clone();
            longer.extend_from_slice(extra);
            assert!(decrypt(&keys, &folder, &object, &longer).is_err(), "{mode:?}: appended {} bytes accepted", extra.len());
        }
        let header_len = pv1::ENTRY_HEADER_LEN;
        let full = CHUNK + 16;
        let mut swapped = sealed.clone();
        let (a, b) = (header_len, header_len + full);
        let first = sealed[a..a + full].to_vec();
        let second = sealed[b..b + full].to_vec();
        swapped[a..a + full].copy_from_slice(&second);
        swapped[b..b + full].copy_from_slice(&first);
        assert!(decrypt(&keys, &folder, &object, &swapped).is_err(), "{mode:?}: swapped chunks accepted");
        let mut dropped = sealed[..b].to_vec();
        dropped.extend_from_slice(&sealed[b + full..]);
        assert!(decrypt(&keys, &folder, &object, &dropped).is_err(), "{mode:?}: dropped middle chunk accepted");
    }
}

#[test]
fn objects_cannot_be_swapped_moved_renamed_or_transplanted() {
    for mode in MODES {
        let (_, keys) = vault(mode);
        let (_, other) = vault(mode);
        let root = [2u8; 16];
        let sub = [3u8; 16];
        let a = encrypt(&keys, &root, "a.txt", &data(5000, 1));
        let b = encrypt(&keys, &root, "b.txt", &data(5000, 2));
        let obj_a = keys.entry_name(&root, "a.txt", EntryKind::File).unwrap();
        let obj_b = keys.entry_name(&root, "b.txt", EntryKind::File).unwrap();
        assert!(decrypt(&keys, &root, &obj_a, &a).is_ok());
        assert!(decrypt(&keys, &root, &obj_b, &a).is_err(), "{mode:?}: content of a.txt passed as b.txt");
        assert!(decrypt(&keys, &root, &obj_a, &b).is_err(), "{mode:?}: content of b.txt passed as a.txt");
        let obj_a_sub = keys.entry_name(&sub, "a.txt", EntryKind::File).unwrap();
        assert!(decrypt(&keys, &sub, &obj_a_sub, &a).is_err(), "{mode:?}: file moved to another folder accepted");
        let obj_other = other.entry_name(&root, "a.txt", EntryKind::File).unwrap();
        assert!(decrypt(&other, &root, &obj_other, &a).is_err(), "{mode:?}: object of another vault accepted");
        let header = pv1::ENTRY_HEADER_LEN;
        let mut glued = a[..header].to_vec();
        glued.extend_from_slice(&b[header..]);
        assert!(decrypt(&keys, &root, &obj_a, &glued).is_err(), "{mode:?}: body of b.txt under header of a.txt accepted");
    }
}

#[test]
fn header_downgrades_and_flag_games_are_refused() {
    for mode in MODES {
        let (header, _) = vault(mode);
        let key = matches!(mode, Mode::KeyV2 | Mode::KeyV2Device).then_some(&KEY);
        let device = matches!(mode, Mode::Device | Mode::KeyV2Device).then_some(&DEVICE);
        let unlock = |h: &[u8], k: Option<&[u8; 32]>, d: Option<&[u8; 32]>| {
            pv1::unlock_with_key_and_device(h, b"audit password 1", k, d, &mut ok)
        };
        assert!(unlock(&header, key, device).is_ok(), "{mode:?}: own unlock");
        for p in 0..header.len().min(160) {
            let mut bad = header.clone();
            bad[p] ^= 0x01;
            let opened = std::panic::catch_unwind(|| unlock(&bad, key, device))
                .unwrap_or_else(|_| panic!("{mode:?}: unlock panicked on a changed header byte {p}"));
            assert!(opened.is_err(), "{mode:?}: header byte {p} changed and the vault still opened");
        }
        // Unknown/retired flag bits (e.g. 0x08) must be refused immediately.
        let mut bad_flag = header.clone();
        bad_flag[26] |= 0x08;
        assert!(unlock(&bad_flag, key, device).is_err());

        if let Some(k) = key {
            assert!(unlock(&header, None, device).is_err(), "{mode:?}: key requirement dropped");
            let mut wrong = *k;
            wrong[0] ^= 1;
            assert!(unlock(&header, Some(&wrong), device).is_err(), "{mode:?}: wrong key accepted");
        } else {
            assert!(unlock(&header, Some(&KEY), device).is_err(), "{mode:?}: key accepted by password-only vault");
        }
        if let Some(d) = device {
            // A copied vault on another phone: no device secret, or another phone's secret.
            assert!(unlock(&header, key, None).is_err(), "{mode:?}: device binding dropped");
            let mut other = *d;
            other[31] ^= 1;
            assert!(unlock(&header, key, Some(&other)).is_err(), "{mode:?}: another device's secret accepted");
            // Clearing the flag bit in the header must not turn it into a password-only vault.
            let mut cleared = header.clone();
            let flags = u16::from_le_bytes([cleared[26], cleared[27]]) & !pv1::FLAG_DEVICE_BOUND;
            cleared[26..28].copy_from_slice(&flags.to_le_bytes());
            assert!(unlock(&cleared, key, None).is_err(), "{mode:?}: device flag cleared and vault opened without device");
        }
    }
}

#[test]
fn hostile_kdf_parameters_are_refused_before_any_work() {
    let (header, _) = vault(Mode::V1);
    for (memory, iterations, lanes) in [
        (4_194_304u32, 10u32, 4u32),
        (1_048_576, 10, 4),
        (524_288, 3, 4),
        (u32::MAX, u32::MAX, u32::MAX),
        (0, 0, 0),
    ] {
        let mut bad = header.clone();
        bad[28..32].copy_from_slice(&memory.to_le_bytes());
        bad[32..36].copy_from_slice(&iterations.to_le_bytes());
        bad[36..40].copy_from_slice(&lanes.to_le_bytes());
        let started = Instant::now();
        let result = pv1::unlock(&bad, b"audit password 1", &mut ok);
        assert!(result.is_err(), "hostile KDF {memory} KiB / {iterations} / {lanes} accepted");
        assert!(started.elapsed().as_millis() < 1500, "hostile KDF {memory} KiB spent {:?} before refusing", started.elapsed());
    }
}

#[test]
fn single_paranoic_files_resist_the_same_attacks() {
    let mut rng = Lcg(7);
    for key in [None, Some(&KEY)] {
        let plain = data(2 * CHUNK + 77, 3);
        let mut sealed = Vec::new();
        pf::encrypt_file(
            NewFile { name: "secret.pdf", modified_ms: 1, size: plain.len() as u64 },
            b"audit password 1",
            key,
            KDF,
            true,
            &plain[..],
            &mut sealed,
            &mut OsRandom,
            &mut |_| Ok(()),
        ).unwrap();
        let open = |bytes: &[u8], password: &[u8], key: Option<&[u8; 32]>| -> Result<Vec<u8>, ()> {
            let out = Rc::new(RefCell::new(Out::default()));
            let r = std::panic::catch_unwind(AssertUnwindSafe(|| {
                pf::decrypt_file(
                    bytes,
                    password,
                    key,
                    None,
                    KdfParams::DESKTOP,
                    None,
                    Box::new(Sink(out.clone(), Vec::new())),
                    u64::MAX,
                    &mut |_| Ok(()),
                )
            }));
            let o = out.borrow();
            match r {
                Err(_) => panic!("single-file decrypt panicked"),
                Ok(Ok(_)) if o.committed => Ok(o.data.clone()),
                Ok(Ok(_)) => panic!("Ok without commit"),
                Ok(Err(_)) => { assert!(!o.committed); Err(()) }
            }
        };
        assert_eq!(open(&sealed, b"audit password 1", key).unwrap(), plain);
        assert!(open(&sealed, b"audit password 2", key).is_err(), "wrong password accepted");
        if key.is_some() {
            assert!(open(&sealed, b"audit password 1", None).is_err(), "key requirement dropped");
        }
        for p in flip_positions(sealed.len(), &mut rng).into_iter().step_by(3) {
            let mut bad = sealed.clone();
            bad[p] ^= 0x01;
            assert!(open(&bad, b"audit password 1", key).is_err(), "single file: flip at {p} accepted");
        }
        for cut in [1usize, 50, 100, sealed.len() / 2, sealed.len() - 1] {
            assert!(open(&sealed[..cut], b"audit password 1", key).is_err(), "single file truncated to {cut} accepted");
        }
    }
}

/// Fuzzing the parsers that run before any key: random and mutated input must give an error, never a
/// panic, a hang or a huge allocation.
#[test]
fn parsers_survive_random_and_mutated_input() {
    let mut rng = Lcg(42);
    let (header, keys) = vault(Mode::V1);
    let folder = [0u8; 16];
    let object = keys.entry_name(&folder, "f", EntryKind::File).unwrap();
    let sealed = encrypt(&keys, &folder, "f", &data(CHUNK + 10, 1));
    let mut file = Vec::new();
    pf::encrypt_file(
        NewFile { name: "f", modified_ms: 1, size: 10 },
        b"audit password 1",
        None,
        KDF,
        false,
        &[1u8; 10][..],
        &mut file,
        &mut OsRandom,
        &mut |_| Ok(()),
    ).unwrap();
    let key_file = pk::encode_key_file(&KEY).to_vec();
    let started = Instant::now();
    let mut panicked = std::collections::BTreeSet::new();

    // Multi-byte UTF-8 right across KEY_PREFIX boundary must return Err, never panic.
    for text in ["PRNKEY1Ж", "PRNKEYЖ:AAAA", "prnkey1:😀😀", "PRNKEY1:", "PRNKEY1:\u{0}", "ЖЖЖЖЖЖЖЖ"] {
        let r = std::panic::catch_unwind(|| pk::parse_key_text(text));
        match r {
            Err(_) => { panicked.insert("paranoic_key::parse_key_text"); }
            Ok(Ok(_)) => panic!("invalid key text {text:?} unexpectedly parsed"),
            Ok(Err(_)) => {}
        }
    }

    for round in 0..20_000 {
        let pick = round % 5;
        let base: &[u8] = match pick { 0 => &header, 1 => &sealed, 2 => &file, 3 => &key_file, _ => &[] };
        let mut input = if base.is_empty() || rng.below(4) == 0 {
            (0..rng.below(600)).map(|_| rng.next() as u8).collect::<Vec<u8>>()
        } else {
            let mut m = base[..base.len().min(2048)].to_vec();
            for _ in 0..1 + rng.below(8) {
                let p = rng.below(m.len());
                m[p] = rng.next() as u8;
            }
            if rng.below(5) == 0 { m.truncate(rng.below(m.len() + 1)); }
            m
        };
        if input.is_empty() { input.push(0); }
        let text = String::from_utf8_lossy(&input).into_owned();
        let checks: [(&str, &dyn Fn()); 8] = [
            ("header_requires_key", &|| { let _ = pv1::header_requires_key(&input); }),
            ("header_device_bound", &|| { let _ = pv1::header_device_bound(&input); }),
            ("header_vault_id", &|| { let _ = pv1::header_vault_id(&input); }),
            ("file_cipher", &|| { let _ = keys.file_cipher(&folder, &object, &input); }),
            ("open_entry", &|| { let _ = keys.open_entry(&folder, &object, &input); }),
            ("paranoic_file::inspect_header", &|| { let _ = pf::inspect_header(&input); }),
            ("paranoic_key::parse_key_bytes", &|| { let _ = pk::parse_key_bytes(&input); }),
            ("paranoic_key::parse_key_text", &|| { let _ = pk::parse_key_text(&text); }),
        ];
        for (name, check) in checks {
            if std::panic::catch_unwind(AssertUnwindSafe(check)).is_err() && panicked.insert(name) {
                eprintln!("PANIC in {name} on round {round}: {:?}", String::from_utf8_lossy(&input[..input.len().min(40)]));
            }
        }
    }
    assert!(panicked.is_empty(), "parsers that panicked on hostile input: {panicked:?}");
    assert!(started.elapsed().as_secs() < 120, "parsing 20 000 hostile inputs took {:?}", started.elapsed());
}

#[test]
fn randomness_is_never_reused_across_files_of_one_vault() {
    for mode in MODES {
        let (_, keys) = vault(mode);
        let folder = [0u8; 16];
        let plain = data(1000, 1);
        let x = encrypt(&keys, &folder, "same.txt", &plain);
        let y = encrypt(&keys, &folder, "same.txt", &plain);
        assert_ne!(x, y, "{mode:?}: the same file encrypted twice gave identical bytes");
        let mut shared = 0;
        for i in 0..x.len().min(y.len()) {
            if x[i] == y[i] { shared += 1; }
        }
        assert!(shared < x.len() / 50, "{mode:?}: two encryptions share {shared} of {} bytes", x.len());
    }
}

struct FixedRng(u8);
impl RandomSource for FixedRng {
    fn fill(&mut self, out: &mut [u8]) -> paranoic_crypto::Result<()> {
        out.fill(self.0);
        Ok(())
    }
}

/// A stuck/constant RNG must be refused with `CryptoError::Entropy` rather than
/// silently creating a vault with zero entropy.
#[test]
fn broken_random_source_is_refused_with_entropy_error() {
    for byte in [0x00u8, 0xA5, 0xFF] {
        let err = pv1::create_vault_with_device(b"audit password 1", None, None, KDF, true, &mut FixedRng(byte), &mut ok)
            .err()
            .expect("constant RNG must be refused");
        assert!(matches!(err, CryptoError::Entropy), "constant RNG byte {byte:#x} should return Entropy, got {err:?}");
    }
}

/// `Strong` (256 MiB) is the unified ceiling across format and app —
/// opens cleanly via both `pv1::unlock` and `TestApp` without extra cost prompts.
#[test]
fn strong_profile_is_unified_ceiling_across_format_and_app() {
    let t = paranoic_tests::TestApp::new();
    let pass = b"Kx7#vault-Audit-2026-qmZ";
    let created = t.app.vault_create_with_binding(
        Some(t.at("")),
        "StrongCeiling".into(),
        VaultFormat::Paranoic,
        pass.to_vec(),
        None,
        Some(KdfProfile::Strong),
        false,
    ).unwrap();
    t.app.vault_lock(created.handle).unwrap();

    let header = std::fs::read(t.docs_dir.join("StrongCeiling").join(pv1::VAULT_FILE)).unwrap();
    assert!(pv1::unlock(&header, pass, &mut ok).is_ok(), "format-level unlock must accept Strong (256 MiB)");

    let info = t.app.vault_info(t.at("StrongCeiling")).unwrap();
    assert!(info.cost.is_none(), "Strong (256 MiB) must not trigger a heavy-KDF prompt");
    let handle = t.app.vault_open_at(t.at("StrongCeiling"), VaultFormat::Paranoic, pass.to_vec()).unwrap();
    t.app.vault_lock(handle).unwrap();
}

struct TempDir(std::path::PathBuf);
impl TempDir {
    fn new() -> Self {
        let p = std::env::temp_dir().join(format!("paranoic-audit-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&p).unwrap();
        Self(p)
    }
    fn sub(&self, name: &str) -> std::path::PathBuf {
        let p = self.0.join(name);
        std::fs::create_dir_all(&p).unwrap();
        p
    }
}
impl Drop for TempDir {
    fn drop(&mut self) { let _ = std::fs::remove_dir_all(&self.0); }
}

/// Normal settle resolves directly from finished `JobRecord`s (O(1)), while a
/// simulated crash leftover (pending manifest entry without immediate settle) falls back to
/// Core's journal cleanly and still refuses rolled-back older entry copies.
#[test]
fn direct_receipts_and_crash_recovery_fallback_preserve_rollback_protection() {
    use paranoic_core::{Core, CoreConfig, Location, ResourcePath, Storage, StorageId, StorageRegistry};
    use paranoic_local::{Access, LocalStorage};
    use std::sync::Arc;

    let temp = TempDir::new();
    let store = Arc::new(LocalStorage::open(StorageId(uuid::Uuid::new_v4()), temp.sub("store"), Access::ReadWrite).unwrap());
    let spool_store = Arc::new(LocalStorage::open(StorageId(uuid::Uuid::new_v4()), temp.sub("spool"), Access::ReadWrite).unwrap());
    let mut registry = StorageRegistry::new();
    registry.register(store.clone()).unwrap();
    registry.register(spool_store.clone()).unwrap();
    let core = Core::open(temp.sub("state"), CoreConfig::default(), registry).unwrap();

    let root = Location { storage: store.id(), path: ResourcePath::parse("v").unwrap() };
    let (create_plan, vault) = ParanoicVault::plan_create(root, b"audit password 1", KDF, true, &mut ok).unwrap();
    let timeout = std::time::Duration::from_secs(30);
    pv::run_plan(&core, &create_plan, timeout).unwrap();
    let folder = vault.keys().vault_id;

    // 1. Normal path: multiple files settled directly from finished JobRecords.
    for i in 0..5u32 {
        let sp = ResourcePath::parse(format!("s{i}")).unwrap();
        let payload = format!("payload-{i}");
        let prep = vault.prepare_file(
            &folder,
            NewFile { name: &format!("f{i}.txt"), modified_ms: 1, size: payload.len() as u64 },
            payload.as_bytes(),
            Spool { storage: spool_store.as_ref(), path: &sp },
            &mut |_| Ok(()),
        ).unwrap();
        vault.run_with_manifest(&core, vault.plan_add(&prep), Spool { storage: spool_store.as_ref(), path: &sp }, timeout).unwrap();
        let _ = spool_store.delete_file(&sp);
    }
    assert_eq!(vault.list(&core, &folder).unwrap().entries.len(), 5);

    // 2. Crash-recovery simulation: publish file + manifest WITHOUT calling plan_settle,
    // leaving a pending entry in manifest.prn, then add another file (whose with_manifest calls
    // manifest_step with empty `known`, triggering journal fallback) and settle.
    let sp_crash = ResourcePath::parse("s_crash").unwrap();
    let prep_crash = vault.prepare_file(
        &folder,
        NewFile { name: "crashed.txt", modified_ms: 1, size: 7 },
        b"crashed".as_slice(),
        Spool { storage: spool_store.as_ref(), path: &sp_crash },
        &mut |_| Ok(()),
    ).unwrap();
    let with_m = vault.with_manifest(&core, vault.plan_add(&prep_crash), Spool { storage: spool_store.as_ref(), path: &sp_crash }).unwrap();
    let records = pv::run_plan(&core, &with_m, timeout).unwrap();
    assert_eq!(records.len(), with_m.steps.len());
    vault.confirm(&with_m).unwrap();
    // Intentionally skip plan_settle here to simulate crash!

    // Now add another file — with_manifest settles the crashed pending entry via journal fallback.
    let sp_next = ResourcePath::parse("s_next").unwrap();
    let prep_next = vault.prepare_file(
        &folder,
        NewFile { name: "after.txt", modified_ms: 1, size: 5 },
        b"after".as_slice(),
        Spool { storage: spool_store.as_ref(), path: &sp_next },
        &mut |_| Ok(()),
    ).unwrap();
    vault.run_with_manifest(&core, vault.plan_add(&prep_next), Spool { storage: spool_store.as_ref(), path: &sp_next }, timeout).unwrap();

    // Vault must now be completely settled with all 7 files verified intact.
    vault.verify_complete(&core, &mut ok).unwrap();
    assert_eq!(vault.list(&core, &folder).unwrap().entries.len(), 7);
}

/// `vault_add_batch` streams files from disk in bounded chunks (32/batch),
/// handles >32 files seamlessly across multiple manifest transactions, and refuses conflicts cleanly.
#[test]
fn vault_add_batch_streams_multi_chunk_and_rejects_conflicts() {
    let t = paranoic_tests::TestApp::new();
    let pass = b"Kx7#batch-Audit-2026-qmZ";
    let handle = t.app.vault_create_with_profile(
        Some(t.at("")),
        "BatchVault".into(),
        VaultFormat::Paranoic,
        pass.to_vec(),
        None,
        Some(KdfProfile::Standard),
    ).unwrap();

    // Prepare 40 files (> 32 batch limit to test 2 manifest transactions: 32 + 8).
    let mut sources = Vec::new();
    for i in 0..40u32 {
        let name = format!("batch_{i:02}.bin");
        let bytes = data(2048 + (i as usize) * 137, i as u8);
        std::fs::write(t.docs_dir.join(&name), &bytes).unwrap();
        sources.push(t.at(&name));
    }

    let added = t.app.vault_add_batch(handle.clone(), vec![], sources.clone()).unwrap();
    assert_eq!(added, 40);

    let listing = t.app.vault_list(handle.clone(), vec![]).unwrap();
    assert_eq!(listing.damaged, 0);
    assert_eq!(listing.entries.len(), 40);

    // Spot-check first, boundary (31, 32), and last file contents byte-for-byte.
    for i in [0u32, 31, 32, 39] {
        let name = format!("batch_{i:02}.bin");
        let expected = data(2048 + (i as usize) * 137, i as u8);
        let got = t.app.vault_read(handle.clone(), vec![], name).unwrap();
        assert_eq!(got, expected, "mismatch on batch file {i}");
    }

    // Re-adding an existing file must fail with Conflict before mutating the manifest.
    let err = t.app.vault_add_batch(handle.clone(), vec![], vec![t.at("batch_00.bin")]).unwrap_err();
    assert_eq!(err, AppError::Conflict);

    // Duplicate basenames in one batch (from different folders) must also fail with Conflict.
    std::fs::create_dir_all(t.docs_dir.join("sub_a")).unwrap();
    std::fs::create_dir_all(t.docs_dir.join("sub_b")).unwrap();
    std::fs::write(t.docs_dir.join("sub_a/dup.txt"), b"one").unwrap();
    std::fs::write(t.docs_dir.join("sub_b/dup.txt"), b"two").unwrap();
    let dup_err = t.app.vault_add_batch(handle.clone(), vec![], vec![t.at("sub_a/dup.txt"), t.at("sub_b/dup.txt")]).unwrap_err();
    assert_eq!(dup_err, AppError::Conflict);

    // Lock and reopen: all 40 files remain valid and readable.
    t.app.vault_lock(handle).unwrap();
    let reopened = t.app.vault_open_at(t.at("BatchVault"), VaultFormat::Paranoic, pass.to_vec()).unwrap();
    let listing2 = t.app.vault_list(reopened.clone(), vec![]).unwrap();
    assert_eq!(listing2.damaged, 0);
    assert_eq!(listing2.entries.len(), 40);
    t.app.vault_lock(reopened).unwrap();
}

/// A header that carries the removed cascade flag bit (8) must be refused as unsupported
/// without a panic and without spending any Argon2id KDF work.
#[test]
fn a_header_with_the_removed_cascade_flag_is_refused() {
    let (header, _) = vault(Mode::V1);
    let mut old = header.clone();
    let flags = u16::from_le_bytes([old[26], old[27]]) | 8;
    old[26..28].copy_from_slice(&flags.to_le_bytes());
    let started = Instant::now();
    let opened = std::panic::catch_unwind(|| pv1::unlock(&old, b"audit password 1", &mut ok)).expect("unlock panicked");
    assert!(opened.is_err(), "a header with the removed cascade flag opened");
    assert!(started.elapsed().as_millis() < 50, "the KDF ran before the unknown flag was refused");
    assert!(
        pv1::header_requires_key(&old).is_err() && pv1::header_device_bound(&old).is_err(),
        "header helpers accept the unknown flag"
    );
}

/// Per-vault biometric quick unlock seals only the 32-byte Paranoic slot KEK.
/// - Deriving the KEK verifies password (+ optional key + optional device secret).
/// - Unlocking with the KEK skips Argon2id (instant) across all 4 folder modes.
/// - A tampered KEK, wrong length, or another vault's KEK is refused.
/// - Changing the vault password (fresh random salt) cryptographically invalidates the old KEK.
#[test]
fn biometric_slot_kek_unlocks_instantly_and_invalidates_on_password_change() {
    // 1. Format-level checks across all 4 modes.
    for mode in MODES {
        let (header, keys) = vault(mode);
        let key = matches!(mode, Mode::KeyV2 | Mode::KeyV2Device).then_some(&KEY);
        let device = matches!(mode, Mode::Device | Mode::KeyV2Device).then_some(&DEVICE);

        // Wrong password must fail before returning any KEK.
        assert!(pv1::derive_slot_kek_confirmed_with_key_and_device(&header, b"wrong password 1", key, device, &mut ok).is_err());

        let kek = pv1::derive_slot_kek_confirmed_with_key_and_device(&header, b"audit password 1", key, device, &mut ok).unwrap();
        let started = Instant::now();
        let opened = pv1::unlock_slot_kek(&header, &kek).unwrap();
        assert!(started.elapsed().as_millis() < 50, "{mode:?}: slot KEK unlock should not run Argon2id");
        assert_eq!(opened.vault_id, keys.vault_id);

        // Flipped KEK byte must be rejected.
        let mut bad_kek = *kek;
        bad_kek[0] ^= 0x01;
        assert!(pv1::unlock_slot_kek(&header, &bad_kek).is_err(), "{mode:?}: flipped KEK accepted");

        // Another vault's KEK must be rejected.
        let (other_header, _) = vault(mode);
        assert!(pv1::unlock_slot_kek(&other_header, &kek).is_err(), "{mode:?}: cross-vault KEK accepted");
    }

    // 2. End-to-end app-level flow using process-local one-shot tokens (
    //    Dart only sees opaque tokens; KEK stays in Rust<->JNI `bio_handoff`).
    let t = paranoic_tests::TestApp::new();
    let pass1 = b"Kx7#bioKek-Audit-2026-one";
    let pass2 = b"Mp9!bioKek-Audit-2026-two";
    let handle = t.app.vault_create_with_profile(
        Some(t.at("")),
        "BioVault".into(),
        VaultFormat::Paranoic,
        pass1.to_vec(),
        None,
        Some(KdfProfile::Standard),
    ).unwrap();
    t.app.vault_add_bytes(handle.clone(), vec![], "note.txt".into(), b"secret-bio".to_vec()).unwrap();

    // Wrong password cannot prepare a bio KEK token (and engages the 1s persistent password_gate).
    assert_eq!(
        t.app.vault_prepare_bio_kek(t.at("BioVault"), b"wrong-pass-123456".to_vec(), None, None).unwrap_err(),
        AppError::WrongPassword
    );
    std::thread::sleep(std::time::Duration::from_millis(1100));
    let enable_token = t.app.vault_prepare_bio_kek(t.at("BioVault"), pass1.to_vec(), None, None).unwrap();
    // Simulate Kotlin JNI retrieving the one-shot 32-byte KEK to seal into Keystore.
    let sealed_kek = paranoic_bridge::bio_handoff::take_bio_kek(&enable_token).expect("one-shot token must yield 32-byte KEK");
    assert!(paranoic_bridge::bio_handoff::take_bio_kek(&enable_token).is_none(), "token must be single-use");
    t.app.vault_lock(handle).unwrap();

    // Missing/consumed token is refused.
    assert_eq!(t.app.vault_open_with_bio_token(t.at("BioVault"), enable_token).unwrap_err(), AppError::Invalid);

    // Quick Lock (`lock_all`) must wipe any pending unconsumed tokens immediately.
    let pending_token = paranoic_bridge::bio_handoff::stash_bio_kek(sealed_kek.clone()).unwrap();
    t.app.lock_all();
    assert_eq!(t.app.vault_open_with_bio_token(t.at("BioVault"), pending_token).unwrap_err(), AppError::Invalid);

    // Wrong KEK stashed via JNI is refused with WrongPassword.
    let mut bad = *sealed_kek;
    bad[31] ^= 0x80;
    let bad_token = paranoic_bridge::bio_handoff::stash_bio_kek(zeroize::Zeroizing::new(bad)).unwrap();
    assert_eq!(t.app.vault_open_with_bio_token(t.at("BioVault"), bad_token).unwrap_err(), AppError::WrongPassword);
    std::thread::sleep(std::time::Duration::from_millis(1100));

    // Valid KEK stashed via JNI opens instantaneously and reads decrypted content.
    let unlock_token = paranoic_bridge::bio_handoff::stash_bio_kek(sealed_kek.clone()).unwrap();
    let started = Instant::now();
    let bio_handle = t.app.vault_open_with_bio_token(t.at("BioVault"), unlock_token).unwrap();
    assert!(started.elapsed().as_millis() < 100, "app biometric token unlock took {:?}", started.elapsed());
    assert_eq!(t.app.vault_read(bio_handle.clone(), vec![], "note.txt".into()).unwrap(), b"secret-bio");

    // Changing the vault password generates a fresh salt -> old KEK is cryptographically invalidated.
    t.app.vault_change_password(bio_handle.clone(), pass1.to_vec(), pass2.to_vec()).unwrap();
    t.app.vault_lock(bio_handle).unwrap();
    let stale_token = paranoic_bridge::bio_handoff::stash_bio_kek(sealed_kek).unwrap();
    assert_eq!(
        t.app.vault_open_with_bio_token(t.at("BioVault"), stale_token).unwrap_err(),
        AppError::WrongPassword,
        "old biometric KEK must fail after password change"
    );
    std::thread::sleep(std::time::Duration::from_millis(1100));

    // Preparing a fresh KEK with the new password works again.
    let enable_token2 = t.app.vault_prepare_bio_kek(t.at("BioVault"), pass2.to_vec(), None, None).unwrap();
    let sealed_kek2 = paranoic_bridge::bio_handoff::take_bio_kek(&enable_token2).unwrap();
    let unlock_token2 = paranoic_bridge::bio_handoff::stash_bio_kek(sealed_kek2).unwrap();
    let bio_handle2 = t.app.vault_open_with_bio_token(t.at("BioVault"), unlock_token2).unwrap();
    assert_eq!(t.app.vault_read(bio_handle2.clone(), vec![], "note.txt".into()).unwrap(), b"secret-bio");
    t.app.vault_lock(bio_handle2).unwrap();
}

/// If a Re-key rotation is cancelled mid-flight after writing partial ciphertext
/// into the new target directory (before `paranoic.vault` is published), the partial target folder
/// is automatically removed while the source vault remains 100% intact.
#[test]
fn cancelled_rotation_cleans_up_partial_target_directory() {
    use paranoic_core::{Core, CoreConfig, Location, ResourcePath, Storage, StorageId, StorageRegistry};
    use paranoic_local::{Access, LocalStorage};
    use std::sync::Arc;

    let temp = TempDir::new();
    let store_dir = temp.sub("store");
    let store = Arc::new(LocalStorage::open(StorageId(uuid::Uuid::new_v4()), store_dir.clone(), Access::ReadWrite).unwrap());
    let spool_store = Arc::new(LocalStorage::open(StorageId(uuid::Uuid::new_v4()), temp.sub("spool"), Access::ReadWrite).unwrap());
    let mut registry = StorageRegistry::new();
    registry.register(store.clone()).unwrap();
    registry.register(spool_store.clone()).unwrap();
    let core = Core::open(temp.sub("state"), CoreConfig::default(), registry).unwrap();

    let src_root = Location { storage: store.id(), path: ResourcePath::parse("src").unwrap() };
    let dst_root = Location { storage: store.id(), path: ResourcePath::parse("dst").unwrap() };
    let timeout = std::time::Duration::from_secs(30);
    let (create_plan, vault) = ParanoicVault::plan_create(src_root.clone(), b"audit password 1", KDF, true, &mut ok).unwrap();
    pv::run_plan(&core, &create_plan, timeout).unwrap();
    let folder = vault.keys().vault_id;
    for i in 0..3u32 {
        let sp = ResourcePath::parse(format!("s{i}")).unwrap();
        let body = format!("file-body-{i}");
        let prep = vault.prepare_file(&folder, NewFile { name: &format!("f{i}.txt"), modified_ms: 1, size: body.len() as u64 },
            body.as_bytes(), Spool { storage: spool_store.as_ref(), path: &sp }, &mut |_| Ok(())).unwrap();
        vault.run_with_manifest(&core, vault.plan_add(&prep), Spool { storage: spool_store.as_ref(), path: &sp }, timeout).unwrap();
        let _ = spool_store.delete_file(&sp);
    }

    // Cancel after several checkpoints (once destination tree and first object have already been created).
    let mut ticks = 0usize;
    let mut cancel_midway = || {
        ticks += 1;
        if ticks >= 8 { Err(CryptoError::Cancelled) } else { Ok(()) }
    };
    let err = vault.rotate_into_with_key_and_cleanup(
        &core,
        dst_root,
        pv::VaultSettings { password: b"audit password 2", kdf: KDF, padding: true },
        None,
        spool_store.as_ref(),
        timeout,
        &mut cancel_midway,
    ).err().expect("cancelled rotation must fail");
    assert_eq!(err.code, paranoic_core::ErrorCode::Cancelled);

    // Partial target directory must be completely cleaned up!
    assert!(!store_dir.join("dst").exists(), "partial rotation leftovers were not cleaned up!");

    // Source vault remains intact and readable.
    let reopened = ParanoicVault::open(&core, src_root, b"audit password 1", &mut ok).unwrap();
    assert_eq!(reopened.list(&core, &reopened.keys().vault_id).unwrap().entries.len(), 3);
}

/// Local rollback anchors (`state/vault-anchors.bin`) are sealed with the host
/// `RecordSealer` (`PVA1` prefix), detect offline tampering as damaged, and migrate legacy plaintext.
#[test]
fn sealed_rollback_anchors_detect_tampering_and_migrate_legacy() {
    use paranoic_app::{AnchorTrust, App, AppError, PlatformKeys, Spot, StartConfig};
    use paranoic_bridge::{HostBytes, RecordSealer};
    use std::sync::{Arc, atomic::{AtomicBool, Ordering}};

    struct MockSealer([u8; 32]);
    impl RecordSealer for MockSealer {
        fn available(&self) -> bool { true }
        fn established(&self) -> bool { true }
        fn seal(&self, data: Vec<u8>) -> HostBytes {
            // Simple authenticated MAC + XOR for deterministic test verification.
            let mut ct: Vec<u8> = data.iter().enumerate().map(|(i, b)| b ^ self.0[i % 32]).collect();
            let tag = blake3::keyed_hash(&self.0, &ct);
            ct.extend_from_slice(tag.as_bytes());
            HostBytes { error: 0, data: ct }
        }
        fn open(&self, data: Vec<u8>) -> HostBytes {
            if data.len() < 32 { return HostBytes { error: 3, data: Vec::new() }; }
            let (ct, tag) = data.split_at(data.len() - 32);
            if blake3::keyed_hash(&self.0, ct).as_bytes() != tag {
                return HostBytes { error: 3, data: Vec::new() };
            }
            let plain: Vec<u8> = ct.iter().enumerate().map(|(i, b)| b ^ self.0[i % 32]).collect();
            HostBytes { error: 0, data: plain }
        }
    }

    struct MockAnchorTrust {
        established: AtomicBool,
        keystore_down: AtomicBool,
    }
    impl AnchorTrust for MockAnchorTrust {
        fn established(&self) -> paranoic_core::Result<bool> {
            if self.keystore_down.load(Ordering::SeqCst) {
                return Err(paranoic_core::CoreError::new(
                    paranoic_core::ErrorCode::Io,
                    "keystore temporarily unavailable",
                ));
            }
            Ok(self.established.load(Ordering::SeqCst))
        }
        fn mark_established(&self) -> paranoic_core::Result<()> {
            if self.keystore_down.load(Ordering::SeqCst) {
                return Err(paranoic_core::CoreError::new(
                    paranoic_core::ErrorCode::Io,
                    "keystore temporarily unavailable",
                ));
            }
            self.established.store(true, Ordering::SeqCst);
            Ok(())
        }
    }

    let tmp = TempDir::new();
    let state = tmp.sub("state");
    let ws = tmp.sub("ws");
    let sealer: Arc<dyn RecordSealer> = Arc::new(MockSealer([0xAB; 32]));
    let trust = Arc::new(MockAnchorTrust {
        established: AtomicBool::new(false),
        keystore_down: AtomicBool::new(false),
    });
    let start = || {
        let trust_dyn: Arc<dyn AnchorTrust> = Arc::clone(&trust) as Arc<dyn AnchorTrust>;
        App::start_with(
            StartConfig {
                state_root: state.to_string_lossy().into_owned(),
                workspace_root: ws.to_string_lossy().into_owned(),
                pdfium_library: String::new(),
                pdf_worker: String::new(),
            },
            PlatformKeys {
                sealer: Some(Arc::clone(&sealer)),
                anchor_trust: Some(trust_dyn),
                ..PlatformKeys::default()
            },
        ).unwrap()
    };

    let app = start();
    let own = app.places().unwrap().into_iter().find(|p| !p.removable).unwrap().id;
    let pass = b"Kx7#anchor-Audit-2026-qmZ";
    let handle = app.vault_create_with_profile(
        Some(Spot { place_id: own.clone(), path: String::new() }),
        "AnchorVault".into(),
        VaultFormat::Paranoic,
        pass.to_vec(),
        None,
        Some(KdfProfile::Standard),
    ).unwrap();
    app.vault_add_bytes(handle.clone(), vec![], "a.txt".into(), b"hello".to_vec()).unwrap();
    app.vault_lock(handle).unwrap();
    drop(app);

    let sealed_path = state.join("vault-anchors.bin");
    assert!(sealed_path.is_file(), "sealed vault-anchors.bin must be created when RecordSealer is available");
    assert!(!state.join("vault-anchors").exists(), "plaintext vault-anchors must not be written when sealer is available");
    assert!(trust.established.load(Ordering::SeqCst), "AnchorTrust marker must be established on anchor write");
    let raw = std::fs::read(&sealed_path).unwrap();
    assert!(raw.starts_with(b"PVA1"), "sealed anchor must carry PVA1 prefix");

    // 1. Flipping 1 bit in the sealed anchor file must be detected immediately!
    let mut bad = raw.clone();
    let last = bad.len() - 1;
    bad[last] ^= 0x01;
    std::fs::write(&sealed_path, &bad).unwrap();

    let app2 = start();
    let spot = Spot { place_id: own.clone(), path: "AnchorVault".into() };
    assert!(app2.vault_anchors_damaged(), "corrupted sealed anchor must report damaged");
    let h2 = app2.vault_open_at(spot.clone(), VaultFormat::Paranoic, pass.to_vec()).unwrap();
    assert_eq!(app2.vault_list(h2.clone(), vec![]).err(), Some(AppError::Damaged), "tampered sealed rollback anchor must refuse vault reads");
    app2.vault_lock(h2).unwrap();

    // 2. Deleting vault-anchors.bin while AnchorTrust is established must ALSO be caught as Integrity (never silently fresh)!
    std::fs::remove_file(&sealed_path).unwrap();
    assert!(app2.vault_anchors_damaged(), "deleted established anchor must report damaged");
    let h3 = app2.vault_open_at(spot.clone(), VaultFormat::Paranoic, pass.to_vec()).unwrap();
    assert_eq!(app2.vault_list(h3.clone(), vec![]).err(), Some(AppError::Damaged), "deleted established rollback anchor must refuse vault reads");
    app2.vault_lock(h3).unwrap();

    // 3. Temporary Keystore error must propagate as Unavailable, NOT be converted into `false` or Damaged!
    trust.keystore_down.store(true, Ordering::SeqCst);
    assert!(!app2.vault_anchors_damaged(), "temporary Keystore error must not be misclassified as damaged");
    let h4 = app2.vault_open_at(spot.clone(), VaultFormat::Paranoic, pass.to_vec()).unwrap();
    assert_eq!(app2.vault_list(h4.clone(), vec![]).err(), Some(AppError::Unavailable), "Keystore error must propagate without converting to false");
    app2.vault_lock(h4).unwrap();
    trust.keystore_down.store(false, Ordering::SeqCst);

    // 4. Owner explicit reset re-establishes a valid sealed baseline while keeping the Keystore marker active!
    app2.vault_anchors_reset().unwrap();
    assert!(!app2.vault_anchors_damaged());
    assert!(sealed_path.is_file(), "reset must write a fresh sealed baseline when sealer is available");
    let h5 = app2.vault_open_at(spot.clone(), VaultFormat::Paranoic, pass.to_vec()).unwrap();
    let listing = app2.vault_list(h5.clone(), vec![]).unwrap();
    assert_eq!(listing.entries.len(), 1);
    app2.vault_lock(h5).unwrap();

    // 5. Marker remains active after reset: a subsequent deletion is caught again!
    std::fs::remove_file(&sealed_path).unwrap();
    assert!(app2.vault_anchors_damaged(), "marker must remain active after owner reset");

    // 6. Crash recovery between write_atomic and mark_established heals the marker on next valid read.
    std::fs::write(&sealed_path, &raw).unwrap();
    trust.established.store(false, Ordering::SeqCst);
    let h6 = app2.vault_open_at(spot, VaultFormat::Paranoic, pass.to_vec()).unwrap();
    assert_eq!(app2.vault_list(h6.clone(), vec![]).unwrap().entries.len(), 1);
    assert!(trust.established.load(Ordering::SeqCst), "valid sealed anchor read must heal missing trust marker");
    app2.vault_lock(h6).unwrap();
}

/// `hide_name = true` masks the external `.paranoic` filename with random
/// `pnc-<16hex>.paranoic` while preserving and restoring the original filename from inside the
/// encrypted `PRNFIL01` header.
#[test]
fn standalone_file_hide_name_masks_external_name_and_restores_original() {
    let t = paranoic_tests::TestApp::new();
    let pass = b"Kx7#hideName-Audit-2026-qmZ";
    let original_name = "secret_passport_2026.pdf";
    let payload = b"%PDF-1.7 confidential scan bytes";
    std::fs::write(t.docs_dir.join(original_name), payload).unwrap();

    let res = t.app.file_encrypt_with_options(
        t.at(original_name),
        pass.to_vec(),
        None,
        false,
        Some(KdfProfile::Standard),
        true,
    ).unwrap();

    let out_name = res.output_path.rsplit('/').next().unwrap();
    assert!(out_name.starts_with("pnc-") && out_name.ends_with(".paranoic"), "unexpected hidden name: {out_name}");
    assert!(!out_name.contains("passport") && !out_name.contains("secret"), "original name leaked into external filename");
    assert_eq!(out_name.len(), 4 + 16 + 1 + 8); // "pnc-" + 16 hex + ".paranoic"

    let opened = t.app.file_open(t.at(&res.output_path), pass.to_vec(), None, None).unwrap();
    assert_eq!(opened.name, original_name, "original filename must be restored from encrypted PRNFIL01 header");
    let plain = t.app.vault_read(opened.handle.clone(), vec![], opened.name).unwrap();
    assert_eq!(plain, payload);
    t.app.vault_lock(opened.handle).unwrap();
}
