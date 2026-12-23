//! Scanner internal-memory default and searchable OCR PDF text layer.
use image::{codecs::png::PngEncoder, ExtendedColorType, ImageEncoder};
use paranoic_app::{ScanPage, Spot};
use paranoic_tests::TestApp;

fn tiny_png(rgb: [u8; 3]) -> Vec<u8> {
    let (w, h) = (32u32, 32u32);
    let mut pixels = Vec::with_capacity((w * h * 3) as usize);
    for _ in 0..(w * h) {
        pixels.extend_from_slice(&rgb);
    }
    let mut out = Vec::new();
    PngEncoder::new(&mut out).write_image(&pixels, w, h, ExtendedColorType::Rgb8).unwrap();
    out
}

fn full_corners() -> Vec<(f32, f32)> {
    vec![(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
}

#[test]
fn scanner_saves_to_internal_memory_with_searchable_cyrillic_and_latin_ocr_layer() {
    let t = TestApp::new();
    let own = t.app.places().unwrap().into_iter().find(|p| !p.removable).unwrap();

    // Create "Сканы" inside internal memory and save a 2-page scan with Russian + English OCR text.
    let job = t.app.create_folder(Spot { place_id: own.id.clone(), path: String::new() }, "Сканы".into(), paranoic_app::App::new_request_id()).unwrap();
    t.finish(job);

    let pages = vec![
        ScanPage {
            bytes: tiny_png([240, 240, 240]),
            corners: full_corners(),
            rotation: 0,
            filter: 1,
            ocr_text: "Договор аренды №42\nМосква 2026".into(),
        },
        ScanPage {
            bytes: tiny_png([230, 235, 240]),
            corners: full_corners(),
            rotation: 0,
            filter: 0,
            ocr_text: "Invoice Berlin 2026\nTotal: 150 EUR".into(),
        },
    ];

    t.app.scan_save(Spot { place_id: own.id.clone(), path: "Сканы".into() }, "scan_ocr.pdf".into(), pages).unwrap();

    // Verify file exists in internal memory and contains the invisible Unicode text layer.
    let listed = t.app.list(Spot { place_id: own.id.clone(), path: "Сканы".into() }).unwrap();
    assert!(listed.entries.iter().any(|e| e.name == "scan_ocr.pdf"), "scan must be saved in internal memory");

    let raw = std::fs::read(t.workspace_dir.join("Сканы/scan_ocr.pdf")).unwrap();
    let text_lossy = String::from_utf8_lossy(&raw);
    assert!(text_lossy.starts_with("%PDF-1.4"));
    assert!(text_lossy.contains("/ToUnicode 6 0 R"));
    assert!(text_lossy.contains("3 Tr"));
    assert!(text_lossy.contains("0414043E0433043E0432043E0440"), "UTF-16BE hex for 'Договор' must be embedded");

    // Refuses internal service folders.
    let err = t.app.scan_save(
        Spot { place_id: own.id.clone(), path: "safe".into() },
        "bad.pdf".into(),
        vec![ScanPage { bytes: tiny_png([255, 255, 255]), corners: full_corners(), rotation: 0, filter: 0, ocr_text: String::new() }],
    );
    assert!(err.is_err(), "internal service directory must be denied");

    // When PARANOIC_PDFIUM is provided, verify real PDFium search extracts both Russian and English pages!
    if std::env::var("PARANOIC_PDFIUM").is_ok_and(|v| !v.is_empty()) {
        let spot = Spot { place_id: own.id, path: "Сканы/scan_ocr.pdf".into() };
        let (ru_hits, _) = t.app.pdf_search(spot.clone(), "договор".into(), 0).unwrap();
        assert_eq!(ru_hits, vec![0], "PDFium must find Cyrillic OCR word on page 0");

        let (ru_num, _) = t.app.pdf_search(spot.clone(), "москва".into(), 0).unwrap();
        assert_eq!(ru_num, vec![0], "PDFium must find Cyrillic line 2 on page 0");

        let (en_hits, _) = t.app.pdf_search(spot.clone(), "berlin".into(), 0).unwrap();
        assert_eq!(en_hits, vec![1], "PDFium must find Latin OCR word on page 1");

        let (both, _) = t.app.pdf_search(spot.clone(), "2026".into(), 0).unwrap();
        assert_eq!(both, vec![0, 1], "PDFium must find shared year on both pages");

        let (none, _) = t.app.pdf_search(spot, "несуществующееслово".into(), 0).unwrap();
        assert!(none.is_empty(), "unrelated word must not match");
    }
}
