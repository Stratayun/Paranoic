//! Archives and device-to-device transfer through the application layer.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
use std::io::Write;
use std::time::{Duration, Instant};
use paranoic_app::*;
use paranoic_tests::*;

const PASSWORD: &[u8] = b"correct horse battery staple 42";

fn zip_with(entries: &[(&str, &[u8])]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    let mut w = zip::ZipWriter::new(&mut out);
    for (name, data) in entries {
        w.start_file(*name, zip::write::SimpleFileOptions::default()).unwrap();
        w.write_all(data).unwrap();
    }
    w.finish().unwrap();
    out.into_inner()
}

/// One archive operation runs at a time in the process (`Busy` otherwise); tests run in parallel.
fn retry<T>(mut f: impl FnMut() -> Result<T>) -> Result<T> {
    let deadline = Instant::now() + Duration::from_secs(60);
    loop {
        match f() {
            Err(AppError::Busy) if Instant::now() < deadline => std::thread::sleep(Duration::from_millis(100)),
            other => return other,
        }
    }
}

#[test] fn archives_round_trip_with_and_without_a_password() {
    let t = TestApp::new();
    t.put("src/a.txt", b"alpha"); t.put("src/b/c.txt", b"gamma");
    for (name, password) in [("plain.zip", Vec::new()), ("locked.zip", PASSWORD.to_vec()), ("plain.7z", Vec::new()), ("locked.7z", PASSWORD.to_vec())] {
        retry(|| t.app.archive_create(vec![t.at("src/a.txt"), t.at("src/b")], password.clone(), t.at(""), name.into())).unwrap();
        let listed: Vec<String> = t.app.archive_list(t.at(name), password.clone()).unwrap().into_iter().filter(|e| !e.folder).map(|e| e.path).collect();
        assert!(listed.iter().any(|p| p.ends_with("a.txt")) && listed.iter().any(|p| p.ends_with("c.txt")), "{name}: {listed:?}");
        if !password.is_empty() {
            assert!(t.app.archive_list(t.at(name), b"wrong horse battery staple 42".to_vec())
                .and_then(|_| t.app.archive_extract(t.at(name), b"wrong horse battery staple 42".to_vec(), t.at(""), "wrong".into())).is_err(),
                "{name}: a wrong password extracted");
            let sealed = t.read(name).unwrap();
            assert!(!sealed.windows(5).any(|w| w == b"alpha"), "{name}: content in the clear inside an encrypted archive");
        }
        let out = format!("out-{name}");
        retry(|| t.app.archive_extract(t.at(name), password.clone(), t.at(""), out.clone())).unwrap();
        let got = files_under(&t.docs_dir.join(&out));
        assert!(got.iter().any(|(_, b)| b == b"alpha") && got.iter().any(|(_, b)| b == b"gamma"), "{name}: extracted {got:?}");
    }
}

/// An archive entry may not climb out of the folder it is extracted into, by any spelling.
#[test] fn extraction_never_writes_outside_its_folder() {
    let t = TestApp::new();
    let evil = zip_with(&[("../escaped.txt", b"x"), ("a/../../escaped2.txt", b"x"), ("/abs/escaped3.txt", b"x"), ("ok.txt", b"fine")]);
    t.put("evil.zip", &evil);
    let _ = retry(|| t.app.archive_extract(t.at("evil.zip"), Vec::new(), t.at(""), "out".into()));
    for name in ["escaped.txt", "escaped2.txt", "abs/escaped3.txt"] {
        assert!(t.read(name).is_none(), "{name} written outside the extraction folder");
    }
    let parent = t.docs_dir.parent().unwrap();
    assert!(!parent.join("escaped.txt").exists() && !parent.join("escaped2.txt").exists(), "written outside the place");
}

#[test] fn extraction_never_replaces_an_existing_folder() {
    let t = TestApp::new();
    t.put("x/keep.txt", b"mine");
    t.put("arch.zip", &zip_with(&[("keep.txt", b"theirs")]));
    let _ = retry(|| t.app.archive_extract(t.at("arch.zip"), Vec::new(), t.at(""), "x".into()));
    assert_eq!(t.read("x/keep.txt").unwrap(), b"mine", "extraction replaced an existing file");
}

