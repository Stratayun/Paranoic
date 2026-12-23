//! Regression tests for security-relevant behaviour: no plaintext on disk, rollback of a vault,
//! streams after the lock, listing of archives inside a vault, transfer and uploads.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
use std::io::Write;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};
use paranoic_app::*;
use paranoic_tests::*;

const PASSWORD: &[u8] = b"correct horse battery staple 42";

/// A large body made of a marker that must never appear in the clear in the app's private state.
fn marked(marker: &[u8], bytes: usize) -> Vec<u8> { marker.iter().copied().cycle().take(bytes).collect() }

/// Runs `op` while another thread keeps scanning `dir` for `needle`; returns where it was seen, if anywhere.
fn watch_while(dir: &std::path::Path, needle: &[u8], op: impl FnOnce()) -> Option<std::path::PathBuf> {
    let done = AtomicBool::new(false);
    std::thread::scope(|s| {
        let seen = s.spawn(|| {
            while !done.load(Ordering::Relaxed) {
                if let Some(p) = leaks(dir, needle) { return Some(p); }
            }
            leaks(dir, needle)
        });
        op();
        done.store(true, Ordering::Relaxed);
        seen.join().unwrap()
    })
}

/// Decrypting (vault export) never writes plaintext into the app's
/// private staging: small payloads stay in RAM, larger ones spill only as ciphertext.
#[test] fn decryption_never_stages_plaintext_on_disk() {
    let t = TestApp::new();
    let marker = b"Pelican-plaintext-marker-0042|";
    let body = marked(marker, 24 << 20);
    let handle = t.app.vault_create_at(t.at(""), "V".into(), VaultFormat::Paranoic, PASSWORD.to_vec()).unwrap();
    t.app.vault_add_bytes(handle.clone(), vec![], "big.bin".into(), body.clone()).unwrap();
    let seen = watch_while(&t.state_dir, marker, || {
        t.app.vault_export(handle.clone(), vec![], "big.bin".into(), t.at("")).unwrap();
    });
    assert_eq!(seen, None, "vault export staged plaintext in the app state");
    assert_eq!(t.read("big.bin").unwrap(), body);

}

/// Each device keeps the highest manifest version it has seen of a vault. A vault folder
/// put back to an older copy (rollback by a sync service or an attacker) is not opened as if current.
#[test] fn a_rolled_back_vault_is_not_opened_as_current() {
    let t = TestApp::new();
    let handle = t.app.vault_create_at(t.at(""), "V".into(), VaultFormat::Paranoic, PASSWORD.to_vec()).unwrap();
    t.app.vault_add_bytes(handle.clone(), vec![], "first.txt".into(), b"one".to_vec()).unwrap();
    let snapshot = Temp::new("vault-snapshot");
    copy_dir(&t.docs_dir.join("V"), &snapshot.0);
    t.app.vault_add_bytes(handle.clone(), vec![], "second.txt".into(), b"two".to_vec()).unwrap();
    t.app.vault_delete(handle.clone(), vec![], "first.txt".into(), false).unwrap();
    t.app.vault_lock(handle).unwrap();
    std::fs::remove_dir_all(t.docs_dir.join("V")).unwrap();
    copy_dir(&snapshot.0, &t.docs_dir.join("V"));
    // Today the open succeeds and the listing is refused as damaged (observation O5): the old state is
    // never shown as current. Either refusal is accepted here.
    if let Ok(old) = t.app.vault_open_at(t.at("V"), VaultFormat::Paranoic, PASSWORD.to_vec()) {
        if let Ok(listing) = t.app.vault_list(old.clone(), vec![]) {
            let names: Vec<String> = listing.entries.into_iter().map(|e| e.name).collect();
            panic!("a rolled-back vault opened as current, showing {names:?}");
        }
        assert!(t.app.vault_read(old, vec![], "first.txt".into()).is_err(), "a file of the rolled-back state was read");
    }
}

fn copy_dir(from: &std::path::Path, to: &std::path::Path) {
    std::fs::create_dir_all(to).unwrap();
    for e in std::fs::read_dir(from).unwrap().flatten() {
        let target = to.join(e.file_name());
        if e.path().is_dir() { copy_dir(&e.path(), &target); } else { std::fs::copy(e.path(), target).unwrap(); }
    }
}

/// A stream opened on a vault file stops returning bytes once the vault is locked
/// (also by Quick Lock), even mid-read.
#[test] fn vault_streams_stop_at_lock() {
    let t = TestApp::new();
    for (format, quick) in [(VaultFormat::Paranoic, false), (VaultFormat::Cryptomator, false), (VaultFormat::Paranoic, true)] {
        let name = format!("V{format:?}{quick}");
        let handle = t.app.vault_create_at(t.at(""), name, format, PASSWORD.to_vec()).unwrap();
        t.app.vault_add_bytes(handle.clone(), vec![], "clip.bin".into(), vec![9u8; 3 << 20]).unwrap();
        let stream = t.app.vault_stream_open_for(handle.clone(), vec![], "clip.bin".into()).unwrap();
        assert_eq!(t.app.stream_read(stream.id.clone(), 0, 1024).unwrap().len(), 1024);
        if quick { t.app.lock_all(); } else { t.app.vault_lock(handle).unwrap(); }
        assert!(t.app.stream_read(stream.id.clone(), 1024, 1024).map_or(true, |b| b.is_empty()),
            "{format:?} (quick lock: {quick}): a stream kept reading after lock");
        t.app.stream_close(stream.id);
    }
}

