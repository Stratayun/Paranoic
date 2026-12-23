//! Text and emphasis from local EPUB reading order or FictionBook XML.
//! All resources stay in the validated package. HTML is never executed.
use super::*;

pub(super) fn open_fb2(input: impl Read, limits: OfficeLimits, check: &mut impl FnMut() -> Result<()>) -> Result<WordView> {
    let text = crate::TextDocument::open(input, limits.part_bytes.min(limits.file_bytes) as usize, &mut *check)?;
    let mut view = WordView::default();
    let mut remaining = limits.text_chars;
    read_body(text.text().as_bytes(), b"FictionBook", limits, &mut view, &mut remaining, &mut |_| Ok(None), check)?;
    Ok(view)
}

pub(super) fn open_epub(package: &Package, check: &mut impl FnMut() -> Result<()>) -> Result<WordView> {
    if let Some(encryption) = package.parts.get("META-INF/encryption.xml") {
        let mut xml = Xml::new(encryption, 64, package.limits.xml_events)?;
        while let Some(event) = xml.next()? {
            if let Event::Start(e) | Event::Empty(e) = event {
                if e.local_name().as_ref() == b"EncryptionMethod" && !matches!(attr(&e, b"Algorithm")?.as_deref(),
                    Some("http://www.idpf.org/2008/embedding" | "http://ns.adobe.com/pdf/enc#RC")) {
                    return Err(CoreError::new(ErrorCode::Unsupported, "encrypted EPUB resources are not supported"));
                }
            }
        }
    }
    let limits = package.limits;
    let mut container = Xml::new(package.part("META-INF/container.xml")?, limits.xml_depth, limits.xml_events)?;
    let mut rootfile = None;
    while let Some(event) = container.next()? {
        if let Event::Start(e) | Event::Empty(e) = event {
            if e.local_name().as_ref() == b"rootfile" && rootfile.is_none() {
                rootfile = attr(&e, b"full-path")?.map(Cow::into_owned);
            }
        }
    }
    let rootfile = internal_path("", &rootfile.ok_or_else(invalid)?)?;
    let mut opf = Xml::new(package.part(&rootfile)?, limits.xml_depth, limits.xml_events)?;
    let mut manifest = BTreeMap::new();
    let mut spine = Vec::new();
    let mut section = Vec::new();
    while let Some(event) = opf.next()? {
        if opf.tick() { check()?; }
        match &event {
            Event::Start(e) => {
                read_package_item(e, section.last().copied(), package, &mut manifest, &mut spine)?;
                let local = e.local_name();
                section.push(if local.as_ref() == b"manifest" { b'm' } else if local.as_ref() == b"spine" { b's' } else { 0 });
            }
            Event::Empty(e) => read_package_item(e, section.last().copied(), package, &mut manifest, &mut spine)?,
            Event::End(_) => { section.pop(); }
            _ => {}
        }
    }
    if spine.is_empty() { return Err(invalid()); }
    let mut view = WordView::default();
    let mut remaining = limits.text_chars;
    let mut images = ImageBudget { attempts: 48, bytes: 12 << 20 };
    for id in spine {
        check()?;
        let href = manifest.get(&id).ok_or_else(unsupported)?;
        let path = internal_path(directory(&rootfile), href)?;
        read_body(package.part(&path)?, b"html", limits, &mut view, &mut remaining,
            &mut |tag| images.read(package, directory(&path), tag), check)?;
        if view.truncated { break; }
    }
    Ok(view)
}

struct ImageBudget { attempts: usize, bytes: usize }

impl ImageBudget {
    fn read(&mut self, package: &Package, base: &str, tag: &BytesStart<'_>) -> Result<Option<Block>> {
        if self.attempts == 0 || self.bytes == 0 { return Ok(None); }
        let Some(source) = attr(tag, b"src")? else { return Ok(None); };
        let Ok(path) = internal_path(base, &source) else { return Ok(None); };
        let Ok(data) = package.part(&path) else { return Ok(None); };
        self.attempts -= 1;
        let limits = crate::ImageLimits { input_bytes: 8 << 20, max_width: 4096, max_height: 4096, max_alloc: 64 << 20 };
        let Ok(png) = crate::thumbnail_image(data, 1024, limits) else { return Ok(None); };
        if png.len() > self.bytes { return Ok(None); }
        self.bytes -= png.len();
        let description = attr(tag, b"alt")?.map(|alt| alt.chars().take(240).collect()).unwrap_or_default();
        Ok(Some(Block::Image { png, description }))
    }
}

