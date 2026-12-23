//! Word, Excel, ODS, EPUB and FB2 parsing in the confined worker (Office
//! was parsed inside the app process, unlike PDF and 7z). The app reads the bounded file into
//! memory, the worker (seccomp + rlimits on Linux/Android, job object + Low integrity on
//! Windows) parses it and returns only the view. A crash or exploit in a parser cannot read
//! the app's memory (keys, sessions). No worker, no parsing: fail closed, as for 7z.
//!
//! Protocol (stdin): u64 length, the limits as 16 little-endian u64, then the file bytes.
//! Reply (stdout): u8 status (0 ok, 1 invalid, 2 limit, 3 unavailable, 4 unsupported) +
//! u64 length + the encoded view. Everything decoded on the app side is bounded by the reply.
use std::{io::{Read, Write}, path::Path, sync::{mpsc, Arc}, time::Duration};
use zeroize::Zeroizing;
use crate::{CoreError, ErrorCode, Result};
use crate::office::{open_office, Block, OfficeLimits, OfficeView, Run, SheetView, WordView, WorkbookView};
use crate::worker_process::{WorkerHost, WorkerProcess};

const OFFICE_DEADLINE: Duration = Duration::from_secs(30);
const MAX_STYLE_CHARS: usize = 256;
const MAX_SHEET_NAME_CHARS: usize = 1024;
const MAX_HEADING_LEVEL: u8 = 9;
const MAX_REPLY_BYTES: u64 = 256 << 20;
const MAX_DECODED_MEM: u64 = 256 << 20;

/// Minimum wire encoding size (in bytes) of each decoded item kind.
const MIN_BLOCK_WIRE: usize = 5;
const MIN_RUN_WIRE: usize = 5;
const MIN_ROW_WIRE: usize = 4;
const MIN_CELL_WIRE: usize = 4;
const MIN_SHEET_WIRE: usize = 9;

fn invalid() -> CoreError { CoreError::new(ErrorCode::InvalidInput, "document rejected") }
fn large() -> CoreError { CoreError::new(ErrorCode::LimitExceeded, "document limit exceeded") }
fn unavailable() -> CoreError { CoreError::new(ErrorCode::Unsupported, "isolated document worker unavailable") }

fn limits_words(l: &OfficeLimits) -> [u64; 16] {
    [l.file_bytes, l.part_bytes, l.total_bytes, l.entries as u64, l.rows as u64, l.columns as u64, l.sheets as u64,
     l.cell_chars as u64, l.blocks as u64, l.text_chars as u64, l.cells as u64, l.xml_depth as u64,
     l.auxiliary_items as u64, l.auxiliary_bytes as u64, l.xml_events, 0]
}
fn limits_from(w: &[u64; 16]) -> OfficeLimits {
    let u = |v: u64| usize::try_from(v).unwrap_or(usize::MAX);
    OfficeLimits { file_bytes: w[0], part_bytes: w[1], total_bytes: w[2], entries: u(w[3]), rows: u(w[4]), columns: u(w[5]),
        sheets: u(w[6]), cell_chars: u(w[7]), blocks: u(w[8]), text_chars: u(w[9]), cells: u(w[10]), xml_depth: u(w[11]),
        auxiliary_items: u(w[12]), auxiliary_bytes: u(w[13]), xml_events: w[14] }
}
/// Bound on the encoded view: text, cell structure and images, with framing.
fn reply_cap(l: &OfficeLimits) -> u64 {
    (l.text_chars as u64).saturating_mul(4).saturating_add((l.cells as u64).saturating_mul(4))
        .saturating_add(l.total_bytes).saturating_add(4 << 20).min(MAX_REPLY_BYTES)
}

