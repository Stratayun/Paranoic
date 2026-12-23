//! Isolated document metadata operations (`Inspect`, `Strip`, `Replace`) running inside the
//! existing confined document worker (`--metadata`).
//!
//! Host process sends only bounded bytes + operation parameters over the worker pipe; untrusted
//! PDF/ZIP/XML parsing, FlateDecode decompression, rebuilding, and independent post-verification
//! execute entirely inside the seccomp + rlimit / Android `isolatedProcess` sandbox.

use std::io::{Read, Write};
use std::path::Path;
use std::sync::{mpsc, Arc};
use std::time::Duration;
use zeroize::Zeroizing;

use crate::budget::{DocumentOpKind, DocumentResourceBudget};
use crate::metadata::{
    read_document_metadata, strip_document_metadata_with_mode, write_document_metadata_with_mode,
    CustomMetadata, DocumentMetadata, MetadataStripMode,
};
use crate::worker_process::{WorkerHost, WorkerProcess};
use crate::{CoreError, ErrorCode, Result};

const MAX_DOC_BYTES: u64 = 128 << 20;
const MAX_NAME_BYTES: usize = 512;
const MAX_FIELD_BYTES: usize = 4096;
const REQUEST_TIMEOUT: Duration = Duration::from_secs(60);

/// Metadata operation executed inside the confined worker.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum MetadataOperation {
    Inspect = 1,
    Strip = 2,
    Replace = 3,
}

fn invalid() -> CoreError { CoreError::new(ErrorCode::InvalidInput, "metadata request rejected") }
fn large() -> CoreError { CoreError::new(ErrorCode::LimitExceeded, "document exceeds metadata size limit") }
fn unsupported() -> CoreError { CoreError::new(ErrorCode::Unsupported, "metadata operation unsupported for this document") }
fn integrity() -> CoreError { CoreError::new(ErrorCode::Integrity, "independent metadata verification failed") }
fn unavailable() -> CoreError { CoreError::new(ErrorCode::Unsupported, "isolated metadata worker unavailable") }

fn read_u8(input: &mut impl Read) -> std::io::Result<u8> {
    let mut b = [0u8; 1];
    input.read_exact(&mut b)?;
    Ok(b[0])
}
fn read_u32(input: &mut impl Read) -> std::io::Result<u32> {
    let mut b = [0u8; 4];
    input.read_exact(&mut b)?;
    Ok(u32::from_le_bytes(b))
}
fn read_u64(input: &mut impl Read) -> std::io::Result<u64> {
    let mut b = [0u8; 8];
    input.read_exact(&mut b)?;
    Ok(u64::from_le_bytes(b))
}
fn read_str(input: &mut impl Read, max: usize) -> Result<String> {
    let len = read_u32(input).map_err(CoreError::io)? as usize;
    if len > max { return Err(large()); }
    let mut buf = vec![0u8; len];
    input.read_exact(&mut buf).map_err(CoreError::io)?;
    String::from_utf8(buf).map_err(|_| invalid())
}
fn write_str(out: &mut impl Write, s: &str) -> std::io::Result<()> {
    let bytes = s.as_bytes();
    out.write_all(&(bytes.len() as u32).to_le_bytes())?;
    out.write_all(bytes)
}

fn encode_meta(meta: &DocumentMetadata) -> Vec<u8> {
    let mut buf = Vec::new();
    for s in [
        meta.format.as_str(),
        meta.author.as_str(),
        meta.title.as_str(),
        meta.description.as_str(),
        meta.date.as_str(),
        meta.place.as_str(),
        meta.software.as_str(),
    ] {
        let _ = write_str(&mut buf, s);
    }
    let flags = u8::from(meta.has_extra)
        | (u8::from(meta.has_comments_or_revisions) << 1)
        | (u8::from(meta.has_attachments) << 2)
        | (u8::from(meta.has_signatures) << 3)
        | (u8::from(meta.has_incremental_revisions) << 4);
    buf.push(flags);
    buf
}

