//! Own servers (WebDAV, Nextcloud). Files move to and from them by hand, as ordinary jobs.

use super::app::app;
use super::model::{Place, Result};
pub use paranoic_app::{OfflineServer, SavedServer, ServerCertInfo};

#[flutter_rust_bridge::frb(mirror(OfflineServer))]
pub struct _OfflineServer { pub id: String, pub label: String }

#[flutter_rust_bridge::frb(mirror(ServerCertInfo))]
pub struct _ServerCertInfo {
    pub host: String,
    pub port: u16,
    pub sha256_hex: String,
    pub sha256_colon: String,
    pub trusted_by_ca: bool,
}

#[flutter_rust_bridge::frb(mirror(SavedServer))]
pub struct _SavedServer {
    pub id: String,
    pub label: String,
    pub url: String,
    pub user: String,
    pub connected: bool,
    pub remember_password: bool,
    pub pinned_cert: Option<String>,
}

/// Probes an `https://` server's TLS certificate without sending HTTP bytes or credentials.
pub fn probe_server_cert(url: String) -> Result<ServerCertInfo> { Ok(app()?.probe_server_cert(url)?) }
/// Connects a WebDAV server; the password or token is sealed with the device key.
pub fn attach_webdav(url: String, user: String, secret: Vec<u8>) -> Result<Place> { Ok(app()?.attach_webdav(url, user, secret)?.into()) }
/// Connects a WebDAV server with explicit password persistence and optional pinned certificate SHA-256.
pub fn attach_webdav_with_options(
    url: String,
    user: String,
    secret: Vec<u8>,
    remember_password: bool,
    cert_sha256: Option<String>,
) -> Result<Place> {
    Ok(app()?.attach_webdav_with_options(url, user, secret, remember_password, cert_sha256)?.into())
}
/// All saved servers (connected or not). No network, no secrets.
pub fn saved_servers() -> Result<Vec<SavedServer>> { Ok(app()?.saved_servers()?) }
/// Connects one saved server on explicit user action (supply `secret` for ask-every-time servers).
pub fn connect_server(place_id: String, secret: Option<Vec<u8>>) -> Result<Place> { Ok(app()?.connect_server(place_id, secret)?.into()) }
/// Disconnects a connected server without forgetting it.
pub fn disconnect_server(place_id: String) -> Result<()> { Ok(app()?.disconnect_server(place_id)?) }
pub fn reconnect_servers() -> Result<u32> { Ok(app()?.reconnect_servers()?) }
/// Connected servers among the places.
/// Whether a connected server keeps deleted files in its own trash.
pub fn server_keeps_trash(place_id: String) -> Result<bool> { Ok(app()?.server_keeps_trash(place_id)) }
pub fn servers() -> Result<Vec<Place>> { Ok(app()?.servers()?.into_iter().map(Into::into).collect()) }
pub fn offline_servers() -> Result<Vec<OfflineServer>> { Ok(app()?.offline_servers()?) }
/// Forgets a saved server or place; nothing on it is touched.
pub fn forget_place(place_id: String) -> Result<()> { Ok(app()?.forget_place(place_id)?) }