/// Shared in-memory allocation budget for decoding an untrusted worker reply.
fn memory_budget(l: &OfficeLimits) -> usize {
    let text_mem = (l.text_chars as u64).saturating_mul(4);
    let img_mem = l.total_bytes;
    let struct_mem = (l.blocks as u64).saturating_mul(std::mem::size_of::<Block>() as u64)
        .saturating_add((l.cells as u64).saturating_mul(std::mem::size_of::<String>() as u64))
        .saturating_add((l.rows as u64).saturating_mul(std::mem::size_of::<Vec<String>>() as u64))
        .saturating_add((l.sheets as u64).saturating_mul(std::mem::size_of::<SheetView>() as u64));
    let total = text_mem.saturating_add(img_mem).saturating_add(struct_mem).saturating_add(4 << 20).min(MAX_DECODED_MEM);
    usize::try_from(total).unwrap_or(MAX_DECODED_MEM as usize)
}

// ---------------------------------------------------------------- encoding

struct Out(Zeroizing<Vec<u8>>);
impl Out {
    fn u8(&mut self, v: u8) { self.0.push(v); }
    fn u32(&mut self, v: usize) { self.0.extend_from_slice(&(v as u32).to_le_bytes()); }
    fn bytes(&mut self, v: &[u8]) { self.u32(v.len()); self.0.extend_from_slice(v); }
    fn str(&mut self, v: &str) { self.bytes(v.as_bytes()); }
    fn rows(&mut self, rows: &[Vec<String>]) { self.u32(rows.len()); for row in rows { self.u32(row.len()); for cell in row { self.str(cell); } } }
}
fn encode(view: &OfficeView) -> Zeroizing<Vec<u8>> {
    let mut out = Out(Zeroizing::new(Vec::new()));
    match view {
        OfficeView::Word(word) => {
            out.u8(1); out.u8(u8::from(word.truncated)); out.u32(word.blocks.len());
            for block in &word.blocks {
                match block {
                    Block::Paragraph { style, heading, list, runs } => {
                        out.u8(1);
                        match style { Some(s) => { out.u8(1); out.str(s); } None => out.u8(0) }
                        match heading { Some(h) => { out.u8(1); out.u8(*h); } None => out.u8(0) }
                        out.u8(u8::from(*list)); out.u32(runs.len());
                        for run in runs { out.str(&run.text); out.u8(u8::from(run.bold) | u8::from(run.italic) << 1 | u8::from(run.underline) << 2); }
                    }
                    Block::Table { rows } => { out.u8(2); out.rows(rows); }
                    Block::Image { png, description } => { out.u8(3); out.bytes(png); out.str(description); }
                }
            }
        }
        OfficeView::Workbook(book) => {
            out.u8(2); out.u8(u8::from(book.truncated)); out.u32(book.sheets.len());
            for sheet in &book.sheets { out.str(&sheet.name); out.u8(u8::from(sheet.truncated)); out.rows(&sheet.rows); }
        }
    }
    out.0
}

