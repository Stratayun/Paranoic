//! Fuzzing of every parser that reads untrusted bytes, on stable Rust (see `paranoic_tests::fuzz`).
//! The five v3 targets keep their checks; ZIP, the transfer code and its QR frame are new.
//! Every target: no panic, and nothing but the genuine input is accepted.
use paranoic_core::{ResourcePath, StorageId};
use paranoic_documents::{ArchiveLimits, ZipService};
use paranoic_formats::{paranoic_manifest, paranoic_v1::{self as v1, Entry, EntryKind, NewFile, NewPlace, ENTRY_HEADER_LEN}};
use paranoic_local::{Access, LocalStorage};
use paranoic_tests::{fuzz::{fixture, fuzz, iterations, Sink, TestRandom}, Temp};
use paranoic_transfer::{qr_decode, qr_matrix, Offer};
use std::io::{Cursor, Write};
use zeroize::Zeroizing;

#[test]
fn v1_vault_header() {
    let fx = fixture(true);
    fuzz("v1_vault_header", &[&fx.header, &fixture(false).header], |data| {
        if let Ok(keys) = v1::unlock_recovery(data, &fx.recovery) {
            assert_eq!(data, fx.header.as_slice(), "forged header accepted");
            assert_eq!(keys.vault_id, fx.keys.vault_id);
        }
        // Wrong length must fail before Argon2 runs on attacker parameters.
        if data.len() != fx.header.len() {
            assert!(v1::unlock(data, b"fuzz password for the fixture", &mut || Ok(())).is_err());
        }
    });
}

#[test]
fn v1_entry_header() {
    let fx = fixture(true);
    let root = fx.keys.vault_id;
    let header = &fx.file.1[..ENTRY_HEADER_LEN];
    fuzz("v1_entry_header", &[header, &fx.folder.1], |data| {
        for (object, genuine) in [(&fx.file.0, header), (&fx.folder.0, fx.folder.1.as_slice())] {
            if let Ok(entry) = fx.keys.open_entry(&root, object, data) {
                assert_eq!(data, genuine, "forged entry accepted");
                match entry { Entry::File { name, .. } | Entry::Folder { name, .. } => assert!(!name.is_empty()) }
            }
        }
    });
    assert!(fx.keys.open_entry(&root, &fx.folder.0, header).is_err(), "file header opened as folder");
    assert!(fx.keys.open_entry(&root, &fx.file.0, &fx.folder.1).is_err(), "folder header opened as file");
}

#[test]
fn v1_manifest() {
    let fx = fixture(true);
    // Seed: a manifest sealed by this vault (empty), and one with a record if the API allows.
    let empty = paranoic_manifest::seal(&fx.keys, &Default::default(), &mut TestRandom(3)).unwrap();
    let mut m = paranoic_manifest::Manifest::default();
    m.sequence = 41;
    for i in 0..5u8 { m.insert_present([i; 16], [i ^ 0x55; 16]).unwrap(); }
    m.begin_change([7; 16], [8; 16], "d/aa/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/cccccccccccccccccccccccccc.f").unwrap();
    m.begin_change([1; 16], [9; 16], "d/aa/x.f").unwrap();
    let full = paranoic_manifest::seal(&fx.keys, &m, &mut TestRandom(4)).unwrap();
    assert_eq!(paranoic_manifest::open(&fx.keys, &full).unwrap(), m);
    fuzz("v1_manifest", &[&empty, &full], |data| {
        if let Ok(manifest) = paranoic_manifest::open(&fx.keys, data) {
            let again = paranoic_manifest::seal(&fx.keys, &manifest, &mut TestRandom(1)).expect("an opened manifest must re-seal");
            assert_eq!(paranoic_manifest::open(&fx.keys, &again).expect("re-sealed manifest must open"), manifest);
            for (locator, record) in manifest.records() {
                assert_eq!(manifest.check(locator, &record.current), paranoic_manifest::Verdict::Accepted);
            }
        }
    });
    // A manifest of another vault never opens.
    assert!(paranoic_manifest::open(&fixture(false).keys, &empty).is_err());
}

#[test]
fn v1_decrypt_file() {
    let seeds = [fixture(true).file.1.as_slice(), fixture(false).file.1.as_slice()];
    fuzz("v1_decrypt_file", &seeds, |data| {
        for padding in [true, false] {
            let fx = fixture(padding);
            let sink = Sink::default();
            let result = fx.keys.decrypt_file(&fx.keys.vault_id, &fx.file.0, data, Box::new(sink.clone()), u64::MAX, &mut |_| Ok(()));
            let state = sink.0.borrow();
            match result {
                Ok(_) => {
                    assert_eq!(state.1, Some(true));
                    assert_eq!(state.0, fx.file_plain, "altered plaintext committed");
                    assert_eq!(data, fx.file.1.as_slice(), "forged object accepted");
                }
                Err(_) => assert_ne!(state.1, Some(true), "commit after failure"),
            }
        }
    });
}

