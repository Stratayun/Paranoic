//! Decode images in the confined worker. The application accepts only bounded
//! RGBA8 pixels and encodes its own PNG, so arbitrary worker output never
//! reaches the viewer's PNG decoder.
use std::{io::{Read, Write}, path::Path, sync::{Arc, mpsc}, time::Duration};
use zeroize::Zeroizing;

use crate::{CoreError, DecodedImage, ErrorCode, ImageLimits, Result, media};
use crate::worker_process::{WorkerHost, WorkerProcess};

const INPUT_MAX: u64 = 32 << 20;
const SIDE_MAX: u32 = 2048;
const FULL_FRAME_MAX: u64 = 32 << 20;
const REQUEST_TIMEOUT: Duration = Duration::from_secs(30);

fn invalid() -> CoreError { CoreError::new(ErrorCode::InvalidInput, "image rejected") }
fn large() -> CoreError { CoreError::new(ErrorCode::LimitExceeded, "image limit exceeded") }
fn unsupported() -> CoreError { CoreError::new(ErrorCode::Unsupported, "image format unsupported") }
fn unavailable() -> CoreError { CoreError::new(ErrorCode::Unsupported, "isolated image worker unavailable") }

fn word(input: &mut impl Read) -> std::io::Result<u64> {
    let mut bytes = [0; 8];
    input.read_exact(&mut bytes)?;
    Ok(u64::from_le_bytes(bytes))
}

/// The smaller output bounds are independent of the decoder's input dimensions.
fn pixel_bytes(width: u32, height: u32, side: u32, limits: ImageLimits) -> Result<usize> {
    let fits = if side == 0 {
        (width <= limits.max_width && height <= limits.max_height)
            || (height <= limits.max_width && width <= limits.max_height)
    } else { width <= side && height <= side };
    if width == 0 || height == 0 || !fits { return Err(invalid()); }
    let bytes = u64::from(width).checked_mul(u64::from(height)).and_then(|n| n.checked_mul(4)).ok_or_else(large)?;
    let cap = if side == 0 { limits.max_alloc.min(FULL_FRAME_MAX) } else { u64::from(side).pow(2) * 4 };
    if bytes > cap { return Err(large()); }
    usize::try_from(bytes).map_err(|_| large())
}

/// Request: six little-endian u64 words, then the image. Reply: status;
/// on success, u64 width, height, and byte length, then RGBA8 pixels.
#[doc(hidden)]
pub fn serve_worker(mut input: impl Read, mut output: impl Write) {
    let result = (|| -> Result<(u32, u32, Zeroizing<Vec<u8>>)> {
        let length = word(&mut input).map_err(CoreError::io)?;
        let number = |input: &mut _| -> Result<u32> {
            u32::try_from(word(input).map_err(CoreError::io)?).map_err(|_| invalid())
        };
        let side = number(&mut input)?;
        let input_bytes = word(&mut input).map_err(CoreError::io)?;
        let max_width = number(&mut input)?;
        let max_height = number(&mut input)?;
        let max_alloc = word(&mut input).map_err(CoreError::io)?;
        if length > input_bytes.min(INPUT_MAX) || !(side == 0 || (16..=SIDE_MAX).contains(&side)) { return Err(large()); }
        let limits = ImageLimits { input_bytes, max_width, max_height, max_alloc };
        let mut data = Zeroizing::new(vec![0; length as usize]);
        input.read_exact(&mut data).map_err(CoreError::io)?;
        if side == 0 {
            let limits = ImageLimits { max_alloc: max_alloc.min(FULL_FRAME_MAX), ..limits };
            let image = crate::decode_image(&data, limits)?;
            Ok((image.width, image.height, image.rgba))
        } else {
            media::thumbnail_pixels(&data, side, limits)
        }
    })();
    let reply = match result {
        Ok((width, height, pixels)) => output.write_all(&[0])
            .and_then(|_| output.write_all(&u64::from(width).to_le_bytes()))
            .and_then(|_| output.write_all(&u64::from(height).to_le_bytes()))
            .and_then(|_| output.write_all(&(pixels.len() as u64).to_le_bytes()))
            .and_then(|_| output.write_all(&pixels)),
        Err(error) => output.write_all(&[match error.code {
            ErrorCode::LimitExceeded => 2,
            ErrorCode::Unsupported => 3,
            _ => 1,
        }]),
    };
    // Keep the child alive until the host reads the complete reply and closes
    // its pipe. Android closes the transport when the process exits.
    if reply.and_then(|_| output.flush()).is_ok() { let _ = input.read(&mut [0]); }
}

