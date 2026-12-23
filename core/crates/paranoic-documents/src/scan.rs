//! Bounded, offline assembly of photo pages. All intermediate pixels and PDF bytes stay in memory.
use std::io::Write;

use image::{codecs::{jpeg::JpegEncoder, png::PngEncoder}, ExtendedColorType, ImageEncoder};
use paranoic_core::{CoreError, ErrorCode, Result};
use zeroize::Zeroizing;

use crate::media::{decode_image, DecodedImage, ImageLimits};

pub const MAX_SCAN_PAGES: usize = 24;
pub const MAX_SCAN_BYTES: usize = 192 << 20;
const MAX_OCR_PAGE_CHARS: usize = 65_536;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ScanPoint { pub x: f32, pub y: f32 }

pub const FULL_PAGE: [ScanPoint; 4] = [
    ScanPoint { x: 0., y: 0. }, ScanPoint { x: 1., y: 0. },
    ScanPoint { x: 1., y: 1. }, ScanPoint { x: 0., y: 1. },
];

pub struct ScanPage {
    pub bytes: Zeroizing<Vec<u8>>,
    pub corners: [ScanPoint; 4],
    pub rotation: u8,
    pub filter: u8,
    /// Optional recognized text for this page, embedded as an invisible searchable PDF text layer.
    pub ocr_text: Zeroizing<String>,
}

fn invalid(message: &str) -> CoreError { CoreError::new(ErrorCode::InvalidInput, message) }
fn too_large() -> CoreError { CoreError::new(ErrorCode::LimitExceeded, "scan exceeds its page or memory limit") }

pub const SCAN_IMAGE_LIMITS: ImageLimits = ImageLimits {
    input_bytes: 32 << 20, max_width: 16384, max_height: 16384, max_alloc: 256 << 20,
};

fn decode(bytes: &[u8]) -> Result<DecodedImage> { decode_image(bytes, SCAN_IMAGE_LIMITS) }

fn luma(rgb: &[u8]) -> u8 {
    ((54 * rgb[0] as u16 + 183 * rgb[1] as u16 + 19 * rgb[2] as u16) >> 8) as u8
}