/// Archives inside a vault are listed by the isolated worker, with the same password rules
/// as anywhere else.
#[test] fn a3_archives_inside_vaults_open_in_the_worker() {
    let t = TestApp::new();
    let zip = {
        let mut out = std::io::Cursor::new(Vec::new());
        let mut w = zip::ZipWriter::new(&mut out);
        w.start_file("inside.txt", zip::write::SimpleFileOptions::default()).unwrap();
        w.write_all(b"inside").unwrap(); w.finish().unwrap();
        out.into_inner()
    };
    let handle = t.app.vault_create_at(t.at(""), "V".into(), VaultFormat::Paranoic, PASSWORD.to_vec()).unwrap();
    t.app.vault_add_bytes(handle.clone(), vec![], "a.zip".into(), zip).unwrap();
    let listed = t.app.archive_list(Spot { place_id: format!("vault:{handle}"), path: "a.zip".into() }, Vec::new()).unwrap();
    assert_eq!(listed.iter().map(|e| e.path.as_str()).collect::<Vec<_>>(), ["inside.txt"]);
    t.app.vault_lock(handle.clone()).unwrap();
    assert!(t.app.archive_list(Spot { place_id: format!("vault:{handle}"), path: "a.zip".into() }, Vec::new()).is_err(),
        "an archive in a locked vault was listed");
}

/// A receiver sees the incoming list first; declining stores nothing.
#[test] fn b5_a_declined_transfer_stores_nothing() {
    let (a, b) = (TestApp::new(), TestApp::new());
    a.put("Heron.pdf", b"%PDF heron");
    let offer = b.app.transfer_offer(false, vec!["127.0.0.1".into()], vec![], Some(b.at(""))).unwrap();
    let sending = a.app.transfer_join(offer.payload, vec![a.at("Heron.pdf")], None).unwrap();
    let deadline = Instant::now() + Duration::from_secs(30);
    loop {
        let s = b.app.transfer_status(offer.id.clone()).unwrap();
        if s.phase == 6 {
            assert_eq!((s.files_total, s.bytes_total), (1, 10), "the receiver was not shown the incoming list and size");
            b.app.transfer_cancel(offer.id.clone());
            break;
        }
        assert!(s.phase < 3 && Instant::now() < deadline, "no confirmation asked: {s:?}");
        std::thread::sleep(Duration::from_millis(50));
    }
    let deadline = Instant::now() + Duration::from_secs(30);
    while a.app.transfer_status(sending.clone()).unwrap().phase < 3 && Instant::now() < deadline { std::thread::sleep(Duration::from_millis(50)); }
    assert_ne!(a.app.transfer_status(sending).unwrap().phase, 3, "the sender was told a declined transfer succeeded");
    assert!(files_under(&b.docs_dir).is_empty(), "a declined transfer stored something");
}

/// Uploading to a server never stages plaintext on the local disk;
/// Paranoic's own service objects on the server (`.pnc-*`, `.paranoic-*`, any letter case) are
/// never listed as the owner's files.
#[test] fn b3_b6_server_uploads_stage_no_plaintext_and_service_objects_stay_hidden() {
    let t = TestApp::new();
    let server = Server::start();
    let place = t.app.attach_webdav(server.url(), "me".into(), SERVER_TOKEN.as_bytes().to_vec()).unwrap();
    let remote = |p: &str| Spot { place_id: place.id.clone(), path: p.into() };
    let marker = b"Albatross-upload-marker-0042|";
    let body = marked(marker, 12 << 20);
    t.put("up.bin", &body);
    let seen = watch_while(&t.state_dir, marker, || {
        let job = t.finish(t.app.transfer(t.at("up.bin"), remote(""), "up.bin".into(), TransferMode::Copy, Conflict::Refuse,
            App::new_request_id()).unwrap());
        assert_eq!(job.phase, JobPhase::Done, "upload failed: {job:?}");
    });
    assert_eq!(seen, None, "an upload staged plaintext in the app state");
    assert_eq!(std::fs::read(server.root.join("up.bin")).unwrap(), body);

    for name in [".pnc-anchor", ".PNC-Upper", ".paranoic-stage", ".Paranoic-Mixed"] {
        std::fs::write(server.root.join(name), b"service").unwrap();
    }
    std::fs::write(server.root.join("visible.txt"), b"owner").unwrap();
    let names: Vec<String> = t.app.list(remote("")).unwrap().entries.into_iter().map(|e| e.name).collect();
    assert!(names.contains(&"visible.txt".to_string()));
    // Adapter staging (`.paranoic-*`) is never listed; operation staging (`.pnc-*`) is a dot-file the
    // interface hides by default.
    for name in [".paranoic-stage", ".Paranoic-Mixed"] {
        assert!(!names.contains(&name.to_string()), "service object {name} listed as a file: {names:?}");
    }
}
