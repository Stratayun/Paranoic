//! Regression tests for backup, a full disk, leaks and hostile documents, plus
//! Android cross-storage folder move & job diagnostics hardening.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use paranoic_app::{AppError, KdfProfile, Spot, TransferMode, Conflict, VaultFormat};
use paranoic_core::{CoreError, ErrorCode};
use paranoic_tests::{leaks, TestApp};
use std::io::Write;
use std::time::{Duration, Instant};

const PASS: &[u8] = b"Kx7#Audit-Linux-Reg-2026";

fn prng_noise(seed: u64, len: usize) -> Vec<u8> {
    let mut x = seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1;
    (0..len)
        .map(|_| {
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            x as u8
        })
        .collect()
}

fn zip_entries(entries: &[(&str, Vec<u8>)]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    let mut w = zip::ZipWriter::new(&mut out);
    for (name, data) in entries {
        w.start_file(
            *name,
            zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated),
        )
        .unwrap();
        w.write_all(data).unwrap();
    }
    w.finish().unwrap();
    out.into_inner()
}

/// Backup + restore across the 64 KiB ephemeral page boundary
/// (40 KiB, 64 KiB, 70 KiB, 200 KiB, and 3 x 1 MiB incompressible random photos).
#[test]
fn backup_and_restore_multi_megabyte_incompressible_files() {
    for (count, size) in [(1usize, 40 << 10), (1, 70 << 10), (1, 200 << 10), (3, 1 << 20)] {
        let t = TestApp::new();
        std::fs::create_dir_all(&t.workspace_dir).unwrap();
        for i in 0..count {
            std::fs::write(
                t.workspace_dir.join(format!("photo_{i}.jpg")),
                prng_noise(i as u64 + 1, size),
            )
            .unwrap();
        }
        let created = t
            .app
            .create_internal_backup(t.at(""), "bk".into(), PASS.to_vec())
            .expect("create_internal_backup must succeed");
        for i in 0..count {
            std::fs::remove_file(t.workspace_dir.join(format!("photo_{i}.jpg"))).unwrap();
        }

        let restored = t
            .app
            .restore_internal_backup(t.at(&created.output_name), PASS.to_vec())
            .expect("restore_internal_backup must succeed across 64 KiB page boundaries");
        assert_eq!(restored.restored_files, count as u64);
        for i in 0..count {
            let actual = std::fs::read(t.workspace_dir.join(format!("photo_{i}.jpg"))).unwrap();
            assert_eq!(
                actual,
                prng_noise(i as u64 + 1, size),
                "restored bytes must match original for count={count}, size={size}, i={i}"
            );
        }
    }
}

/// Disk full (`ENOSPC` / `ErrorKind::StorageFull`) maps to distinct `NoSpace`.
#[test]
fn disk_full_io_error_maps_to_no_space() {
    let e_kind = CoreError::io(std::io::Error::new(std::io::ErrorKind::StorageFull, "disk full"));
    assert_eq!(e_kind.code, ErrorCode::NoSpace);

    #[cfg(unix)]
    {
        let e_raw = CoreError::io(std::io::Error::from_raw_os_error(28));
        assert_eq!(e_raw.code, ErrorCode::NoSpace);
    }
}

