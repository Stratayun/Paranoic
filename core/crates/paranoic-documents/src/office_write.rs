//! DOCX, ODT and XLSX files written by the app, and their editing.
//!
//! The editor works with text: Markdown for documents, tab-separated rows for a table.
//! Writing is deterministic (no dates, no author, no compression), so a file can be edited
//! only when this module reproduces it byte for byte from its own text: a document made in
//! Word or LibreOffice never passes and stays read-only instead of losing its formatting.
use std::io::{Cursor, Write};
use zeroize::Zeroizing;
use crate::office::{open_office, Block, OfficeKind, OfficeLimits, OfficeView, Run};
use crate::{CoreError, ErrorCode, Result};

const HEADINGS: usize = 6;

/// The kinds this module writes, by file extension.
pub fn writable_office_kind(name: &str) -> Option<OfficeKind> {
    match name.rsplit_once('.')?.1.to_ascii_lowercase().as_str() {
        "docx" => Some(OfficeKind::Docx),
        "odt" => Some(OfficeKind::Odt),
        "xlsx" => Some(OfficeKind::Xlsx),
        _ => None,
    }
}

/// A new package with `text`. Read back before it is returned, under the limits of the phone:
/// what the app could not open or edit again is refused here, not after saving.
pub fn write_office(kind: OfficeKind, text: &str) -> Result<Zeroizing<Vec<u8>>> {
    let text = clean(text);
    let bytes = package(kind, &text)?;
    let view = open_office(Cursor::new(&bytes[..]), OfficeLimits::phone(), || Ok(()))?;
    if office_text(kind, &bytes, &view)?.is_none() {
        return Err(CoreError::new(ErrorCode::LimitExceeded, "document is too large to be edited again"));
    }
    Ok(bytes)
}

/// Cheap check before parsing: a package of this module starts with the same bytes.
pub fn may_be_own_office(kind: OfficeKind, bytes: &[u8]) -> bool {
    package(kind, "").is_ok_and(|empty| {
        let head = first_entry(&empty);
        head > 0 && bytes.len() > head && bytes[..head] == empty[..head]
    })
}

/// The editable text of `bytes` (parsed as `view`), or None when it is not a file of this module.
pub fn office_text(kind: OfficeKind, bytes: &[u8], view: &OfficeView) -> Result<Option<Zeroizing<String>>> {
    let text = match view {
        OfficeView::Word(word) if !word.truncated => markdown(&word.blocks),
        OfficeView::Workbook(book) if !book.truncated && book.sheets.len() <= 1 =>
            Some(rows_text(book.sheets.first().map_or(&[][..], |sheet| &sheet.rows))),
        _ => None,
    };
    let Some(text) = text else { return Ok(None); };
    Ok((package(kind, &text)?[..] == *bytes).then_some(text))
}

/// Only what XML can carry; line ends as `\n`.
fn clean(text: &str) -> Zeroizing<String> {
    Zeroizing::new(text.chars().filter(|c| matches!(c, '\n' | '\t') || (*c >= ' ' && !matches!(c, '\u{7f}'..='\u{9f}' | '\u{fffe}' | '\u{ffff}'))).collect())
}