fn cross(a: ScanPoint, b: ScanPoint, c: ScanPoint) -> f32 {
    (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
}

fn valid(corners: &[ScanPoint; 4]) -> bool {
    corners.iter().all(|p| (0. ..=1.).contains(&p.x) && (0. ..=1.).contains(&p.y))
        && (0..4).all(|i| cross(corners[i], corners[(i + 1) % 4], corners[(i + 2) % 4]) > 0.002)
}

/// Find the largest bright connected region against a darker background.
/// Return the full frame for low contrast or an ambiguous contour.
pub fn detect_scan(bytes: &[u8]) -> Result<[ScanPoint; 4]> {
    detect_scan_frame(&decode(bytes)?)
}

pub fn detect_scan_frame(image: &DecodedImage) -> Result<[ScanPoint; 4]> {
    let width = (image.width * 160 / image.width.max(image.height)).max(1) as usize;
    let height = (image.height * 160 / image.width.max(image.height)).max(1) as usize;
    if width < 8 || height < 8 { return Ok(FULL_PAGE); }
    let mut values = Zeroizing::new(Vec::with_capacity(width * height));
    for y in 0..height {
        for x in 0..width {
            let offset = (y * image.height as usize / height * image.width as usize
                + x * image.width as usize / width) * 4;
            values.push(luma(&image.rgba[offset..offset + 3]));
        }
    }
    let (low, high) = values.iter().fold((u8::MAX, u8::MIN), |(low, high), &value| (low.min(value), high.max(value)));
    if high - low < 22 { return Ok(FULL_PAGE); }
    let threshold = otsu(&values);
    let mut visited = vec![false; values.len()];
    let mut best = Vec::new();
    for start in 0..values.len() {
        if visited[start] || values[start] <= threshold { continue; }
        let mut region = vec![start];
        visited[start] = true;
        let mut next = 0;
        while next < region.len() {
            let i = region[next];
            next += 1;
            let x = i % width;
            let y = i / width;
            for neighbor in [
                (x > 0).then(|| i - 1), (x + 1 < width).then(|| i + 1),
                (y > 0).then(|| i - width), (y + 1 < height).then(|| i + width),
            ].into_iter().flatten() {
                if !visited[neighbor] && values[neighbor] > threshold {
                    visited[neighbor] = true;
                    region.push(neighbor);
                }
            }
        }
        if region.len() > best.len() { best = region; }
    }
    if best.len() < values.len() / 8 || best.len() > values.len() * 9 / 10 { return Ok(FULL_PAGE); }
    let point = |i: usize| ScanPoint {
        x: (i % width) as f32 / (width - 1) as f32,
        y: (i / width) as f32 / (height - 1) as f32,
    };
    let mut corners = [point(best[0]); 4];
    for p in best.into_iter().map(point) {
        if p.x + p.y < corners[0].x + corners[0].y { corners[0] = p; }
        if p.x - p.y > corners[1].x - corners[1].y { corners[1] = p; }
        if p.x + p.y > corners[2].x + corners[2].y { corners[2] = p; }
        if p.x - p.y < corners[3].x - corners[3].y { corners[3] = p; }
    }
    let pinned = corners.iter().filter(|p| p.x == 0. || p.y == 0. || p.x == 1. || p.y == 1.).count();
    Ok(if valid(&corners) && pinned <= 2 { corners } else { FULL_PAGE })
}

fn otsu(values: &[u8]) -> u8 {
    let mut counts = [0u64; 256];
    for value in values { counts[*value as usize] += 1; }
    let total = values.len() as u64;
    let sum: u64 = counts.iter().enumerate().map(|(i, c)| i as u64 * c).sum();
    let (mut left, mut left_sum, mut best, mut threshold) = (0, 0, 0., 127);
    for (i, count) in counts.into_iter().enumerate() {
        left += count;
        left_sum += i as u64 * count;
        let right = total - left;
        if right == 0 { break; }
        if left == 0 { continue; }
        let diff = left_sum as f64 / left as f64 - (sum - left_sum) as f64 / right as f64;
        let variance = left as f64 * right as f64 * diff * diff;
        if variance > best { best = variance; threshold = i as u8; }
    }
    threshold
}

struct Projection {
    origin: ScanPoint,
    horizontal: ScanPoint,
    vertical: ScanPoint,
    g: f32,
    h: f32,
}

impl Projection {
    fn new([a, b, c, d]: [ScanPoint; 4]) -> Result<Self> {
        let dx1 = b.x - c.x;
        let dy1 = b.y - c.y;
        let dx2 = d.x - c.x;
        let dy2 = d.y - c.y;
        let sx = a.x - b.x + c.x - d.x;
        let sy = a.y - b.y + c.y - d.y;
        let det = dx1 * dy2 - dx2 * dy1;
        if det.abs() < 0.00001 { return Err(invalid("invalid page corners")); }
        let g = (sx * dy2 - dx2 * sy) / det;
        let h = (dx1 * sy - sx * dy1) / det;
        Ok(Self { origin: a, horizontal: ScanPoint { x: b.x * (1. + g) - a.x, y: b.y * (1. + g) - a.y },
            vertical: ScanPoint { x: d.x * (1. + h) - a.x, y: d.y * (1. + h) - a.y }, g, h })
    }

    fn at(&self, u: f32, v: f32) -> ScanPoint {
        let scale = 1. + self.g * u + self.h * v;
        ScanPoint { x: (self.origin.x + self.horizontal.x * u + self.vertical.x * v) / scale,
            y: (self.origin.y + self.horizontal.y * u + self.vertical.y * v) / scale }
    }
}

fn render(page: &ScanPage, max_side: u32, decode: &mut impl FnMut(&[u8]) -> Result<DecodedImage>)
    -> Result<(u32, u32, Zeroizing<Vec<u8>>)>
{
    if !valid(&page.corners) || page.rotation > 3 || page.filter > 2 {
        return Err(invalid("invalid crop, rotation or filter"));
    }
    let image = decode(&page.bytes)?;
    let [a, b, c, d] = page.corners;
    let distance = |a: ScanPoint, b: ScanPoint| ((a.x - b.x) * image.width as f32).hypot((a.y - b.y) * image.height as f32);
    let w = distance(a, b).max(distance(c, d));
    let h = distance(a, d).max(distance(b, c));
    let scale = (max_side as f32 / w.max(h)).min(1.);
    let (w, h) = ((w * scale).round().max(1.) as u32, (h * scale).round().max(1.) as u32);
    let (width, height) = if page.rotation.is_multiple_of(2) { (w, h) } else { (h, w) };
    let projection = Projection::new(page.corners)?;
    let mut rgb = Zeroizing::new(Vec::with_capacity((width * height * 3) as usize));
    for y in 0..height {
        for x in 0..width {
            let u = (x as f32 + 0.5) / width as f32;
            let v = (y as f32 + 0.5) / height as f32;
            let (u, v) = match page.rotation { 1 => (v, 1. - u), 2 => (1. - u, 1. - v),
                3 => (1. - v, u), _ => (u, v) };
            let p = projection.at(u, v);
            let sx = (p.x * image.width as f32) as u32;
            let sy = (p.y * image.height as f32) as u32;
            let at = ((sy.min(image.height - 1) * image.width + sx.min(image.width - 1)) * 4) as usize;
            let alpha = image.rgba[at + 3] as u16;
            let pixels = [0, 1, 2].map(|ch| ((image.rgba[at + ch] as u16 * alpha + 255 * (255 - alpha)) / 255) as u8);
            match page.filter {
                1 => rgb.extend_from_slice(&[luma(&pixels); 3]),
                2 => rgb.extend_from_slice(&[if luma(&pixels) >= 155 { 255 } else { 0 }; 3]),
                _ => rgb.extend_from_slice(&pixels),
            }
        }
    }
    Ok((width, height, rgb))
}

pub fn preview_scan(page: &ScanPage) -> Result<Zeroizing<Vec<u8>>> {
    preview_scan_with(page, decode)
}

pub fn preview_scan_with(page: &ScanPage, mut decode: impl FnMut(&[u8]) -> Result<DecodedImage>) -> Result<Zeroizing<Vec<u8>>> {
    let (w, h, pixels) = render(page, 800, &mut decode)?;
    let mut png = Zeroizing::new(Vec::new());
    PngEncoder::new(&mut *png).write_image(&pixels, w, h, ExtendedColorType::Rgb8)
        .map_err(|_| invalid("could not encode scan preview"))?;
    Ok(png)
}

struct Pdf {
    bytes: Zeroizing<Vec<u8>>,
    offsets: Vec<usize>,
}

impl Pdf {
    fn object(&mut self, body: impl FnOnce(&mut Vec<u8>) -> std::io::Result<()>) -> Result<()> {
        self.offsets.push(self.bytes.len());
        writeln!(self.bytes, "{} 0 obj", self.offsets.len()).map_err(CoreError::io)?;
        body(&mut self.bytes).map_err(CoreError::io)?;
        self.bytes.extend_from_slice(b"\nendobj\n");
        Ok(())
    }
}

fn normalize_ocr_lines(raw: &str) -> Vec<Vec<u16>> {
    let mut lines = Vec::new();
    let mut remaining = MAX_OCR_PAGE_CHARS;
    for raw_line in raw.split('\n') {
        if remaining == 0 { break; }
        let mut units = Vec::new();
        for ch in raw_line.chars() {
            if remaining == 0 { break; }
            let mapped = match ch {
                '\r' => continue,
                '\t' => ' ',
                c if c.is_control() => ' ',
                c => c,
            };
            let code = mapped as u32;
            if (0x20..=0xFFFF).contains(&code) && !(0xD800..=0xDFFF).contains(&code) {
                units.push(code as u16);
                remaining -= 1;
            } else if code > 0xFFFF {
                units.push(0x0020);
                remaining -= 1;
            }
        }
        while units.last() == Some(&0x0020) { units.pop(); }
        if !units.is_empty() { lines.push(units); }
    }
    lines
}

fn build_to_unicode_cmap(chars: &std::collections::BTreeSet<u16>) -> String {
    use std::fmt::Write as _;
    let mut out = String::from(
        "/CIDInit /ProcSet findresource begin\n\
         12 dict begin\n\
         begincmap\n\
         /CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n\
         /CMapName /Adobe-Identity-UCS def\n\
         /CMapType 2 def\n\
         1 begincodespacerange\n\
         <0000> <FFFF>\n\
         endcodespacerange\n",
    );
    let all: Vec<u16> = chars.iter().copied().collect();
    for chunk in all.chunks(100) {
        let _ = writeln!(out, "{} beginbfchar", chunk.len());
        for &u in chunk {
            let _ = writeln!(out, "<{u:04X}> <{u:04X}>");
        }
        out.push_str("endbfchar\n");
    }
    out.push_str(
        "endcmap\n\
         CMapName currentdict /CMap defineresource pop\n\
         end\n\
         end\n",
    );
    out
}

fn append_ocr_layer(content: &mut String, lines: &[Vec<u16>], page_h: f64) {
    use std::fmt::Write as _;
    if lines.is_empty() { return; }
    let font_size = (page_h / (lines.len().max(24) as f64 * 1.35)).clamp(4.0, 12.0);
    let step = (page_h - 24.0).max(font_size) / lines.len().max(1) as f64;
    let line_step = step.min(font_size * 1.35).max(font_size * 0.8);
    let _ = writeln!(content, "q\nBT\n3 Tr\n/F1 {font_size:.2} Tf");
    for (idx, line) in lines.iter().enumerate() {
        let y = (page_h - 16.0 - idx as f64 * line_step).max(4.0);
        let _ = write!(content, "1 0 0 1 12.00 {y:.2} Tm\n<");
        for &u in line {
            let _ = write!(content, "{u:04X}");
        }
        content.push_str("> Tj\n");
    }
    content.push_str("ET\nQ\n");
}

pub fn scan_pdf(pages: &[ScanPage]) -> Result<Zeroizing<Vec<u8>>> {
    scan_pdf_with(pages, decode)
}

pub fn scan_pdf_with(pages: &[ScanPage], mut decode: impl FnMut(&[u8]) -> Result<DecodedImage>) -> Result<Zeroizing<Vec<u8>>> {
    if pages.is_empty() { return Err(invalid("add a page before exporting")); }
    if pages.len() > MAX_SCAN_PAGES || pages.iter().map(|p| p.bytes.len()).sum::<usize>() > MAX_SCAN_BYTES {
        return Err(too_large());
    }
    let ocr_pages: Vec<Vec<Vec<u16>>> = pages.iter().map(|p| normalize_ocr_lines(&p.ocr_text)).collect();
    let mut used_chars = std::collections::BTreeSet::<u16>::new();
    for lines in &ocr_pages {
        for line in lines {
            used_chars.extend(line.iter().copied());
        }
    }
    let has_ocr = !used_chars.is_empty();
    let first_page_obj = if has_ocr { 7 } else { 3 };

    let mut pdf = Pdf { bytes: Zeroizing::new(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n".to_vec()), offsets: Vec::new() };
    pdf.object(|out| write!(out, "<< /Type /Catalog /Pages 2 0 R >>"))?;
    pdf.object(|out| {
        write!(out, "<< /Type /Pages /Count {} /Kids [", pages.len())?;
        for i in 0..pages.len() { write!(out, " {} 0 R", first_page_obj + i * 3)?; }
        write!(out, " ] >>")
    })?;
    if has_ocr {
        // Shared invisible Unicode font (objects 3..=6) for PDF text search (Cyrillic, Latin, etc.).
        pdf.object(|out| write!(out, "<< /Type /Font /Subtype /Type0 /BaseFont /ParanoicOCR /Encoding /Identity-H /DescendantFonts [4 0 R] /ToUnicode 6 0 R >>"))?;
        pdf.object(|out| write!(out, "<< /Type /Font /Subtype /CIDFontType2 /BaseFont /ParanoicOCR /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /FontDescriptor 5 0 R /DW 500 >>"))?;
        pdf.object(|out| write!(out, "<< /Type /FontDescriptor /FontName /ParanoicOCR /Flags 4 /FontBBox [0 -200 1000 900] /ItalicAngle 0 /Ascent 900 /Descent -200 /CapHeight 700 /StemV 80 >>"))?;
        let cmap = build_to_unicode_cmap(&used_chars);
        pdf.object(|out| write!(out, "<< /Length {} >>\nstream\n{cmap}endstream", cmap.len()))?;
    }
    for (i, page) in pages.iter().enumerate() {
        let (width, height, pixels) = render(page, 2048, &mut decode)?;
        let mut jpeg = Zeroizing::new(Vec::new());
        JpegEncoder::new_with_quality(&mut *jpeg, 88).encode(&pixels, width, height, ExtendedColorType::Rgb8)
            .map_err(|_| invalid("could not encode scanned page"))?;
        let page_w = width as f64 * 842. / width.max(height) as f64;
        let page_h = height as f64 * 842. / width.max(height) as f64;
        let object = first_page_obj + i * 3;
        let page_lines = &ocr_pages[i];
        let font_res = if page_lines.is_empty() { "" } else { " /Font << /F1 3 0 R >>" };
        pdf.object(|out| write!(out, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {page_w:.3} {page_h:.3}] /Resources << /XObject << /Scan {} 0 R >>{font_res} >> /Contents {} 0 R >>", object + 1, object + 2))?;
        pdf.object(|out| {
            writeln!(out, "<< /Type /XObject /Subtype /Image /Width {width} /Height {height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {} >>\nstream", jpeg.len())?;
            out.write_all(&jpeg)?;
            write!(out, "\nendstream")
        })?;
        let mut content = format!("q {page_w:.3} 0 0 {page_h:.3} 0 0 cm /Scan Do Q\n");
        append_ocr_layer(&mut content, page_lines, page_h);
        pdf.object(|out| write!(out, "<< /Length {} >>\nstream\n{content}endstream", content.len()))?;
        if pdf.bytes.len() > 32 << 20 { return Err(too_large()); }
    }
    let xref = pdf.bytes.len();
    let size = pdf.offsets.len() + 1;
    writeln!(pdf.bytes, "xref\n0 {size}\n0000000000 65535 f ").map_err(CoreError::io)?;
    for offset in &pdf.offsets { writeln!(pdf.bytes, "{offset:010} 00000 n ").map_err(CoreError::io)?; }
    writeln!(pdf.bytes, "trailer\n<< /Size {size} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF").map_err(CoreError::io)?;
    Ok(pdf.bytes)
}

