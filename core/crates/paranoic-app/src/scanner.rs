//! Document scanner: page edges found in the worker, pages straightened and saved as one PDF; photos stay in memory.

use crate::{App, Result, Spot};
use paranoic_bridge::{NativeScanPage, NativeScanPoint};

/// A page: the photo (JPEG/PNG bytes), four corners as fractions of the photo (top-left clockwise),
/// `rotation` in quarter turns 0–3, `filter` 0 colour, 1 grey, 2 black and white, and optional `ocr_text`
/// embedded as an invisible searchable text layer in the PDF.
#[derive(Clone, Debug, PartialEq)]
pub struct ScanPage { pub bytes: Vec<u8>, pub corners: Vec<(f32, f32)>, pub rotation: u8, pub filter: u8, pub ocr_text: String }

fn native(p: ScanPage) -> NativeScanPage {
    NativeScanPage {
        bytes: p.bytes,
        corners: p.corners.into_iter().map(|(x, y)| NativeScanPoint { x, y }).collect(),
        rotation: p.rotation,
        filter: p.filter,
        ocr_text: p.ocr_text,
    }
}

impl App {
    /// The page's corners in a photo (fractions 0–1), found in the isolated worker.
    pub fn scan_detect(&self, photo: Vec<u8>) -> Result<Vec<(f32, f32)>> {
        Ok(self.runtime.scan_detect(photo)?.into_iter().map(|p| (p.x, p.y)).collect())
    }
    /// The straightened, filtered page as PNG.
    pub fn scan_preview(&self, page: ScanPage) -> Result<Vec<u8>> { Ok(self.runtime.scan_preview(native(page))?) }
    /// Saves the pages as one PDF `name` in `parent` (internal memory or a local folder, never replacing).
    pub fn scan_save(&self, parent: Spot, name: String, pages: Vec<ScanPage>) -> Result<()> {
        Ok(self.runtime.scan_save(parent.into(), name, pages.into_iter().map(native).collect(), App::new_request_id())?)
    }
}
