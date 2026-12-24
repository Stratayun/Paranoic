//! Text recognition runs in the confined worker: the page and the models go in through the pipe, text comes out.
//! Needs the packages `tesseract-ocr` and `tesseract-ocr-rus` (PARANOIC_SKIP_INTEROP=1 skips the tests).
#![cfg(all(target_os = "linux", feature = "pdf"))]
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
use std::{io::{Read, Write}, path::{Path, PathBuf}, process::{Child, Command, Stdio}};

const PAGE: &[u8] = include_bytes!("data/ocr_page.png");
const LIBRARY: &str = "/usr/lib/x86_64-linux-gnu/libtesseract.so.5";
const MODELS: &str = "/usr/share/tesseract-ocr/5/tessdata";

fn ready() -> bool {
    if std::env::var_os("PARANOIC_SKIP_INTEROP").is_some() { eprintln!("skipped: text recognition (PARANOIC_SKIP_INTEROP)"); return false; }
    for file in [PathBuf::from(LIBRARY), Path::new(MODELS).join("rus.traineddata"), Path::new(MODELS).join("eng.traineddata")] {
        assert!(file.is_file(), "{} is missing: install tesseract-ocr and tesseract-ocr-rus, or set PARANOIC_SKIP_INTEROP=1", file.display());
    }
    true
}
fn start(library: &str) -> Child {
    Command::new(paranoic_tests::core_binary("PARANOIC_PDF_WORKER", "paranoic-pdf-worker")).args(["--ocr", library])
        .env_clear().stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn().unwrap()
}
fn block(data: &[u8]) -> Vec<u8> { [&(data.len() as u64).to_le_bytes()[..], data].concat() }
fn request(languages: &[u8], picture: &[u8]) -> Vec<u8> {
    let mut out = vec![languages.len() as u8];
    for language in languages {
        out.push(*language);
        let name = if *language == 1 { "rus" } else { "eng" };
        out.extend(block(&std::fs::read(Path::new(MODELS).join(format!("{name}.traineddata"))).unwrap()));
    }
    out.extend(block(picture));
    out
}
/// Status and text of one request to a fresh worker.
fn ask(request: &[u8]) -> (u8, String) {
    let mut worker = start(LIBRARY);
    // The worker may refuse before it has read everything.
    let mut input = worker.stdin.take().unwrap();
    let _ = input.write_all(request).and_then(|()| input.flush());
    let mut output = worker.stdout.take().unwrap();
    let mut status = [0];
    output.read_exact(&mut status).unwrap();
    let mut text = String::new();
    if status[0] == 0 {
        let mut length = [0; 4];
        output.read_exact(&mut length).unwrap();
        output.take(u64::from(u32::from_le_bytes(length))).read_to_string(&mut text).unwrap();
    }
    drop(input);
    assert!(worker.wait().unwrap().success());
    (status[0], text)
}

#[test]
fn reads_russian_and_english_on_one_page() {
    if !ready() { return; }
    let (status, text) = ask(&request(&[1, 2], PAGE));
    assert_eq!(status, 0);
    // Both models must be in use: Tesseract silently goes on with one when the other does not load.
    for line in ["Договор аренды квартиры в Москве", "Payment terms: the tenant shall pay monthly", "Подпись директора и печать"] {
        assert!(text.contains(line), "«{line}» is not in: {text}");
    }
    let (status, text) = ask(&request(&[2], PAGE));
    assert!(status == 0 && text.contains("Payment terms") && !text.contains("Договор"), "{text}");
}

#[test]
fn refuses_what_is_not_a_page() {
    if !ready() { return; }
    assert_eq!(ask(&request(&[2], b"not a picture at all")).0, 3, "unknown format");
    assert_eq!(ask(&request(&[2], &PAGE[..PAGE.len() / 2])).0, 1, "cut picture");
    assert_eq!(ask(&[0]).0, 1, "no language");
    assert_eq!(ask(&[1, 9]).0, 1, "unknown language");
    assert_eq!(ask(&[&[1, 2][..], &(u64::MAX).to_le_bytes()].concat()).0, 2, "endless model");
    // A model that is not one: refused, no crash.
    assert_eq!(ask(&[&[1, 2][..], &block(&[7; 4096]), &block(PAGE)].concat()).0, 3, "damaged model");
}

#[test]
fn says_when_the_library_is_missing() {
    let mut worker = start("/nowhere/libtesseract.so");
    let mut status = [9];
    worker.stdout.take().unwrap().read_exact(&mut status).unwrap();
    assert_eq!(status[0], 3);
    worker.wait().unwrap();
}
