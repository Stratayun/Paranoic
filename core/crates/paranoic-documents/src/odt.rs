//! OpenDocument text (ODT) for the read-only viewer: headings, lists, bold, italic, underline
//! and tables. Drawings, notes, comments and tracked deletions are not shown, as for DOCX.
use super::*;

#[derive(Clone, Default)]
struct Style { parent: Option<String>, display: Option<String>, bold: Option<bool>, italic: Option<bool>, underline: Option<bool> }

fn styles(package: &Package, part: &[u8], limits: OfficeLimits, found: &mut BTreeMap<(bool, String), Style>, check: &mut impl FnMut() -> Result<()>) -> Result<()> {
    let mut xml = Xml::new(part, limits.xml_depth, limits.xml_events)?;
    let mut current: Option<(bool, String)> = None;
    while let Some(event) = xml.next()? {
        if xml.tick() { check()?; }
        match &event {
            Event::Start(e) | Event::Empty(e) => match e.local_name().as_ref() {
                b"body" => break,
                b"style" => {
                    let text = match attr(e, b"family")?.as_deref() { Some("text") => true, Some("paragraph") => false, _ => { current = None; continue; } };
                    let Some(name) = attr(e, b"name")? else { continue; };
                    let (parent, display) = (attr(e, b"parent-style-name")?.map(Cow::into_owned), attr(e, b"display-name")?.map(Cow::into_owned));
                    package.reserve_auxiliary(1, name.len().saturating_mul(2).saturating_add(parent.as_ref().map_or(0, String::len)).saturating_add(display.as_ref().map_or(0, String::len)))?;
                    let key = (text, name.into_owned());
                    found.insert(key.clone(), Style { parent, display, ..Style::default() });
                    current = matches!(event, Event::Start(_)).then_some(key);
                }
                b"text-properties" => if let Some(style) = current.as_ref().and_then(|key| found.get_mut(key)) {
                    style.bold = attr(e, b"font-weight")?.map(|v| v == "bold" || v.parse::<u16>().is_ok_and(|w| w >= 600));
                    style.italic = attr(e, b"font-style")?.map(|v| matches!(v.as_ref(), "italic" | "oblique"));
                    style.underline = attr(e, b"text-underline-style")?.map(|v| v != "none");
                },
                _ => {}
            },
            Event::End(e) if e.local_name().as_ref() == b"style" => current = None,
            _ => {}
        }
    }
    Ok(())
}