struct In<'a> {
    data: &'a [u8],
    at: usize,
    limits: OfficeLimits,
    mem_left: usize,
    cells_left: usize,
    text_chars_left: usize,
    runs_left: usize,
    image_bytes_left: u64,
}
impl<'a> In<'a> {
    fn new(data: &'a [u8], limits: OfficeLimits) -> Self {
        let runs_cap = limits.text_chars.max(limits.blocks).min(2_000_000);
        Self {
            data,
            at: 0,
            limits,
            mem_left: memory_budget(&limits),
            cells_left: limits.cells,
            text_chars_left: limits.text_chars,
            runs_left: runs_cap,
            image_bytes_left: limits.total_bytes,
        }
    }
    fn remaining(&self) -> usize { self.data.len() - self.at }
    fn charge_mem(&mut self, bytes: usize) -> Result<()> {
        self.mem_left = self.mem_left.checked_sub(bytes).ok_or_else(large)?;
        Ok(())
    }
    fn vec_with_cap<T>(&mut self, count: usize) -> Result<Vec<T>> {
        let need = count.checked_mul(std::mem::size_of::<T>()).ok_or_else(large)?;
        self.charge_mem(need)?;
        let mut out = Vec::new();
        out.try_reserve_exact(count).map_err(|_| large())?;
        Ok(out)
    }
    fn take(&mut self, n: usize) -> Result<&'a [u8]> {
        let end = self.at.checked_add(n).filter(|&e| e <= self.data.len()).ok_or_else(invalid)?;
        let slice = &self.data[self.at..end]; self.at = end; Ok(slice)
    }
    fn u8(&mut self) -> Result<u8> { Ok(self.take(1)?[0]) }
    fn flag(&mut self) -> Result<bool> { match self.u8()? { 0 => Ok(false), 1 => Ok(true), _ => Err(invalid()) } }
    /// Validates count against BOTH the semantic limit (`max_items`) and the minimum
    /// encoded byte footprint (`min_wire_bytes`) before any allocation.
    fn count(&mut self, max_items: usize, min_wire_bytes: usize) -> Result<usize> {
        let b = self.take(4)?;
        let n = u32::from_le_bytes([b[0], b[1], b[2], b[3]]) as usize;
        if n > max_items { return Err(large()); }
        match n.checked_mul(min_wire_bytes) {
            Some(need) if need <= self.remaining() => Ok(n),
            _ => Err(invalid()),
        }
    }
    fn bytes(&mut self, max_bytes: usize) -> Result<&'a [u8]> {
        let n = self.count(max_bytes, 1)?;
        self.take(n)
    }
    fn str_bounded(&mut self, max_chars: Option<usize>, charge_text: bool) -> Result<String> {
        let max_bytes = max_chars.map(|c| c.saturating_mul(4)).unwrap_or(self.mem_left).min(self.mem_left);
        let raw = self.bytes(max_bytes)?;
        let text = std::str::from_utf8(raw).map_err(|_| invalid())?;
        let chars = text.chars().count();
        if max_chars.is_some_and(|cap| chars > cap) { return Err(large()); }
        if charge_text {
            self.text_chars_left = self.text_chars_left.checked_sub(chars).ok_or_else(large)?;
        }
        self.charge_mem(raw.len())?;
        let mut out = String::new();
        out.try_reserve_exact(raw.len()).map_err(|_| large())?;
        out.push_str(text);
        Ok(out)
    }
    fn rows(&mut self) -> Result<Vec<Vec<String>>> {
        let n = self.count(self.limits.rows, MIN_ROW_WIRE)?;
        let mut rows = self.vec_with_cap::<Vec<String>>(n)?;
        for _ in 0..n {
            let c = self.count(self.limits.columns, MIN_CELL_WIRE)?;
            self.cells_left = self.cells_left.checked_sub(c).ok_or_else(large)?;
            let mut row = self.vec_with_cap::<String>(c)?;
            for _ in 0..c { row.push(self.str_bounded(Some(self.limits.cell_chars), true)?); }
            rows.push(row);
        }
        Ok(rows)
    }
}

