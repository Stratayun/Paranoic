//! Speed of the Paranoic v2 formats against Paranoic v1 and Cryptomator, on the same data in memory
//! (no disk, so only the cryptography is measured). Run in release:
//!   cargo test --release --manifest-path tests/core/Cargo.toml --test bench -- --ignored --nocapture --test-threads=1
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::{cell::RefCell, io::Write, rc::Rc, time::Instant};

use paranoic_crypto::StreamSink;
use paranoic_formats::{
    paranoic_file as pf,
    paranoic_v1::{self as pv1, EntryKind, KdfParams, NewFile, OsRandom, VaultKeys},
    CryptomatorContentLimits, CryptomatorGcmKey, CryptomatorLengthPolicy,
};
use zeroize::Zeroizing;

const KDF: KdfParams = KdfParams { memory_kib: 65_536, iterations: 1, lanes: 1 };
const MIB: usize = 1 << 20;
fn ok() -> paranoic_crypto::Result<()> { Ok(()) }

struct Sink(Rc<RefCell<usize>>, usize);
impl Write for Sink {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> { self.1 += b.len(); Ok(b.len()) }
    fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
}
impl StreamSink for Sink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> { *self.0.borrow_mut() = self.1; Ok(()) }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> { Ok(()) }
}
struct Keep(Rc<RefCell<Vec<u8>>>, Vec<u8>);
impl Write for Keep {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> { self.1.extend_from_slice(b); Ok(b.len()) }
    fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
}
impl StreamSink for Keep {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> { *self.0.borrow_mut() = std::mem::take(&mut { self.1 }); Ok(()) }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> { Ok(()) }
}

fn mbps(bytes: usize, started: Instant) -> f64 { bytes as f64 / MIB as f64 / started.elapsed().as_secs_f64() }

fn paranoic(keys: &VaultKeys, plain: &[u8]) -> (f64, f64) {
    let folder = [0u8; 16];
    let object = keys.entry_name(&folder, "big.bin", EntryKind::File).unwrap();
    let started = Instant::now();
    let mut sealed = Vec::with_capacity(plain.len() + plain.len() / 1000 + 4096);
    keys.encrypt_file(&folder, NewFile { name: "big.bin", modified_ms: 1, size: plain.len() as u64 }, plain, &mut sealed, &mut OsRandom, &mut |_| Ok(())).unwrap();
    let enc = mbps(plain.len(), started);
    let got = Rc::new(RefCell::new(0));
    let started = Instant::now();
    keys.decrypt_file(&folder, &object, &sealed[..], Box::new(Sink(got.clone(), 0)), u64::MAX, &mut |_| Ok(())).unwrap();
    let dec = mbps(plain.len(), started);
    assert_eq!(*got.borrow(), plain.len());
    (enc, dec)
}

#[test]
#[ignore = "benchmark: run in release with --ignored --nocapture"]
fn cipher_throughput() {
    let plain: Vec<u8> = (0..64 * MIB).map(|i| (i as u8).wrapping_mul(13)).collect();
    let mode = |key: Option<&[u8; 32]>, device: bool| {
        let mut secret = |_: &[u8; 16]| Ok([0x55u8; 32]);
        let device_fn: Option<&mut dyn FnMut(&[u8; 16]) -> paranoic_crypto::Result<[u8; 32]>> = if device { Some(&mut secret) } else { None };
        pv1::create_vault_with_device(b"bench password 1", key, device_fn, KDF, true, &mut OsRandom, &mut ok).unwrap().1
    };
    let key = [9u8; 32];
    let rows = [
        ("Paranoic v1 (XChaCha20-Poly1305)", mode(None, false)),
        ("Paranoic v2 key+password", mode(Some(&key), false)),
        ("Paranoic device-bound", mode(None, true)),
    ];
    eprintln!("\n64 MiB in memory, MiB/s (encrypt / decrypt):");
    for (name, keys) in &rows {
        paranoic(keys, &plain[..4 * MIB]);
        // Best of three: the first pass on a cold machine is noisy.
        let (e, d) = (0..3).map(|_| paranoic(keys, &plain)).fold((0.0f64, 0.0f64), |a, b| (a.0.max(b.0), a.1.max(b.1)));
        eprintln!("  {name:<50} {e:>8.0} / {d:>8.0}");
    }
    // Single .paranoic file: same chunk cipher, plus its own header and KDF (KDF excluded by FAST params).
    let started = Instant::now();
    let mut sealed = Vec::with_capacity(plain.len() + 4 * MIB);
    pf::encrypt_file(NewFile { name: "big.bin", modified_ms: 1, size: plain.len() as u64 }, b"bench password 1", None, KDF, true,
        &plain[..], &mut sealed, &mut OsRandom, &mut |_| Ok(())).unwrap();
    let e = mbps(plain.len(), started);
    eprintln!("  {:<50} {e:>8.0} / (not measured)", "Single .paranoic file (includes a 64 MiB KDF)");
    // Cryptomator v8 content (AES-256-GCM), the reference the owner compares with.
    let cm = CryptomatorGcmKey::from_unwrapped_encryption_key(Zeroizing::new([5u8; 32]));
    let (mut e, mut d) = (0.0f64, 0.0f64);
    for _ in 0..3 {
        let out = Rc::new(RefCell::new(Vec::new()));
        let started = Instant::now();
        cm.encrypt(&plain[..], Box::new(Keep(out.clone(), Vec::with_capacity(plain.len() + 4 * MIB))), CryptomatorContentLimits::default(), |_| Ok(())).unwrap();
        e = e.max(mbps(plain.len(), started));
        let sealed = out.borrow().clone();
        let got = Rc::new(RefCell::new(0));
        let started = Instant::now();
        cm.decrypt(&sealed[..], Box::new(Sink(got.clone(), 0)), CryptomatorContentLimits::default(), CryptomatorLengthPolicy::AllowUnauthenticated, |_| Ok(())).unwrap();
        d = d.max(mbps(plain.len(), started));
    }
    eprintln!("  {:<50} {e:>8.0} / {d:>8.0}", "Cryptomator v8 (AES-256-GCM)");
}