/// Full secret session (Paranoic vault + Cryptomator vault + standalone `.paranoic`
/// + internal backup/restore) leaves zero plaintext content or secret filenames outside vaults.
#[test]
fn full_session_and_standalone_paranoic_leave_no_filename_or_plaintext_leaks() {
    let t = TestApp::new();
    let needle_name = "Zebrafinch-Audit-7781";
    let needle_body = b"Content-Needle-Quokka-55193";
    let mut body = Vec::new();
    for _ in 0..200 {
        body.extend_from_slice(needle_body);
        body.push(b'\n');
    }

    for format in [VaultFormat::Paranoic, VaultFormat::Cryptomator] {
        let h = t
            .app
            .vault_create_with_binding(
                Some(t.at("")),
                format!("V{format:?}"),
                format,
                PASS.to_vec(),
                None,
                Some(KdfProfile::Standard),
                false,
            )
            .unwrap()
            .handle;
        t.app
            .vault_add_bytes(h.clone(), vec![], format!("{needle_name}.txt"), body.clone())
            .unwrap();
        let _ = t.app.vault_read(h.clone(), vec![], format!("{needle_name}.txt")).unwrap();
        t.app.vault_lock(h).unwrap();
    }

    // Standalone `.paranoic` with default options hides the external filename too.
    t.put(&format!("{needle_name}-single.txt"), &body);
    let enc = t
        .app
        .file_encrypt(t.at(&format!("{needle_name}-single.txt")), PASS.to_vec(), None, true)
        .unwrap();
    assert!(enc.original_deleted);
    assert!(
        enc.output_path.starts_with("pnc-") && enc.output_path.ends_with(".paranoic"),
        "expected hidden pnc-*.paranoic name, got {}",
        enc.output_path
    );
    t.app.lock_all();

    assert_eq!(leaks(&t.docs_dir, needle_body), None, "plaintext leaked in docs_dir");
    assert_eq!(leaks(&t.docs_dir, needle_name.as_bytes()), None, "secret filename leaked in docs_dir");
    assert_eq!(leaks(&t.state_dir, needle_body), None, "plaintext leaked in state_dir");
    assert_eq!(leaks(&t.state_dir, needle_name.as_bytes()), None, "secret filename leaked in state_dir");
}