fn read_package_item(tag: &BytesStart<'_>, section: Option<u8>, package: &Package,
    manifest: &mut BTreeMap<String, String>, spine: &mut Vec<String>) -> Result<()> {
    match (section, tag.local_name().as_ref()) {
        (Some(b'm'), b"item") if attr(tag, b"media-type")?.as_deref() == Some("application/xhtml+xml") => {
            let id = attr(tag, b"id")?.ok_or_else(invalid)?.into_owned();
            let href = attr(tag, b"href")?.ok_or_else(invalid)?.into_owned();
            package.reserve_auxiliary(1, id.len() + href.len())?;
            if manifest.insert(id, href).is_some() { return Err(invalid()); }
        }
        (Some(b's'), b"itemref") => {
            let id = attr(tag, b"idref")?.ok_or_else(invalid)?.into_owned();
            package.reserve_auxiliary(1, id.len())?;
            spine.push(id);
        }
        _ => {}
    }
    Ok(())
}

fn internal_path(base: &str, href: &str) -> Result<String> {
    let href = href.split(['#', '?']).next().ok_or_else(invalid)?;
    let mut decoded = Vec::with_capacity(href.len());
    let mut bytes = href.as_bytes().iter().copied();
    while let Some(byte) = bytes.next() {
        if byte == b'%' {
            let digit = |byte: Option<u8>| byte.and_then(|b| char::from(b).to_digit(16)).ok_or_else(invalid);
            decoded.push((digit(bytes.next())? * 16 + digit(bytes.next())?) as u8);
        } else { decoded.push(byte); }
    }
    let path = std::str::from_utf8(&decoded).map_err(|_| invalid())?;
    if path.is_empty() || path.starts_with('/') || path.contains(['\\', ':']) || path.chars().any(char::is_control) {
        return Err(invalid());
    }
    resolve(base, path)
}

#[derive(Clone, Copy, Default)]
struct Style { bold: bool, italic: bool, underline: bool }

#[derive(Clone, Copy, Default)]
struct Element {
    body: bool,
    hidden: bool,
    pre: bool,
    style: Style,
    paragraph: Option<(Option<u8>, bool)>,
}

fn element(name: &[u8], parent: Element, root: &[u8]) -> Element {
    let epub = root == b"html";
    let paragraph = match name {
        b"h1" | b"title" => Some((Some(1), false)),
        b"h2" | b"subtitle" => Some((Some(2), false)),
        b"h3" => Some((Some(3), false)),
        b"h4" | b"h5" | b"h6" => Some((Some(4), false)),
        b"li" => Some((None, true)),
        b"p" | b"div" | b"section" | b"blockquote" | b"pre" | b"v" | b"tr" => Some((None, false)),
        _ => None,
    };
    let paragraph = if !epub && parent.paragraph.is_some_and(|(heading, _)| heading.is_some()) && name == b"p" {
        parent.paragraph
    } else { paragraph };
    Element {
        body: parent.body || name == b"body",
        hidden: parent.hidden || matches!(name, b"script" | b"style" | b"svg" | b"head" | b"iframe" | b"object" | b"video" | b"audio" | b"form" | b"noscript"),
        pre: parent.pre || name == b"pre",
        style: Style {
            bold: parent.style.bold || matches!(name, b"strong" | b"b"),
            italic: parent.style.italic || matches!(name, b"em" | b"i" | b"emphasis"),
            underline: parent.style.underline || matches!(name, b"a" | b"u"),
        },
        paragraph,
    }
}