fn package(kind: OfficeKind, text: &str) -> Result<Zeroizing<Vec<u8>>> {
    let part = |s: &str| Zeroizing::new(s.to_owned());
    match kind {
        OfficeKind::Docx => zip(&[
            ("[Content_Types].xml", part(DOCX_TYPES)), ("_rels/.rels", part(DOCX_RELS)),
            ("word/_rels/document.xml.rels", part(DOCX_DOCUMENT_RELS)), ("word/styles.xml", part(DOCX_STYLES)),
            ("word/numbering.xml", part(DOCX_NUMBERING)), ("word/document.xml", docx(&parse(text)))]),
        OfficeKind::Odt => zip(&[
            ("mimetype", part("application/vnd.oasis.opendocument.text")), ("META-INF/manifest.xml", part(ODT_MANIFEST)),
            ("styles.xml", part(ODT_STYLES)), ("content.xml", odt(&parse(text)))]),
        OfficeKind::Xlsx => zip(&[
            ("[Content_Types].xml", part(XLSX_TYPES)), ("_rels/.rels", part(XLSX_RELS)),
            ("xl/workbook.xml", part(XLSX_WORKBOOK)), ("xl/_rels/workbook.xml.rels", part(XLSX_WORKBOOK_RELS)),
            ("xl/styles.xml", part(XLSX_STYLES)), ("xl/worksheets/sheet1.xml", sheet(text)?)]),
        OfficeKind::Ods => Err(CoreError::new(ErrorCode::Unsupported, "this format is not written")),
    }
}

/// Stored entries with a fixed date: the same text always gives the same bytes.
fn zip(parts: &[(&str, Zeroizing<String>)]) -> Result<Zeroizing<Vec<u8>>> {
    let failed = || CoreError::new(ErrorCode::InvalidInput, "document package could not be written");
    let size = parts.iter().map(|(name, body)| 2 * name.len() + body.len() + 128).sum::<usize>() + 64;
    // Allocated once, so no copy of the text is left behind by a growing buffer.
    let mut writer = zip::ZipWriter::new(Cursor::new(Vec::with_capacity(size)));
    let options = zip::write::SimpleFileOptions::default()
        .compression_method(zip::CompressionMethod::Stored).last_modified_time(zip::DateTime::default());
    for (name, body) in parts {
        writer.start_file(*name, options).map_err(|_| failed())?;
        writer.write_all(body.as_bytes()).map_err(CoreError::io)?;
    }
    Ok(Zeroizing::new(writer.finish().map_err(|_| failed())?.into_inner()))
}

/// Length of the first local entry (header, name, body).
fn first_entry(zip: &[u8]) -> usize {
    let word = |at: usize| zip.get(at..at + 2).map_or(0, |b| usize::from(u16::from_le_bytes([b[0], b[1]])));
    let size = zip.get(18..22).map_or(0, |b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]) as usize);
    30 + word(26) + word(28) + size
}

// ---------------- Markdown ----------------

