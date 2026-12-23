//! Own servers (WebDAV, Nextcloud) as places. Files move to and from them by hand, as ordinary jobs.
//! Network connections happen ONLY on explicit user action. Passwords are sealed with the
//! device key when remembered, or kept only in RAM until lock/disconnect when "ask every time".

use crate::events::AppEvent;
use crate::secret::password;
use crate::{App, Place, Result};

/// A saved server that is not connected now (unreachable, refused, ask-every-time, or not yet opened).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OfflineServer { pub id: String, pub label: String }

/// Result of a TLS-only certificate probe of an `https://` server (no HTTP bytes or credentials sent).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ServerCertInfo {
    pub host: String,
    pub port: u16,
    pub sha256_hex: String,
    pub sha256_colon: String,
    pub trusted_by_ca: bool,
}

/// Full metadata of a saved own/WebDAV server (connected or not).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SavedServer {
    pub id: String,
    pub label: String,
    pub url: String,
    pub user: String,
    pub connected: bool,
    pub remember_password: bool,
    pub pinned_cert: Option<String>,
}

impl App {
    /// Probes an `https://` server's TLS certificate so the owner can inspect and pin a custom home cert.
    pub fn probe_server_cert(&self, url: String) -> Result<ServerCertInfo> {
        let info = self.runtime.probe_server_cert(url)?;
        Ok(ServerCertInfo {
            host: info.host,
            port: info.port,
            sha256_hex: info.sha256_hex,
            sha256_colon: info.sha256_colon,
            trusted_by_ca: info.trusted_by_ca,
        })
    }

    /// Connects a WebDAV server with default options (remember password sealed with device key, public CA).
    pub fn attach_webdav(&self, url: String, user: String, secret: Vec<u8>) -> Result<Place> {
        self.attach_webdav_with_options(url, user, secret, true, None)
    }

    /// Connects a WebDAV server with explicit password persistence and optional pinned certificate SHA-256.
    pub fn attach_webdav_with_options(
        &self,
        url: String,
        user: String,
        secret: Vec<u8>,
        remember_password: bool,
        cert_sha256: Option<String>,
    ) -> Result<Place> {
        let secret = password(secret)?;
        let attached = self.runtime.attach_webdav_with_options(
            url,
            user,
            secret.to_string(),
            remember_password,
            cert_sha256,
        )?;
        self.places.save(self.runtime.grants()?)?;
        self.events.send(AppEvent::PlacesChanged);
        Ok(attached.space.into())
    }

    /// All saved own/WebDAV servers (both connected and disconnected). No network, no secrets.
    pub fn saved_servers(&self) -> Result<Vec<SavedServer>> {
        Ok(self.runtime.saved_servers()?.into_iter().map(|s| SavedServer {
            id: s.id,
            label: s.label,
            url: s.url,
            user: s.user,
            connected: s.connected,
            remember_password: s.remember_password,
            pinned_cert: s.pinned_cert,
        }).collect())
    }

    /// Connects one saved server on explicit user action. For "ask every time" servers, pass `secret`.
    /// If the server's pinned certificate changed, returns `AppError::CertMismatch`.
    pub fn connect_server(&self, place_id: String, secret: Option<Vec<u8>>) -> Result<Place> {
        let override_secret = match secret {
            Some(bytes) if !bytes.is_empty() => Some(password(bytes)?.to_string()),
            _ => None,
        };
        let space = self.runtime.connect_cloud(place_id, override_secret)?;
        self.events.send(AppEvent::PlacesChanged);
        Ok(space.into())
    }

    /// Disconnects a connected server without forgetting it.
    pub fn disconnect_server(&self, place_id: String) -> Result<()> {
        self.runtime.disconnect_cloud(place_id)?;
        self.events.send(AppEvent::PlacesChanged);
        Ok(())
    }

    /// Connects saved servers that have a remembered password (only on explicit user action).
    pub fn reconnect_servers(&self) -> Result<u32> {
        let connected = self.runtime.reconnect_cloud()?.len() as u32;
        if connected > 0 { self.events.send(AppEvent::PlacesChanged); }
        Ok(connected)
    }

    /// Whether a connected server keeps deleted files in its own trash; unknown and unconnected ones do not.
    pub fn server_keeps_trash(&self, place_id: String) -> bool { self.runtime.server_keeps_trash(&place_id).unwrap_or(false) }

    /// Connected servers among the places.
    pub fn servers(&self) -> Result<Vec<Place>> {
        let ids: Vec<String> = self.runtime.grants()?.into_iter().filter(|g| g.reference.starts_with("webdav:")).map(|g| g.id).collect();
        Ok(self.places()?.into_iter().filter(|p| ids.contains(&p.id)).collect())
    }

    pub fn offline_servers(&self) -> Result<Vec<OfflineServer>> {
        Ok(self.runtime.offline_servers()?.into_iter().map(|s| OfflineServer { id: s.id, label: s.label }).collect())
    }

    /// Forgets a saved server or place, connected or not; nothing on it is touched.
    pub fn forget_place(&self, place_id: String) -> Result<()> { self.detach(place_id) }
}
