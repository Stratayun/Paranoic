//! Transfer between the owner's devices by QR code over the local network (protocol and crypto in the core).

use crate::{App, Result, Spot};
use std::sync::Arc;

/// A shown code: the session id, the text inside the QR, and its modules (`size`×`size`, row by row).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TransferOffer { pub id: String, pub payload: String, pub size: u32, pub modules: Vec<bool> }

/// Terminal or in-progress transfer outcome, distinguishing partial saves from complete failures.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TransferOutcome {
    InProgress,
    Completed,
    Partial,
    Cancelled,
    Failed,
}

impl TransferOutcome {
    fn from_code(code: u8) -> Self {
        match code {
            paranoic_bridge::OUTCOME_COMPLETED => Self::Completed,
            paranoic_bridge::OUTCOME_PARTIAL => Self::Partial,
            paranoic_bridge::OUTCOME_CANCELLED => Self::Cancelled,
            paranoic_bridge::OUTCOME_FAILED => Self::Failed,
            _ => Self::InProgress,
        }
    }
}

/// One normalized entry of the full incoming transfer manifest.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TransferManifestItem {
    pub name: String,
    pub size: u64,
}

/// Paginated slice of the incoming transfer manifest held in Rust.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TransferManifestPage {
    pub items: Vec<TransferManifestItem>,
    pub total: u32,
    pub offset: u32,
    pub digest: String,
}

/// Incoming file held in staging awaiting explicit owner approval because it triggered
/// a `warning` or `uninspectable` verdict in the unified incoming security filter.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TransferFileWarning {
    pub file_name: String,
    pub verdict: String,
    pub issues: Vec<String>,
}

/// `phase`: 1 waiting, 2 transferring, 3 done, 4 failed, 5 cancelled, 6 awaiting manifest confirmation,
/// 7 awaiting file security warning confirmation.
/// `error`: 0 none, 1 authentication, 2 timeout, 3 declined, 4 integrity, 5 network, 6 storage,
/// 7 limits, 8 invalid code.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TransferStatus {
    pub phase: u8,
    pub outcome: TransferOutcome,
    pub files_done: u32,
    pub files_total: u32,
    pub bytes_done: u64,
    pub bytes_total: u64,
    pub current: String,
    pub stored: Vec<String>,
    pub error: u8,
    pub manifest_digest: String,
    pub pending_warning: Option<TransferFileWarning>,
}

impl App {
    /// Shows a code: this device sends `files` (`send`) or receives into `target`. `hosts`: this device's local IPs.
    pub fn transfer_offer(&self, send: bool, hosts: Vec<String>, files: Vec<Spot>, target: Option<Spot>) -> Result<TransferOffer> {
        let o = Arc::clone(&self.runtime).transfer_offer(send, hosts, files.into_iter().map(Into::into).collect(), target.map(Into::into))?;
        Ok(TransferOffer { id: o.id, payload: o.payload, size: o.qr_size, modules: o.qr.into_iter().map(|m| m != 0).collect() })
    }

    /// Whether a scanned code wants this device to receive (true) or to send.
    pub fn transfer_code(&self, payload: String) -> Result<bool> { Ok(self.runtime.transfer_code(payload)?.we_receive) }

    /// Joins a scanned code: sends `files` or receives into `target`, as the code asks. Returns the session id.
    pub fn transfer_join(&self, payload: String, files: Vec<Spot>, target: Option<Spot>) -> Result<String> {
        Ok(Arc::clone(&self.runtime).transfer_join(payload, files.into_iter().map(Into::into).collect(), target.map(Into::into))?)
    }

    pub fn transfer_status(&self, id: String) -> Result<TransferStatus> {
        let s = self.runtime.transfer_status(id)?;
        Ok(TransferStatus {
            phase: s.phase,
            outcome: TransferOutcome::from_code(s.outcome),
            files_done: s.files_done,
            files_total: s.files_total,
            bytes_done: s.bytes_done,
            bytes_total: s.bytes_total,
            current: s.current,
            stored: s.stored,
            error: s.error,
            manifest_digest: s.manifest_digest,
            pending_warning: s.pending_warning.map(|w| TransferFileWarning {
                file_name: w.file_name,
                verdict: w.verdict,
                issues: w.issues,
            }),
        })
    }

    /// Reads a page of the full incoming transfer manifest stored in Rust.
    pub fn transfer_manifest_page(&self, id: String, offset: u32, limit: u32) -> Result<TransferManifestPage> {
        let page = self.runtime.transfer_manifest_page(id, offset, limit)?;
        Ok(TransferManifestPage {
            items: page.items.into_iter().map(|i| TransferManifestItem { name: i.name, size: i.size }).collect(),
            total: page.total,
            offset: page.offset,
            digest: page.digest,
        })
    }

    /// Confirms an incoming transfer manifest awaiting approval (phase 6), bound to `manifest_digest`.
    pub fn transfer_accept(&self, id: String, manifest_digest: String) -> Result<()> {
        Ok(self.runtime.transfer_accept(id, manifest_digest)?)
    }

    /// Owner's decision on a `warning` or `uninspectable` incoming file (phase 7).
    pub fn transfer_decide_warning(&self, id: String, allow: bool) -> Result<()> {
        Ok(self.runtime.transfer_decide_warning(id, allow)?)
    }

    pub fn transfer_cancel(&self, id: String) { self.runtime.transfer_cancel(id) }

    /// A transfer code in a grayscale camera frame, if any; the frame is not kept.
    pub fn qr_decode(&self, gray: Vec<u8>, width: u32, height: u32) -> Option<String> { self.runtime.qr_decode(gray, width, height) }

    /// A Paranoic key card (`PRNKEY1:...`) in a grayscale camera frame, if any; the frame is not kept.
    pub fn qr_decode_key(&self, gray: Vec<u8>, width: u32, height: u32) -> Option<String> { self.runtime.qr_decode_key(gray, width, height) }
}