#[test]
#[ignore = "benchmark: run in release with --ignored --nocapture"]
fn many_small_files() {
    // Opening a folder of photos: the per-file cost (keys, headers, allocations) dominates, not the bulk cipher.
    let plain = vec![7u8; 200 * 1024];
    eprintln!("\n500 files of 200 KiB, files/s (encrypt / decrypt):");
    for name in ["Paranoic v1"] {
        let keys = pv1::create_vault_with_device(b"bench password 1", None, None, KDF, true, &mut OsRandom, &mut ok).unwrap().1;
        let folder = [0u8; 16];
        let mut sealed = Vec::new();
        let started = Instant::now();
        for i in 0..500 {
            let mut out = Vec::with_capacity(plain.len() + 4096);
            keys.encrypt_file(&folder, NewFile { name: &format!("f{i}.jpg"), modified_ms: 1, size: plain.len() as u64 }, &plain[..], &mut out, &mut OsRandom, &mut |_| Ok(())).unwrap();
            sealed.push(out);
        }
        let e = 500.0 / started.elapsed().as_secs_f64();
        let started = Instant::now();
        for (i, s) in sealed.iter().enumerate() {
            let object = keys.entry_name(&folder, &format!("f{i}.jpg"), EntryKind::File).unwrap();
            keys.decrypt_file(&folder, &object, &s[..], Box::new(Sink(Rc::new(RefCell::new(0)), 0)), u64::MAX, &mut |_| Ok(())).unwrap();
        }
        let d = 500.0 / started.elapsed().as_secs_f64();
        eprintln!("  {name:<20} {e:>8.0} / {d:>8.0}");
    }
}

#[test]
#[ignore = "benchmark: run in release with --ignored --nocapture"]
fn unlock_time_per_kdf_profile() {
    eprintln!("\nArgon2id unlock time (this machine; a phone is typically 2–4× slower):");
    for (name, kdf) in [
        ("PHONE 128 MiB, 1 lane (old default)", KdfParams::PHONE),
        ("STANDARD 128 MiB, 2 lanes", KdfParams::STANDARD),
        ("STRONG 256 MiB, 4 lanes", KdfParams::STRONG),
        ("DESKTOP 256 MiB, 1 lane", KdfParams::DESKTOP),
    ] {
        let (header, _, _) = pv1::create_vault_with_device(b"bench password 1", None, None, kdf, false, &mut OsRandom, &mut ok).unwrap();
        let started = Instant::now();
        let opened = pv1::unlock(&header, b"bench password 1", &mut ok);
        eprintln!("  {name:<40} {:>6} ms  {}", started.elapsed().as_millis(), if opened.is_ok() { "" } else { "REFUSED" });
    }
}

#[test]
#[ignore = "benchmark: run in release with --ignored --nocapture"]
fn through_the_app() {
    use paranoic_app::{KdfProfile, VaultFormat};
    use paranoic_tests::TestApp;
    // The whole path a phone takes: journal job, manifest, spool, disk. Same files for every folder kind.
    let small = vec![3u8; 100 * 1024];
    // BENCH_FILES=<n> changes the number of small files (does the per-file cost grow with the vault?).
    let count: usize = std::env::var("BENCH_FILES").ok().and_then(|v| v.parse().ok()).unwrap_or(100);
    let big: Vec<u8> = (0..32 * MIB).map(|i| (i as u8).wrapping_mul(7)).collect();
    eprintln!("\nThrough the app (journal, manifest, disk): {count} files of 100 KiB / one 32 MiB file / read back all");
    for (name, format) in [("Paranoic v1", VaultFormat::Paranoic), ("Cryptomator", VaultFormat::Cryptomator)] {
        // BENCH_ONLY=<name> limits the run to one folder kind (for strace / profiling).
        if std::env::var("BENCH_ONLY").is_ok_and(|only| only != name) { continue; }
        let t = TestApp::new();
        let handle = t.app.vault_create_with_binding(Some(t.at("")), "Vault".into(), format, b"Kx7#bench-Audit-2026-qmZ".to_vec(), None,
            Some(KdfProfile::Standard), false).unwrap().handle;
        let started = Instant::now();
        for i in 0..count { t.app.vault_add_bytes(handle.clone(), vec![], format!("f{i}.jpg"), small.clone()).unwrap(); }
        let small_s = started.elapsed().as_secs_f64();
        let started = Instant::now();
        t.app.vault_add_bytes(handle.clone(), vec![], "big.bin".into(), big.clone()).unwrap();
        let big_s = started.elapsed().as_secs_f64();
        let started = Instant::now();
        for i in 0..count { assert_eq!(t.app.vault_read(handle.clone(), vec![], format!("f{i}.jpg")).unwrap().len(), small.len()); }
        assert_eq!(t.app.vault_read(handle.clone(), vec![], "big.bin".into()).unwrap().len(), big.len());
        let read_s = started.elapsed().as_secs_f64();
        eprintln!("  {name:<20} {:>7.2} s ({:>5.1} ms/file) / {:>6.2} s ({:>5.0} MiB/s) / {:>6.2} s",
            small_s, small_s * 1000.0 / count as f64, big_s, 32.0 / big_s, read_s);
    }
}