/// Decodes and validates a worker-encoded Office view under `limits` and a shared
/// memory budget. Never allocates based on unchecked worker counts.
pub fn decode_view(data: &[u8], limits: &OfficeLimits) -> Result<OfficeView> {
    limits.validate()?;
    if data.len() as u64 > reply_cap(limits) { return Err(large()); }
    let mut input = In::new(data, *limits);
    let view = match input.u8()? {
        1 => {
            let truncated = input.flag()?;
            let count = input.count(limits.blocks, MIN_BLOCK_WIRE)?;
            let mut word = WordView { blocks: input.vec_with_cap(count)?, truncated };
            for _ in 0..count {
                let block = match input.u8()? {
                    1 => {
                        let style = if input.flag()? { Some(input.str_bounded(Some(MAX_STYLE_CHARS), false)?) } else { None };
                        let heading = if input.flag()? {
                            let h = input.u8()?;
                            if h > MAX_HEADING_LEVEL { return Err(invalid()); }
                            Some(h)
                        } else { None };
                        let list = input.flag()?;
                        let n = input.count(input.runs_left, MIN_RUN_WIRE)?;
                        input.runs_left = input.runs_left.checked_sub(n).ok_or_else(large)?;
                        let mut runs = input.vec_with_cap::<Run>(n)?;
                        for _ in 0..n {
                            let text = input.str_bounded(None, true)?;
                            let flags = input.u8()?;
                            if flags > 7 { return Err(invalid()); }
                            runs.push(Run { text, bold: flags & 1 != 0, italic: flags & 2 != 0, underline: flags & 4 != 0 });
                        }
                        Block::Paragraph { style, heading, list, runs }
                    }
                    2 => Block::Table { rows: input.rows()? },
                    3 => {
                        let cap = usize::try_from(limits.part_bytes.min(input.image_bytes_left))
                            .unwrap_or(usize::MAX).min(input.mem_left);
                        let raw = input.bytes(cap)?;
                        input.image_bytes_left = input.image_bytes_left.checked_sub(raw.len() as u64).ok_or_else(large)?;
                        let mut png = input.vec_with_cap::<u8>(raw.len())?;
                        png.extend_from_slice(raw);
                        Block::Image { png: Zeroizing::new(png), description: input.str_bounded(Some(limits.cell_chars), true)? }
                    }
                    _ => return Err(invalid()),
                };
                word.blocks.push(block);
            }
            OfficeView::Word(word)
        }
        2 => {
            let truncated = input.flag()?;
            let count = input.count(limits.sheets, MIN_SHEET_WIRE)?;
            let mut book = WorkbookView { sheets: input.vec_with_cap(count)?, truncated };
            for _ in 0..count {
                let name = input.str_bounded(Some(MAX_SHEET_NAME_CHARS), false)?;
                let truncated = input.flag()?;
                book.sheets.push(SheetView { name, truncated, rows: input.rows()? });
            }
            OfficeView::Workbook(book)
        }
        _ => return Err(invalid()),
    };
    if input.at != data.len() { return Err(invalid()); }
    Ok(view)
}

fn status_of(error: &CoreError) -> u8 {
    match error.code { ErrorCode::LimitExceeded => 2, ErrorCode::Unsupported => 4, _ => 1 }
}
fn error_of(status: u8) -> CoreError {
    match status {
        2 => large(),
        3 => unavailable(),
        4 => CoreError::new(ErrorCode::Unsupported, "document kind not supported"),
        _ => invalid(),
    }
}

// ---------------------------------------------------------------- worker side

/// Runs inside the confined worker (`--office`). Reads one request, answers once, exits.
pub fn serve_worker(mut input: impl Read, mut output: impl Write) {
    let mut reply = |status: u8, payload: &[u8]| {
        let _ = output.write_all(&[status]).and_then(|_| output.write_all(&(payload.len() as u64).to_le_bytes()))
            .and_then(|_| output.write_all(payload)).and_then(|_| output.flush());
    };
    let mut word = [0u8; 8];
    if input.read_exact(&mut word).is_err() { return; }
    let length = u64::from_le_bytes(word);
    let mut raw = [0u64; 16];
    for slot in &mut raw { if input.read_exact(&mut word).is_err() { return; } *slot = u64::from_le_bytes(word); }
    let limits = limits_from(&raw);
    if limits.validate().is_err() { reply(1, &[]); return; }
    if length > limits.file_bytes || length > 1 << 30 { reply(2, &[]); return; }
    let mut data = Zeroizing::new(Vec::new());
    if data.try_reserve_exact(length as usize).is_err() { reply(2, &[]); return; }
    data.resize(length as usize, 0);
    if input.read_exact(&mut data).is_err() { return; }
    match open_office(std::io::Cursor::new(&data[..]), limits, || Ok(())) {
        Ok(view) => {
            let encoded = encode(&view);
            if encoded.len() as u64 > reply_cap(&limits) { reply(2, &[]); } else { reply(0, &encoded); }
        }
        Err(error) => reply(status_of(&error), &[]),
    }
}

// ---------------------------------------------------------------- app side