fn decode_meta(mut bytes: &[u8]) -> Result<DocumentMetadata> {
    let format = read_str(&mut bytes, 32)?;
    let author = read_str(&mut bytes, MAX_FIELD_BYTES)?;
    let title = read_str(&mut bytes, MAX_FIELD_BYTES)?;
    let description = read_str(&mut bytes, MAX_FIELD_BYTES)?;
    let date = read_str(&mut bytes, MAX_FIELD_BYTES)?;
    let place = read_str(&mut bytes, MAX_FIELD_BYTES)?;
    let software = read_str(&mut bytes, MAX_FIELD_BYTES)?;
    let flags = read_u8(&mut bytes).map_err(|_| invalid())?;
    if !bytes.is_empty() { return Err(invalid()); }
    Ok(DocumentMetadata {
        format,
        author,
        title,
        description,
        date,
        place,
        software,
        has_extra: flags & 1 != 0,
        has_comments_or_revisions: flags & 2 != 0,
        has_attachments: flags & 4 != 0,
        has_signatures: flags & 8 != 0,
        has_incremental_revisions: flags & 16 != 0,
    })
}

fn status_of(err: &CoreError) -> u8 {
    match err.code {
        ErrorCode::LimitExceeded => 2,
        ErrorCode::Unsupported => 3,
        ErrorCode::Integrity => 4,
        _ => 1,
    }
}

fn error_from_status(code: u8) -> CoreError {
    match code {
        2 => large(),
        3 => unsupported(),
        4 => integrity(),
        _ => invalid(),
    }
}

/// Worker entry point invoked by `paranoic-pdf-worker --metadata` AFTER entering the sandbox.
#[doc(hidden)]
pub fn serve_worker(mut input: impl Read, mut output: impl Write) {
    let result: Result<Vec<u8>> = (|| {
        let op = read_u8(&mut input).map_err(CoreError::io)?;
        let mode_byte = read_u8(&mut input).map_err(CoreError::io)?;
        let mode = match mode_byte {
            0 => MetadataStripMode::Standard,
            1 => MetadataStripMode::Extended,
            _ => return Err(invalid()),
        };
        let name = read_str(&mut input, MAX_NAME_BYTES)?;
        let custom = if op == MetadataOperation::Replace as u8 {
            Some(CustomMetadata {
                author: read_str(&mut input, MAX_FIELD_BYTES)?,
                description: read_str(&mut input, MAX_FIELD_BYTES)?,
                date: read_str(&mut input, MAX_FIELD_BYTES)?,
                place: read_str(&mut input, MAX_FIELD_BYTES)?,
            })
        } else {
            None
        };
        let doc_len = read_u64(&mut input).map_err(CoreError::io)?;
        if doc_len > MAX_DOC_BYTES {
            return Err(large());
        }
        let mut doc = Zeroizing::new(vec![0u8; doc_len as usize]);
        input.read_exact(&mut doc).map_err(CoreError::io)?;

        match op {
            1 => {
                let meta = read_document_metadata(&name, &doc)?;
                Ok(encode_meta(&meta))
            }
            2 => strip_document_metadata_with_mode(&name, &doc, mode),
            3 => {
                let c = custom.as_ref().ok_or_else(invalid)?;
                write_document_metadata_with_mode(&name, &doc, c, mode)
            }
            _ => Err(invalid()),
        }
    })();

    let reply = match result {
        Ok(payload) => output
            .write_all(&[0])
            .and_then(|_| output.write_all(&(payload.len() as u64).to_le_bytes()))
            .and_then(|_| output.write_all(&payload)),
        Err(err) => output.write_all(&[status_of(&err)]),
    };
    // Keep child alive until host finishes reading and closes stdin (Android pipe semantics).
    if reply.and_then(|_| output.flush()).is_ok() {
        let _ = input.read(&mut [0]);
    }
}

