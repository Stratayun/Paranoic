#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
use paranoic_transfer::*;
use std::io::{Read, Write};
use std::sync::atomic::AtomicBool;
use std::time::{Duration, Instant};

#[derive(Default)]
struct Memory { current: Option<(FileInfo, Vec<u8>)>, stored: Vec<(String, Vec<u8>)>, aborted: usize }
impl Sink for Memory {
    fn begin(&mut self, file: &FileInfo) -> std::result::Result<(), String> { self.current = Some((file.clone(), Vec::new())); Ok(()) }
    fn write(&mut self, data: &[u8]) -> std::result::Result<(), String> { self.current.as_mut().unwrap().1.extend_from_slice(data); Ok(()) }
    fn finish(&mut self, size: u64, digest: &[u8; 32]) -> std::result::Result<String, String> {
        let (info, bytes) = self.current.take().unwrap();
        assert_eq!(bytes.len() as u64, size);
        assert_eq!(blake3::hash(&bytes).as_bytes(), digest);
        self.stored.push((info.name.clone(), bytes));
        Ok(info.name)
    }
    fn abort(&mut self) { self.current = None; self.aborted += 1; }
}

fn files() -> Vec<(String, Vec<u8>)> {
    let big: Vec<u8> = (0..700_000u32).map(|i| (i * 31 % 251) as u8).collect();
    vec![("пустой.txt".into(), vec![]), ("photo.jpg".into(), big), ("notes.md".into(), b"# hi".to_vec())]
}
fn outgoing(list: &[(String, Vec<u8>)]) -> Vec<Outgoing> {
    list.iter().map(|(n, b)| Outgoing { name: n.clone(), size: b.len() as u64, reader: Box::new(std::io::Cursor::new(b.clone())) }).collect()
}
fn local(offer: &Offer) -> Offer { Offer { hosts: vec!["127.0.0.1".into()], ..offer.clone() } }
fn deadline() -> Instant { Instant::now() + Duration::from_secs(20) }

#[test] fn files_arrive_whole_and_checked() {
    let stop = AtomicBool::new(false);
    let (listener, offer) = Listener::open(Mode::Receive, vec!["127.0.0.1".into()]).unwrap();
    let parsed = Offer::parse(&offer.payload()).unwrap();
    assert_eq!(parsed, offer);
    let list = files();
    let sender = { let list = list.clone(); std::thread::spawn(move || {
        let stop = AtomicBool::new(false);
        let mut session = connect(&parsed, &stop).unwrap();
        send(&mut session, outgoing(&list), &mut |_, _| {}, &stop).unwrap()
    }) };
    let mut session = listener.accept(deadline(), &stop).unwrap();
    let mut sink = Memory::default();
    let mut seen = Vec::new();
    let names = receive(&mut session, &mut |m| { seen = m.to_vec(); true }, &mut sink, &mut |_, _| {}, &stop).unwrap();
    assert_eq!(sender.join().unwrap(), 3);
    assert_eq!(names, ["пустой.txt", "photo.jpg", "notes.md"]);
    assert_eq!(sink.stored, list);
    assert_eq!(seen.len(), 3);
}

#[test] fn a_wrong_code_gets_nothing_and_the_right_one_still_works() {
    let stop = AtomicBool::new(false);
    let (listener, offer) = Listener::open(Mode::Receive, vec!["127.0.0.1".into()]).unwrap();
    let mut wrong = local(&offer);
    wrong.secret = zeroize::Zeroizing::new([7u8; 32]);
    let good = local(&offer);
    let attempts = std::thread::spawn(move || {
        let stop = AtomicBool::new(false);
        assert!(connect(&wrong, &stop).is_err(), "a wrong secret completed the handshake");
        // Raw noise is dropped too.
        let mut raw = std::net::TcpStream::connect(("127.0.0.1", good.port)).unwrap();
        raw.write_all(&[0u8; 69]).unwrap();
        let mut sink = [0u8; 1];
        assert!(raw.read(&mut sink).map(|n| n == 0).unwrap_or(true), "noise got an answer");
        let mut session = connect(&good, &stop).unwrap();
        send(&mut session, outgoing(&[("a.txt".into(), b"ok".to_vec())]), &mut |_, _| {}, &stop).unwrap()
    });
    let mut session = listener.accept(deadline(), &stop).unwrap();
    let mut sink = Memory::default();
    receive(&mut session, &mut |_| true, &mut sink, &mut |_, _| {}, &stop).unwrap();
    assert_eq!(attempts.join().unwrap(), 1);
}

