//! Integration test for incoming «Share» file security filter & journaled import:
//! verifies clean files, extension mismatch / executable masquerading, BiDi filename spoofing,
//! archive path traversal (`../`) blocking, zip-bomb blocking, and non-overwriting import + staging cleanup.

use std::io::Write;
use paranoic_app::{AppError, Spot};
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
fn incoming_share_filter_catches_spoofing_traversal_bombs_and_imports_cleanly() {
    let t = TestApp::new();
    let stage_tmp = Temp::new("incoming-stage");
    let stage = stage_tmp.path();

    // 1. Clean PNG image -> ok verdict, imports into internal memory without overwrite & removes staged copy.
    let png_bytes = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x00\x90wS\xde";
    let png1 = stage.join("s1.bin");
    std::fs::write(&png1, png_bytes).expect("write png");
    let r_ok = t.app.inspect_incoming_file(png1.display().to_string(), "photo.png".into()).expect("inspect png");
    assert_eq!(r_ok.verdict, "ok");
    assert_eq!(r_ok.detected_kind, "image");
    assert_eq!(r_ok.detected_mime, "image/png");
    assert!(r_ok.issues.is_empty());

    let places = t.app.places().expect("places");
    let own_id = places.iter().find(|p| !p.removable).expect("own place").id.clone();

    let saved1 = t.app.import_incoming_file(
        png1.display().to_string(),
        Spot { place_id: own_id.clone(), path: String::new() },
        "photo.png".into(),
    ).expect("import 1");
    assert_eq!(saved1, "photo.png");
    assert!(!png1.exists(), "staged file must be deleted after import");

    // Second import with same name must not overwrite -> produces `photo (2).png`.
    let png2 = stage.join("s2.bin");
    std::fs::write(&png2, png_bytes).expect("write png2");
    let saved2 = t.app.import_incoming_file(
        png2.display().to_string(),
        Spot { place_id: own_id.clone(), path: String::new() },
        "photo.png".into(),
    ).expect("import 2");
    assert_eq!(saved2, "photo (2).png");

    // 2. ELF binary disguised as `vacation.jpg` -> warning + extension_mismatch + executable_payload.
    let fake_jpg = stage.join("s3.bin");
    std::fs::write(&fake_jpg, b"\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00").expect("write elf");
    let r_spoof = t.app.inspect_incoming_file(fake_jpg.display().to_string(), "vacation.jpg".into()).expect("inspect elf");
    assert_eq!(r_spoof.verdict, "warning");
    assert_eq!(r_spoof.detected_kind, "executable");
    assert!(r_spoof.issues.contains(&"extension_mismatch".to_owned()));
    assert!(r_spoof.issues.contains(&"executable_payload".to_owned()));

    // 3. BiDi override + path traversal in raw filename -> sanitized safe_name + issues recorded.
    let note = stage.join("s4.bin");
    std::fs::write(&note, b"Hello from another app").expect("write note");
    let r_bidi = t.app.inspect_incoming_file(
        note.display().to_string(),
        "../../evil/report_\u{202E}txt.exe".into(),
    ).expect("inspect bidi");
    assert_eq!(r_bidi.verdict, "warning");
    assert!(!r_bidi.safe_name.contains('/'));
    assert!(!r_bidi.safe_name.contains(".."));
    assert!(!r_bidi.safe_name.contains('\u{202E}'));
    assert!(r_bidi.issues.contains(&"bidi_spoof".to_owned()));
    assert!(r_bidi.issues.contains(&"path_traversal_name".to_owned()));

    // 4. ZIP archive with path traversal (`../escape.txt`) -> blocked & refused by import_incoming_file!
    let bad_zip = stage.join("s5.zip");
    std::fs::write(&bad_zip, make_zip(&[("../escape.txt", b"boom")])).expect("write bad zip");
    let r_trav = t.app.inspect_incoming_file(bad_zip.display().to_string(), "docs.zip".into()).expect("inspect trav");
    assert_eq!(r_trav.verdict, "blocked");
    assert!(r_trav.issues.contains(&"archive_path_traversal".to_owned()));
    let import_err = t.app.import_incoming_file(
        bad_zip.display().to_string(),
        Spot { place_id: own_id.clone(), path: String::new() },
        "docs.zip".into(),
    );
    assert!(matches!(import_err, Err(AppError::Invalid)), "blocked files must be rejected by core import");

    // 5. ZIP bomb (high compression ratio exceeding ArchiveLimits::ratio = 250) -> blocked with zip_bomb!
    let zeros = vec![0u8; 4 * 1024 * 1024]; // 4 MiB of zeros compresses to ~4 KiB (>1000x ratio)
    let bomb_zip = stage.join("s6.zip");
    std::fs::write(&bomb_zip, make_zip(&[("huge.bin", &zeros)])).expect("write bomb");
    let r_bomb = t.app.inspect_incoming_file(bomb_zip.display().to_string(), "bomb.zip".into()).expect("inspect bomb");
    assert_eq!(r_bomb.verdict, "blocked");
    assert!(r_bomb.issues.contains(&"zip_bomb".to_owned()));

    // 6. Clean ZIP archive -> ok verdict.
    let good_zip = stage.join("s7.zip");
    std::fs::write(&good_zip, make_zip(&[("folder/readme.txt", b"paranoic clean archive")])).expect("write good zip");
    let r_good_zip = t.app.inspect_incoming_file(good_zip.display().to_string(), "pack.zip".into()).expect("inspect good zip");
    assert_eq!(r_good_zip.verdict, "ok");
    assert_eq!(r_good_zip.detected_kind, "zip");

    // 7. Password-protected ZIP (AES) -> honest `uninspectable` verdict with `encrypted_archive`.
    let mut enc_zip_buf = std::io::Cursor::new(Vec::new());
    {
        let mut zw = zip::ZipWriter::new(&mut enc_zip_buf);
        let opts = zip::write::SimpleFileOptions::default()
            .compression_method(zip::CompressionMethod::Deflated)
            .with_aes_encryption(zip::AesMode::Aes256, "secret-zip-pass");
        zw.start_file("secret.txt", opts).expect("start encrypted zip entry");
        zw.write_all(b"encrypted content inside zip").expect("write encrypted zip entry");
        zw.finish().expect("finish encrypted zip");
    }
    let enc_zip = stage.join("s8.zip");
    std::fs::write(&enc_zip, enc_zip_buf.into_inner()).expect("write enc zip");
    let r_enc_zip = t.app.inspect_incoming_file(enc_zip.display().to_string(), "locked.zip".into()).expect("inspect enc zip");
    assert_eq!(r_enc_zip.verdict, "uninspectable", "encrypted ZIP must be marked uninspectable, not ok");
    assert!(r_enc_zip.issues.contains(&"encrypted_archive".to_owned()));

    // 8. Password-protected 7z (encrypted headers & payload) -> honest `uninspectable` verdict with `encrypted_archive`.
    let enc_7z = stage.join("s9.7z");
    {
        let payload = b"secret inside 7z";
        let sources = vec![paranoic_documents::ZipSource {
            path: paranoic_core::ResourcePath::parse("doc.txt").expect("path"),
            bytes: payload.len() as u64,
            reader: Some(Box::new(std::io::Cursor::new(payload.to_vec()))),
        }];
        let mut out = std::io::Cursor::new(Vec::new());
        paranoic_documents::SevenZipService::create(
            &mut out,
            sources,
            paranoic_documents::CodecLimits::default(),
            Some(zeroize::Zeroizing::new("secret-7z-pass".to_owned())),
            |_| Ok(()),
        )
        .expect("create encrypted 7z");
        std::fs::write(&enc_7z, out.into_inner()).expect("write encrypted 7z");
    }
    let r_enc_7z = t.app.inspect_incoming_file(enc_7z.display().to_string(), "locked.7z".into()).expect("inspect enc 7z");
    assert_eq!(r_enc_7z.verdict, "uninspectable", "encrypted 7z must be marked uninspectable, not ok");
    assert!(r_enc_7z.issues.contains(&"encrypted_archive".to_owned()));
}
