use paranoic_documents::{open_office, Block, OfficeLimits, OfficeView, WordView};
use std::io::{Cursor, Write};
use zip::{write::SimpleFileOptions, ZipWriter};

fn epub(chapter_href: &str) -> Vec<u8> {
    let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
    let package = format!(r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><manifest>
        <item id="end" href="end.xhtml" media-type="application/xhtml+xml"/>
        <item id="start" href="{chapter_href}" media-type="application/xhtml+xml"/>
        </manifest><spine><itemref idref="start"/><itemref idref="end"/></spine></package>"#);
    let options = SimpleFileOptions::default().compression_method(zip::CompressionMethod::Stored);
    for (path, text) in [
        ("mimetype", "application/epub+zip"),
        ("META-INF/container.xml", r#"<container><rootfiles><rootfile full-path="Book/content.opf"/></rootfiles></container>"#),
        ("Book/content.opf", &package),
        ("Book/end.xhtml", "<html><body><h2>Then</h2></body></html>"),
        ("Book/start here.xhtml", "<!DOCTYPE html><html><head><title>Hidden</title></head><body><h1>First</h1><p>Hello <strong>reader</strong>!&nbsp;</p><img src=\"cover.png\" alt=\"Sample cover\"/><script>Hidden script</script></body></html>"),
    ] {
        zip.start_file(path, options).unwrap();
        zip.write_all(text.as_bytes()).unwrap();
    }
    zip.start_file("Book/cover.png", options).unwrap();
    let mut png = Cursor::new(Vec::new());
    image::DynamicImage::new_rgba8(2, 3).write_to(&mut png, image::ImageFormat::Png).unwrap();
    zip.write_all(png.get_ref()).unwrap();
    zip.finish().unwrap().into_inner()
}

fn read(bytes: impl AsRef<[u8]>) -> WordView {
    match open_office(Cursor::new(bytes), OfficeLimits::phone(), || Ok(())).unwrap() {
        OfficeView::Word(word) => word,
        OfficeView::Workbook(_) => panic!("expected reader document"),
    }
}

fn paragraph(block: &Block) -> (String, Option<u8>) {
    let Block::Paragraph { runs, heading, .. } = block else { panic!("expected text") };
    (runs.iter().map(|r| r.text.as_str()).collect(), *heading)
}

#[test]
fn epub_follows_spine_and_reads_local_xhtml_as_inert_text() {
    let book = read(epub("start%20here.xhtml"));
    assert_eq!(book.blocks.iter().filter(|block| matches!(block, Block::Paragraph { .. })).map(paragraph).collect::<Vec<_>>(),
        [("First".into(), Some(1)), ("Hello reader! ".into(), None), ("Then".into(), Some(2))]);
    let Block::Paragraph { runs, .. } = &book.blocks[1] else { panic!("expected text") };
    assert!(runs.iter().any(|run| run.bold && run.text.trim() == "reader"));
    let Block::Image { png, description } = &book.blocks[2] else { panic!("expected EPUB image"); };
    assert_eq!(description, "Sample cover");
    assert!(png.starts_with(b"\x89PNG"));
}

#[test]
fn epub_requires_a_local_resource() {
    let data = epub("https://example.invalid/start.xhtml");
    assert!(open_office(Cursor::new(data), OfficeLimits::phone(), || Ok(())).is_err());
}

#[test]
fn fictionbook_reads_body_and_section_headings() {
    let book = read(r#"<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
        <description><title-info><book-title>Metadata</book-title></title-info></description>
        <body><section><title><p>Глава первая</p></title><p>Чтение <emphasis>книги</emphasis>.</p></section></body>
        </FictionBook>"#);
    assert_eq!(book.blocks.iter().map(paragraph).collect::<Vec<_>>(),
        [("Глава первая".into(), Some(1)), ("Чтение книги.".into(), None)]);
}
