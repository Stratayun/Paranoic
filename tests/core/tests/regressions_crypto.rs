//! Regression tests for vaults, the manifest, transfer, PDF and sealed state files.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::cell::RefCell;
use std::io::Write;
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, Instant};

use paranoic_app::{App, AppError, AppLockState, PlatformKeys, Spot, StartConfig, TrashTarget};
use paranoic_core::*;
use paranoic_crypto::StreamSink;
use paranoic_documents::metadata::strip_document_metadata;
use paranoic_formats::paranoic_manifest::Manifest;
use paranoic_formats::paranoic_v1::{EntryKind, KdfParams, NewFile};
use paranoic_formats::paranoic_vault::*;
use paranoic_local::{Access, LocalStorage};
use paranoic_tests::{Temp, TestApp, TestSealer};
use paranoic_transfer::Offer;

const FAST: KdfParams = KdfParams { memory_kib: 65_536, iterations: 1, lanes: 1 };
const PASSWORD: &[u8] = b"vault-audit-f7785ea-password";
const LIMIT: Duration = Duration::from_secs(60);

fn ok() -> paranoic_crypto::Result<()> { Ok(()) }

#[derive(Default)]
struct Out { data: Vec<u8> }
struct Sink(Rc<RefCell<Out>>, Vec<u8>);
impl Write for Sink {
    fn write(&mut self, b: &[u8]) -> std::io::Result<usize> { self.1.extend_from_slice(b); Ok(b.len()) }
    fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
}
impl StreamSink for Sink {
    fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> { self.0.borrow_mut().data = self.1.clone(); Ok(()) }
    fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> { Ok(()) }
}

/// A direct Paranoic vault folder (`paranoic.vault`) AND a folder nested beyond scan depth
/// must BOTH be refused by `trash_move` (fail-closed).
#[test]
fn c1_direct_vault_and_deep_tree_refused_by_trash() {
    let t = TestApp::new();
    t.put("MyVault/paranoic.vault", b"PRNVLT01fakeheader");
    let direct = t.app.trash_move(vec![TrashTarget { at: t.at("MyVault"), folder: true }]).unwrap();
    assert_eq!(direct.succeeded_ids.len(), 0);
    assert_eq!(direct.failed.len(), 1);
    assert_eq!(direct.failed[0].error, AppError::Unsupported);
    assert!(t.docs_dir.join("MyVault/paranoic.vault").exists());

    // Build a directory chain deeper than VAULT_SCAN_DEPTH (32) with a vault at the bottom.
    let mut rel = String::from("DeepRoot");
    for i in 0..35 {
        rel.push_str(&format!("/d{i}"));
    }
    t.put(&format!("{rel}/paranoic.vault"), b"PRNVLT01deep");
    let deep = t.app.trash_move(vec![TrashTarget { at: t.at("DeepRoot"), folder: true }]).unwrap();
    assert_eq!(deep.succeeded_ids.len(), 0, "deep tree exceeding scan limit must fail closed");
    assert_eq!(deep.failed.len(), 1);
    assert_eq!(deep.failed[0].error, AppError::Unsupported);
    assert!(t.docs_dir.join(format!("{rel}/paranoic.vault")).exists());
}