/// Parse `data` (already read, bounded by `limits.file_bytes`) in the confined worker
/// with a strict end-to-end IPC deadline.
/// `worker`: absolute path of `paranoic-pdf-worker`; Android passes its isolated-service host.
pub fn open_office_isolated(data: &[u8], limits: OfficeLimits, worker: &Path, host: Option<Arc<dyn WorkerHost>>) -> Result<OfficeView> {
    open_office_isolated_with_deadline(data, limits, worker, host, OFFICE_DEADLINE)
}

/// Same as [`open_office_isolated`], with an explicit IPC deadline. On expiry, crash, or
/// protocol violation the worker is killed immediately and its pipes/slot are released.
pub fn open_office_isolated_with_deadline(data: &[u8], limits: OfficeLimits, worker: &Path,
    host: Option<Arc<dyn WorkerHost>>, deadline: Duration) -> Result<OfficeView> {
    limits.validate()?;
    if data.len() as u64 > limits.file_bytes { return Err(large()); }
    if worker.as_os_str().is_empty() { return Err(unavailable()); }
    let est = (data.len() as u64).saturating_mul(3).clamp(8 << 20, 96 << 20);
    let _lease = crate::budget::DocumentResourceBudget::global().acquire(crate::budget::DocumentOpKind::Office, est)?;
    let mut request = Zeroizing::new(Vec::new());
    let req_len = (8usize * 17).checked_add(data.len()).ok_or_else(large)?;
    request.try_reserve_exact(req_len).map_err(|_| large())?;
    request.extend_from_slice(&(data.len() as u64).to_le_bytes());
    for word in limits_words(&limits) { request.extend_from_slice(&word.to_le_bytes()); }
    request.extend_from_slice(data);

    let mut child = WorkerProcess::spawn_office(worker, host)?;
    let (Some(mut stdin), Some(mut stdout)) = (child.stdin.take(), child.stdout.take()) else {
        let _ = child.kill(); let _ = child.wait(); return Err(unavailable());
    };
    let cap = reply_cap(&limits);
    let (reply_tx, reply_rx) = mpsc::sync_channel::<Result<Zeroizing<Vec<u8>>>>(1);
    let writer = std::thread::Builder::new().name("paranoic-office-req".into()).spawn(move || {
        // Ends once the request is written (EOF signals completion) or the pipe breaks on kill.
        let _ = stdin.write_all(&request).and_then(|_| stdin.flush());
        drop(stdin);
    });
    if writer.is_err() {
        let _ = child.kill(); let _ = child.wait();
        return Err(unavailable());
    }
    let reader = std::thread::Builder::new().name("paranoic-office-rep".into()).spawn(move || {
        let result: Result<Zeroizing<Vec<u8>>> = (|| {
            let mut head = [0u8; 9];
            stdout.read_exact(&mut head).map_err(|_| unavailable())?;
            let length = u64::from_le_bytes([head[1], head[2], head[3], head[4], head[5], head[6], head[7], head[8]]);
            if head[0] != 0 {
                if length != 0 { return Err(invalid()); }
                return Err(error_of(head[0]));
            }
            if length > cap { return Err(large()); }
            let len = usize::try_from(length).map_err(|_| large())?;
            let mut payload = Zeroizing::new(Vec::new());
            payload.try_reserve_exact(len).map_err(|_| large())?;
            payload.resize(len, 0);
            stdout.read_exact(&mut payload).map_err(|_| unavailable())?;
            Ok(payload)
        })();
        let _ = reply_tx.send(result);
    });
    if reader.is_err() {
        let _ = child.kill(); let _ = child.wait();
        return Err(unavailable());
    }
    let payload = match reply_rx.recv_timeout(deadline) {
        Ok(Ok(payload)) => payload,
        Ok(Err(err)) => { let _ = child.kill(); let _ = child.wait(); return Err(err); }
        Err(_) => { let _ = child.kill(); let _ = child.wait(); return Err(unavailable()); }
    };
    let _ = child.kill();
    let _ = child.wait();
    decode_view(&payload, &limits)
}

