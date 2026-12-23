//! Document scanner.

use super::app::app;
use super::model::{Result, Spot};

/// Corners are x0, y0, x1, y1, … (four points, fractions of the photo, top-left clockwise).
#[derive(Clone, Debug)]
pub struct ScanPage { pub bytes: Vec<u8>, pub corners: Vec<f32>, pub rotation: u8, pub filter: u8, pub ocr_text: String }

fn page(p: ScanPage) -> paranoic_app::ScanPage {
    paranoic_app::ScanPage {
        bytes: p.bytes,
        corners: p.corners.chunks(2).map(|c| (c[0], *c.get(1).unwrap_or(&0.0))).collect(),
        rotation: p.rotation,
        filter: p.filter,
        ocr_text: p.ocr_text,
    }
}

/// The page's corners in a photo as x0, y0, x1, y1, …
pub fn scan_detect(photo: Vec<u8>) -> Result<Vec<f32>> {
    Ok(app()?.scan_detect(photo)?.into_iter().flat_map(|(x, y)| [x, y]).collect())
}
pub fn scan_preview(page_in: ScanPage) -> Result<Vec<u8>> { Ok(app()?.scan_preview(page(page_in))?) }
pub fn scan_save(parent: Spot, name: String, pages: Vec<ScanPage>) -> Result<()> {
    Ok(app()?.scan_save(parent.into(), name, pages.into_iter().map(page).collect())?)
}