/// A relay that flips one bit of the first large encrypted frame (man in the middle without the key).
#[test] fn a_modified_frame_ends_the_session_and_nothing_is_stored() {
    let stop = AtomicBool::new(false);
    let (listener, offer) = Listener::open(Mode::Receive, vec!["127.0.0.1".into()]).unwrap();
    let relay = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let relay_port = relay.local_addr().unwrap().port();
    let target = offer.port;
    std::thread::spawn(move || {
        let (mut client, _) = relay.accept().unwrap();
        let mut server = std::net::TcpStream::connect(("127.0.0.1", target)).unwrap();
        let (mut c2, mut s2) = (client.try_clone().unwrap(), server.try_clone().unwrap());
        std::thread::spawn(move || { let _ = std::io::copy(&mut s2, &mut c2); });
        let mut seen = 0usize; let mut flipped = false;
        let mut buffer = vec![0u8; 65536];
        loop {
            let n = match client.read(&mut buffer) { Ok(0) | Err(_) => break, Ok(n) => n };
            if !flipped && seen + n > 4000 { let at = 4000usize.saturating_sub(seen).min(n - 1); buffer[at] ^= 1; flipped = true; }
            seen += n;
            if server.write_all(&buffer[..n]).is_err() { break; }
        }
    });
    let via_relay = Offer { port: relay_port, ..local(&offer) };
    let list = files();
    std::thread::spawn(move || {
        let stop = AtomicBool::new(false);
        if let Ok(mut session) = connect(&via_relay, &stop) { let _ = send(&mut session, outgoing(&list), &mut |_, _| {}, &stop); }
    });
    let mut session = listener.accept(deadline(), &stop).unwrap();
    let mut sink = Memory::default();
    let result = receive(&mut session, &mut |_| true, &mut sink, &mut |_, _| {}, &stop);
    assert_eq!(result.unwrap_err(), Error::Authentication);
    assert!(sink.stored.iter().all(|(name, _)| name == "пустой.txt"), "a tampered file was stored");
}

#[test] fn names_and_codes_are_strict() {
    for bad in ["", ".", "..", "../x", "a/b", "a\\b", "C:x", "a\nb", " lead", "x".repeat(256).as_str(),
        "CON", "con", "PRN", "AUX", "NUL", "COM1", "COM9", "LPT1", "lpt3.bin", "COM1.txt", "CON.txt", "file.", "a.", "NUL."] {
        assert!(!valid_name(bad), "{bad:?}");
    }
    assert!(valid_name("COM0"));
    assert!(valid_name("COM10"));
    assert!(valid_name("commit.txt"));
    assert!(valid_name("Отчёт 2026.pdf"));
    let (_l, offer) = Listener::open(Mode::Send, vec!["192.168.1.5".into(), "10.0.0.2".into()]).unwrap();
    let text = offer.payload();
    assert_eq!(offer.version, PROTOCOL_VERSION);
    assert_eq!(Offer::parse(&text).unwrap().mode, Mode::Send);
    // A host name would make the scanner resolve (and possibly leave the local network): refused.
    assert!(Offer::parse(&text.replace("192.168.1.5", "evil.example")).is_err());
    assert!(Offer::parse(&text.replace(":2:s:", ":3:s:")).is_err());
    assert!(Offer::parse(&text.replace(":2:s:", ":0:s:")).is_err());
    assert!(Offer::parse("https://example.com").is_err());
    // A manifest with a path is refused by the sender before anything is sent.
    let stop = AtomicBool::new(false);
    let (listener, offer) = Listener::open(Mode::Receive, vec!["127.0.0.1".into()]).unwrap();
    let offer = local(&offer);
    let t = std::thread::spawn(move || { let stop = AtomicBool::new(false); let mut s = connect(&offer, &stop).unwrap();
        send(&mut s, outgoing(&[("../evil".into(), b"x".to_vec())]), &mut |_, _| {}, &stop) });
    let _session = listener.accept(deadline(), &stop).unwrap();
    assert_eq!(t.join().unwrap().unwrap_err(), Error::Limit);
}