fn read_body(bytes: &[u8], root: &[u8], limits: OfficeLimits, view: &mut WordView,
    remaining: &mut usize, image: &mut impl FnMut(&BytesStart<'_>) -> Result<Option<Block>>,
    check: &mut impl FnMut() -> Result<()>) -> Result<()> {
    let mut xml = Xml::new(bytes, limits.xml_depth, limits.xml_events)?;
    xml.xhtml_doctype = root == b"html";
    let mut seen_root = false;
    let mut seen_body = false;
    let mut tags: Vec<Element> = Vec::new();
    let mut paragraph = Paragraph::default();
    while let Some(event) = xml.next()? {
        if xml.tick() { check()?; }
        let parent = tags.last().copied().unwrap_or_default();
        if let Event::Start(tag) | Event::Empty(tag) = &event {
            if parent.body && !parent.hidden && tag.local_name().as_ref() == b"img" {
                if let Some(block) = image(tag)? {
                    paragraph.flush(view);
                    if view.blocks.len() < limits.blocks { view.blocks.push(block); }
                }
            }
        }
        match &event {
            Event::Start(tag) => {
                let local = tag.local_name();
                if tags.is_empty() {
                    if seen_root || local.as_ref() != root { return Err(unsupported()); }
                    seen_root = true;
                }
                let next = element(local.as_ref(), parent, root);
                seen_body |= next.body;
                if let Some((heading, list)) = next.paragraph.filter(|_| next.body && !next.hidden) {
                    paragraph.flush(view);
                    paragraph.heading = heading;
                    paragraph.list = list;
                }
                tags.push(next);
            }
            Event::End(_) => {
                if parent.body && !parent.hidden && parent.paragraph.is_some() { paragraph.flush(view); }
                tags.pop();
            }
            Event::Empty(tag) if parent.body && !parent.hidden && matches!(tag.local_name().as_ref(), b"br" | b"empty-line" | b"hr") => paragraph.flush(view),
            _ if parent.body && !parent.hidden => {
                if let Some(value) = book_text(&event)? {
                    let mut rest = value.as_ref();
                    while !rest.is_empty() && *remaining > 0 && view.blocks.len() < limits.blocks {
                        let mut boundary = 4096usize.saturating_sub(paragraph.bytes).min(rest.len());
                        while boundary > 0 && !rest.is_char_boundary(boundary) { boundary -= 1; }
                        if boundary == 0 { paragraph.flush(view); continue; }
                        paragraph.append(&rest[..boundary], parent, remaining);
                        rest = &rest[boundary..];
                        if paragraph.bytes >= 4096 || paragraph.runs.len() >= 256 { paragraph.flush(view); }
                    }
                }
            }
            _ => {}
        }
        if view.blocks.len() >= limits.blocks || *remaining == 0 {
            if view.blocks.len() < limits.blocks { paragraph.flush(view); }
            view.truncated = true;
            return Ok(());
        }
    }
    paragraph.flush(view);
    if !seen_body || !seen_root { return Err(unsupported()); }
    Ok(())
}

fn book_text<'a>(event: &'a Event<'_>) -> Result<Option<Cow<'a, str>>> {
    if let Event::GeneralRef(reference) = event {
        let name = reference.decode().map_err(|_| invalid())?;
        let content = match name.as_ref() {
            "nbsp" => " ", "shy" => "\u{AD}", "ndash" => "–", "mdash" => "—", "hellip" => "…",
            "laquo" => "«", "raquo" => "»", "lsquo" => "‘", "rsquo" => "’", "ldquo" => "“",
            "rdquo" => "”", "copy" => "©", "thinsp" => " ",
            _ => return text(event),
        };
        return Ok(Some(Cow::Borrowed(content)));
    }
    text(event)
}

#[derive(Default)]
struct Paragraph {
    heading: Option<u8>,
    list: bool,
    runs: Vec<Run>,
    pending_space: bool,
    bytes: usize,
}

impl Paragraph {
    fn append(&mut self, text: &str, element: Element, remaining: &mut usize) {
        let mut segment = String::new();
        let mut has_text = !self.runs.is_empty();
        for character in text.chars() {
            if !element.pre && character.is_ascii_whitespace() {
                self.pending_space = has_text;
                continue;
            }
            let space = usize::from(self.pending_space);
            let cost = space + character.len_utf8();
            if cost > *remaining { *remaining = 0; break; }
            *remaining -= cost;
            if self.pending_space { segment.push(' '); self.pending_space = false; }
            segment.push(character);
            has_text = true;
        }
        if segment.is_empty() { return; }
        self.bytes += segment.len();
        let Style { bold, italic, underline } = element.style;
        if let Some(last) = self.runs.last_mut().filter(|last| last.bold == bold && last.italic == italic && last.underline == underline) {
            last.text.push_str(&segment);
            segment.zeroize();
        } else { self.runs.push(Run { text: segment, bold, italic, underline }); }
    }

    fn flush(&mut self, view: &mut WordView) {
        self.pending_space = false;
        self.bytes = 0;
        if self.runs.is_empty() { return; }
        view.blocks.push(Block::Paragraph { style: None, heading: self.heading.take(), list: std::mem::take(&mut self.list),
            runs: std::mem::take(&mut self.runs) });
    }
}

impl Drop for Paragraph {
    fn drop(&mut self) {
        for run in &mut self.runs { run.text.zeroize(); }
    }
}