const CHUNK: usize = 64 * 1024;

fn roundtrip(data: &[u8]) {
    if data.len() < 12 { return; }
    let fx = fixture(data[0] & 1 == 1);
    let keys = &fx.keys;
    let root = keys.vault_id;
    let base = [0usize, CHUNK - 1, CHUNK, CHUNK + 1, 2 * CHUNK][usize::from(data[1]) % 5];
    let size = base + usize::from(data[2]) % 300;
    let seed = u64::from_le_bytes(data[3..11].try_into().unwrap());
    let name_len = usize::from(data[11]) % 40;
    let name: String = data.get(12..12 + name_len).unwrap_or_default().iter().map(|b| char::from(b'a' + b % 26)).collect();
    let name = if name.is_empty() { "x".to_owned() } else { name };
    let plain: Vec<u8> = (0..size).map(|i| data[i % data.len()] ^ (i as u8)).collect();

    let mut rng = TestRandom(seed);
    let mut object_bytes = Vec::new();
    keys.encrypt_file(&root, NewFile { name: &name, modified_ms: seed, size: size as u64 }, &plain[..], &mut object_bytes,
        &mut rng, &mut |_| Ok(())).expect("encrypt");
    let object = keys.entry_name(&root, &name, EntryKind::File).expect("name");
    let decrypt = |bytes: &[u8], object: &str| {
        let sink = Sink::default();
        let r = keys.decrypt_file(&root, object, bytes, Box::new(sink.clone()), u64::MAX, &mut |_| Ok(()));
        let s = sink.0.borrow().clone();
        (r.is_ok(), s)
    };
    let (ok, (out, committed)) = decrypt(&object_bytes, &object);
    assert!(ok && committed == Some(true) && out == plain, "round trip failed");

    let at = (seed as usize) % object_bytes.len();
    let mut damaged = object_bytes.clone();
    match data[1] >> 4 & 3 {
        0 => damaged.truncate(at),
        1 => damaged.push(data[2]),
        _ => damaged[at] ^= 1 | data[2],
    }
    let (ok, (_, committed)) = decrypt(&damaged, &object);
    assert!(!ok && committed != Some(true), "damage not detected");

    let new_name = format!("{name}-renamed");
    let header = &object_bytes[..ENTRY_HEADER_LEN];
    let mut renamed = keys.reissue_header(&root, &object, header, &NewPlace { folder: &root, name: &new_name, modified_ms: 1 }, &mut rng)
        .expect("reissue");
    renamed.extend_from_slice(&object_bytes[ENTRY_HEADER_LEN..]);
    let new_object = keys.entry_name(&root, &new_name, EntryKind::File).expect("name");
    let (ok, (out, _)) = decrypt(&renamed, &new_object);
    assert!(ok && out == plain, "renamed object does not decrypt");
    assert!(!decrypt(&renamed, &object).0, "renamed header opened under the old name");
}

#[test]
fn v1_roundtrip() {
    // Each case encrypts up to ~2 chunks three times; a tenth of the budget is plenty.
    let mut rng = TestRandom(0x0f0f);
    let _ = fixture(true); let _ = fixture(false);
    for _ in 0..(iterations() / 10).max(50) {
        let len = 12 + rng.below(60);
        let data: Vec<u8> = (0..len).map(|_| rng.next() as u8).collect();
        roundtrip(&data);
    }
}

// ---- ZIP ------------------------------------------------------------------------------------

fn zip_seeds() -> Vec<Vec<u8>> {
    use zip::{write::SimpleFileOptions, AesMode, CompressionMethod, ZipWriter};
    let build = |aes: bool| {
        let mut w = ZipWriter::new(Cursor::new(Vec::new()));
        let base = SimpleFileOptions::default();
        let opts = |m| { let o = base.compression_method(m); if aes { o.with_aes_encryption(AesMode::Aes256, "pw") } else { o } };
        w.add_directory("dir/", base).unwrap();
        w.start_file("dir/a.txt", opts(CompressionMethod::Deflated)).unwrap();
        w.write_all(&b"hello zip ".repeat(200)).unwrap();
        w.start_file("b.bin", opts(CompressionMethod::Stored)).unwrap();
        w.write_all(&(0..3000u32).map(|i| i as u8).collect::<Vec<_>>()).unwrap();
        w.finish().unwrap().into_inner()
    };
    vec![build(false), build(true)]
}