fn call_worker(
    op: MetadataOperation,
    mode: MetadataStripMode,
    name: &str,
    custom: Option<&CustomMetadata>,
    bytes: &[u8],
    worker: &Path,
    host: Option<Arc<dyn WorkerHost>>,
) -> Result<Vec<u8>> {
    if bytes.len() as u64 > MAX_DOC_BYTES {
        return Err(large());
    }
    if name.len() > MAX_NAME_BYTES {
        return Err(invalid());
    }
    // Reserve heavy-operation memory budget (input + working copy + output, clamped to budget).
    let est = (bytes.len() as u64).saturating_mul(3).max(4 << 20);
    let _lease = DocumentResourceBudget::global().acquire(DocumentOpKind::Metadata, est)?;

    let mut process = WorkerProcess::spawn_metadata(worker, host)?;
    let (Some(mut stdin), Some(mut stdout)) = (process.stdin.take(), process.stdout.take()) else {
        return Err(unavailable());
    };

    let name_owned = name.to_owned();
    let custom_owned = custom.cloned();
    let payload_in = Zeroizing::new(bytes.to_vec());
    let (tx, rx) = mpsc::sync_channel(1);
    std::thread::Builder::new()
        .name("paranoic-meta-worker-io".into())
        .spawn(move || {
            let res: Result<Vec<u8>> = (|| {
                stdin.write_all(&[op as u8, match mode { MetadataStripMode::Standard => 0, MetadataStripMode::Extended => 1 }])
                    .map_err(|_| unavailable())?;
                write_str(&mut stdin, &name_owned).map_err(|_| unavailable())?;
                if let Some(c) = custom_owned {
                    write_str(&mut stdin, &c.author).map_err(|_| unavailable())?;
                    write_str(&mut stdin, &c.description).map_err(|_| unavailable())?;
                    write_str(&mut stdin, &c.date).map_err(|_| unavailable())?;
                    write_str(&mut stdin, &c.place).map_err(|_| unavailable())?;
                }
                stdin.write_all(&(payload_in.len() as u64).to_le_bytes()).map_err(|_| unavailable())?;
                stdin.write_all(&payload_in).and_then(|_| stdin.flush()).map_err(|_| unavailable())?;
                drop(payload_in);

                let status = read_u8(&mut stdout).map_err(|_| unavailable())?;
                if status != 0 {
                    return Err(error_from_status(status));
                }
                let out_len = read_u64(&mut stdout).map_err(|_| unavailable())?;
                if out_len > MAX_DOC_BYTES + (8 << 20) {
                    return Err(large());
                }
                let mut out = vec![0u8; out_len as usize];
                stdout.read_exact(&mut out).map_err(|_| unavailable())?;
                drop(stdin);
                Ok(out)
            })();
            let _ = tx.send(res);
        })
        .map_err(|_| unavailable())?;

    rx.recv_timeout(REQUEST_TIMEOUT).map_err(|_| unavailable())?
}

/// Inspects PDF/Office metadata inside the confined document worker.
pub fn inspect_isolated(
    name: &str,
    bytes: &[u8],
    worker: &Path,
    host: Option<Arc<dyn WorkerHost>>,
) -> Result<DocumentMetadata> {
    let raw = call_worker(MetadataOperation::Inspect, MetadataStripMode::Standard, name, None, bytes, worker, host)?;
    decode_meta(&raw)
}

/// Strips PDF/Office metadata inside the confined document worker (with independent post-verification).
pub fn strip_isolated(
    name: &str,
    bytes: &[u8],
    mode: MetadataStripMode,
    worker: &Path,
    host: Option<Arc<dyn WorkerHost>>,
) -> Result<Vec<u8>> {
    call_worker(MetadataOperation::Strip, mode, name, None, bytes, worker, host)
}

/// Strips and replaces PDF/Office metadata inside the confined document worker (with post-verification).
pub fn replace_isolated(
    name: &str,
    bytes: &[u8],
    custom: &CustomMetadata,
    mode: MetadataStripMode,
    worker: &Path,
    host: Option<Arc<dyn WorkerHost>>,
) -> Result<Vec<u8>> {
    call_worker(MetadataOperation::Replace, mode, name, Some(custom), bytes, worker, host)
}