/// One line of the text is one paragraph; lines that start with `|` make a table.
fn parse(text: &str) -> Vec<Block> {
    let lines: Vec<&str> = text.split('\n').collect();
    let mut blocks = Vec::new();
    let plain = |style: Option<&str>, heading, list, runs| Block::Paragraph { style: style.map(str::to_owned), heading, list, runs };
    let literal = |s: &str| if s.is_empty() { Vec::new() } else { vec![Run { text: s.to_owned(), ..Run::default() }] };
    let mut at = 0;
    while at < lines.len() {
        let line = lines[at];
        at += 1;
        if fence(line) {
            match lines[at..].iter().position(|l| fence(l)) {
                Some(end) if end > 0 => {
                    for code in &lines[at..at + end] { blocks.push(plain(Some("Code"), None, false, literal(code))); }
                    at += end + 1;
                }
                // An empty block stays as typed, both lines of it.
                Some(_) => { blocks.push(plain(None, None, false, literal(line))); blocks.push(plain(None, None, false, literal(lines[at]))); at += 1; }
                None => blocks.push(plain(None, None, false, literal(line))),
            }
        } else if let Some(first) = cells(line) {
            let mut rows = vec![first];
            while let Some(row) = lines.get(at).and_then(|l| cells(l)) {
                at += 1;
                let separator = rows.len() == 1 && row.iter().all(|c| c.contains('-') && c.chars().all(|c| matches!(c, '-' | ':')));
                if !separator { rows.push(row); } else if let Some(third) = lines.get(at).and_then(|l| cells(l)) { at += 1; rows.push(third); } else { break; }
            }
            let width = rows.iter().map(Vec::len).max().unwrap_or(0);
            for row in &mut rows { row.resize(width, String::new()); }
            blocks.push(Block::Table { rows });
            // Word wants a paragraph after a table.
            if at == lines.len() { blocks.push(plain(None, None, false, Vec::new())); }
        } else if let Some((level, rest)) = heading(line) {
            blocks.push(plain(None, Some(level), false, inline(rest)));
        } else if let Some((mark, rest)) = check(line) {
            blocks.push(plain(None, None, false, merged([literal(mark), inline(rest)].concat())));
        } else if let Some(rest) = line.strip_prefix("- ").or_else(|| line.strip_prefix("* ")) {
            blocks.push(plain(None, None, true, inline(rest)));
        } else if let Some(rest) = line.strip_prefix("> ") {
            blocks.push(plain(Some("Quote"), None, false, inline(rest)));
        } else if matches!(line.trim(), "---" | "***") {
            blocks.push(plain(Some("Divider"), None, false, Vec::new()));
        } else {
            blocks.push(plain(None, None, false, inline(line)));
        }
    }
    blocks
}
fn fence(line: &str) -> bool { line.trim_start().starts_with("```") }
fn heading(line: &str) -> Option<(u8, &str)> {
    let level = line.bytes().take_while(|b| *b == b'#').count();
    if level == 0 || level > HEADINGS { return None; }
    line[level..].strip_prefix(' ').map(|rest| (level as u8, rest))
}
fn check(line: &str) -> Option<(&'static str, &str)> {
    let rest = line.strip_prefix("- ").or_else(|| line.strip_prefix("* "))?;
    rest.strip_prefix("[ ] ").map(|r| ("☐ ", r)).or_else(|| rest.strip_prefix("[x] ").map(|r| ("☑ ", r)))
}
/// Cells of `| a | b |`; `\|` is a bar inside a cell.
fn cells(line: &str) -> Option<Vec<String>> {
    let body = line.trim().strip_prefix('|')?;
    let (mut row, mut cell) = (Vec::new(), String::new());
    let mut chars = body.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '\\' if chars.peek() == Some(&'|') => { chars.next(); cell.push('|'); }
            '|' => { row.push(cell.trim().to_owned()); cell = String::new(); }
            c => cell.push(c),
        }
    }
    if !cell.trim().is_empty() { row.push(cell.trim().to_owned()); }
    (!row.is_empty()).then_some(row)
}
/// `*italic*`, `**bold**`, `***both***`; anything else stays as typed.
fn inline(text: &str) -> Vec<Run> {
    let mut runs: Vec<Run> = Vec::new();
    let mut rest = text;
    while let Some(start) = rest.find('*') {
        runs.push(Run { text: rest[..start].to_owned(), ..Run::default() });
        rest = &rest[start..];
        let stars = rest.bytes().take_while(|b| *b == b'*').count();
        let body = &rest[stars..];
        let end = body.find('*').filter(|end| stars <= 3 && body[*end..].bytes().take_while(|b| *b == b'*').count() >= stars
            && body[..*end].trim() == &body[..*end]);
        match end {
            Some(end) if end > 0 => {
                runs.push(Run { text: body[..end].to_owned(), bold: stars > 1, italic: stars != 2, underline: false });
                rest = &body[end + stars..];
            }
            _ => { runs.push(Run { text: rest[..stars].to_owned(), ..Run::default() }); rest = body; }
        }
    }
    runs.push(Run { text: rest.to_owned(), ..Run::default() });
    merged(runs)
}
fn merged(runs: Vec<Run>) -> Vec<Run> {
    let mut out: Vec<Run> = Vec::new();
    for run in runs {
        if run.text.is_empty() { continue; }
        match out.last_mut() {
            Some(last) if (last.bold, last.italic) == (run.bold, run.italic) => last.text.push_str(&run.text),
            _ => out.push(run),
        }
    }
    out
}