fn receive(mut reply: impl Read, side: u32, limits: ImageLimits) -> Result<(u32, u32, Zeroizing<Vec<u8>>)> {
    let mut status = [0];
    reply.read_exact(&mut status).map_err(|_| unavailable())?;
    match status[0] { 0 => {}, 2 => return Err(large()), 3 => return Err(unsupported()), _ => return Err(invalid()) }
    let width = u32::try_from(word(&mut reply).map_err(|_| unavailable())?).map_err(|_| invalid())?;
    let height = u32::try_from(word(&mut reply).map_err(|_| unavailable())?).map_err(|_| invalid())?;
    let bytes = pixel_bytes(width, height, side, limits)?;
    if word(&mut reply).map_err(|_| unavailable())? != bytes as u64 { return Err(invalid()); }
    let mut pixels = Zeroizing::new(vec![0; bytes]);
    reply.read_exact(&mut pixels).map_err(|_| unavailable())?;
    Ok((width, height, pixels))
}

fn decode(data: Zeroizing<Vec<u8>>, side: u32, limits: ImageLimits, worker: &Path,
    host: Option<Arc<dyn WorkerHost>>) -> Result<(u32, u32, Zeroizing<Vec<u8>>)> {
    if data.len() as u64 > limits.input_bytes.min(INPUT_MAX) { return Err(large()); }
    let est = (data.len() as u64).saturating_add(16 << 20).min(64 << 20);
    let _lease = crate::budget::DocumentResourceBudget::global().acquire(crate::budget::DocumentOpKind::Image, est)?;
    let mut process = WorkerProcess::spawn_image(worker, host)?;
    let (Some(mut input), Some(output)) = (process.stdin.take(), process.stdout.take()) else { return Err(unavailable()); };
    let (send, receive_reply) = mpsc::sync_channel(1);
    std::thread::Builder::new().name("paranoic-image-worker-io".into()).spawn(move || {
        let result = (|| {
            for field in [data.len() as u64, u64::from(side), limits.input_bytes,
                u64::from(limits.max_width), u64::from(limits.max_height), limits.max_alloc] {
                input.write_all(&field.to_le_bytes()).map_err(|_| unavailable())?;
            }
            input.write_all(&data).and_then(|_| input.flush()).map_err(|_| unavailable())?;
            drop(data);
            let reply = receive(output, side, limits);
            drop(input);
            reply
        })();
        let _ = send.send(result);
    }).map_err(|_| unavailable())?;
    receive_reply.recv_timeout(REQUEST_TIMEOUT).map_err(|_| unavailable())?
}

pub fn thumbnail(data: Zeroizing<Vec<u8>>, side: u32, limits: ImageLimits, worker: &Path,
    host: Option<Arc<dyn WorkerHost>>) -> Result<Zeroizing<Vec<u8>>> {
    if !(16..=SIDE_MAX).contains(&side) { return Err(CoreError::new(ErrorCode::InvalidInput, "thumbnail size out of range")); }
    let (width, height, pixels) = decode(data, side, limits, worker, host)?;
    media::encode_rgba_png(width, height, &pixels)
}

pub fn full_frame(data: &[u8], limits: ImageLimits, worker: &Path,
    host: Option<Arc<dyn WorkerHost>>) -> Result<DecodedImage> {
    if data.len() as u64 > limits.input_bytes.min(INPUT_MAX) { return Err(large()); }
    let (width, height, pixels) = decode(Zeroizing::new(data.to_vec()), 0, limits, worker, host)?;
    DecodedImage::from_worker(width, height, pixels)
}

/// Decode a potentially large photo (e.g. 12–50 MP phone shot) inside the confined worker and
/// downscale it there so only a bounded RGBA frame (`<= max_side` per edge) crosses the pipe.
pub fn bounded_frame(data: &[u8], max_side: u32, limits: ImageLimits, worker: &Path,
    host: Option<Arc<dyn WorkerHost>>) -> Result<DecodedImage> {
    if !(16..=SIDE_MAX).contains(&max_side) {
        return Err(CoreError::new(ErrorCode::InvalidInput, "frame size out of range"));
    }
    if data.len() as u64 > limits.input_bytes.min(INPUT_MAX) { return Err(large()); }
    let (width, height, pixels) = decode(Zeroizing::new(data.to_vec()), max_side, limits, worker, host)?;
    DecodedImage::from_worker(width, height, pixels)
}

