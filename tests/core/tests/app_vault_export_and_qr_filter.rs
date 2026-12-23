//! Integration tests for:
//! 1. Streaming encrypted export (`.paranoic`) directly from an open vault without plaintext on disk.
//! 2. Incoming security filter on the QR transfer receiver (blocking traversal/bomb archives and stripping BiDi names).

use std::io::Write;
use std::time::{Duration, Instant};

use paranoic_app::{AppError, Spot, VaultFormat};
use paranoic_tests::{Temp, TestApp};

fn make_zip(entries: &[(&str, &[u8])]) -> Vec<u8> {
    let mut cursor = std::io::Cursor::new(Vec::new());
    {
        let mut zw = zip::ZipWriter::new(&mut cursor);
        let opts = zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);
        for (name, data) in entries {
            zw.start_file(*name, opts).expect("start_file");
            zw.write_all(data).expect("write_all");
        }
        zw.finish().expect("finish");
    }
    cursor.into_inner()
}

#[test]
fn vault_export_encrypted_streams_to_paranoic_with_password_and_key_without_overwrite() {
    let t = TestApp::new();
    let places = t.app.places().expect("places");
    let own_id = places.iter().find(|p| !p.removable).expect("own place").id.clone();

    let ext = Temp::new("vault-enc-export");
    let ext_place = t.app.attach_folder(ext.path().display().to_string()).expect("attach ext");
    let ext_root = Spot { place_id: ext_place.id.clone(), path: String::new() };
    let own_root = Spot { place_id: own_id.clone(), path: String::new() };

    // Create a Paranoic vault inside internal memory and add a secret file.
    let handle = t.app
        .vault_create_at(own_root, "SecretVault".into(), VaultFormat::Paranoic, b"vault-pass-2026".to_vec())
        .expect("create vault");
    let payload = b"top secret contract payload 98765";
    t.app
        .vault_add_bytes(handle.clone(), vec![], "contract.txt".into(), payload.to_vec())
        .expect("add secret file");

    // 1. Export encrypted (password-only) into external folder.
    let res1 = t.app
        .vault_export_encrypted(
            handle.clone(),
            vec![],
            "contract.txt".into(),
            ext_root.clone(),
            b"export-pass-123".to_vec(),
            None,
        )
        .expect("encrypted export 1");
    assert_eq!(res1.output_path, "contract.txt.paranoic");
    assert!(!res1.original_deleted);
    let raw = std::fs::read(ext.path().join(&res1.output_path)).expect("read ciphertext");
    assert_eq!(&raw[..8], b"PRNFIL01");
    assert!(!raw.windows(payload.len()).any(|w| w == payload));

    // Verify exported `.paranoic` opens with export password and decrypts identically.
    let spot1 = Spot { place_id: ext_place.id.clone(), path: res1.output_path.clone() };
    let opened1 = t.app
        .file_open(spot1.clone(), b"export-pass-123".to_vec(), None, None)
        .expect("open exported .paranoic");
    assert_eq!(opened1.name, "contract.txt");
    let roundtrip = t.app.vault_read(opened1.handle.clone(), vec![], opened1.name.clone()).expect("read");
    assert_eq!(roundtrip.as_slice(), payload);

    // 2. Second export to the same folder must NOT overwrite -> creates `(2)` sibling and supports key + password.
    let gen_key = t.app.key_generate().expect("generate key");
    let res2 = t.app
        .vault_export_encrypted(
            handle,
            vec![],
            "contract.txt".into(),
            ext_root,
            b"export-pass-456".to_vec(),
            Some(gen_key.text.as_bytes().to_vec()),
        )
        .expect("encrypted export 2 with key");
    assert_eq!(res2.output_path, "contract.txt (2).paranoic");

    let spot2 = Spot { place_id: ext_place.id.clone(), path: res2.output_path.clone() };
    let info2 = t.app.file_info(spot2.clone()).expect("info2");
    assert!(info2.requires_key);
    let opened2 = t.app
        .file_open(spot2.clone(), b"export-pass-456".to_vec(), Some(gen_key.text.as_bytes().to_vec()), None)
        .expect("open key+password export");
    let roundtrip2 = t.app.vault_read(opened2.handle, vec![], opened2.name).expect("read2");
    assert_eq!(roundtrip2.as_slice(), payload);
    let wrong_no_key = t.app.file_open(spot2, b"export-pass-456".to_vec(), None, None);
    assert!(matches!(wrong_no_key, Err(AppError::WrongPassword)));
}