/// Replacing a file at the same deterministic HMAC path and crashing after manifest Step 0
/// during a second replace MUST NOT reuse an earlier historical `Succeeded` job receipt to brick the entry.
#[cfg(target_os = "linux")]
#[test]
fn c2_historical_job_receipt_does_not_brick_recreated_file() {
    let temp = Temp::new("audit-c2");
    let vault_dir = temp.path().join("vault");
    let spool_dir = temp.path().join("spool");
    let state_dir = temp.path().join("state");
    std::fs::create_dir_all(&vault_dir).unwrap();
    std::fs::create_dir_all(&spool_dir).unwrap();
    std::fs::create_dir_all(&state_dir).unwrap();

    let storage = Arc::new(LocalStorage::open(StorageId(uuid::Uuid::new_v4()), &vault_dir, Access::ReadWrite).unwrap());
    let spool_storage = Arc::new(LocalStorage::open(StorageId(uuid::Uuid::new_v4()), &spool_dir, Access::ReadWrite).unwrap());
    let mut registry = StorageRegistry::default();
    registry.register(storage.clone()).unwrap();
    registry.register(spool_storage.clone()).unwrap();
    let core = Core::open(&state_dir, CoreConfig::default(), registry).unwrap();
    let vault_loc = Location { storage: storage.id(), path: ResourcePath::parse("v").unwrap() };

    let (create_plan, _) = ParanoicVault::plan_create(vault_loc.clone(), PASSWORD, FAST, true, &mut ok).unwrap();
    assert!(run_plan(&core, &create_plan, LIMIT).unwrap().iter().all(|r| r.state == JobState::Succeeded));

    let vault = ParanoicVault::open(&core, vault_loc.clone(), PASSWORD, &mut ok).unwrap();
    let root = vault.root_folder();

    let run_full = |plan: VaultPlan, tag: &str| {
        let sp = ResourcePath::parse(format!("m-{tag}")).unwrap();
        let full = vault.with_manifest(&core, plan, Spool { storage: spool_storage.as_ref(), path: &sp }).unwrap();
        let recs = run_plan(&core, &full, LIMIT).unwrap();
        assert!(recs.iter().all(|r| r.state == JobState::Succeeded), "{recs:?}");
        vault.confirm(&full).unwrap();
        if let Some(settle) = vault.plan_settle(&core, Spool { storage: spool_storage.as_ref(), path: &sp }).unwrap() {
            assert!(run_plan(&core, &settle, LIMIT).unwrap().iter().all(|r| r.state == JobState::Succeeded));
            vault.confirm(&settle).unwrap();
        }
        let _ = spool_storage.delete_file(&manifest_spool_path(&sp).unwrap());
    };

    // 1. Add a.txt (v1), then replace a.txt -> v1x, leaving a historical Succeeded replace job in journal.
    let sp1 = ResourcePath::parse("f1").unwrap();
    let prep1 = vault.prepare_file(&root, NewFile { name: "a.txt", modified_ms: 1, size: 2 }, b"v1".as_slice(),
        Spool { storage: spool_storage.as_ref(), path: &sp1 }, &mut |_| Ok(())).unwrap();
    run_full(vault.plan_add(&prep1), "add1");

    let sp1b = ResourcePath::parse("f1b").unwrap();
    let prep1b = vault.prepare_file(&root, NewFile { name: "a.txt", modified_ms: 2, size: 3 }, b"v1x".as_slice(),
        Spool { storage: spool_storage.as_ref(), path: &sp1b }, &mut |_| Ok(())).unwrap();
    let stat1 = vault.stat(&core, &root, "a.txt", EntryKind::File).unwrap();
    run_full(vault.plan_replace(&prep1b, stat1), "rep1");

    // 2. Prepare a replacement to v2, publish ONLY Step 0 (the manifest with pending v2), then simulate crash!
    let sp2 = ResourcePath::parse("f2").unwrap();
    let prep2 = vault.prepare_file(&root, NewFile { name: "a.txt", modified_ms: 3, size: 2 }, b"v2".as_slice(),
        Spool { storage: spool_storage.as_ref(), path: &sp2 }, &mut |_| Ok(())).unwrap();
    let stat1b = vault.stat(&core, &root, "a.txt", EntryKind::File).unwrap();
    let rep2 = vault.plan_replace(&prep2, stat1b);
    let mp = ResourcePath::parse("m-crash").unwrap();
    let with_m = vault.with_manifest(&core, rep2, Spool { storage: spool_storage.as_ref(), path: &mp }).unwrap();

    // Execute ONLY Step 0 (manifest publish), NOT Step 1 (payload replace).
    let submitted = core.submit(with_m.steps[0].clone()).unwrap();
    let deadline = Instant::now() + LIMIT;
    let rec0 = loop {
        let rec = core.job(submitted.id).unwrap();
        if matches!(rec.state, JobState::Succeeded | JobState::Failed | JobState::NeedsAttention) {
            break rec;
        }
        assert!(Instant::now() < deadline, "step 0 did not finish");
        std::thread::sleep(Duration::from_millis(10));
    };
    assert_eq!(rec0.state, JobState::Succeeded);

    // 3. Settle with FULL journal history (which contains the historical Succeeded replace for a.txt!).
    let all_records = core.jobs(0, None, 1000).unwrap().jobs;
    let settle_sp = ResourcePath::parse("m-settle").unwrap();
    if let Some(settle) = vault.plan_settle_with_records(&core, Spool { storage: spool_storage.as_ref(), path: &settle_sp }, &all_records).unwrap() {
        let recs = run_plan(&core, &settle, LIMIT).unwrap();
        assert!(recs.iter().all(|r| r.state == JobState::Succeeded), "{recs:?}");
        vault.confirm(&settle).unwrap();
    }

    // 4. a.txt must still be readable and match v1x (NOT bricked by stale receipt claiming v2 succeeded!).
    let out = Rc::new(RefCell::new(Out::default()));
    vault.read_file(&core, &root, "a.txt", Box::new(Sink(out.clone(), Vec::new())), u64::MAX, &mut |_| Ok(())).unwrap();
    assert_eq!(out.borrow().data.as_slice(), b"v1x");
}

