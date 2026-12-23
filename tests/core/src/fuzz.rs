//! Fuzzing on stable Rust: genuine inputs mutated by a deterministic mutator, many times, in every
//! `cargo test` run (no nightly, no libFuzzer). The checks are those of the v3 libFuzzer targets.
//! `PARANOIC_FUZZ_ITERS` sets the iterations per target (default 2000); `PARANOIC_FUZZ_SEED` the seed.
#![allow(clippy::unwrap_used)]
use paranoic_crypto::StreamSink;
use paranoic_formats::paranoic_v1::{self as v1, KdfParams, NewFile, RandomSource, VaultKeys};
use std::{cell::RefCell, io::Write, rc::Rc, sync::OnceLock};

/// Deterministic randomness (SplitMix64) — fixtures and mutation only, never production.
pub struct TestRandom(pub u64);
impl TestRandom {
    pub fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
    pub fn below(&mut self, n: usize) -> usize { if n == 0 { 0 } else { (self.next() % n as u64) as usize } }
}
impl RandomSource for TestRandom {
    fn fill(&mut self, out: &mut [u8]) -> paranoic_crypto::Result<()> {
        for b in out.iter_mut() { *b = self.next() as u8; }
        Ok(())
    }
}

pub fn iterations() -> usize { std::env::var("PARANOIC_FUZZ_ITERS").ok().and_then(|v| v.parse().ok()).unwrap_or(2000) }
fn seed() -> u64 { std::env::var("PARANOIC_FUZZ_SEED").ok().and_then(|v| v.parse().ok()).unwrap_or(0x5eed) }

/// One mutation of `input`, mixing in `other` seeds: bit flips, byte sets, interesting values,
/// truncation, extension, insertion, deletion, duplication and splicing.
pub fn mutate(rng: &mut TestRandom, input: &[u8], others: &[&[u8]]) -> Vec<u8> {
    let mut d = input.to_vec();
    for _ in 0..1 + rng.below(4) {
        let len = d.len();
        match rng.below(10) {
            0 if len > 0 => { let i = rng.below(len); d[i] ^= 1 << rng.below(8); }
            1 if len > 0 => { let i = rng.below(len); d[i] = rng.next() as u8; }
            2 if len > 0 => { let i = rng.below(len); d[i] = [0, 1, 0x7f, 0x80, 0xff][rng.below(5)]; }
            3 if len >= 4 => { let i = rng.below(len - 3); d[i..i + 4].copy_from_slice(&[0xff, 0xff, 0xff, 0x7f]); }
            4 => d.truncate(rng.below(len + 1)),
            5 => { let n = 1 + rng.below(64); for _ in 0..n { d.push(rng.next() as u8); } }
            6 => { let i = rng.below(len + 1); d.insert(i, rng.next() as u8); }
            7 if len > 0 => { let i = rng.below(len); let n = 1 + rng.below((len - i).min(32)); d.drain(i..i + n); }
            8 if len > 0 => { let i = rng.below(len); let n = 1 + rng.below((len - i).min(64)); let chunk = d[i..i + n].to_vec(); let j = rng.below(d.len() + 1); d.splice(j..j, chunk); }
            _ if !others.is_empty() => { let o = others[rng.below(others.len())]; let cut = rng.below(d.len() + 1); let from = rng.below(o.len() + 1); d.truncate(cut); d.extend_from_slice(&o[from..]); }
            _ => {}
        }
    }
    d
}

/// Runs `check` on every seed and on `iterations()` mutations of them.
pub fn fuzz(name: &str, seeds: &[&[u8]], mut check: impl FnMut(&[u8])) {
    let mut rng = TestRandom(seed() ^ name.bytes().fold(0u64, |h, b| h.wrapping_mul(31).wrapping_add(u64::from(b))));
    for s in seeds { check(s); }
    for i in 0..iterations() {
        let base = seeds[rng.below(seeds.len())];
        let input = mutate(&mut rng, base, seeds);
        let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| check(&input)));
        if let Err(panic) = result {
            let path = std::env::temp_dir().join(format!("paranoic-fuzz-{name}-{i}.bin"));
            let _ = std::fs::write(&path, &input);
            std::panic::resume_unwind(Box::new(format!("{name}: iteration {i} failed, input saved to {}: {:?}", path.display(),
                panic.downcast_ref::<String>().cloned().or_else(|| panic.downcast_ref::<&str>().map(|s| s.to_string())))));
        }
    }
}

pub struct Fixture {
    pub header: Vec<u8>,
    pub recovery: [u8; 32],
    pub keys: VaultKeys,
    /// (object name, bytes) of a file "sample.txt" in the root folder.
    pub file: (String, Vec<u8>),
    pub file_plain: Vec<u8>,
    /// (object name, header) of a folder "Folder" in the root folder.
    pub folder: (String, Vec<u8>),
}

const KDF: KdfParams = KdfParams { memory_kib: 65_536, iterations: 1, lanes: 1 };

pub fn fixture(padding: bool) -> &'static Fixture {
    static PADDED: OnceLock<Fixture> = OnceLock::new();
    static PLAIN: OnceLock<Fixture> = OnceLock::new();
    let cell = if padding { &PADDED } else { &PLAIN };
    cell.get_or_init(|| build(padding))
}

fn build(padding: bool) -> Fixture {
    let mut rng = TestRandom(if padding { 1 } else { 2 });
    let (header, keys) = v1::create_vault(b"fuzz password for the fixture", KDF, padding, &mut rng, &mut || Ok(())).unwrap();
    let (header, recovery) = v1::set_recovery(&header, &keys, &mut rng).unwrap();
    let keys = v1::unlock_recovery(&header, &recovery).unwrap();
    let root = keys.vault_id;
    let file_plain: Vec<u8> = (0..70_000u32).map(|i| (i % 251) as u8).collect();
    let mut bytes = Vec::new();
    keys.encrypt_file(&root, NewFile { name: "sample.txt", modified_ms: 7, size: file_plain.len() as u64 },
        &file_plain[..], &mut bytes, &mut rng, &mut |_| Ok(())).unwrap();
    let object = keys.entry_name(&root, "sample.txt", v1::EntryKind::File).unwrap();
    let child = [9u8; 16];
    let folder = keys.seal_folder(&root, "Folder", 8, &child, &mut rng).unwrap();
    let folder_object = keys.entry_name(&root, "Folder", v1::EntryKind::Folder).unwrap();
    Fixture { header, recovery: *recovery, keys, file: (object, bytes), file_plain, folder: (folder_object, folder) }
}

/// Sink recording whether the decryptor committed and what it wrote.
#[derive(Clone, Default)]
pub struct Sink(pub Rc<RefCell<(Vec<u8>, Option<bool>)>>);
impl Write for Sink {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> { self.0.borrow_mut().0.extend_from_slice(b); Ok(b.len()) }
    fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
}
impl StreamSink for Sink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> { self.0.borrow_mut().1 = Some(true); Ok(()) }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> { self.0.borrow_mut().1 = Some(false); Ok(()) }
}
