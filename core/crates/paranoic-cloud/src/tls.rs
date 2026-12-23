//! Custom TLS certificate probing (TOFU) and strict SHA-256 leaf pinning for own servers.
//!
//! * `probe_server_cert` performs a TLS-only handshake (no HTTP bytes, no credentials), checks
//!   whether the certificate chains to public WebPKI roots, and returns the leaf SHA-256 fingerprint.
//! * `pinned_tls_config` builds a `rustls::ClientConfig` that accepts ONLY the exact pinned leaf
//!   certificate SHA-256 while still verifying TLS 1.2/1.3 handshake signatures. Any change in the
//!   server certificate aborts the handshake BEFORE any request or password is sent and records the
//!   observed fingerprint so the caller can raise a clear MitM / interception warning.

use std::fmt;
use std::io;
use std::net::{TcpStream, ToSocketAddrs};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use reqwest::Url;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::client::WebPkiServerVerifier;
use rustls::crypto::{verify_tls12_signature, verify_tls13_signature, WebPkiSupportedAlgorithms};
use rustls::{CertificateError, ClientConfig, ClientConnection, DigitallySignedStruct, OtherError, RootCertStore, SignatureScheme, StreamOwned};
use rustls_pki_types::{CertificateDer, ServerName, UnixTime};
use sha2::{Digest, Sha256};

use crate::{CoreError, ErrorCode, Result};

/// Fixed error message marker for a pinned certificate change (MitM / unannounced rotation).
pub const CERT_MISMATCH_MARKER: &str = "server TLS certificate changed; possible interception";

/// True when `error` indicates a pinned server certificate mismatch.
pub fn is_cert_mismatch(error: &CoreError) -> bool {
    error.code == ErrorCode::Integrity && error.message == CERT_MISMATCH_MARKER
}

/// Result of a TLS-only probe of an `https://` server.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CertProbe {
    pub host: String,
    pub port: u16,
    /// Lowercase 64-character hex SHA-256 of the leaf DER certificate.
    pub sha256_hex: String,
    /// Human-readable colon-separated uppercase SHA-256 (`AA:BB:...`).
    pub sha256_colon: String,
    /// True when standard public WebPKI CA + hostname verification succeeded.
    pub trusted_by_ca: bool,
}

/// Parses a 64-hex SHA-256 fingerprint (ignoring optional `:` or whitespace separators).
pub fn parse_cert_sha256(text: &str) -> Result<[u8; 32]> {
    let hex: String = text.chars().filter(|c| !c.is_whitespace() && *c != ':').collect();
    if hex.len() != 64 || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(CoreError::new(ErrorCode::InvalidInput, "invalid certificate SHA-256 fingerprint"));
    }
    let mut out = [0u8; 32];
    for (i, slot) in out.iter_mut().enumerate() {
        let pair = hex.get(i * 2..i * 2 + 2).ok_or_else(|| CoreError::new(ErrorCode::InvalidInput, "invalid hex"))?;
        *slot = u8::from_str_radix(pair, 16).map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid hex"))?;
    }
    Ok(out)
}

pub fn format_cert_sha256_hex(digest: &[u8; 32]) -> String {
    let mut s = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write as _;
        let _ = write!(&mut s, "{b:02x}");
    }
    s
}

pub fn format_cert_sha256_colon(digest: &[u8; 32]) -> String {
    let mut s = String::with_capacity(95);
    for (i, b) in digest.iter().enumerate() {
        use std::fmt::Write as _;
        if i > 0 { s.push(':'); }
        let _ = write!(&mut s, "{b:02X}");
    }
    s
}