/// The text of parsed blocks; None for what the text cannot carry.
fn markdown(blocks: &[Block]) -> Option<Zeroizing<String>> {
    let mut lines: Vec<Zeroizing<String>> = Vec::new();
    let mut code = false;
    for block in blocks {
        let is_code = matches!(block, Block::Paragraph { style: Some(s), .. } if s == "Code");
        if is_code != code { lines.push(Zeroizing::new("```".into())); code = is_code; }
        match block {
            Block::Image { .. } => return None,
            Block::Table { rows } => {
                for (index, row) in rows.iter().enumerate() {
                    lines.push(Zeroizing::new(format!("|{}", row.iter().map(|c| format!(" {} |", c.replace('|', "\\|"))).collect::<String>())));
                    if index == 0 { lines.push(Zeroizing::new(format!("|{}", " --- |".repeat(row.len())))); }
                }
            }
            Block::Paragraph { style, heading, list, runs } => {
                let mut line = Zeroizing::new(match (style.as_deref(), heading) {
                    (_, Some(level)) => format!("{} ", "#".repeat(usize::from(*level))),
                    (Some("Quote"), _) => "> ".into(),
                    (Some("Divider"), _) => "---".into(),
                    _ if *list => "- ".into(),
                    _ => String::new(),
                });
                let open = line.is_empty() && !is_code;
                for (index, run) in runs.iter().enumerate() {
                    let marks = "*".repeat(usize::from(run.bold) * 2 + usize::from(run.italic));
                    let mut text = run.text.as_str();
                    if index == 0 && open && marks.is_empty() {
                        for (mark, typed) in [("☐ ", "- [ ] "), ("☑ ", "- [x] ")] {
                            if let Some(rest) = text.strip_prefix(mark) { line.push_str(typed); text = rest; break; }
                        }
                    }
                    line.push_str(&marks); line.push_str(text); line.push_str(&marks);
                }
                lines.push(line);
            }
        }
    }
    if code { lines.push(Zeroizing::new("```".into())); }
    let mut text = Zeroizing::new(String::with_capacity(lines.iter().map(|l| l.len() + 1).sum()));
    for (index, line) in lines.iter().enumerate() { if index > 0 { text.push('\n'); } text.push_str(line); }
    Some(text)
}

/// Rows as lines, cells split by tabs, without empty tails.
fn rows_text(rows: &[Vec<String>]) -> Zeroizing<String> {
    let mut text = Zeroizing::new(String::new());
    for (index, row) in rows.iter().enumerate() {
        if index > 0 { text.push('\n'); }
        let used = row.iter().rposition(|c| !c.is_empty()).map_or(0, |last| last + 1);
        for (column, cell) in row[..used].iter().enumerate() { if column > 0 { text.push('\t'); } text.push_str(cell); }
    }
    text
}

// ---------------- parts ----------------

fn escape(out: &mut String, text: &str) {
    for c in text.chars() {
        match c { '&' => out.push_str("&amp;"), '<' => out.push_str("&lt;"), '>' => out.push_str("&gt;"), c => out.push(c) }
    }
}