#[test] fn v2_listener_refuses_v1_and_tampered_mlkem_handshake() {
    let stop = AtomicBool::new(false);
    let (listener, offer) = Listener::open(Mode::Receive, vec!["127.0.0.1".into()]).unwrap();
    // 1. PNXF1 is removed: both Offer::parse(":1:") and connect(version=1) are rejected with InvalidCode.
    assert_eq!(Offer::parse(&offer.payload().replace(":2:", ":1:")).unwrap_err(), Error::InvalidCode);
    let mut v1_downgrade = local(&offer);
    v1_downgrade.version = 1;
    let good = local(&offer);
    let client = std::thread::spawn(move || {
        let stop = AtomicBool::new(false);
        assert_eq!(connect(&v1_downgrade, &stop).err(), Some(Error::InvalidCode), "v1 must be rejected as InvalidCode");
        // 2. Raw PNXF1 bytes on the wire are dropped by the v2 listener.
        let mut raw_v1 = std::net::TcpStream::connect(("127.0.0.1", good.port)).unwrap();
        let mut v1_hello = Vec::with_capacity(69);
        v1_hello.extend_from_slice(b"PNXF1");
        v1_hello.resize(69, 0x33);
        raw_v1.write_all(&v1_hello).unwrap();
        let mut probe = [0u8; 1];
        assert!(raw_v1.read(&mut probe).map(|n| n == 0).unwrap_or(true), "PNXF1 hello got an answer");
        // 3. Tampered ML-KEM encapsulation key bytes in PNXF2 hello must fail MAC check.
        let mut raw = std::net::TcpStream::connect(("127.0.0.1", good.port)).unwrap();
        let mut bogus = Vec::with_capacity(5 + 32 + 1184 + 32);
        bogus.extend_from_slice(b"PNXF2");
        bogus.resize(5 + 32 + 1184 + 32, 0x5A);
        raw.write_all(&bogus).unwrap();
        assert!(raw.read(&mut probe).map(|n| n == 0).unwrap_or(true), "tampered PNXF2 hello got an answer");
        // 4. Genuine v2 hybrid X25519 + ML-KEM-768 handshake still succeeds cleanly.
        let mut session = connect(&good, &stop).unwrap();
        send(&mut session, outgoing(&[("pq.txt".into(), b"quantum-safe".to_vec())]), &mut |_, _| {}, &stop).unwrap()
    });
    let mut session = listener.accept(deadline(), &stop).unwrap();
    let mut sink = Memory::default();
    receive(&mut session, &mut |_| true, &mut sink, &mut |_, _| {}, &stop).unwrap();
    assert_eq!(client.join().unwrap(), 1);
    assert_eq!(sink.stored, vec![("pq.txt".into(), b"quantum-safe".to_vec())]);
}

#[test] fn oversized_serialized_manifest_is_rejected_before_transfer() {
    // 1,000 files each with a 255-byte name is within MAX_FILES and MAX_NAME_BYTES individually,
    // yet serializes to >275 KiB (> MAX_MANIFEST_BYTES = 263,151). checked_manifest must reject it.
    let huge: Vec<FileInfo> = (0..MAX_FILES)
        .map(|i| {
            let prefix = format!("{i:04}_");
            let pad = "a".repeat(MAX_NAME_BYTES - prefix.len());
            FileInfo { name: format!("{prefix}{pad}"), size: 123 }
        })
        .collect();
    assert_eq!(checked_manifest(&huge).unwrap_err(), Error::Limit);

    // Smaller manifest within MAX_MANIFEST_BYTES succeeds and yields a deterministic digest.
    let small: Vec<FileInfo> = (0..50)
        .map(|i| FileInfo { name: format!("file_{i:02}.txt"), size: 100 })
        .collect();
    assert_eq!(checked_manifest(&small).unwrap(), 5000);
    let d1 = manifest_digest(&small).unwrap();
    let d2 = manifest_digest(&small).unwrap();
    assert_eq!(d1, d2);
    assert_eq!(d1.len(), 64);
}

#[test] fn qr_round_trip() {
    let (_l, offer) = Listener::open(Mode::Receive, vec!["192.168.1.5".into()]).unwrap();
    let payload = offer.payload();
    let (size, modules) = qr_matrix(&payload).unwrap();
    // Render 6 px per module with a quiet zone, as a camera would see it.
    let scale = 6usize; let border = 4usize; let side = (size as usize + 2 * border) * scale;
    let mut gray = vec![255u8; side * side];
    for y in 0..size as usize { for x in 0..size as usize { if modules[y * size as usize + x] {
        for dy in 0..scale { for dx in 0..scale { gray[((y + border) * scale + dy) * side + (x + border) * scale + dx] = 0; } } } } }
    assert_eq!(qr_decode(&gray, side, side).as_deref(), Some(payload.as_str()));
    assert_eq!(qr_decode(&vec![255u8; 100 * 100], 100, 100), None);
}

#[test] fn self_test_passes() {
    let results = paranoic_transfer::self_test();
    assert!(results.iter().any(|(name, ok)| *name == "ml_kem_768" && *ok));
    assert!(results.iter().all(|(_, ok)| *ok), "{results:?}");
}

/// One machine opening many bad connections no longer closes the offer;
/// after a few failures its connections are dropped unread.
#[test] fn one_noisy_address_cannot_close_the_offer() {
    let stop = std::sync::Arc::new(AtomicBool::new(false));
    let (listener, offer) = Listener::open(Mode::Receive, vec!["127.0.0.1".into()]).unwrap();
    let port = offer.port;
    let flood = { let stop = stop.clone(); std::thread::spawn(move || {
        for _ in 0..40 {
            if let Ok(mut raw) = std::net::TcpStream::connect(("127.0.0.1", port)) { let _ = raw.write_all(&[0u8; 69]); }
            std::thread::sleep(std::time::Duration::from_millis(60));
        }
        stop.store(true, std::sync::atomic::Ordering::Relaxed);
    }) };
    let result = listener.accept(deadline(), &stop);
    flood.join().unwrap();
    assert!(matches!(result, Err(paranoic_transfer::Error::Cancelled)), "the offer was closed by noise: {:?}", result.err());
}