/// Performs a TLS-only handshake (sending zero HTTP bytes or credentials) and returns the
/// presented leaf certificate SHA-256 fingerprint and whether public CAs trust it.
pub fn probe_server_cert(https_url: &str) -> Result<CertProbe> {
    let url = Url::parse(https_url).map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid server URL"))?;
    if url.scheme() != "https" {
        return Err(CoreError::new(ErrorCode::InvalidInput, "certificate probe requires https URL"));
    }
    let raw_host = url.host_str().ok_or_else(|| CoreError::new(ErrorCode::InvalidInput, "missing server host"))?;
    let host = raw_host.trim_start_matches('[').trim_end_matches(']').to_owned();
    let port = url.port_or_known_default().unwrap_or(443);

    let addrs: Vec<_> = (host.as_str(), port)
        .to_socket_addrs()
        .map_err(|_| CoreError::new(ErrorCode::Io, "cannot resolve server host"))?
        .collect();
    if addrs.is_empty() {
        return Err(CoreError::new(ErrorCode::Io, "cannot resolve server host"));
    }

    let timeout = Duration::from_secs(15);
    let mut tcp = None;
    for addr in addrs {
        if let Ok(stream) = TcpStream::connect_timeout(&addr, timeout) {
            let _ = stream.set_read_timeout(Some(timeout));
            let _ = stream.set_write_timeout(Some(timeout));
            tcp = Some(stream);
            break;
        }
    }
    let tcp = tcp.ok_or_else(|| CoreError::new(ErrorCode::Io, "cannot connect to server"))?;

    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let mut roots = RootCertStore::empty();
    roots.extend(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
    let webpki = WebPkiServerVerifier::builder_with_provider(Arc::new(roots), Arc::clone(&provider))
        .build()
        .map_err(|_| CoreError::new(ErrorCode::Io, "TLS verifier unavailable"))?;

    let observed = Arc::new(Mutex::new(None::<([u8; 32], bool)>));
    let verifier = Arc::new(ProbeCertVerifier {
        webpki,
        algs: provider.signature_verification_algorithms,
        observed: Arc::clone(&observed),
    });

    let config = ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .map_err(|_| CoreError::new(ErrorCode::Io, "TLS protocol versions unavailable"))?
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth();

    let server_name = ServerName::try_from(host.clone())
        .map_err(|_| CoreError::new(ErrorCode::InvalidInput, "invalid TLS server name"))?;
    let conn = ClientConnection::new(Arc::new(config), server_name)
        .map_err(|_| CoreError::new(ErrorCode::Io, "TLS handshake init failed"))?;
    let mut tls = StreamOwned::new(conn, tcp);
    while tls.conn.is_handshaking() {
        tls.conn.complete_io(&mut tls.sock).map_err(|e| {
            if e.kind() == io::ErrorKind::TimedOut {
                CoreError::new(ErrorCode::Io, "TLS handshake timed out")
            } else {
                CoreError::new(ErrorCode::Io, "TLS handshake failed")
            }
        })?;
    }
    // Close cleanly without sending any HTTP request or credentials.
    tls.conn.send_close_notify();
    let _ = tls.conn.complete_io(&mut tls.sock);

    let (digest, trusted_by_ca) = observed
        .lock()
        .ok()
        .and_then(|g| *g)
        .ok_or_else(|| CoreError::new(ErrorCode::Io, "server presented no certificate"))?;

    Ok(CertProbe {
        host,
        port,
        sha256_hex: format_cert_sha256_hex(&digest),
        sha256_colon: format_cert_sha256_colon(&digest),
        trusted_by_ca,
    })
}

type ProbeSlot = Arc<Mutex<Option<([u8; 32], bool)>>>;

/// Builds a `rustls::ClientConfig` strictly pinned to `expected_sha256`.
/// Certificate mismatches are attached directly to the connection's `PinMismatchError` so parallel
/// requests on the same `Http` client never race on shared error state.
pub(crate) fn pinned_tls_config(expected_sha256: [u8; 32]) -> Result<ClientConfig> {
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let verifier = Arc::new(PinnedCertVerifier {
        expected: expected_sha256,
        algs: provider.signature_verification_algorithms,
    });
    let config = ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .map_err(|_| CoreError::new(ErrorCode::Io, "TLS protocol versions unavailable"))?
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth();
    Ok(config)
}

/// Inspects an error source chain (including `std::io::Error::get_ref()`, which `io::Error::source()`
/// otherwise skips) to determine whether THIS specific TLS connection aborted due to a pinned
/// certificate mismatch.
pub(crate) fn has_pin_mismatch(error: &(dyn std::error::Error + 'static)) -> bool {
    fn check(err: &(dyn std::error::Error + 'static)) -> bool {
        if err.downcast_ref::<PinMismatchError>().is_some() {
            return true;
        }
        if let Some(rustls::Error::InvalidCertificate(CertificateError::Other(other))) =
            err.downcast_ref::<rustls::Error>()
        {
            if other.0.as_ref().downcast_ref::<PinMismatchError>().is_some() {
                return true;
            }
        }
        if let Some(io_err) = err.downcast_ref::<std::io::Error>() {
            if let Some(inner) = io_err.get_ref() {
                if check(inner) {
                    return true;
                }
            }
        }
        false
    }
    let mut cur: Option<&(dyn std::error::Error + 'static)> = Some(error);
    while let Some(err) = cur {
        if check(err) {
            return true;
        }
        cur = err.source();
    }
    false
}

#[derive(Debug)]
pub(crate) struct PinMismatchError {
    #[allow(dead_code)]
    pub observed: [u8; 32],
}

impl fmt::Display for PinMismatchError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(CERT_MISMATCH_MARKER)
    }
}

impl std::error::Error for PinMismatchError {}

#[derive(Debug)]
struct PinnedCertVerifier {
    expected: [u8; 32],
    algs: WebPkiSupportedAlgorithms,
}

impl ServerCertVerifier for PinnedCertVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> std::result::Result<ServerCertVerified, rustls::Error> {
        let actual: [u8; 32] = Sha256::digest(end_entity.as_ref()).into();
        if actual == self.expected {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(rustls::Error::InvalidCertificate(CertificateError::Other(OtherError(Arc::new(
                PinMismatchError { observed: actual },
            )))))
        }
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        verify_tls12_signature(message, cert, dss, &self.algs)
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        verify_tls13_signature(message, cert, dss, &self.algs)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.algs.supported_schemes()
    }
}

#[derive(Debug)]
struct ProbeCertVerifier {
    webpki: Arc<WebPkiServerVerifier>,
    algs: WebPkiSupportedAlgorithms,
    observed: ProbeSlot,
}

impl ServerCertVerifier for ProbeCertVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        intermediates: &[CertificateDer<'_>],
        server_name: &ServerName<'_>,
        ocsp_response: &[u8],
        now: UnixTime,
    ) -> std::result::Result<ServerCertVerified, rustls::Error> {
        let digest: [u8; 32] = Sha256::digest(end_entity.as_ref()).into();
        let trusted = self.webpki.verify_server_cert(end_entity, intermediates, server_name, ocsp_response, now).is_ok();
        if let Ok(mut slot) = self.observed.lock() {
            *slot = Some((digest, trusted));
        }
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        verify_tls12_signature(message, cert, dss, &self.algs)
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        verify_tls13_signature(message, cert, dss, &self.algs)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.algs.supported_schemes()
    }
}