fn docx(blocks: &[Block]) -> Zeroizing<String> {
    let mut x = Zeroizing::new(String::from(concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
        r#"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>"#)));
    fn text(x: &mut String, value: &str) {
        for (index, part) in value.split('\t').enumerate() {
            if index > 0 { x.push_str("<w:tab/>"); }
            if !part.is_empty() { x.push_str(r#"<w:t xml:space="preserve">"#); escape(x, part); x.push_str("</w:t>"); }
        }
    }
    for block in blocks {
        match block {
            Block::Paragraph { style, heading, list, runs } => {
                x.push_str("<w:p>");
                if let Some(level) = heading { x.push_str(&format!(r#"<w:pPr><w:pStyle w:val="Heading{level}"/></w:pPr>"#)); }
                else if let Some(style) = style { x.push_str(&format!(r#"<w:pPr><w:pStyle w:val="{style}"/></w:pPr>"#)); }
                else if *list { x.push_str(r#"<w:pPr><w:pStyle w:val="ListParagraph"/><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr>"#); }
                for run in runs {
                    x.push_str("<w:r>");
                    if run.bold || run.italic {
                        x.push_str("<w:rPr>");
                        if run.bold { x.push_str("<w:b/>"); }
                        if run.italic { x.push_str("<w:i/>"); }
                        x.push_str("</w:rPr>");
                    }
                    text(&mut x, &run.text);
                    x.push_str("</w:r>");
                }
                x.push_str("</w:p>");
            }
            Block::Table { rows } => {
                let columns = rows.first().map_or(1, Vec::len).max(1);
                let width = 9638 / columns;
                x.push_str(r#"<w:tbl><w:tblPr><w:tblStyle w:val="TableGrid"/><w:tblW w:w="0" w:type="auto"/></w:tblPr><w:tblGrid>"#);
                for _ in 0..columns { x.push_str(&format!(r#"<w:gridCol w:w="{width}"/>"#)); }
                x.push_str("</w:tblGrid>");
                for row in rows {
                    x.push_str("<w:tr>");
                    for cell in row {
                        x.push_str(&format!(r#"<w:tc><w:tcPr><w:tcW w:w="{width}" w:type="dxa"/></w:tcPr><w:p>"#));
                        if !cell.is_empty() { x.push_str("<w:r>"); text(&mut x, cell); x.push_str("</w:r>"); }
                        x.push_str("</w:p></w:tc>");
                    }
                    x.push_str("</w:tr>");
                }
                x.push_str("</w:tbl>");
            }
            Block::Image { .. } => {}
        }
    }
    x.push_str(concat!(r#"<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>"#,
        r#"<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="709" w:footer="709" w:gutter="0"/>"#,
        "</w:sectPr></w:body></w:document>"));
    x
}

fn odt(blocks: &[Block]) -> Zeroizing<String> {
    /// A space next to an edge or another space is collapsed by readers unless it is an element.
    fn text(x: &mut String, value: &str, before: Option<char>, after: Option<char>) {
        let mut previous = before;
        let mut chars = value.chars().peekable();
        while let Some(c) = chars.next() {
            let next = chars.peek().copied().or(after);
            match c {
                '\t' => x.push_str("<text:tab/>"),
                ' ' if previous.is_none_or(|p| p == ' ' || p == '\t') || next.is_none_or(|n| n == ' ' || n == '\t') => x.push_str("<text:s/>"),
                c => escape(x, c.encode_utf8(&mut [0; 4])),
            }
            previous = Some(c);
        }
    }
    let mut x = Zeroizing::new(String::from(concat!(r#"<?xml version="1.0" encoding="UTF-8"?>"#, "\n",
        r#"<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" "#,
        r#"xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" "#,
        r#"xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" "#,
        r#"office:version="1.3"><office:automatic-styles>"#,
        r#"<style:style style:name="T1" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>"#,
        r#"<style:style style:name="T2" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>"#,
        r#"<style:style style:name="T3" style:family="text"><style:text-properties fo:font-style="italic" fo:font-weight="bold"/></style:style>"#,
        r#"<style:style style:name="Grid" style:family="table"><style:table-properties table:border-model="collapsing"/></style:style>"#,
        r#"<style:style style:name="Cell" style:family="table-cell"><style:table-cell-properties fo:padding="0.1cm" fo:border="0.5pt solid #808080"/></style:style>"#,
        r#"</office:automatic-styles><office:body><office:text>"#)));
    let mut in_list = false;
    let mut tables = 0;
    for block in blocks {
        let is_list = matches!(block, Block::Paragraph { list: true, .. });
        if is_list != in_list { x.push_str(if is_list { r#"<text:list text:style-name="Bullets">"# } else { "</text:list>" }); in_list = is_list; }
        match block {
            Block::Paragraph { style, heading, list, runs } => {
                let close = if let Some(level) = heading {
                    x.push_str(&format!(r#"<text:h text:style-name="Heading_20_{level}" text:outline-level="{level}">"#)); "</text:h>"
                } else if *list { x.push_str(r#"<text:list-item><text:p text:style-name="Standard">"#); "</text:p></text:list-item>" }
                else { x.push_str(&format!(r#"<text:p text:style-name="{}">"#, style.as_deref().unwrap_or("Standard"))); "</text:p>" };
                for (index, run) in runs.iter().enumerate() {
                    let before = index.checked_sub(1).and_then(|i| runs[i].text.chars().last());
                    let after = runs.get(index + 1).and_then(|r| r.text.chars().next());
                    let mark = usize::from(run.bold) * 2 + usize::from(run.italic);
                    if mark > 0 { x.push_str(&format!(r#"<text:span text:style-name="T{mark}">"#)); }
                    text(&mut x, &run.text, before, after);
                    if mark > 0 { x.push_str("</text:span>"); }
                }
                x.push_str(close);
            }
            Block::Table { rows } => {
                tables += 1;
                let columns = rows.first().map_or(1, Vec::len).max(1);
                x.push_str(&format!(r#"<table:table table:name="Table{tables}" table:style-name="Grid"><table:table-column table:number-columns-repeated="{columns}"/>"#));
                for row in rows {
                    x.push_str("<table:table-row>");
                    for cell in row {
                        x.push_str(r#"<table:table-cell table:style-name="Cell" office:value-type="string"><text:p text:style-name="Standard">"#);
                        text(&mut x, cell, None, None);
                        x.push_str("</text:p></table:table-cell>");
                    }
                    x.push_str("</table:table-row>");
                }
                x.push_str("</table:table>");
            }
            Block::Image { .. } => {}
        }
    }
    if in_list { x.push_str("</text:list>"); }
    x.push_str("</office:text></office:body></office:document-content>");
    x
}

/// Cells are text, except plain numbers. A formula typed as text stays text: nothing here evaluates it.
fn sheet(text: &str) -> Result<Zeroizing<String>> {
    let limits = OfficeLimits::phone();
    let mut x = Zeroizing::new(String::from(concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
        r#"<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetFormatPr defaultColWidth="16" defaultRowHeight="15"/><sheetData>"#)));
    for (row, line) in text.trim_end_matches(['\n', '\t']).split('\n').enumerate() {
        if row >= limits.rows { return Err(too_large()); }
        let mut opened = false;
        for (column, value) in line.split('\t').enumerate() {
            if value.is_empty() { continue; }
            if column >= limits.columns || value.len() > limits.cell_chars { return Err(too_large()); }
            if !opened { x.push_str(&format!(r#"<row r="{}">"#, row + 1)); opened = true; }
            let at = format!("{}{}", column_name(column), row + 1);
            if is_number(value) { x.push_str(&format!(r#"<c r="{at}"><v>{value}</v></c>"#)); } else {
                x.push_str(&format!(r#"<c r="{at}" t="inlineStr"><is><t xml:space="preserve">"#));
                escape(&mut x, value);
                x.push_str("</t></is></c>");
            }
        }
        if opened { x.push_str("</row>"); }
    }
    x.push_str("</sheetData></worksheet>");
    Ok(x)
}
/// A number that is shown again exactly as typed: "007", "1e5" and card numbers stay text.
fn is_number(value: &str) -> bool {
    value.bytes().all(|b| b.is_ascii_digit() || matches!(b, b'-' | b'.')) && value.bytes().filter(u8::is_ascii_digit).count() <= 15
        && value.parse::<f64>().is_ok_and(|n| if n.fract() == 0.0 { (n as i64).to_string() == value } else { n.to_string() == value })
}
fn column_name(mut index: usize) -> String {
    let mut name = String::new();
    loop {
        name.insert(0, char::from(b'A' + (index % 26) as u8));
        if index < 26 { return name; }
        index = index / 26 - 1;
    }
}
fn too_large() -> CoreError { CoreError::new(ErrorCode::LimitExceeded, "table exceeds the editable size") }

const DOCX_TYPES: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">"#,
    r#"<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>"#,
    r#"<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>"#,
    r#"<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>"#,
    r#"<Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/></Types>"#);
const DOCX_RELS: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#,
    r#"<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"#);
const DOCX_DOCUMENT_RELS: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#,
    r#"<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>"#,
    r#"<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/></Relationships>"#);
const DOCX_NUMBERING: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:abstractNum w:abstractNumId="0"><w:multiLevelType w:val="hybridMultilevel"/>"#,
    r#"<w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/><w:lvlText w:val="•"/><w:lvlJc w:val="left"/><w:pPr><w:ind w:left="720" w:hanging="360"/></w:pPr></w:lvl>"#,
    r#"</w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num></w:numbering>"#);
macro_rules! docx_heading { ($n:literal, $level:literal, $size:literal) => { concat!(
    r#"<w:style w:type="paragraph" w:styleId="Heading"#, $n, r#""><w:name w:val="heading "#, $n, r#""/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>"#,
    r#"<w:pPr><w:keepNext/><w:spacing w:before="240" w:after="80"/><w:outlineLvl w:val=""#, $level, r#""/></w:pPr><w:rPr><w:b/><w:sz w:val=""#, $size, r#""/></w:rPr></w:style>"#) } }
const DOCX_STYLES: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:docDefaults><w:rPrDefault><w:rPr>"#,
    r#"<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/><w:sz w:val="22"/></w:rPr></w:rPrDefault>"#,
    r#"<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="264" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>"#,
    r#"<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>"#,
    docx_heading!("1", "0", "36"), docx_heading!("2", "1", "30"), docx_heading!("3", "2", "26"),
    docx_heading!("4", "3", "24"), docx_heading!("5", "4", "22"), docx_heading!("6", "5", "22"),
    r#"<w:style w:type="paragraph" w:styleId="ListParagraph"><w:name w:val="List Paragraph"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:contextualSpacing/></w:pPr></w:style>"#,
    r#"<w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/><w:qFormat/><w:pPr><w:ind w:left="567"/></w:pPr><w:rPr><w:i/><w:color w:val="595959"/></w:rPr></w:style>"#,
    r#"<w:style w:type="paragraph" w:customStyle="1" w:styleId="Code"><w:name w:val="Code"/><w:basedOn w:val="Normal"/><w:pPr><w:shd w:val="clear" w:color="auto" w:fill="F2F2F2"/><w:spacing w:after="0"/></w:pPr>"#,
    r#"<w:rPr><w:rFonts w:ascii="Courier New" w:hAnsi="Courier New" w:cs="Courier New"/><w:sz w:val="20"/></w:rPr></w:style>"#,
    r#"<w:style w:type="paragraph" w:customStyle="1" w:styleId="Divider"><w:name w:val="Divider"/><w:basedOn w:val="Normal"/><w:pPr><w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="808080"/></w:pBdr></w:pPr></w:style>"#,
    r#"<w:style w:type="table" w:styleId="TableGrid"><w:name w:val="Table Grid"/><w:tblPr><w:tblBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="808080"/>"#,
    r#"<w:left w:val="single" w:sz="4" w:space="0" w:color="808080"/><w:bottom w:val="single" w:sz="4" w:space="0" w:color="808080"/><w:right w:val="single" w:sz="4" w:space="0" w:color="808080"/>"#,
    r#"<w:insideH w:val="single" w:sz="4" w:space="0" w:color="808080"/><w:insideV w:val="single" w:sz="4" w:space="0" w:color="808080"/></w:tblBorders>"#,
    r#"<w:tblCellMar><w:left w:w="108" w:type="dxa"/><w:right w:w="108" w:type="dxa"/></w:tblCellMar></w:tblPr></w:style></w:styles>"#);

const ODT_MANIFEST: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8"?>"#, "\n",
    r#"<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.3">"#,
    r#"<manifest:file-entry manifest:full-path="/" manifest:version="1.3" manifest:media-type="application/vnd.oasis.opendocument.text"/>"#,
    r#"<manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/><manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/></manifest:manifest>"#);
macro_rules! odt_heading { ($n:literal, $size:literal) => { concat!(
    r#"<style:style style:name="Heading_20_"#, $n, r#"" style:display-name="Heading "#, $n, r#"" style:family="paragraph" style:parent-style-name="Standard" style:next-style-name="Standard" "#,
    r#"style:default-outline-level=""#, $n, r#""><style:paragraph-properties fo:margin-top="0.42cm" fo:margin-bottom="0.14cm" fo:keep-with-next="always"/><style:text-properties fo:font-size=""#, $size,
    r#"" fo:font-weight="bold"/></style:style>"#) } }
const ODT_STYLES: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8"?>"#, "\n",
    r#"<office:document-styles xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" "#,
    r#"xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" "#,
    r#"office:version="1.3"><office:styles>"#,
    r#"<style:style style:name="Standard" style:family="paragraph"><style:paragraph-properties fo:margin-bottom="0.21cm" fo:line-height="110%"/><style:text-properties fo:font-family="Calibri" fo:font-size="11pt"/></style:style>"#,
    odt_heading!("1", "18pt"), odt_heading!("2", "15pt"), odt_heading!("3", "13pt"), odt_heading!("4", "12pt"), odt_heading!("5", "11pt"), odt_heading!("6", "11pt"),
    r##"<style:style style:name="Quote" style:family="paragraph" style:parent-style-name="Standard"><style:paragraph-properties fo:margin-left="1cm"/><style:text-properties fo:font-style="italic" fo:color="#595959"/></style:style>"##,
    r##"<style:style style:name="Code" style:family="paragraph" style:parent-style-name="Standard"><style:paragraph-properties fo:margin-bottom="0cm" fo:background-color="#f2f2f2"/><style:text-properties fo:font-family="'Courier New'" fo:font-size="10pt"/></style:style>"##,
    r##"<style:style style:name="Divider" style:family="paragraph" style:parent-style-name="Standard"><style:paragraph-properties fo:border-bottom="0.5pt solid #808080"/></style:style>"##,
    r#"<text:list-style style:name="Bullets"><text:list-level-style-bullet text:level="1" text:bullet-char="•"><style:list-level-properties text:list-level-position-and-space-mode="label-alignment">"#,
    r#"<style:list-level-label-alignment text:label-followed-by="listtab" text:list-tab-stop-position="1.27cm" fo:text-indent="-0.635cm" fo:margin-left="1.27cm"/></style:list-level-properties></text:list-level-style-bullet></text:list-style>"#,
    r#"</office:styles><office:automatic-styles><style:page-layout style:name="Page"><style:page-layout-properties fo:page-width="21cm" fo:page-height="29.7cm" fo:margin="2cm"/></style:page-layout></office:automatic-styles>"#,
    r#"<office:master-styles><style:master-page style:name="Standard" style:page-layout-name="Page"/></office:master-styles></office:document-styles>"#);

const XLSX_TYPES: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">"#,
    r#"<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>"#,
    r#"<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>"#,
    r#"<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>"#,
    r#"<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>"#);
const XLSX_RELS: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#,
    r#"<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#);
const XLSX_WORKBOOK: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">"#,
    r#"<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>"#);
const XLSX_WORKBOOK_RELS: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#,
    r#"<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>"#,
    r#"<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>"#);
const XLSX_STYLES: &str = concat!(r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#, "\n",
    r#"<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>"#,
    r#"<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"#,
    r#"<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs></styleSheet>"#);