/// A DOCX containing a 20+ MiB XML part is rejected immediately by `document_metadata_strip`
/// instead of parsing tens of megabytes of XML on mobile.
#[test]
fn huge_office_xml_part_rejected_fast_by_metadata_strip() {
    let ct = br#"<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"#.to_vec();
    let rels = br#"<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="r1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"#.to_vec();
    let mut huge_doc = br#"<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p w:rsidR=""#.to_vec();
    huge_doc.extend(std::iter::repeat_n(b'A', 20 << 20));
    huge_doc.extend_from_slice(br#""/></w:body></w:document>"#);

    let bytes = zip_entries(&[
        ("[Content_Types].xml", ct),
        ("_rels/.rels", rels),
        ("word/document.xml", huge_doc),
    ]);
    let t = TestApp::new();
    t.put("huge-attr.docx", &bytes);

    let started = Instant::now();
    let res = t.app.document_metadata_strip(t.at("huge-attr.docx"), true);
    let elapsed = started.elapsed();

    assert!(
        matches!(res, Err(AppError::Limit)),
        "expected AppError::Limit for 20 MiB XML part, got {res:?}"
    );
    assert!(
        elapsed < Duration::from_secs(3),
        "oversized XML part should fail fast, took {elapsed:?}"
    );
}

/// Cross-place folder move + diagnostics_report_text() capturing failed/attention job diagnostics without paths.
#[test]
fn cross_place_folder_move_succeeds_and_failed_job_appears_in_diagnostics() {
    let t = TestApp::new();
    let second_tmp = paranoic_tests::Temp::new("second-place");
    let second_dir = second_tmp.path().to_path_buf();
    let second = t.app.attach_folder(second_dir.display().to_string()).unwrap();

    // Move a folder with nested files across two places.
    std::fs::create_dir_all(t.docs_dir.join("Album/sub")).unwrap();
    std::fs::write(t.docs_dir.join("Album/a.txt"), b"hello").unwrap();
    std::fs::write(t.docs_dir.join("Album/sub/b.bin"), prng_noise(9, 128 << 10)).unwrap();

    let job = t
        .app
        .transfer(
            t.at("Album"),
            Spot { place_id: second.id.clone(), path: String::new() },
            "Album".into(),
            TransferMode::Move,
            Conflict::Refuse,
            paranoic_app::App::new_request_id(),
        )
        .unwrap();
    let finished = t.finish(job);
    assert_eq!(finished.phase, paranoic_app::JobPhase::Done, "cross-place folder move must finish Done");
    assert!(!t.docs_dir.join("Album").exists(), "source folder should be removed after verified move");
    assert_eq!(std::fs::read(second_dir.join("Album/a.txt")).unwrap(), b"hello");
    assert_eq!(std::fs::read(second_dir.join("Album/sub/b.bin")).unwrap(), prng_noise(9, 128 << 10));

    // Trigger a failing background job (Conflict::Refuse onto an existing destination) and verify
    // sanitized diagnostics record it without leaking the filename.
    t.put("SecretCollisionName999.txt", b"src");
    std::fs::write(second_dir.join("SecretCollisionName999.txt"), b"dst").unwrap();
    let bad = t
        .app
        .transfer(
            t.at("SecretCollisionName999.txt"),
            Spot { place_id: second.id, path: String::new() },
            "SecretCollisionName999.txt".into(),
            TransferMode::Move,
            Conflict::Refuse,
            paranoic_app::App::new_request_id(),
        )
        .unwrap();
    let failed = t.finish(bad);
    assert_eq!(failed.phase, paranoic_app::JobPhase::Failed);

    let report = t.app.diagnostics_report_text();
    assert!(
        report.contains("AlreadyExists") && report.contains("job(Failed):"),
        "diagnostics report must record sanitized failed background job; got:\n{report}"
    );
    assert!(
        !report.contains("SecretCollisionName999"),
        "diagnostics report must never leak filenames:\n{report}"
    );
}

/// SAF diagnostics hardening: forgetting a place must not cause `recent_files()` or `labelled_files()`
/// to spam `NotFound: storage grant unavailable` into the diagnostics error log.
#[test]
fn recent_and_labelled_files_skip_detached_places_without_diagnostics_spam() {
    let t = TestApp::new();
    let extra_tmp = paranoic_tests::Temp::new("detached-place");
    let extra_dir = extra_tmp.path().to_path_buf();
    std::fs::write(extra_dir.join("note.txt"), b"hello").unwrap();
    let extra = t.app.attach_folder(extra_dir.display().to_string()).unwrap();

    let spot = Spot { place_id: extra.id.clone(), path: "note.txt".into() };
    t.app.remember_file(spot.clone()).unwrap();
    t.app.set_file_labels(spot, vec!["Избранное".into()]).unwrap();

    // Detach the external place (simulating switch to SAF mode).
    t.app.forget_place(extra.id).unwrap();

    let recent = t.app.recent_files().unwrap();
    let labelled = t.app.labelled_files("Избранное".into()).unwrap();
    assert!(recent.is_empty(), "detached place recent entries must be filtered out");
    assert!(labelled.is_empty(), "detached place labelled entries must be filtered out");

    let report = t.app.diagnostics_report_text();
    assert!(
        !report.contains("storage grant unavailable"),
        "recent/labelled reads must not spam 'storage grant unavailable' into diagnostics:\n{report}"
    );
}

/// Home overview document count must match document_catalog() exactly and ignore files inside encrypted vaults.
#[test]
fn overview_document_count_matches_document_catalog_and_skips_vaults() {
    let t = TestApp::new();
    // 1 supported document (pdf) + 1 unsupported extension (csv) + 1 vault containing a dummy .txt file.
    t.put("guide.pdf", b"%PDF-1.4\n");
    t.put("table.csv", b"a,b\n1,2\n");
    std::fs::create_dir_all(t.docs_dir.join("SecretVault")).unwrap();
    std::fs::write(t.docs_dir.join("SecretVault/paranoic.vault"), b"stub").unwrap();
    std::fs::write(t.docs_dir.join("SecretVault/hidden.txt"), b"inside vault").unwrap();

    let ov = t.app.overview(t.docs.id.clone()).unwrap();
    let catalog = t.app.document_catalog().unwrap();
    let docs_in_place = catalog
        .entries
        .iter()
        .filter(|e| e.at.place_id == t.docs.id)
        .count() as u64;

    assert_eq!(docs_in_place, 1, "only guide.pdf should be listed in document_catalog");
    assert_eq!(
        ov.kind_counts[3], docs_in_place,
        "overview document count must match document_catalog (got {}, expected {})",
        ov.kind_counts[3], docs_in_place
    );
}