#[test]
fn qr_transfer_enforces_unified_filter_warning_confirmation_and_blocks_traversal() {
    let sender = TestApp::new();
    let receiver = TestApp::new();

    let send_tmp = Temp::new("qr-send");
    let recv_tmp = Temp::new("qr-recv");
    let send_place = sender.app.attach_folder(send_tmp.path().display().to_string()).expect("attach send");
    let recv_place = receiver.app.attach_folder(recv_tmp.path().display().to_string()).expect("attach recv");
    let recv_root = Spot { place_id: recv_place.id.clone(), path: String::new() };

    let run_transfer = |file_name: &str, bytes: &[u8], allow_warning: Option<bool>| {
        std::fs::write(send_tmp.path().join(file_name), bytes).expect("write src");
        let offer = receiver.app
            .transfer_offer(false, vec!["127.0.0.1".into()], vec![], Some(recv_root.clone()))
            .expect("receiver offer");
        let send_id = sender.app
            .transfer_join(
                offer.payload,
                vec![Spot { place_id: send_place.id.clone(), path: file_name.into() }],
                None,
            )
            .expect("sender join");

        let deadline = Instant::now() + Duration::from_secs(10);
        let mut accepted = false;
        let mut saw_warning: Option<paranoic_app::TransferFileWarning> = None;
        let mut decided_warning = false;
        loop {
            let st = receiver.app.transfer_status(offer.id.clone()).expect("recv status");
            if st.phase == 6 && !accepted {
                receiver.app.transfer_accept(offer.id.clone(), st.manifest_digest.clone()).expect("accept manifest");
                accepted = true;
            }
            if st.phase == 7 && !decided_warning {
                saw_warning = st.pending_warning.clone();
                if let Some(allow) = allow_warning {
                    receiver.app.transfer_decide_warning(offer.id.clone(), allow).expect("decide warning");
                    decided_warning = true;
                }
            }
            if (3..=5).contains(&st.phase) {
                let _ = sender.app.transfer_cancel(send_id);
                return (st, saw_warning);
            }
            assert!(Instant::now() < deadline, "transfer timed out in phase {}", st.phase);
            std::thread::sleep(Duration::from_millis(25));
        }
    };

    // 1. BiDi filename -> pauses in phase 7 (`warning`, `bidi_spoof`); when allowed, saves sanitized.
    let bidi_name = "invoice_\u{202E}gpj.txt";
    let (st_bidi, warn_bidi) = run_transfer(bidi_name, b"hello clean text", Some(true));
    let warn_bidi = warn_bidi.expect("BiDi spoof file must pause in phase 7 for owner confirmation");
    assert_eq!(warn_bidi.verdict, "warning");
    assert!(warn_bidi.issues.contains(&"bidi_spoof".to_owned()));
    assert_eq!(st_bidi.phase, 3);
    assert_eq!(st_bidi.outcome, paranoic_app::TransferOutcome::Completed);
    assert_eq!(st_bidi.stored.len(), 1);
    assert!(!st_bidi.stored[0].contains('\u{202E}'), "BiDi char must be stripped");
    assert!(recv_tmp.path().join(&st_bidi.stored[0]).is_file());

    // 2. Executable disguised as `.jpg` -> pauses in phase 7 (`warning`, `extension_mismatch` + `executable_payload`);
    // when declined, never published to destination.
    let (st_declined, warn_exe) = run_transfer("vacation.jpg", b"\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00", Some(false));
    let warn_exe = warn_exe.expect("spoofed executable must trigger phase 7 warning");
    assert_eq!(warn_exe.verdict, "warning");
    assert!(warn_exe.issues.contains(&"executable_payload".to_owned()));
    assert!(warn_exe.issues.contains(&"extension_mismatch".to_owned()));
    assert_eq!(st_declined.phase, 4);
    assert_eq!(st_declined.outcome, paranoic_app::TransferOutcome::Failed);
    assert!(!recv_tmp.path().join("vacation.jpg").exists());

    // 3. Malicious ZIP containing `../escape.txt` -> blocked automatically in phase 4 without prompting!
    let evil_zip = make_zip(&[("../escape.txt", b"pwned")]);
    let (st_evil, warn_evil) = run_transfer("evil.zip", &evil_zip, Some(true));
    assert!(warn_evil.is_none(), "blocked files must reject immediately without warning prompt");
    assert_eq!(st_evil.phase, 4, "archive with ../ path traversal must be blocked");
    assert!(!recv_tmp.path().join("evil.zip").exists(), "blocked archive must never be published");
}

