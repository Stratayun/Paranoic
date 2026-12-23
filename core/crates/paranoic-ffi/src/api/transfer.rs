//! Transfer between the owner's devices by QR code over the local network.

use super::app::app;
use super::model::{Result, Spot};
pub use paranoic_app::{
    TransferFileWarning, TransferManifestItem, TransferManifestPage, TransferOffer,
    TransferOutcome, TransferStatus,
};

#[flutter_rust_bridge::frb(mirror(TransferOffer))]
pub struct _TransferOffer { pub id: String, pub payload: String, pub size: u32, pub modules: Vec<bool> }

#[flutter_rust_bridge::frb(mirror(TransferOutcome))]
pub enum _TransferOutcome { InProgress, Completed, Partial, Cancelled, Failed }

#[flutter_rust_bridge::frb(mirror(TransferManifestItem))]
pub struct _TransferManifestItem { pub name: String, pub size: u64 }

#[flutter_rust_bridge::frb(mirror(TransferManifestPage))]
pub struct _TransferManifestPage {
    pub items: Vec<TransferManifestItem>,
    pub total: u32,
    pub offset: u32,
    pub digest: String,
}

#[flutter_rust_bridge::frb(mirror(TransferFileWarning))]
pub struct _TransferFileWarning {
    pub file_name: String,
    pub verdict: String,
    pub issues: Vec<String>,
}

#[flutter_rust_bridge::frb(mirror(TransferStatus))]
pub struct _TransferStatus {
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

pub fn transfer_offer(send: bool, hosts: Vec<String>, files: Vec<Spot>, target: Option<Spot>) -> Result<TransferOffer> {
    Ok(app()?.transfer_offer(send, hosts, files.into_iter().map(Into::into).collect(), target.map(Into::into))?)
}
/// Whether a scanned code wants this device to receive (true) or to send.
pub fn transfer_code(payload: String) -> Result<bool> { Ok(app()?.transfer_code(payload)?) }
pub fn transfer_join(payload: String, files: Vec<Spot>, target: Option<Spot>) -> Result<String> {
    Ok(app()?.transfer_join(payload, files.into_iter().map(Into::into).collect(), target.map(Into::into))?)
}
pub fn transfer_status(id: String) -> Result<TransferStatus> { Ok(app()?.transfer_status(id)?) }
pub fn transfer_manifest_page(id: String, offset: u32, limit: u32) -> Result<TransferManifestPage> {
    Ok(app()?.transfer_manifest_page(id, offset, limit)?)
}
pub fn transfer_accept(id: String, manifest_digest: String) -> Result<()> {
    Ok(app()?.transfer_accept(id, manifest_digest)?)
}
pub fn transfer_decide_warning(id: String, allow: bool) -> Result<()> {
    Ok(app()?.transfer_decide_warning(id, allow)?)
}
pub fn transfer_cancel(id: String) -> Result<()> { app()?.transfer_cancel(id); Ok(()) }
/// A transfer code in a grayscale frame (one byte per pixel), if any.
pub fn qr_decode(gray: Vec<u8>, width: u32, height: u32) -> Result<Option<String>> { Ok(app()?.qr_decode(gray, width, height)) }
/// A Paranoic key card (`PRNKEY1:...`) in a grayscale frame, if any.
pub fn qr_decode_key(gray: Vec<u8>, width: u32, height: u32) -> Result<Option<String>> { Ok(app()?.qr_decode_key(gray, width, height)) }