pub(super) fn open(package: &Package, limits: OfficeLimits, budget: &mut Budget, check: &mut impl FnMut() -> Result<()>) -> Result<WordView> {
    let mut found = BTreeMap::new();
    if let Ok(part) = package.part("styles.xml") { styles(package, part, limits, &mut found, check)?; }
    styles(package, package.part("content.xml")?, limits, &mut found, check)?;
    // A property set on the style or on the nearest parent (bounded against cycles).
    let property = |text: bool, name: &str, get: fn(&Style) -> Option<bool>| -> Option<bool> {
        let mut current = name;
        for _ in 0..16 {
            let style = found.get(&(text, current.to_owned()))?;
            if let Some(value) = get(style) { return Some(value); }
            current = style.parent.as_deref()?;
        }
        None
    };
    let is_title = |name: &str| -> bool {
        let mut current = name;
        for _ in 0..16 {
            if current == "Title" { return true; }
            match found.get(&(false, current.to_owned())) {
                Some(style) if style.display.as_deref() == Some("Title") => return true,
                Some(Style { parent: Some(parent), .. }) => current = parent,
                _ => return false,
            }
        }
        false
    };

    let mut view = WordView::default();
    let mut xml = Xml::new(package.part("content.xml")?, limits.xml_depth, limits.xml_events)?;
    let (mut in_text, mut skip, mut tables, mut lists) = (false, 0usize, 0usize, 0usize);
    let mut table: Vec<Vec<String>> = Vec::new(); let mut row: Vec<String> = Vec::new(); let mut cell = String::new();
    let (mut cell_paragraphs, mut cell_repeat) = (0usize, 1u64);
    // The open paragraph: style, heading level, runs, and the formats of the nested spans.
    let mut paragraph: Option<(Option<String>, Option<u8>)> = None;
    let mut runs: Vec<Run> = Vec::new();
    let mut formats: Vec<(bool, bool, bool)> = Vec::new();
    let mut after_space = true;
    while let Some(event) = xml.next()? {
        if xml.tick() { check()?; }
        if view.blocks.len() >= limits.blocks { view.truncated = true; break; }
        let mut put = |value: &str, tables: usize, formats: &[(bool, bool, bool)], budget: &mut Budget| {
            if tables > 0 { budget.push(&mut cell, value, limits.cell_chars); return; }
            let (bold, italic, underline) = formats.last().copied().unwrap_or_default();
            match runs.last_mut() {
                Some(last) if (last.bold, last.italic, last.underline) == (bold, italic, underline) => budget.push(&mut last.text, value, usize::MAX),
                _ => { let mut run = Run { text: String::new(), bold, italic, underline }; budget.push(&mut run.text, value, usize::MAX); runs.push(run); }
            }
        };
        match &event {
            Event::Start(e) | Event::Empty(e) => {
                let empty = matches!(event, Event::Empty(_));
                let name = e.local_name(); let name = name.as_ref();
                // <office:text> is the document itself.
                if name == b"text" && !in_text { in_text = !empty; continue; }
                if !in_text { continue; }
                if skip > 0 || matches!(name, b"tracked-changes" | b"annotation" | b"note" | b"frame" | b"custom-shape" | b"object" | b"forms" | b"ruby-text") {
                    if !empty { skip += 1; } continue;
                }
                match name {
                    b"list" if !empty => lists += 1,
                    b"table" if !empty => { tables += 1; if tables == 1 { table = Vec::new(); } }
                    b"table-row" if tables == 1 => row = Vec::new(),
                    b"table-cell" | b"covered-table-cell" if tables == 1 => {
                        cell_repeat = repeat(e, b"number-columns-repeated")?; cell_paragraphs = 0;
                        if empty { for _ in 0..cell_repeat.min(limits.columns as u64) { if row.len() < limits.columns && budget.reserve(1) { row.push(String::new()); } else { view.truncated = true; break; } } }
                    }
                    b"p" | b"h" => {
                        after_space = true;
                        if tables > 0 {
                            if cell_paragraphs > 0 { put("\n", tables, &[], budget); } cell_paragraphs += 1;
                            if !empty { formats.push((false, false, false)); }
                            continue;
                        }
                        let style = attr(e, b"style-name")?.map(Cow::into_owned);
                        let heading = if name == b"h" { Some(attr(e, b"outline-level")?.and_then(|v| v.parse::<u8>().ok()).unwrap_or(1).clamp(1, 9)) }
                            else { style.as_deref().is_some_and(is_title).then_some(0) };
                        if empty { view.blocks.push(Block::Paragraph { style, heading, list: lists > 0, runs: Vec::new() }); continue; }
                        // Direct formatting of a whole paragraph; a named style (a quote, a heading) is shown by its kind.
                        let automatic = style.as_deref().filter(|s| found.get(&(false, (*s).to_owned())).is_some_and(|s| s.parent.is_some() && s.display.is_none()));
                        let own = |get: fn(&Style) -> Option<bool>| heading.is_none() && automatic.and_then(|s| found.get(&(false, s.to_owned()))).and_then(get).unwrap_or(false);
                        formats.push(if matches!(style.as_deref(), Some("Quote")) { (false, false, false) } else { (own(|s| s.bold), own(|s| s.italic), own(|s| s.underline)) });
                        paragraph = Some((style, heading));
                    }
                    b"span" if !empty => {
                        let (bold, italic, underline) = formats.last().copied().unwrap_or_default();
                        let style = attr(e, b"style-name")?;
                        let set = |get: fn(&Style) -> Option<bool>, now: bool| style.as_deref().and_then(|s| property(true, s, get)).unwrap_or(now);
                        formats.push((set(|s| s.bold, bold), set(|s| s.italic, italic), set(|s| s.underline, underline)));
                    }
                    b"s" if !formats.is_empty() => {
                        let count = attr(e, b"c")?.and_then(|c| c.parse::<usize>().ok()).unwrap_or(1).min(limits.cell_chars).min(budget.chars);
                        put(&" ".repeat(count), tables, &formats, budget); after_space = false;
                    }
                    b"tab" if !formats.is_empty() => { put("\t", tables, &formats, budget); after_space = false; }
                    b"line-break" if !formats.is_empty() => { put("\n", tables, &formats, budget); after_space = true; }
                    _ => {}
                }
            }
            Event::End(e) => {
                if !in_text { continue; }
                if skip > 0 { skip -= 1; continue; }
                match e.local_name().as_ref() {
                    b"text" => break,
                    b"list" => lists = lists.saturating_sub(1),
                    b"span" => { formats.pop(); }
                    b"p" | b"h" => {
                        formats.clear();
                        if let Some((style, heading)) = paragraph.take() {
                            view.blocks.push(Block::Paragraph { style, heading, list: lists > 0, runs: std::mem::take(&mut runs) });
                        }
                    }
                    b"table-cell" | b"covered-table-cell" if tables == 1 => {
                        for _ in 0..cell_repeat.min(limits.columns as u64) {
                            if row.len() < limits.columns && budget.reserve(1) { row.push(cell.clone()); } else { view.truncated = true; break; }
                        }
                        cell.zeroize(); cell.clear();
                    }
                    b"table-row" if tables == 1 => { if table.len() < limits.rows && budget.reserve(1) { table.push(std::mem::take(&mut row)); } else { view.truncated = true; } }
                    b"table" => { tables = tables.saturating_sub(1); if tables == 0 { view.blocks.push(Block::Table { rows: std::mem::take(&mut table) }); } }
                    _ => {}
                }
            }
            other => if in_text && skip == 0 && !formats.is_empty() {
                if let Some(value) = text(other)? {
                    // White space in the XML is one space, and none at the start of a line.
                    let mut shown = Zeroizing::new(String::with_capacity(value.len()));
                    for c in value.chars() {
                        if matches!(c, ' ' | '\t' | '\n' | '\r') { if !after_space { shown.push(' '); after_space = true; } } else { shown.push(c); after_space = false; }
                    }
                    if !shown.is_empty() { put(&shown, tables, &formats, budget); }
                }
            },
        }
        if budget.chars == 0 { view.truncated = true; break; }
    }
    view.truncated |= budget.truncated;
    check()?; Ok(view)
}
