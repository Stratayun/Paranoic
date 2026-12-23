//! Small JSON files in the state folder, written atomically (temporary file, then rename).

use crate::{AppError, Result};
use std::io::Write;
use std::path::{Path, PathBuf};

pub(crate) fn read(path: &Path) -> Result<Option<String>> {
    match std::fs::read_to_string(path) {
        Ok(text) => Ok(Some(text)),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(_) => Err(AppError::Unavailable),
    }
}

pub(crate) fn write(path: &Path, text: &str) -> Result<()> { write_bytes(path, text.as_bytes()) }

pub(crate) fn read_bytes(path: &Path) -> Result<Option<Vec<u8>>> {
    match std::fs::read(path) {
        Ok(bytes) => Ok(Some(bytes)),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(_) => Err(AppError::Unavailable),
    }
}

pub(crate) fn write_bytes(path: &Path, bytes: &[u8]) -> Result<()> {
    let temporary: PathBuf = path.with_extension("tmp");
    let mut file = std::fs::File::create(&temporary).map_err(|_| AppError::Unavailable)?;
    file.write_all(bytes).and_then(|()| file.sync_all()).map_err(|_| AppError::Unavailable)?;
    std::fs::rename(&temporary, path).map_err(|_| AppError::Unavailable)
}
