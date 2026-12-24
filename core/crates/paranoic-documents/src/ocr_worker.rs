//! Text recognition inside the confined worker (`--ocr`): the page is decoded and read here, the app only gets text.
//!
//! Request: u8 number of models; for each a u8 language (1 Russian, 2 English), u64 length and the model; then u64
//! length and the encoded picture. Reply: u8 status (0 ok, 1 invalid, 2 limit, 3 unavailable); on success u32 length
//! and UTF-8 text.
use std::io::{Read, Write};
use paranoic_tesseract::{Library, Model};
use zeroize::Zeroizing;
use crate::{media, CoreError, ErrorCode, ImageLimits, Result};

const MODEL_MAX: u64 = 32 << 20;
const PICTURE_MAX: u64 = 24 << 20;
const TEXT_MAX: usize = 1 << 20;
/// Enough for small print on an A4 page; more only takes longer.
const SIDE_MAX: u32 = 2400;
const LIMITS: ImageLimits = ImageLimits { input_bytes: PICTURE_MAX, max_width: 16384, max_height: 16384, max_alloc: 256 << 20 };

fn byte(input: &mut impl Read) -> Result<u8> {
    let mut one = [0];
    input.read_exact(&mut one).map_err(CoreError::io)?;
    Ok(one[0])
}
fn block(input: &mut impl Read, limit: u64) -> Result<Vec<u8>> {
    let mut length = [0; 8];
    input.read_exact(&mut length).map_err(CoreError::io)?;
    let length = u64::from_le_bytes(length);
    if length > limit { return Err(CoreError::new(ErrorCode::LimitExceeded, "input exceeds the recognition limit")); }
    let mut data = vec![0; length as usize];
    input.read_exact(&mut data).map_err(CoreError::io)?;
    Ok(data)
}

fn answer(library: &Library, input: &mut impl Read) -> Result<Zeroizing<String>> {
    let count = byte(input)?;
    if !(1..=2).contains(&count) { return Err(CoreError::new(ErrorCode::InvalidInput, "wrong number of languages")); }
    let mut models: Vec<Model> = Vec::new();
    for _ in 0..count {
        let language = match byte(input)? { 1 => "rus", 2 => "eng", _ => return Err(CoreError::new(ErrorCode::InvalidInput, "unknown language")) };
        if models.iter().any(|m| m.language == language) { return Err(CoreError::new(ErrorCode::InvalidInput, "language given twice")); }
        models.push(Model { language, data: block(input, MODEL_MAX)? });
    }
    let picture = Zeroizing::new(block(input, PICTURE_MAX)?);
    let (width, height, grey) = media::grey_page(&picture, SIDE_MAX, LIMITS)?;
    drop(picture);
    let text = library.recognize(models, width, height, &grey)
        .ok_or_else(|| CoreError::new(ErrorCode::Unsupported, "text recognition unavailable"))?;
    if text.len() > TEXT_MAX { return Err(CoreError::new(ErrorCode::LimitExceeded, "recognised text is too long")); }
    Ok(text)
}

/// One page per process. Call only after the process is confined.
pub fn serve_worker(library: &Library, mut input: impl Read, mut output: impl Write) {
    let sent = match answer(library, &mut input) {
        Ok(text) => output.write_all(&[0]).and_then(|()| output.write_all(&(text.len() as u32).to_le_bytes()))
            .and_then(|()| output.write_all(text.as_bytes())),
        Err(error) => output.write_all(&[match error.code {
            ErrorCode::LimitExceeded => 2,
            ErrorCode::Unsupported => 3,
            _ => 1,
        }]),
    };
    // Stay until the host has read the reply and closed its pipe: Android closes the transport when the process exits.
    if sent.and_then(|()| output.flush()).is_ok() { let _ = input.read(&mut [0]); }
}