/// Plaintext downgrade files (`PAJ1` for app_lock) must be rejected
/// as corrupt/tampered whenever a device sealer is established.
#[test]
fn h1_plaintext_state_rejected_when_sealer_established() {
    let temp = Temp::new("audit-h1");
    let state = temp.path().join("state");
    let workspace = temp.path().join("own");
    std::fs::create_dir_all(&state).unwrap();
    std::fs::create_dir_all(&workspace).unwrap();

    // Plant plaintext app_lock.bin (PAJ1) before starting App with an established sealer.
    let mut forged = b"PAJ1".to_vec();
    forged.extend_from_slice(br#"{"v":1,"salt":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],"hash":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],"memory_kib":65536,"iterations":1,"lanes":1,"quick":false,"failures":0,"locked_until_ms":0}"#);
    std::fs::write(state.join("app-lock.bin"), forged).unwrap();

    let app = App::start_with(
        StartConfig {
            state_root: state.display().to_string(),
            workspace_root: workspace.display().to_string(),
            pdfium_library: String::new(),
            pdf_worker: String::new(),
        },
        PlatformKeys { sealer: Some(TestSealer::new(0x55)), ..Default::default() },
    ).unwrap();
    let status = app.app_lock_status().unwrap();
    assert_eq!(status.state, AppLockState::Corrupt, "plaintext PAJ1 must be rejected when sealer is established");
}

/// Non-ASCII UTF-8 QR payloads with multi-byte characters crossing byte index 8 must never panic.
#[test]
fn h3_qr_offer_parse_non_ascii_utf8_never_panics() {
    for payload in [
        "Привет мир из QR кода!",
        "🔒🔐🛡️📦🚀",
        "PNXF2:😀:тест",
        "ЯЯЯЯЯЯЯЯЯЯЯЯ",
        "",
    ] {
        assert!(Offer::parse(payload).is_err(), "invalid payload must return Err without panicking: {payload}");
    }
}

/// A small PDF with a huge object number (`2000000000 0 obj`) must NOT OOM when stripped,
/// and `0 0 obj` or `/Encrypt` trailers must be rejected cleanly.
#[test]
fn h4_pdf_sparse_xref_prevents_oom_and_rejects_obj0_and_encrypt() {
    // 1. Huge object number PDF (100+ bytes): must strip quickly using sparse xref subsections.
    let huge_obj_pdf = concat!(
        "%PDF-1.4\n",
        "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
        "2 0 obj\n<< /Type /Pages /Kids [2000000000 0 R] /Count 1 >>\nendobj\n",
        "2000000000 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>\nendobj\n",
        "trailer\n<< /Size 2000000001 /Root 1 0 R >>\n",
        "startxref\n0\n%%EOF\n"
    ).as_bytes();
    let t0 = Instant::now();
    let stripped = strip_document_metadata("huge.pdf", huge_obj_pdf).expect("sparse xref strip should succeed");
    assert!(t0.elapsed() < Duration::from_secs(2), "strip took too long: {:?}", t0.elapsed());
    assert!(stripped.len() < 4096, "stripped PDF must stay tiny, got {} bytes", stripped.len());

    // 2. Object number 0 must be rejected.
    let zero_obj_pdf = concat!(
        "%PDF-1.4\n",
        "0 0 obj\n<< /Type /Catalog >>\nendobj\n",
        "trailer\n<< /Size 1 /Root 0 0 R >>\nstartxref\n0\n%%EOF\n"
    ).as_bytes();
    assert!(strip_document_metadata("zero.pdf", zero_obj_pdf).is_err());

    // 3. Encrypted PDF (/Encrypt in trailer) must be rejected.
    let enc_pdf = concat!(
        "%PDF-1.4\n",
        "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
        "2 0 obj\n<< /Type /Pages /Kids [] /Count 0 >>\nendobj\n",
        "3 0 obj\n<< /Filter /Standard /V 4 /R 4 >>\nendobj\n",
        "trailer\n<< /Size 4 /Root 1 0 R /Encrypt 3 0 R >>\nstartxref\n0\n%%EOF\n"
    ).as_bytes();
    assert!(strip_document_metadata("enc.pdf", enc_pdf).is_err());
}

/// M1: `Manifest::begin_change` must enforce the `MAX_PENDING` (4096) bound so pending records cannot grow unbounded.
#[test]
fn m1_manifest_enforces_max_pending_bound() {
    let mut m = Manifest::default();
    let hash = [2u8; 16];
    for i in 0u32..4096 {
        let mut loc = [0u8; 16];
        loc[..4].copy_from_slice(&i.to_le_bytes());
        let path = format!("p/{i}");
        m.begin_change(loc, hash, &path).unwrap();
    }
    let overflow = m.begin_change([0xFFu8; 16], [9u8; 16], "p/overflow");
    assert!(overflow.is_err(), "exceeding MAX_PENDING (4096) must fail");
}

/// M4: `backup_restore_journal.json` must be sealed on disk (no plaintext filenames) when a device sealer is active.
#[test]
fn m4_backup_restore_journal_is_sealed_on_disk() {
    let t = TestApp::new();
    std::fs::write(t.workspace_dir.join("top_secret_journal_canary.txt"), b"classified").unwrap();
    let ext = Temp::new("audit-m4-backup");
    let ext_place = t.app.attach_folder(ext.path().display().to_string()).unwrap();
    let ext_root = Spot { place_id: ext_place.id.clone(), path: String::new() };
    let res = t.app.create_internal_backup(ext_root, "m4-bak".into(), b"strong-pass-123".to_vec()).unwrap();
    std::fs::remove_file(t.workspace_dir.join("top_secret_journal_canary.txt")).unwrap();
    let backup_spot = Spot { place_id: ext_place.id, path: res.output_name };
    let restored = t.app.restore_internal_backup(backup_spot, b"strong-pass-123".to_vec()).unwrap();
    assert_eq!(restored.restored_files, 1);

    let journal_path = t.state_dir.join("backup_restore_journal.json");
    if journal_path.exists() {
        let raw = std::fs::read(&journal_path).unwrap();
        assert!(raw.starts_with(b"PBR1"), "restore journal must be sealed with PBR1 magic");
        assert!(
            !raw.windows(b"top_secret_journal_canary".len()).any(|w| w == b"top_secret_journal_canary"),
            "restore journal must not contain plaintext filenames"
        );
    }
}
