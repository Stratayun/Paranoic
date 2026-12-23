//! DOCX, ODT and XLSX made in the app: what is written opens again with the same text, a file
//! from another program is only shown, and saving never replaces a file changed elsewhere.

use paranoic_app::{AppError, Spot};
use paranoic_documents::{office_text, open_office, write_office, Block, OfficeKind, OfficeLimits, OfficeView};
use paranoic_tests::TestApp;
use std::io::{Cursor, Write};

const TEXT: &str = "# Отчёт & <план>\n\nОбычный, **жирный**, *курсив*,  два пробела\tи табуляция\n- первый\n- **второй**\n- [ ] купить\n- [x] сделано\n> цитата\n---\n## Таблица\n| Имя | Сумма |\n| --- | --- |\n| a\\|b | 10 |\n|  | - |\n\n```\nlet a = 1;\n\n  let b = *c;\n```\nконец ";

fn view(bytes: &[u8]) -> OfficeView { open_office(Cursor::new(bytes), OfficeLimits::phone(), || Ok(())).unwrap() }
fn again(kind: OfficeKind, text: &str) -> String {
    let bytes = write_office(kind, text).unwrap_or_else(|e| panic!("{kind:?} {text:?}: {e:?}"));
    office_text(kind, &bytes, &view(&bytes)).unwrap().unwrap().to_string()
}

#[test]
fn documents_open_again_with_the_same_text() {
    for kind in [OfficeKind::Docx, OfficeKind::Odt] {
        assert_eq!(again(kind, TEXT), TEXT, "{kind:?}");
        for text in ["", "\n", "a\n", "| only |", "***оба***", "* звезда", "2 * 3 * 4", "```\nне закрыт"] {
            let first = again(kind, text);
            assert_eq!(again(kind, &first), first, "{kind:?} {text:?}");
        }
        let OfficeView::Word(word) = view(&write_office(kind, TEXT).unwrap()) else { panic!() };
        assert!(matches!(&word.blocks[0], Block::Paragraph { heading: Some(1), runs, .. } if runs[0].text == "Отчёт & <план>"));
        assert!(matches!(&word.blocks[3], Block::Paragraph { list: true, .. }));
        assert!(word.blocks.iter().any(|b| matches!(b, Block::Table { rows } if rows.len() == 3 && rows[1] == ["a|b", "10"])));
    }
}

#[test]
fn tables_keep_numbers_and_text() {
    let text = "Имя\tСумма\tКод\nхлеб\t12.5\t007\n\n\t=1+1\t4111111111111111\nконец\t-3\t1e5";
    assert_eq!(again(OfficeKind::Xlsx, text), text);
    assert_eq!(again(OfficeKind::Xlsx, "a\t\t\n\n\n"), "a");
    assert_eq!(again(OfficeKind::Xlsx, ""), "");
    assert!(write_office(OfficeKind::Xlsx, &"\n".repeat(3000).replace('\n', "x\n")).is_err());
}

/// Whatever is typed can be edited again after saving.
#[test]
fn any_text_stays_editable() {
    let pieces = ["*", "**", "***", "a", "b", " ", "  ", "\t", "\n", "\n", "- ", "- [ ] ", "- [x] ", "☐ ", "# ", "## ", "|", "\\", "> ", "---", "```", "`", "~~", "[x](y)", "&", "<", "1. "];
    let mut seed = 0x9e37_79b9_7f4a_7c15u64;
    for _ in 0..1500 {
        let mut text = String::new();
        for _ in 0..(seed >> 58) + 1 {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
            text.push_str(pieces[(seed % pieces.len() as u64) as usize]);
        }
        for kind in [OfficeKind::Docx, OfficeKind::Odt, OfficeKind::Xlsx] {
            let first = again(kind, &text);
            assert_eq!(again(kind, &first), first, "{kind:?} {text:?}");
        }
    }
}

#[test]
fn files_are_created_edited_and_never_overwritten() {
    let t = TestApp::new();
    let at = |p: &str| Spot { place_id: t.docs.id.clone(), path: p.into() };
    for (name, text, next) in [("a.docx", TEXT, "новый"), ("b.odt", TEXT, "новый"), ("c.xlsx", "a\t1", "a\t2\nb")] {
        t.app.office_text_save_as(at(""), name.into(), text.into()).unwrap();
        assert!(matches!(t.app.office_text_save_as(at(""), name.into(), "x".into()), Err(AppError::Conflict)));
        let opened = t.app.office_text_open(at(name)).unwrap().expect("made here");
        assert_eq!(opened.text, text);
        let version = t.app.office_text_save(at(name), opened.version.clone(), next.into()).unwrap();
        assert!(matches!(t.app.office_text_save(at(name), opened.version, "старый".into()), Err(AppError::Changed)));
        let opened = t.app.office_text_open(at(name)).unwrap().unwrap();
        assert_eq!(opened.text, next);
        t.app.office_text_save(at(name), version, text.into()).unwrap();
        assert_eq!(t.app.office_text_open(at(name)).unwrap().unwrap().text, text);
    }
    assert!(t.app.office_text_save_as(at(""), "d.ods".into(), "x".into()).is_err());
}

/// One added byte of formatting, and the file is only shown.
#[test]
fn files_of_other_programs_are_only_shown() {
    let t = TestApp::new();
    let own = write_office(OfficeKind::Docx, "текст").unwrap();
    let mut zip = zip::ZipArchive::new(Cursor::new(&own[..])).unwrap();
    let mut other = zip::ZipWriter::new(Cursor::new(Vec::new()));
    let options = zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Stored).last_modified_time(zip::DateTime::default());
    for i in 0..zip.len() {
        let mut part = zip.by_index(i).unwrap();
        let mut body = String::new();
        std::io::Read::read_to_string(&mut part, &mut body).unwrap();
        let name = part.name().unwrap().into_owned();
        other.start_file(name, options).unwrap();
        other.write_all(body.replace("<w:r><w:t", "<w:r><w:rPr><w:color w:val=\"FF0000\"/></w:rPr><w:t").as_bytes()).unwrap();
    }
    std::fs::write(t.docs_dir.join("red.docx"), other.finish().unwrap().into_inner()).unwrap();
    let spot = || Spot { place_id: t.docs.id.clone(), path: "red.docx".into() };
    assert!(t.app.office_text_open(spot()).unwrap().is_none());
    assert_eq!(t.app.office_open(spot()).unwrap().blocks.len(), 1);
}

/// `OFFICE_OUT=dir` keeps the files, to open them in another program; `OFFICE_IN` reads ones it wrote.
#[test]
fn samples_for_other_programs() {
    if let Ok(dir) = std::env::var("OFFICE_OUT") {
        for (kind, name, text) in [(OfficeKind::Docx, "s.docx", TEXT), (OfficeKind::Odt, "s.odt", TEXT), (OfficeKind::Xlsx, "s.xlsx", "Имя\tСумма\nхлеб\t12.5\n=1+1\t007")] {
            std::fs::write(format!("{dir}/{name}"), &write_office(kind, text).unwrap()[..]).unwrap();
        }
    }
    if let Ok(files) = std::env::var("OFFICE_IN") {
        for file in files.split(':') { println!("{file}: {:#?}", view(&std::fs::read(file).unwrap())); }
    }
}