/// Waits for the end of a transfer, confirming the incoming manifest (phase 6) with its digest.
/// Both tests look at the one list of transfers of the process, so they take turns.
static TRANSFERS: std::sync::Mutex<()> = std::sync::Mutex::new(());

fn wait(app: &App, id: &str) -> TransferStatus {
    let deadline = Instant::now() + Duration::from_secs(60);
    loop {
        let s = app.transfer_status(id.into()).unwrap();
        if s.phase == 6 {
            let _ = app.transfer_accept(id.into(), s.manifest_digest.clone());
        }
        if (3..=5).contains(&s.phase) || Instant::now() > deadline { return s; }
        std::thread::sleep(Duration::from_millis(50));
    }
}

#[test] fn transfer_between_two_devices_over_a_qr_code() {
    let _turn = TRANSFERS.lock().unwrap_or_else(|e| e.into_inner());
    let (a, b) = (TestApp::new(), TestApp::new());
    a.put("Kestrel.pdf", b"%PDF-1.4 kestrel content");
    // B shows a code to receive; A scans it and sends.
    let offer = b.app.transfer_offer(false, vec!["127.0.0.1".into()], vec![], Some(b.at(""))).unwrap();
    let sending = a.app.transfer_join(offer.payload.clone(), vec![a.at("Kestrel.pdf")], None).unwrap();
    let receiving = std::thread::scope(|s| {
        let got = s.spawn(|| wait(&b.app, &offer.id));
        let sent = wait(&a.app, &sending);
        (sent, got.join().unwrap())
    });
    let (sent, got) = receiving;
    assert_eq!((sent.phase, got.phase), (3, 3), "transfer did not finish: {sent:?} {got:?}");
    assert_eq!(b.read("Kestrel.pdf").unwrap(), b"%PDF-1.4 kestrel content");
    // The same code can not be used again, and a changed code is refused.
    let again = a.app.transfer_join(offer.payload.clone(), vec![a.at("Kestrel.pdf")], None);
    if let Ok(id) = again { assert_ne!(wait(&a.app, &id).phase, 3, "a used code worked twice"); }
    let mut forged = offer.payload.clone();
    let last = forged.pop().unwrap(); forged.push(if last == 'A' { 'B' } else { 'A' });
    let forged_join = a.app.transfer_join(forged, vec![a.at("Kestrel.pdf")], None);
    if let Ok(id) = forged_join { assert_ne!(wait(&a.app, &id).phase, 3, "a changed code transferred"); }
}

#[test] fn a_received_file_never_replaces_one_already_there() {
    let _turn = TRANSFERS.lock().unwrap_or_else(|e| e.into_inner());
    let (a, b) = (TestApp::new(), TestApp::new());
    a.put("same.txt", b"incoming");
    b.put("same.txt", b"already here");
    let offer = b.app.transfer_offer(false, vec!["127.0.0.1".into()], vec![], Some(b.at(""))).unwrap();
    let sending = a.app.transfer_join(offer.payload, vec![a.at("same.txt")], None).unwrap();
    let got = std::thread::scope(|s| { let got = s.spawn(|| wait(&b.app, &offer.id)); wait(&a.app, &sending); got.join().unwrap() });
    assert_eq!(got.phase, 3, "transfer did not finish: {got:?}");
    assert_eq!(b.read("same.txt").unwrap(), b"already here", "a received file replaced an existing one");
    assert!(files_under(&b.docs_dir).iter().any(|(_, d)| d == b"incoming"), "received file lost");
}

/// Scans may be saved into internal memory, but empty pages and internal service folders are refused.
#[test] fn scanner_refuses_empty_pages_and_internal_service_paths() {
    let t = TestApp::new();
    let own = t.app.places().unwrap().into_iter().find(|p| !p.removable).unwrap();
    assert!(t.app.scan_save(Spot { place_id: own.id.clone(), path: String::new() }, "x.pdf".into(), vec![]).is_err());
    assert!(t.app.scan_save(Spot { place_id: own.id, path: "safe".into() }, "x.pdf".into(), vec![]).is_err());
}
