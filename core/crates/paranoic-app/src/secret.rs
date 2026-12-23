use crate::{AppError, Result};
use zeroize::Zeroizing;

/// Passwords cross into Rust as bytes and are wiped after use; the core facade still takes a `String`,
/// built here inside a wiping wrapper.
pub(crate) fn password(bytes: Vec<u8>) -> Result<Zeroizing<String>> {
    let bytes = Zeroizing::new(bytes);
    let text = std::str::from_utf8(&bytes).map_err(|_| AppError::Invalid)?;
    Ok(Zeroizing::new(text.to_owned()))
}
