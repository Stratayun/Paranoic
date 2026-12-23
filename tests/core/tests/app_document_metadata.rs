//! PDF and Office (DOCX / ODT) metadata inspection, complete stripping, and custom replacement
//! (date, author, description, place) via the real App pipeline.

use std::io::{Cursor, Write};
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

use paranoic_tests::TestApp;

/// Builds a valid minimal PDF 1.4 document with an /Info dictionary and an uncompressed XMP stream.
fn sample_pdf(author: &str, creator: &str, xmp_secret: &str) -> Vec<u8> {
    let mut pdf = Vec::new();
    pdf.extend_from_slice(b"%PDF-1.4\n");
    let mut offsets = Vec::new();

    // 1 0 obj: Catalog
    offsets.push(pdf.len());
    pdf.extend_from_slice(b"1 0 obj\n<< /Type /Catalog /Pages 2 0 R /Metadata 5 0 R >>\nendobj\n");
    // 2 0 obj: Pages
    offsets.push(pdf.len());
    pdf.extend_from_slice(b"2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n");
    // 3 0 obj: Page
    offsets.push(pdf.len());
    pdf.extend_from_slice(b"3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] >>\nendobj\n");
    // 4 0 obj: Info
    offsets.push(pdf.len());
    pdf.extend_from_slice(
        format!(
            "4 0 obj\n<< /Title (Draft) /Author ({author}) /Creator ({creator}) /Producer (SecretPDF 9.9) /CreationDate (D:20260102030405Z) >>\nendobj\n"
        )
        .as_bytes(),
    );
    // 5 0 obj: XMP Metadata stream
    let xmp = format!(
        "<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?><x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\"><xmp:CreatorTool>{xmp_secret}</xmp:CreatorTool></rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end=\"w\"?>"
    );
    offsets.push(pdf.len());
    pdf.extend_from_slice(
        format!(
            "5 0 obj\n<< /Type /Metadata /Subtype /XML /Length {} >>\nstream\n{xmp}\nendstream\nendobj\n",
            xmp.len()
        )
        .as_bytes(),
    );

    let xref_offset = pdf.len();
    pdf.extend_from_slice(format!("xref\n0 {}\n0000000000 65535 f \n", offsets.len() + 1).as_bytes());
    for off in &offsets {
        pdf.extend_from_slice(format!("{off:010} 00000 n \n").as_bytes());
    }
    pdf.extend_from_slice(
        format!(
            "trailer\n<< /Size {} /Root 1 0 R /Info 4 0 R >>\nstartxref\n{xref_offset}\n%%EOF\n",
            offsets.len() + 1
        )
        .as_bytes(),
    );
    pdf
}