#[test]
fn zip_open_and_extract() {
    let temp = Temp::new("fuzz-zip");
    let storage = LocalStorage::open(StorageId(uuid::Uuid::new_v4()), &temp.0, Access::ReadWrite).unwrap();
    let limits = ArchiveLimits { total_bytes: 1 << 20, entry_bytes: 1 << 20, ..ArchiveLimits::default() };
    let seeds = zip_seeds();
    let refs: Vec<&[u8]> = seeds.iter().map(Vec::as_slice).collect();
    let (mut n, mut opened, mut extracted) = (0usize, 0usize, 0usize);
    fuzz("zip", &refs, |data| {
        n += 1;
        let Ok(mut service) = ZipService::open(Cursor::new(data.to_vec()), limits, || Ok(())) else { return };
        opened += 1;
        assert!(service.entries().len() <= limits.entries);
        for e in service.entries() { assert!(e.bytes <= limits.entry_bytes, "entry over the limit listed"); }
        let target = format!("o{n}");
        let written = service.extract(&storage, &ResourcePath::parse(&target).unwrap(), Some(Zeroizing::new("pw".into())), |_| Ok(()));
        if let Ok(bytes) = written { extracted += 1; assert!(bytes <= limits.total_bytes); }
    });
    eprintln!("zip: {n} cases, {opened} opened, {extracted} extracted");
    // Depth guard: mutants must reach the parser, not stop at the first byte.
    assert!(opened * 20 >= n && extracted > 0, "mutator too shallow for zip");
    // Nothing ever lands outside the extraction folders.
    for (path, _) in paranoic_tests::files_under(&temp.0) {
        let rel = path.strip_prefix(&temp.0).unwrap();
        let top = rel.components().next().unwrap().as_os_str().to_string_lossy().to_string();
        assert!(top.starts_with('o') || top.starts_with('.'), "file outside the extraction folders: {rel:?}");
    }
}

// ---- transfer code and QR frame -------------------------------------------------------------

fn render(payload: &str) -> (Vec<u8>, usize) {
    let (size, modules) = qr_matrix(payload).unwrap();
    let (scale, border, size) = (3usize, 4usize, size as usize);
    let side = (size + 2 * border) * scale;
    let mut gray = vec![255u8; side * side];
    for y in 0..size { for x in 0..size { if modules[y * size + x] {
        for dy in 0..scale { for dx in 0..scale { gray[((y + border) * scale + dy) * side + (x + border) * scale + dx] = 0; } } } } }
    (gray, side)
}

#[test]
fn transfer_code_parse() {
    let good = format!("paranoic-transfer:2:r:4242:{}:192.168.1.2,10.0.0.7", "A".repeat(43));
    let v1_legacy = format!("paranoic-transfer:1:r:4242:{}:192.168.1.2", "A".repeat(43));
    assert!(Offer::parse(&good).is_ok(), "valid v2 seed must parse");
    assert!(Offer::parse(&v1_legacy).is_err(), "legacy v1 transfer code must be rejected");
    let seeds = [good.as_bytes(), v1_legacy.as_bytes(), b"paranoic-transfer:2:s:1:AAAA:::".as_slice()];
    let mut parsed_ok = 0usize;
    fuzz("transfer_code", &seeds, |data| {
        let Ok(text) = std::str::from_utf8(data) else { return };
        if let Ok(offer) = Offer::parse(text) {
            parsed_ok += 1;
            assert_ne!(offer.port, 0);
            assert!(!offer.hosts.is_empty() && offer.hosts.len() <= 8);
            assert!(offer.hosts.iter().all(|h| h.parse::<std::net::IpAddr>().is_ok()), "a host name reached the offer");
            assert_eq!(Offer::parse(&offer.payload()).unwrap().payload(), offer.payload());
        }
    });
    assert!(parsed_ok > 0, "transfer_code_parse never reached the Ok branch");
}

#[test]
fn qr_frame() {
    let good = format!("paranoic-transfer:2:r:4242:{}:192.168.1.2", "A".repeat(43));
    let foreign = "https://example.com/not-a-transfer-code";
    let (frame, side) = render(&good);
    let (other, other_side) = render(foreign);
    assert_eq!(qr_decode(&frame, side, side).as_deref(), Some(good.as_str()));
    assert_eq!(qr_decode(&other, other_side, other_side), None, "a foreign code was returned");
    let mut rng = TestRandom(0x9c);
    let mut decoded = 0usize;
    for i in 0..(iterations() / 10).max(50) {
        // Pixel noise of the right size, then frames of the wrong size.
        let mut noisy = frame.clone();
        for _ in 0..1 + rng.below(400) { let at = rng.below(noisy.len()); noisy[at] = rng.next() as u8; }
        if let Some(text) = qr_decode(&noisy, side, side) { decoded += 1; assert!(Offer::parse(&text).is_ok(), "decoded non-offer {text:?}"); }
        let mutated = paranoic_tests::fuzz::mutate(&mut rng, &frame, &[&other]);
        let (w, h) = if i % 2 == 0 { (side, mutated.len() / side.max(1)) } else { (1 + rng.below(5000), 1 + rng.below(50)) };
        let _ = qr_decode(&mutated, w, h);
    }
    eprintln!("qr: {decoded} noisy frames still decoded");
    assert!(decoded > 0, "noise too heavy: the decoder was never exercised to the end");
}