#[test]
fn qr_transfer_full_manifest_paging_digest_binding_and_partial_report() {
    let sender = TestApp::new();
    let receiver = TestApp::new();

    let send_tmp = Temp::new("qr-page-send");
    let recv_tmp = Temp::new("qr-page-recv");
    let send_place = sender.app.attach_folder(send_tmp.path().display().to_string()).expect("attach send");
    let recv_place = receiver.app.attach_folder(recv_tmp.path().display().to_string()).expect("attach recv");
    let recv_root = Spot { place_id: recv_place.id.clone(), path: String::new() };

    // Part A: 60 files — verify full manifest paging (>50 entries) + digest-bound transfer_accept.
    let mut spots = Vec::new();
    for i in 0..60 {
        let name = format!("doc_{i:02}.txt");
        std::fs::write(send_tmp.path().join(&name), format!("payload-{i}")).expect("write");
        spots.push(Spot { place_id: send_place.id.clone(), path: name });
    }

    let offer = receiver.app
        .transfer_offer(false, vec!["127.0.0.1".into()], vec![], Some(recv_root.clone()))
        .expect("offer");
    let send_id = sender.app.transfer_join(offer.payload, spots, None).expect("join");

    let deadline = Instant::now() + Duration::from_secs(20);
    let mut checked_manifest = false;
    let final_st = loop {
        let st = receiver.app.transfer_status(offer.id.clone()).expect("status");
        if st.phase == 6 && !checked_manifest {
            assert_eq!(st.files_total, 60);
            assert_eq!(st.manifest_digest.len(), 64);

            // Wrong manifest digest MUST be rejected.
            assert!(receiver.app.transfer_accept(offer.id.clone(), "0".repeat(64)).is_err());

            // Read all 60 items across 3 pages.
            let p1 = receiver.app.transfer_manifest_page(offer.id.clone(), 0, 25).expect("p1");
            let p2 = receiver.app.transfer_manifest_page(offer.id.clone(), 25, 25).expect("p2");
            let p3 = receiver.app.transfer_manifest_page(offer.id.clone(), 50, 25).expect("p3");
            assert_eq!(p1.total, 60);
            assert_eq!(p1.items.len(), 25);
            assert_eq!(p2.items.len(), 25);
            assert_eq!(p3.items.len(), 10);
            assert_eq!(p1.items[0].name, "doc_00.txt");
            assert_eq!(p3.items[9].name, "doc_59.txt");

            receiver.app.transfer_accept(offer.id.clone(), p1.digest).expect("accept");
            checked_manifest = true;
        }
        if (3..=5).contains(&st.phase) {
            let _ = sender.app.transfer_cancel(send_id);
            break st;
        }
        assert!(Instant::now() < deadline, "60-file transfer timed out in phase {}", st.phase);
        std::thread::sleep(Duration::from_millis(25));
    };
    assert!(checked_manifest);
    assert_eq!(final_st.phase, 3);
    assert_eq!(final_st.outcome, paranoic_app::TransferOutcome::Completed);
    assert_eq!(final_st.stored.len(), 60);

    // Part B: Partial transfer report — 3 files where file 1 saves cleanly and file 2 is blocked!
    std::fs::write(send_tmp.path().join("first_ok.txt"), b"saved before interruption").expect("write ok");
    std::fs::write(send_tmp.path().join("second_evil.zip"), make_zip(&[("../boom.txt", b"x")])).expect("write evil");
    std::fs::write(send_tmp.path().join("third_unreached.txt"), b"never arrives").expect("write third");

    let offer2 = receiver.app
        .transfer_offer(false, vec!["127.0.0.1".into()], vec![], Some(recv_root))
        .expect("offer2");
    let send_id2 = sender.app
        .transfer_join(
            offer2.payload,
            vec![
                Spot { place_id: send_place.id.clone(), path: "first_ok.txt".into() },
                Spot { place_id: send_place.id.clone(), path: "second_evil.zip".into() },
                Spot { place_id: send_place.id.clone(), path: "third_unreached.txt".into() },
            ],
            None,
        )
        .expect("join2");

    let deadline2 = Instant::now() + Duration::from_secs(15);
    let mut accepted2 = false;
    let partial_st = loop {
        let st = receiver.app.transfer_status(offer2.id.clone()).expect("status2");
        if st.phase == 6 && !accepted2 {
            receiver.app.transfer_accept(offer2.id.clone(), st.manifest_digest.clone()).expect("accept2");
            accepted2 = true;
        }
        if (3..=5).contains(&st.phase) {
            let _ = sender.app.transfer_cancel(send_id2);
            break st;
        }
        assert!(Instant::now() < deadline2, "partial transfer timed out in phase {}", st.phase);
        std::thread::sleep(Duration::from_millis(25));
    };
    assert_eq!(partial_st.phase, 4);
    assert_eq!(partial_st.outcome, paranoic_app::TransferOutcome::Partial);
    assert_eq!(partial_st.files_total, 3);
    assert_eq!(partial_st.stored, vec!["first_ok.txt".to_owned()]);
    assert!(recv_tmp.path().join("first_ok.txt").is_file());
    assert!(!recv_tmp.path().join("second_evil.zip").exists());
    assert!(!recv_tmp.path().join("third_unreached.txt").exists());
}