fn sample_docx() -> Vec<u8> {
    let mut out = Vec::new();
    {
        let mut z = ZipWriter::new(Cursor::new(&mut out));
        let opts = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        z.start_file("[Content_Types].xml", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/><Override PartName="/docProps/custom.xml" ContentType="application/vnd.openxmlformats-officedocument.custom-properties+xml"/></Types>"#).unwrap();
        z.start_file("_rels/.rels", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/custom-properties" Target="docProps/custom.xml"/></Relationships>"#).unwrap();
        z.start_file("word/document.xml", opts).unwrap();
        z.write_all(b"<w:document><w:body><w:p><w:r><w:t>Hello DOCX body</w:t></w:r></w:p></w:body></w:document>").unwrap();
        z.start_file("docProps/core.xml", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/"><dc:creator>Alice Hidden</dc:creator><cp:lastModifiedBy>Bob Secret</cp:lastModifiedBy><dc:title>Confidential Plan</dc:title><dcterms:created>2026-03-04T05:06:07Z</dcterms:created></cp:coreProperties>"#).unwrap();
        z.start_file("docProps/app.xml", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"><Application>Microsoft Word 16</Application><Company>Secret Corp</Company></Properties>"#).unwrap();
        z.start_file("docProps/custom.xml", opts).unwrap();
        z.write_all(b"<Properties><property name=\"InternalID\">999</property></Properties>").unwrap();
        z.start_file("docProps/thumbnail.jpeg", opts).unwrap();
        z.write_all(b"\xFF\xD8\xFFfake-thumb").unwrap();
        z.finish().unwrap();
    }
    out
}

fn sample_odt() -> Vec<u8> {
    let mut out = Vec::new();
    {
        let mut z = ZipWriter::new(Cursor::new(&mut out));
        let stored = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
        let deflated = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        z.start_file("mimetype", stored).unwrap();
        z.write_all(b"application/vnd.oasis.opendocument.text").unwrap();
        z.start_file("content.xml", deflated).unwrap();
        z.write_all(b"<office:document-content>ODT Body Text</office:document-content>").unwrap();
        z.start_file("meta.xml", deflated).unwrap();
        z.write_all(br#"<?xml version="1.0"?><office:document-meta xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0"><office:meta><meta:initial-creator>Carol Secret</meta:initial-creator><dc:creator>Carol Secret</dc:creator><meta:generator>LibreOffice/24</meta:generator><dc:date>2026-05-06T07:08:09Z</dc:date></office:meta></office:document-meta>"#).unwrap();
        z.start_file("Thumbnails/thumbnail.png", deflated).unwrap();
        z.write_all(b"\x89PNGfake-thumb").unwrap();
        z.start_file("META-INF/manifest.xml", deflated).unwrap();
        z.write_all(br#"<manifest:manifest><manifest:file-entry manifest:full-path="content.xml"/><manifest:file-entry manifest:full-path="Thumbnails/thumbnail.png"/></manifest:manifest>"#).unwrap();
        z.finish().unwrap();
    }
    out
}

#[test]
fn pdf_metadata_read_strip_and_custom_unicode_write_preserves_original() {
    let t = TestApp::new();
    let orig = sample_pdf("Ivan Petrov", "SecretWriter", "LeakyXmpTool-42");
    t.put("report.pdf", &orig);

    let read = t.app.document_metadata_read(t.at("report.pdf")).unwrap();
    assert_eq!(read.format, "pdf");
    assert_eq!(read.author, "Ivan Petrov");
    assert_eq!(read.title, "Draft");
    assert_eq!(read.date, "2026-01-02 03:04:05");
    assert!(read.software.contains("SecretWriter"));
    assert!(read.has_extra);

    // Strip creates a new clean sibling; original stays untouched; zero leaked metadata bytes in clean copy.
    let clean_name = t.app.document_metadata_strip(t.at("report.pdf"), false).unwrap();
    assert_eq!(clean_name, "report_clean.pdf");
    assert_eq!(t.read("report.pdf").unwrap(), orig);

    let clean_bytes = t.read(&clean_name).unwrap();
    assert!(clean_bytes.starts_with(b"%PDF-1.4"));
    assert!(!String::from_utf8_lossy(&clean_bytes).contains("Ivan Petrov"));
    assert!(!String::from_utf8_lossy(&clean_bytes).contains("SecretWriter"));
    assert!(!String::from_utf8_lossy(&clean_bytes).contains("SecretPDF"));
    assert!(!String::from_utf8_lossy(&clean_bytes).contains("LeakyXmpTool-42"));

    let clean_meta = t.app.document_metadata_read(t.at(&clean_name)).unwrap();
    assert!(clean_meta.author.is_empty());
    assert!(clean_meta.title.is_empty());
    assert!(clean_meta.software.is_empty());
    assert!(clean_meta.date.is_empty());

    // Custom write with Cyrillic/Unicode values.
    let custom_name = t.app.document_metadata_write(
        t.at("report.pdf"),
        "Анна Смирнова".into(),
        "Сводный отчёт за декабрь 2026 года без лишних метаданных".into(),
        "2026-12-13 10:20:30".into(),
        "Берлин, Германия".into(),
        false,
    ).unwrap();
    assert_eq!(custom_name, "report_meta.pdf");

    let custom_bytes = t.read(&custom_name).unwrap();
    assert!(!String::from_utf8_lossy(&custom_bytes).contains("Ivan Petrov"));
    assert!(!String::from_utf8_lossy(&custom_bytes).contains("LeakyXmpTool-42"));

    let custom_meta = t.app.document_metadata_read(t.at(&custom_name)).unwrap();
    assert_eq!(custom_meta.author, "Анна Смирнова");
    assert_eq!(custom_meta.description, "Сводный отчёт за декабрь 2026 года без лишних метаданных");
    assert_eq!(custom_meta.date, "2026-12-13 10:20:30");
    assert_eq!(custom_meta.place, "Берлин, Германия");
    assert!(custom_meta.software.is_empty());
}

#[test]
fn docx_and_odt_metadata_read_strip_and_custom_write() {
    let t = TestApp::new();
    let docx = sample_docx();
    t.put("plan.docx", &docx);

    let read = t.app.document_metadata_read(t.at("plan.docx")).unwrap();
    assert_eq!(read.format, "docx");
    assert_eq!(read.author, "Alice Hidden");
    assert_eq!(read.title, "Confidential Plan");
    assert_eq!(read.software, "Microsoft Word 16");
    assert!(read.has_extra);

    let clean_docx = t.app.document_metadata_strip(t.at("plan.docx"), false).unwrap();
    assert_eq!(clean_docx, "plan_clean.docx");
    assert_eq!(t.read("plan.docx").unwrap(), docx);
    let clean_read = t.app.document_metadata_read(t.at(&clean_docx)).unwrap();
    assert!(clean_read.author.is_empty());
    assert!(clean_read.title.is_empty());
    assert!(clean_read.software.is_empty());
    assert!(!clean_read.has_extra);

    // Verify document content preserved & custom/thumbnail removed.
    let mut zip = ZipArchive::new(Cursor::new(t.read(&clean_docx).unwrap())).unwrap();
    assert!(zip.by_name("word/document.xml").is_ok());
    assert!(zip.by_name("docProps/custom.xml").is_err());
    assert!(zip.by_name("docProps/thumbnail.jpeg").is_err());

    let custom_docx = t.app.document_metadata_write(
        t.at("plan.docx"),
        "Новый автор".into(),
        "Публичная копия".into(),
        "2026-12-01 09:00:00".into(),
        "Москва".into(),
        false,
    ).unwrap();
    let custom_read = t.app.document_metadata_read(t.at(&custom_docx)).unwrap();
    assert_eq!(custom_read.author, "Новый автор");
    assert_eq!(custom_read.description, "Публичная копия");
    assert_eq!(custom_read.date, "2026-12-01T09:00:00Z");
    assert_eq!(custom_read.place, "Москва");
    assert!(custom_read.software.is_empty());

    // ODT test: mimetype must stay first & uncompressed, thumbnail stripped, custom tags written.
    let odt = sample_odt();
    t.put("notes.odt", &odt);
    let odt_read = t.app.document_metadata_read(t.at("notes.odt")).unwrap();
    assert_eq!(odt_read.format, "odt");
    assert_eq!(odt_read.author, "Carol Secret");
    assert!(odt_read.has_extra);

    let clean_odt = t.app.document_metadata_strip(t.at("notes.odt"), false).unwrap();
    let odt_bytes = t.read(&clean_odt).unwrap();
    let mut odt_zip = ZipArchive::new(Cursor::new(odt_bytes)).unwrap();
    {
        let first = odt_zip.by_index(0).unwrap();
        assert_eq!(first.name().unwrap(), "mimetype");
        assert_eq!(first.compression(), CompressionMethod::Stored);
    }
    assert!(odt_zip.by_name("Thumbnails/thumbnail.png").is_err());
    assert!(odt_zip.by_name("content.xml").is_ok());
    let odt_clean_meta = t.app.document_metadata_read(t.at(&clean_odt)).unwrap();
    assert!(odt_clean_meta.author.is_empty());
    assert!(odt_clean_meta.software.is_empty());
    assert!(!odt_clean_meta.has_extra);

    let custom_odt = t.app.document_metadata_write(
        t.at("notes.odt"),
        "Author ODT".into(),
        "Clean ODT copy".into(),
        "2026-12-13".into(),
        "Munich".into(),
        false,
    ).unwrap();
    let odt_custom_meta = t.app.document_metadata_read(t.at(&custom_odt)).unwrap();
    assert_eq!(odt_custom_meta.author, "Author ODT");
    assert_eq!(odt_custom_meta.description, "Clean ODT copy");
    assert_eq!(odt_custom_meta.date, "2026-12-13T00:00:00Z");
    assert_eq!(odt_custom_meta.place, "Munich");
}

/// PDF with FlateDecode-compressed XMP stream and incremental revision must have BOTH
/// `/Info` and compressed XMP fully removed, collapsed to a single revision, with page text preserved.
#[test]
fn pdf_compressed_xmp_and_incremental_revision_are_fully_stripped() {
    use flate2::{write::ZlibEncoder, Compression};

    let xmp_xml = concat!(
        "<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>",
        "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">",
        "<rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">",
        "<rdf:Description xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\">",
        "<dc:creator><rdf:Seq><rdf:li>ExampleAuthor</rdf:li></rdf:Seq></dc:creator>",
        "<xmp:CreatorTool>HiddenCompressor 2.0</xmp:CreatorTool>",
        "</rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end=\"w\"?>"
    );
    let mut enc = ZlibEncoder::new(Vec::new(), Compression::default());
    enc.write_all(xmp_xml.as_bytes()).unwrap();
    let compressed_xmp = enc.finish().unwrap();
    // Confirm the test fixture genuinely hides ExampleAuthor behind FlateDecode.
    assert!(!String::from_utf8_lossy(&compressed_xmp).contains("ExampleAuthor"));

    let mut pdf = Vec::new();
    pdf.extend_from_slice(b"%PDF-1.5\n");
    let mut offsets = Vec::new();
    offsets.push(pdf.len());
    pdf.extend_from_slice(b"1 0 obj\n<< /Type /Catalog /Pages 2 0 R /Metadata 6 0 R >>\nendobj\n");
    offsets.push(pdf.len());
    pdf.extend_from_slice(b"2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n");
    offsets.push(pdf.len());
    pdf.extend_from_slice(b"3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Contents 4 0 R >>\nendobj\n");
    let page_stream = b"BT /F1 12 Tf 10 100 Td (ExampleVisibleBody) Tj ET";
    offsets.push(pdf.len());
    pdf.extend_from_slice(format!("4 0 obj\n<< /Length {} >>\nstream\n", page_stream.len()).as_bytes());
    pdf.extend_from_slice(page_stream);
    pdf.extend_from_slice(b"\nendstream\nendobj\n");
    offsets.push(pdf.len());
    pdf.extend_from_slice(b"5 0 obj\n<< /Author (InfoAuthor) /Title (OldSecretTitle) >>\nendobj\n");
    offsets.push(pdf.len());
    pdf.extend_from_slice(
        format!("6 0 obj\n<< /Type /Metadata /Subtype /XML /Filter /FlateDecode /Length {} >>\nstream\n", compressed_xmp.len()).as_bytes(),
    );
    pdf.extend_from_slice(&compressed_xmp);
    pdf.extend_from_slice(b"\nendstream\nendobj\n");

    let xref1 = pdf.len();
    pdf.extend_from_slice(format!("xref\n0 {}\n0000000000 65535 f \n", offsets.len() + 1).as_bytes());
    for off in &offsets {
        pdf.extend_from_slice(format!("{off:010} 00000 n \n").as_bytes());
    }
    pdf.extend_from_slice(format!("trailer\n<< /Size {} /Root 1 0 R /Info 5 0 R >>\nstartxref\n{xref1}\n%%EOF\n", offsets.len() + 1).as_bytes());

    // Append an incremental update revising /Info (creating a second %%EOF).
    let rev_info_off = pdf.len();
    pdf.extend_from_slice(b"5 0 obj\n<< /Author (RevisedInfoAuthor) /Title (VisibleTitle) >>\nendobj\n");
    let xref2 = pdf.len();
    pdf.extend_from_slice(format!("xref\n5 1\n{rev_info_off:010} 00000 n \ntrailer\n<< /Size 7 /Root 1 0 R /Info 5 0 R /Prev {xref1} >>\nstartxref\n{xref2}\n%%EOF\n").as_bytes());

    let t = TestApp::new();
    t.put("compressed.pdf", &pdf);

    let meta = t.app.document_metadata_read(t.at("compressed.pdf")).unwrap();
    assert_eq!(meta.author, "RevisedInfoAuthor");
    assert!(meta.has_extra, "compressed XMP must be detected");
    assert!(meta.has_incremental_revisions, "multiple %%EOF revisions must be flagged");

    let clean_name = t.app.document_metadata_strip(t.at("compressed.pdf"), false).unwrap();
    let clean = t.read(&clean_name).unwrap();
    let clean_str = String::from_utf8_lossy(&clean);

    // Body text preserved, zero old metadata (neither InfoAuthor, RevisedInfoAuthor, nor ExampleAuthor).
    assert!(clean_str.contains("ExampleVisibleBody"), "page text must be preserved");
    assert!(!clean_str.contains("InfoAuthor"));
    assert!(!clean_str.contains("RevisedInfoAuthor"));
    assert!(!clean_str.contains("ExampleAuthor"));
    assert!(!clean_str.contains("HiddenCompressor"));
    assert!(!clean_str.contains("/Metadata"), "Catalog /Metadata reference must be removed");
    assert!(!clean_str.contains("/Info"), "Trailer /Info reference must be removed");
    assert_eq!(clean_str.matches("%%EOF").count(), 1, "incremental revisions must be collapsed to one");

    // Re-parsing the cleaned PDF must report zero metadata and no incremental revisions.
    let re_read = t.app.document_metadata_read(t.at(&clean_name)).unwrap();
    assert!(re_read.author.is_empty());
    assert!(re_read.title.is_empty());
    assert!(!re_read.has_extra);
    assert!(!re_read.has_incremental_revisions);
}

/// Extended Office privacy cleanup strips reviewer names, initials, dates, and people.xml
/// in DOCX comments and tracked changes, and ODT annotation creators, while preserving document content.
#[test]
fn office_extended_privacy_cleanup_strips_reviewer_identities() {
    use std::io::Read as _;

    // 1. DOCX with comment author, people.xml, and tracked insertion.
    let mut docx = Vec::new();
    {
        let mut z = ZipWriter::new(Cursor::new(&mut docx));
        let opts = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        z.start_file("[Content_Types].xml", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/><Override PartName="/word/comments.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/><Override PartName="/word/people.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.people+xml"/></Types>"#).unwrap();
        z.start_file("word/document.xml", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Main body text</w:t></w:r><w:ins w:id="1" w:author="ExampleReviewer" w:date="2026-01-01T10:00:00Z"><w:r><w:t> added clause</w:t></w:r></w:ins></w:p></w:body></w:document>"#).unwrap();
        z.start_file("word/comments.xml", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:comment w:id="0" w:author="ExampleReviewer" w:initials="ER" w:date="2026-01-01T12:00:00Z"><w:p><w:r><w:t>Please check section 2</w:t></w:r></w:p></w:comment></w:comments>"#).unwrap();
        z.start_file("word/people.xml", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><w15:people xmlns:w15="http://schemas.microsoft.com/office/word/2012/wordml"><w15:person w15:author="ExampleReviewer"/></w15:people>"#).unwrap();
        z.start_file("docProps/core.xml", opts).unwrap();
        z.write_all(br#"<?xml version="1.0"?><cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:creator>ExampleAuthor</dc:creator></cp:coreProperties>"#).unwrap();
        z.finish().unwrap();
    }

    let t = TestApp::new();
    t.put("reviewed.docx", &docx);
    let read = t.app.document_metadata_read(t.at("reviewed.docx")).unwrap();
    assert_eq!(read.author, "ExampleAuthor");
    assert!(read.has_comments_or_revisions);

    // Extended cleanup removes ExampleAuthor, ExampleReviewer, initials, and word/people.xml.
    let ext_name = t.app.document_metadata_strip(t.at("reviewed.docx"), true).unwrap();
    let ext_bytes = t.read(&ext_name).unwrap();
    let mut z = ZipArchive::new(Cursor::new(ext_bytes)).unwrap();
    assert!(z.by_name("word/people.xml").is_err(), "word/people.xml must be dropped in Extended mode");
    let mut comments = String::new();
    z.by_name("word/comments.xml").unwrap().read_to_string(&mut comments).unwrap();
    assert!(!comments.contains("ExampleReviewer"), "comment author leaked: {comments}");
    assert!(!comments.contains("\"ER\""), "comment initials leaked: {comments}");
    assert!(!comments.contains("2026-01-01"), "comment date leaked: {comments}");
    assert!(comments.contains("Please check section 2"), "comment body must be preserved");
    let mut body = String::new();
    z.by_name("word/document.xml").unwrap().read_to_string(&mut body).unwrap();
    assert!(!body.contains("ExampleReviewer"), "tracked-change author leaked: {body}");
    assert!(body.contains("Main body text"));

    // 2. ODT with annotation creator.
    let mut odt = Vec::new();
    {
        let mut z = ZipWriter::new(Cursor::new(&mut odt));
        let stored = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
        let deflated = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
        z.start_file("mimetype", stored).unwrap();
        z.write_all(b"application/vnd.oasis.opendocument.text").unwrap();
        z.start_file("content.xml", deflated).unwrap();
        z.write_all(br#"<?xml version="1.0"?><office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"><office:body><office:annotation><dc:creator>OdtReviewer</dc:creator><dc:date>2026-01-01</dc:date><text:p>Annotation note</text:p></office:annotation><text:p>Keep body</text:p></office:body></office:document-content>"#).unwrap();
        z.start_file("meta.xml", deflated).unwrap();
        z.write_all(br#"<?xml version="1.0"?><office:document-meta xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:dc="http://purl.org/dc/elements/1.1/"><office:meta><dc:creator>OdtAuthor</dc:creator></office:meta></office:document-meta>"#).unwrap();
        z.finish().unwrap();
    }
    t.put("reviewed.odt", &odt);
    let odt_meta = t.app.document_metadata_read(t.at("reviewed.odt")).unwrap();
    assert!(odt_meta.has_comments_or_revisions);

    let odt_ext = t.app.document_metadata_strip(t.at("reviewed.odt"), true).unwrap();
    let mut oz = ZipArchive::new(Cursor::new(t.read(&odt_ext).unwrap())).unwrap();
    let mut content = String::new();
    oz.by_name("content.xml").unwrap().read_to_string(&mut content).unwrap();
    assert!(!content.contains("OdtReviewer"), "ODT annotation creator leaked: {content}");
    assert!(content.contains("Annotation note"));
    assert!(content.contains("Keep body"));
}

/// Isolated `--metadata` worker process end-to-end verification.
#[test]
fn isolated_metadata_worker_round_trip() {
    let worker = paranoic_tests::core_binary("PARANOIC_PDF_WORKER", "paranoic-pdf-worker");
    if !worker.is_file() {
        eprintln!("skipping isolated_metadata_worker_round_trip: build paranoic-pdf-worker first");
        return;
    }
    let pdf = sample_pdf("WorkerAuthor", "WorkerTool", "WorkerXmpSecret");
    let meta = paranoic_documents::metadata_isolated::inspect_isolated("sample.pdf", &pdf, &worker, None).unwrap();
    assert_eq!(meta.author, "WorkerAuthor");
    assert!(meta.has_extra);

    let stripped = paranoic_documents::metadata_isolated::strip_isolated(
        "sample.pdf",
        &pdf,
        paranoic_documents::MetadataStripMode::Extended,
        &worker,
        None,
    )
    .unwrap();
    assert!(!String::from_utf8_lossy(&stripped).contains("WorkerAuthor"));
    assert!(!String::from_utf8_lossy(&stripped).contains("WorkerXmpSecret"));

    let custom = paranoic_documents::CustomMetadata {
        author: "Public Name".into(),
        description: "Summary".into(),
        date: "2026-12-14".into(),
        place: "Berlin".into(),
    };
    let replaced = paranoic_documents::metadata_isolated::replace_isolated(
        "sample.pdf",
        &pdf,
        &custom,
        paranoic_documents::MetadataStripMode::Standard,
        &worker,
        None,
    )
    .unwrap();
    let re = paranoic_documents::metadata_isolated::inspect_isolated("sample.pdf", &replaced, &worker, None).unwrap();
    assert_eq!(re.author, "Public Name");
    assert_eq!(re.place, "Berlin");
    assert!(re.software.is_empty());
}

/// Unified DocumentResourceBudget ceiling/concurrency and 7z CodecMemory policy.
#[test]
fn document_resource_budget_and_sevenz_unknown_codec_policy() {
    use paranoic_core::ErrorCode;
    use paranoic_documents::budget::{ram_ceiling_bytes, DocumentOpKind, DocumentResourceBudget};
    use std::time::Duration;

    // 1. RAM calibration tiers match the specification.
    assert_eq!(ram_ceiling_bytes(4096), 128 << 20);
    assert_eq!(ram_ceiling_bytes(8192), 256 << 20);
    assert_eq!(ram_ceiling_bytes(16384), 512 << 20);

    // 2. Budget enforces single-op ceiling, blocks concurrent overflow with Busy, and releases on drop.
    let budget: &'static DocumentResourceBudget = Box::leak(Box::new(DocumentResourceBudget::with_limit(64 << 20)));
    let too_big = budget.acquire_timeout(DocumentOpKind::Pdf, 80 << 20, Duration::from_millis(20));
    assert_eq!(too_big.err().map(|e| e.code), Some(ErrorCode::LimitExceeded));

    let lease1 = budget.acquire_timeout(DocumentOpKind::Office, 40 << 20, Duration::from_millis(20)).unwrap();
    assert_eq!(budget.snapshot(), (40 << 20, 64 << 20, 1));
    let busy = budget.acquire_timeout(DocumentOpKind::Archive, 32 << 20, Duration::from_millis(30));
    assert_eq!(busy.err().map(|e| e.code), Some(ErrorCode::Busy));
    drop(lease1);
    assert_eq!(budget.snapshot(), (0, 64 << 20, 0));
    let lease2 = budget.acquire_timeout(DocumentOpKind::Archive, 32 << 20, Duration::from_millis(20)).unwrap();
    assert_eq!(budget.snapshot(), (32 << 20, 64 << 20, 1));
    drop(lease2);
}
