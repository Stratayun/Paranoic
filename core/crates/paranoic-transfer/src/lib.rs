//! Paranoic transfer v2: files between the owner's own devices on the local network, paired by a
//! QR code. No cloud, no server, nothing stored.
//!
//! Threat model. The QR code is the only out-of-band channel: it carries the listener's addresses,
//! port and a fresh 256-bit secret, shown on screen for one session. Anyone on the network can
//! connect, but without the secret the handshake fails before any ML-KEM work or file data moves.
//! The session key mixes in BOTH an ephemeral X25519 exchange AND an ephemeral ML-KEM-768
//! (NIST FIPS 203) encapsulation, so a recorded session cannot be decrypted later even by an
//! adversary who photographed the QR code AND later acquires a quantum computer (post-quantum
//! forward secrecy against a passive recorder). An active attacker who sees the QR code *during*
//! the session can impersonate a side: keep the screen to yourself while pairing.
//!
//! Wire format v2 (`PNXF2`, default):
//! `I -> L: "PNXF2" | eI(32) | ek_mlkem768(1184) | MAC(k_mac, "init2" | role | eI | ek)`
//! `L -> I: eL(32) | ct_mlkem768(1088) | MAC(k_mac, "resp2" | role | eI | ek | eL | ct)`
//! with `k_mac = BLAKE3-derive("paranoic transfer v2 mac", secret)`.
//! Hybrid KEM combiner (transcript-bound):
//! `BLAKE3-derive-xof("paranoic transfer v2 session", secret | role | ss_x25519 | ss_mlkem | eI | ek | eL | ct)`
//! → 64 bytes, one ChaCha20-Poly1305 key per direction; nonce = 4 zero bytes | 64-bit frame counter;
//! AAD = `"PNXF2"`.
//!
//! Each file ends with its size and BLAKE3; the receiver compares both with what it wrote before
//! it publishes anything.
#![deny(unsafe_code)]

use chacha20poly1305::{aead::{Aead, KeyInit, Payload}, ChaCha20Poly1305, Key, Nonce};
use ml_kem::{
    kem::{Decapsulate, Encapsulate},
    Ciphertext, Encoded, EncodedSizeUser, KemCore, MlKem768, MlKem768Params,
};
use rand_core::{OsRng, RngCore};
use serde::{Deserialize, Serialize};
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};
use x25519_dalek::{EphemeralSecret, PublicKey};
use zeroize::Zeroizing;

pub const SCHEME: &str = "paranoic-transfer";
pub const PROTOCOL_VERSION: u8 = 2;
pub const MAX_FILES: usize = 1000;
pub const MAX_NAME_BYTES: usize = 255;
pub const MAX_SESSION_BYTES: u64 = 16 << 30;
pub const MAX_FILE_BYTES: u64 = MAX_SESSION_BYTES;
const CHUNK: usize = 256 * 1024;
const MAX_FRAME: usize = CHUNK + 1024;
/// Maximum serialized JSON manifest payload that fits inside one encrypted frame
/// (`1` byte frame kind + `16` byte Poly1305 tag).
pub const MAX_MANIFEST_BYTES: usize = MAX_FRAME - 17;
const MAGIC_V2: &[u8; 5] = b"PNXF2";
const MLKEM768_EK_LEN: usize = 1184;
const MLKEM768_CT_LEN: usize = 1088;
const HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(10);
const IDLE_TIMEOUT: Duration = Duration::from_secs(120);
/// Failed handshakes in all before the offer closes (many different senders in the network).
const MAX_BAD_ATTEMPTS: u32 = 256;
/// Failed handshakes from one address after which its connections are closed unread
/// One machine opening 32 connections closed the offer for everyone).
const MAX_BAD_PER_ADDRESS: u32 = 3;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Error {
    /// The payload is not a Paranoic transfer code, or a field is malformed.
    InvalidCode,
    /// The other side failed authentication (wrong code, tampering, or not Paranoic).
    Authentication,
    /// Nobody connected in time, or the other side went silent.
    Timeout,
    Cancelled,
    /// The other side declined or stopped the transfer.
    Declined,
    /// A name, size or count outside the protocol limits.
    Limit,
    /// Received content did not match its announced size or hash.
    Integrity,
    /// Network or local I/O failure; the text is for diagnostics only (no file contents).
    Io(String),
    /// The receiving side could not store a file (message from the store, no contents).
    Store(String),
}
pub type Result<T> = std::result::Result<T, Error>;
fn io(error: std::io::Error) -> Error {
    match error.kind() {
        std::io::ErrorKind::TimedOut | std::io::ErrorKind::WouldBlock => Error::Timeout,
        _ => Error::Io(error.kind().to_string()),
    }
}

/// What the device showing the QR code does; the scanning device does the opposite.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode { Send, Receive }

/// Contents of the QR code.
#[derive(Clone, PartialEq, Eq)]
pub struct Offer { pub version: u8, pub mode: Mode, pub port: u16, pub secret: Zeroizing<[u8; 32]>, pub hosts: Vec<String> }

impl std::fmt::Debug for Offer {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Offer").field("version", &self.version).field("mode", &self.mode).field("port", &self.port).field("hosts", &self.hosts).finish_non_exhaustive()
    }
}

impl Offer {
    /// `paranoic-transfer:2:<s|r>:<port>:<secret base64url>:<host,host,...>`
    pub fn payload(&self) -> String {
        use base64::Engine;
        let mode = match self.mode { Mode::Send => "s", Mode::Receive => "r" };
        format!("{SCHEME}:{}:{mode}:{}:{}:{}", self.version, self.port, base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(*self.secret), self.hosts.join(","))
    }
    pub fn parse(text: &str) -> Result<Self> {
        use base64::Engine;
        if text.len() > 1024 { return Err(Error::InvalidCode); }
        let parts: Vec<&str> = text.trim().splitn(6, ':').collect();
        if parts.len() != 6 || parts[0] != SCHEME { return Err(Error::InvalidCode); }
        if parts[1] != "2" { return Err(Error::InvalidCode); }
        let version: u8 = PROTOCOL_VERSION;
        let mode = match parts[2] { "s" => Mode::Send, "r" => Mode::Receive, _ => return Err(Error::InvalidCode) };
        let port: u16 = parts[3].parse().map_err(|_| Error::InvalidCode)?;
        if port == 0 { return Err(Error::InvalidCode); }
        let bytes = base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(parts[4]).map_err(|_| Error::InvalidCode)?;
        let secret: [u8; 32] = bytes.as_slice().try_into().map_err(|_| Error::InvalidCode)?;
        let hosts: Vec<String> = parts[5].split(',').filter(|h| !h.is_empty()).map(str::to_owned).collect();
        // Literal addresses only: a code never makes the scanner resolve names.
        if hosts.is_empty() || hosts.len() > 8 || hosts.iter().any(|h| h.parse::<std::net::IpAddr>().is_err()) {
            return Err(Error::InvalidCode);
        }
        Ok(Self { version, mode, port, secret: Zeroizing::new(secret), hosts })
    }
}

/// Listening side: shows the QR code and waits for exactly one authenticated device.
/// Always enforces `PNXF2` (hybrid X25519 + ML-KEM-768) with zero silent downgrade to v1.
pub struct Listener { socket: TcpListener, secret: Zeroizing<[u8; 32]>, mode: Mode }

impl Listener {
    /// Binds a random port on all interfaces. `hosts`: this device's local addresses for the code.
    pub fn open(mode: Mode, hosts: Vec<String>) -> Result<(Self, Offer)> {
        let socket = TcpListener::bind("0.0.0.0:0").map_err(io)?;
        let port = socket.local_addr().map_err(io)?.port();
        let mut secret = Zeroizing::new([0u8; 32]);
        OsRng.fill_bytes(&mut secret[..]);
        let offer = Offer { version: PROTOCOL_VERSION, mode, port, secret: secret.clone(), hosts };
        Ok((Self { socket, secret, mode }, offer))
    }
    pub fn mode(&self) -> Mode { self.mode }
    /// Accepts connections until one completes the hybrid v2 handshake. Failed attempts (wrong code,
    /// v1 downgrade, scanners, noise, silence until timeout) are dropped. An address that failed
    /// a few times is then ignored, so one machine cannot hold the offer or close it; the offer
    /// closes only after many failures from many addresses.
    pub fn accept(&self, deadline: Instant, cancel: &AtomicBool) -> Result<Session> {
        self.socket.set_nonblocking(true).map_err(io)?;
        let mut bad = 0;
        let mut per_address: std::collections::HashMap<std::net::IpAddr, u32> = std::collections::HashMap::new();
        loop {
            if cancel.load(Ordering::Relaxed) { return Err(Error::Cancelled); }
            if Instant::now() > deadline { return Err(Error::Timeout); }
            match self.socket.accept() {
                Ok((stream, from)) => {
                    let failures = per_address.get(&from.ip()).copied().unwrap_or(0);
                    if failures >= MAX_BAD_PER_ADDRESS || per_address.len() >= 4096 && failures == 0 && bad >= MAX_BAD_ATTEMPTS / 2 {
                        drop(stream); // closed unread: costs nothing, counts nothing
                        continue;
                    }
                    stream.set_nonblocking(false).map_err(io)?;
                    match Session::respond_v2(stream, &self.secret, self.mode) {
                        Ok(session) => return Ok(session),
                        Err(_) => {
                            *per_address.entry(from.ip()).or_insert(0) += 1;
                            bad += 1;
                            if bad >= MAX_BAD_ATTEMPTS { return Err(Error::Authentication); }
                        }
                    }
                }
                Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => std::thread::sleep(Duration::from_millis(50)),
                Err(error) => return Err(io(error)),
            }
        }
    }
}

/// Scanning side: tries the listed addresses in order. Accepts only `PNXF2` (`PROTOCOL_VERSION`).
pub fn connect(offer: &Offer, cancel: &AtomicBool) -> Result<Session> {
    if offer.version != PROTOCOL_VERSION { return Err(Error::InvalidCode); }
    let mut last = Error::Timeout;
    for host in &offer.hosts {
        if cancel.load(Ordering::Relaxed) { return Err(Error::Cancelled); }
        let Ok(ip) = host.parse::<std::net::IpAddr>() else { continue };
        match TcpStream::connect_timeout(&SocketAddr::new(ip, offer.port), Duration::from_secs(3)) {
            Ok(stream) => return Session::initiate_v2(stream, &offer.secret, offer.mode),
            Err(error) => last = io(error),
        }
    }
    Err(last)
}

fn mac_key_v2(secret: &[u8; 32]) -> Zeroizing<[u8; 32]> {
    Zeroizing::new(blake3::derive_key("paranoic transfer v2 mac", secret))
}
fn mode_tag(mode: Mode) -> u8 { match mode { Mode::Send => b's', Mode::Receive => b'r' } }

fn keyed_mac(key: &[u8; 32], parts: &[&[u8]]) -> blake3::Hash {
    let mut hasher = blake3::Hasher::new_keyed(key);
    for part in parts { hasher.update(part); }
    hasher.finalize()
}

/// An authenticated, encrypted channel. Frames in each direction carry a counter nonce.
pub struct Session {
    stream: TcpStream,
    send: ChaCha20Poly1305,
    recv: ChaCha20Poly1305,
    send_counter: u64,
    recv_counter: u64,
    aad: &'static [u8; 5],
}

impl Session {
    fn initiate_v2(mut stream: TcpStream, secret: &[u8; 32], mode: Mode) -> Result<Self> {
        stream.set_read_timeout(Some(HANDSHAKE_TIMEOUT)).map_err(io)?;
        stream.set_write_timeout(Some(HANDSHAKE_TIMEOUT)).map_err(io)?;
        let key = mac_key_v2(secret);
        let role = [mode_tag(mode)];
        let mine = EphemeralSecret::random_from_rng(OsRng);
        let my_public = PublicKey::from(&mine);
        let (dk, ek) = MlKem768::generate(&mut OsRng);
        let ek_bytes = ek.as_bytes();
        let init_mac = keyed_mac(&key, &[b"init2", &role, my_public.as_bytes(), ek_bytes.as_slice()]);
        let mut hello = Vec::with_capacity(5 + 32 + MLKEM768_EK_LEN + 32);
        hello.extend_from_slice(MAGIC_V2);
        hello.extend_from_slice(my_public.as_bytes());
        hello.extend_from_slice(ek_bytes.as_slice());
        hello.extend_from_slice(init_mac.as_bytes());
        stream.write_all(&hello).map_err(io)?;

        let mut answer = vec![0u8; 32 + MLKEM768_CT_LEN + 32];
        stream.read_exact(&mut answer).map_err(io)?;
        let mut theirs_x25519 = [0u8; 32];
        theirs_x25519.copy_from_slice(&answer[..32]);
        let ct_slice = &answer[32..32 + MLKEM768_CT_LEN];
        let mut tag = [0u8; 32];
        tag.copy_from_slice(&answer[32 + MLKEM768_CT_LEN..]);
        let expected = keyed_mac(&key, &[b"resp2", &role, my_public.as_bytes(), ek_bytes.as_slice(), &theirs_x25519, ct_slice]);
        // Verify MAC before running ML-KEM decapsulation (constant-time equality).
        if expected != blake3::Hash::from(tag) { return Err(Error::Authentication); }

        let their_public = PublicKey::from(theirs_x25519);
        let shared = mine.diffie_hellman(&their_public);
        if !shared.was_contributory() { return Err(Error::Authentication); }
        let ss_x25519 = Zeroizing::new(*shared.as_bytes());
        let ct = Ciphertext::<MlKem768>::try_from(ct_slice).map_err(|_| Error::Authentication)?;
        let ss_pq_raw = dk.decapsulate(&ct).map_err(|_| Error::Authentication)?;
        let mut ss_pq = Zeroizing::new([0u8; 32]);
        ss_pq.copy_from_slice(ss_pq_raw.as_slice());

        Self::keyed_v2(
            stream,
            secret,
            role[0],
            &ss_x25519,
            &ss_pq,
            my_public.as_bytes(),
            ek_bytes.as_slice(),
            their_public.as_bytes(),
            ct_slice,
            true,
        )
    }

    fn respond_v2(mut stream: TcpStream, secret: &[u8; 32], mode: Mode) -> Result<Self> {
        stream.set_read_timeout(Some(HANDSHAKE_TIMEOUT)).map_err(io)?;
        stream.set_write_timeout(Some(HANDSHAKE_TIMEOUT)).map_err(io)?;
        let mut magic = [0u8; 5];
        stream.read_exact(&mut magic).map_err(io)?;
        if &magic != MAGIC_V2 { return Err(Error::Authentication); }
        let mut body = vec![0u8; 32 + MLKEM768_EK_LEN + 32];
        stream.read_exact(&mut body).map_err(io)?;
        let key = mac_key_v2(secret);
        let role = [mode_tag(mode)];
        let mut theirs_x25519 = [0u8; 32];
        theirs_x25519.copy_from_slice(&body[..32]);
        let ek_slice = &body[32..32 + MLKEM768_EK_LEN];
        let mut tag = [0u8; 32];
        tag.copy_from_slice(&body[32 + MLKEM768_EK_LEN..]);
        // Verify MAC before parsing or encapsulating ML-KEM key (blocks unauthenticated PQ DoS).
        if keyed_mac(&key, &[b"init2", &role, &theirs_x25519, ek_slice]) != blake3::Hash::from(tag) {
            return Err(Error::Authentication);
        }

        let ek_encoded = Encoded::<ml_kem::kem::EncapsulationKey<MlKem768Params>>::try_from(ek_slice)
            .map_err(|_| Error::Authentication)?;
        let ek = ml_kem::kem::EncapsulationKey::<MlKem768Params>::from_bytes(&ek_encoded);
        let (ct, ss_pq_raw) = ek.encapsulate(&mut OsRng).map_err(|_| Error::Authentication)?;
        let mut ss_pq = Zeroizing::new([0u8; 32]);
        ss_pq.copy_from_slice(ss_pq_raw.as_slice());

        let mine = EphemeralSecret::random_from_rng(OsRng);
        let my_public = PublicKey::from(&mine);
        let their_public = PublicKey::from(theirs_x25519);
        let shared = mine.diffie_hellman(&their_public);
        if !shared.was_contributory() { return Err(Error::Authentication); }
        let ss_x25519 = Zeroizing::new(*shared.as_bytes());

        let resp_mac = keyed_mac(&key, &[b"resp2", &role, &theirs_x25519, ek_slice, my_public.as_bytes(), ct.as_slice()]);
        let mut answer = Vec::with_capacity(32 + MLKEM768_CT_LEN + 32);
        answer.extend_from_slice(my_public.as_bytes());
        answer.extend_from_slice(ct.as_slice());
        answer.extend_from_slice(resp_mac.as_bytes());
        stream.write_all(&answer).map_err(io)?;

        Self::keyed_v2(
            stream,
            secret,
            role[0],
            &ss_x25519,
            &ss_pq,
            their_public.as_bytes(),
            ek_slice,
            my_public.as_bytes(),
            ct.as_slice(),
            false,
        )
    }

    #[allow(clippy::too_many_arguments)]
    fn keyed_v2(
        stream: TcpStream,
        secret: &[u8; 32],
        role: u8,
        ss_x25519: &[u8; 32],
        ss_pq: &[u8; 32],
        initiator_x25519: &[u8; 32],
        initiator_ek: &[u8],
        responder_x25519: &[u8; 32],
        responder_ct: &[u8],
        is_initiator: bool,
    ) -> Result<Self> {
        let mut hasher = blake3::Hasher::new_derive_key("paranoic transfer v2 session");
        hasher.update(secret);
        hasher.update(&[role]);
        hasher.update(ss_x25519);
        hasher.update(ss_pq);
        hasher.update(initiator_x25519);
        hasher.update(initiator_ek);
        hasher.update(responder_x25519);
        hasher.update(responder_ct);
        let mut keys = Zeroizing::new([0u8; 64]);
        hasher.finalize_xof().fill(&mut keys[..]);
        Self::finish_session(stream, &keys, is_initiator, MAGIC_V2)
    }

    fn finish_session(stream: TcpStream, keys: &[u8; 64], is_initiator: bool, aad: &'static [u8; 5]) -> Result<Self> {
        let forward = ChaCha20Poly1305::new(Key::from_slice(&keys[..32]));
        let backward = ChaCha20Poly1305::new(Key::from_slice(&keys[32..]));
        stream.set_read_timeout(Some(IDLE_TIMEOUT)).map_err(io)?;
        stream.set_write_timeout(Some(IDLE_TIMEOUT)).map_err(io)?;
        let _ = stream.set_nodelay(true);
        let (send, recv) = if is_initiator { (forward, backward) } else { (backward, forward) };
        Ok(Self { stream, send, recv, send_counter: 0, recv_counter: 0, aad })
    }

    fn nonce(counter: u64) -> [u8; 12] {
        let mut nonce = [0u8; 12];
        nonce[4..].copy_from_slice(&counter.to_be_bytes());
        nonce
    }

    fn write_frame(&mut self, kind: u8, payload: &[u8]) -> Result<()> {
        if payload.len() > MAX_MANIFEST_BYTES {
            return Err(Error::Limit);
        }
        let mut plain = Zeroizing::new(Vec::with_capacity(payload.len() + 1));
        plain.push(kind);
        plain.extend_from_slice(payload);
        let nonce = Self::nonce(self.send_counter);
        self.send_counter = self.send_counter.checked_add(1).ok_or(Error::Limit)?;
        let sealed = self.send.encrypt(Nonce::from_slice(&nonce), Payload { msg: &plain, aad: self.aad })
            .map_err(|_| Error::Io("encryption".into()))?;
        let length = u32::try_from(sealed.len()).map_err(|_| Error::Limit)?;
        self.stream.write_all(&length.to_be_bytes()).map_err(io)?;
        self.stream.write_all(&sealed).map_err(io)
    }

    fn read_frame(&mut self) -> Result<(u8, Zeroizing<Vec<u8>>)> {
        let mut length = [0u8; 4];
        self.stream.read_exact(&mut length).map_err(io)?;
        let length = u32::from_be_bytes(length) as usize;
        if !(17..=MAX_FRAME).contains(&length) { return Err(Error::Authentication); }
        let mut sealed = vec![0u8; length];
        self.stream.read_exact(&mut sealed).map_err(io)?;
        let nonce = Self::nonce(self.recv_counter);
        self.recv_counter = self.recv_counter.checked_add(1).ok_or(Error::Limit)?;
        let plain = Zeroizing::new(self.recv.decrypt(Nonce::from_slice(&nonce), Payload { msg: &sealed, aad: self.aad })
            .map_err(|_| Error::Authentication)?);
        let kind = *plain.first().ok_or(Error::Authentication)?;
        Ok((kind, Zeroizing::new(plain[1..].to_vec())))
    }
}

const MANIFEST: u8 = 1;
const ACCEPT: u8 = 2;
const DECLINE: u8 = 3;
const DATA: u8 = 4;
const END: u8 = 5;
const STORED: u8 = 6;
const DONE: u8 = 7;

#[derive(Serialize, Deserialize, Debug, Clone, PartialEq, Eq)]
pub struct FileInfo { pub name: String, pub size: u64 }
#[derive(Serialize, Deserialize)]
struct Manifest { files: Vec<FileInfo> }
#[derive(Serialize)]
struct ManifestRef<'a> { files: &'a [FileInfo] }
#[derive(Serialize, Deserialize)]
struct End { size: u64, blake3: String }
#[derive(Serialize, Deserialize)]
struct Stored { ok: bool }

/// A plain file name: no separators, no "." / "..", no control characters, bounded length.
/// Windows device names (`CON`, `PRN`, `AUX`, `NUL`, `COM1`–`COM9`, `LPT1`–`LPT9`, also
/// `CON.txt`) and a trailing dot are refused.
pub fn valid_name(name: &str) -> bool {
    !name.is_empty() && name.len() <= MAX_NAME_BYTES && name != "." && name != ".."
        && !name.contains(['/', '\\', ':']) && !name.chars().any(char::is_control)
        && name.trim() == name && !name.ends_with('.') && !windows_device_name(name)
}

fn windows_device_name(name: &str) -> bool {
    let stem = name.split('.').next().unwrap_or("");
    let upper = stem.to_ascii_uppercase();
    matches!(upper.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || ((upper.starts_with("COM") || upper.starts_with("LPT")) && upper.len() == 4
            && upper.as_bytes()[3].is_ascii_digit() && upper.as_bytes()[3] != b'0')
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Progress { pub files_done: usize, pub files_total: usize, pub bytes_done: u64, pub bytes_total: u64 }

/// One file to send: its name on the other side, exact size and a reader positioned at its start.
pub struct Outgoing { pub name: String, pub size: u64, pub reader: Box<dyn Read + Send> }

/// Validates file count, names, sizes, AND verifies that the serialized JSON manifest fits
/// inside a single encrypted transport frame (`<= MAX_MANIFEST_BYTES`).
pub fn checked_manifest(files: &[FileInfo]) -> Result<u64> {
    if files.is_empty() || files.len() > MAX_FILES { return Err(Error::Limit); }
    let mut total = 0u64;
    for file in files {
        if !valid_name(&file.name) || file.size > MAX_FILE_BYTES { return Err(Error::Limit); }
        total = total.checked_add(file.size).ok_or(Error::Limit)?;
        if total > MAX_SESSION_BYTES { return Err(Error::Limit); }
    }
    let encoded = serde_json::to_vec(&ManifestRef { files }).map_err(|_| Error::Limit)?;
    if encoded.len() > MAX_MANIFEST_BYTES {
        return Err(Error::Limit);
    }
    Ok(total)
}

/// Stable BLAKE3 hex digest of a validated manifest, used to bind receiver acceptance
/// strictly to the exact manifest the owner reviewed.
pub fn manifest_digest(files: &[FileInfo]) -> Result<String> {
    checked_manifest(files)?;
    let encoded = serde_json::to_vec(&ManifestRef { files }).map_err(|_| Error::Limit)?;
    Ok(blake3::hash(&encoded).to_hex().to_string())
}

/// Sender: announce, wait for acceptance, stream each file and wait until the receiver confirms
/// it was stored. Returns how many files the receiver stored.
pub fn send(session: &mut Session, files: Vec<Outgoing>, progress: &mut dyn FnMut(Progress, &str), cancel: &AtomicBool) -> Result<usize> {
    let infos: Vec<FileInfo> = files.iter().map(|f| FileInfo { name: f.name.clone(), size: f.size }).collect();
    let total = checked_manifest(&infos)?;
    let manifest = serde_json::to_vec(&Manifest { files: infos }).map_err(|_| Error::Limit)?;
    session.write_frame(MANIFEST, &manifest)?;
    match session.read_frame()?.0 {
        ACCEPT => {}
        DECLINE => return Err(Error::Declined),
        _ => return Err(Error::Authentication),
    }
    let mut state = Progress { files_total: files.len(), bytes_total: total, ..Progress::default() };
    let mut stored = 0;
    let mut buffer = Zeroizing::new(vec![0u8; CHUNK]);
    for mut file in files {
        progress(state, &file.name);
        let mut hasher = blake3::Hasher::new();
        let mut sent = 0u64;
        loop {
            if cancel.load(Ordering::Relaxed) { let _ = session.write_frame(DECLINE, &[]); return Err(Error::Cancelled); }
            let want = usize::try_from((file.size - sent).min(CHUNK as u64)).map_err(|_| Error::Limit)?;
            if want == 0 { break; }
            let read = file.reader.read(&mut buffer[..want]).map_err(io)?;
            if read == 0 { return Err(Error::Integrity); } // the source shrank while sending
            hasher.update(&buffer[..read]);
            session.write_frame(DATA, &buffer[..read])?;
            sent += read as u64;
            state.bytes_done += read as u64;
            progress(state, &file.name);
        }
        let end = serde_json::to_vec(&End { size: sent, blake3: hasher.finalize().to_hex().to_string() }).map_err(|_| Error::Limit)?;
        session.write_frame(END, &end)?;
        let (kind, payload) = session.read_frame()?;
        match kind {
            STORED => {
                let answer: Stored = serde_json::from_slice(&payload).map_err(|_| Error::Authentication)?;
                if answer.ok { stored += 1; }
            }
            DECLINE => return Err(Error::Declined),
            _ => return Err(Error::Authentication),
        }
        state.files_done += 1;
        progress(state, &file.name);
    }
    session.write_frame(DONE, &[])?;
    Ok(stored)
}

/// Where received files go. `begin` opens private staging for one file; `finish` gets the checked
/// size and BLAKE3 and publishes (never replacing anything); `abort` discards the staging.
pub trait Sink {
    fn begin(&mut self, file: &FileInfo) -> std::result::Result<(), String>;
    fn write(&mut self, data: &[u8]) -> std::result::Result<(), String>;
    fn finish(&mut self, size: u64, blake3: &[u8; 32]) -> std::result::Result<String, String>;
    fn abort(&mut self);
}

/// Receiver: `accept` sees the announced names and sizes and may decline. Returns the stored names.
pub fn receive(session: &mut Session, accept: &mut dyn FnMut(&[FileInfo]) -> bool, sink: &mut dyn Sink,
    progress: &mut dyn FnMut(Progress, &str), cancel: &AtomicBool) -> Result<Vec<String>> {
    let (kind, payload) = session.read_frame()?;
    if kind != MANIFEST { return Err(Error::Authentication); }
    let manifest: Manifest = serde_json::from_slice(&payload).map_err(|_| Error::Authentication)?;
    let total = checked_manifest(&manifest.files)?;
    if !accept(&manifest.files) { let _ = session.write_frame(DECLINE, &[]); return Err(Error::Declined); }
    session.write_frame(ACCEPT, &[])?;
    let mut state = Progress { files_total: manifest.files.len(), bytes_total: total, ..Progress::default() };
    let mut stored = Vec::new();
    for file in &manifest.files {
        progress(state, &file.name);
        sink.begin(file).map_err(Error::Store)?;
        let mut hasher = blake3::Hasher::new();
        let mut received = 0u64;
        let end = loop {
            if cancel.load(Ordering::Relaxed) { sink.abort(); let _ = session.write_frame(DECLINE, &[]); return Err(Error::Cancelled); }
            let (kind, payload) = match session.read_frame() { Ok(frame) => frame, Err(error) => { sink.abort(); return Err(error); } };
            match kind {
                DATA => {
                    received = received.checked_add(payload.len() as u64).ok_or(Error::Limit)?;
                    if received > file.size { sink.abort(); return Err(Error::Integrity); }
                    hasher.update(&payload);
                    if let Err(error) = sink.write(&payload) { sink.abort(); let _ = session.write_frame(DECLINE, &[]); return Err(Error::Store(error)); }
                    state.bytes_done += payload.len() as u64;
                    progress(state, &file.name);
                }
                END => break serde_json::from_slice::<End>(&payload).map_err(|_| Error::Authentication),
                DECLINE => { sink.abort(); return Err(Error::Declined); }
                _ => { sink.abort(); return Err(Error::Authentication); }
            }
        };
        let end = match end { Ok(end) => end, Err(error) => { sink.abort(); return Err(error); } };
        let digest = hasher.finalize();
        // Size and hash must match what arrived, before anything is published.
        if end.size != received || received != file.size || end.blake3 != digest.to_hex().as_str() {
            sink.abort();
            let _ = session.write_frame(DECLINE, &[]);
            return Err(Error::Integrity);
        }
        match sink.finish(received, digest.as_bytes()) {
            Ok(name) => {
                stored.push(name);
                session.write_frame(STORED, &serde_json::to_vec(&Stored { ok: true }).map_err(|_| Error::Limit)?)?;
            }
            Err(error) => {
                let _ = session.write_frame(DECLINE, &[]);
                return Err(Error::Store(error));
            }
        }
        state.files_done += 1;
        progress(state, &file.name);
    }
    match session.read_frame()?.0 { DONE => Ok(stored), _ => Err(Error::Authentication) }
}

/// QR modules (row-major, `true` = dark) for a payload; `size` × `size`.
pub fn qr_matrix(payload: &str) -> Result<(u32, Vec<bool>)> {
    let code = qrcode::QrCode::with_error_correction_level(payload.as_bytes(), qrcode::EcLevel::M).map_err(|_| Error::Limit)?;
    let width = code.width();
    let modules = code.to_colors().into_iter().map(|c| c == qrcode::Color::Dark).collect();
    Ok((u32::try_from(width).map_err(|_| Error::Limit)?, modules))
}

/// Decodes a Paranoic transfer code from a grayscale camera frame (`width` × `height`, one byte
/// per pixel). Anything else in view is ignored. The frame is only read, never kept.
pub fn qr_decode(gray: &[u8], width: usize, height: usize) -> Option<String> {
    if width == 0 || height == 0 || width.checked_mul(height)? != gray.len() || width > 4096 || height > 4096 { return None; }
    let mut image = rqrr::PreparedImage::prepare_from_greyscale(width, height, |x, y| gray[y * width + x]);
    for grid in image.detect_grids() {
        if let Ok((_, content)) = grid.decode() {
            if content.starts_with(SCHEME) && Offer::parse(&content).is_ok() { return Some(content); }
        }
    }
    None
}

/// Decodes a QR code whose text starts with `prefix` (ASCII case-insensitive) from a grayscale frame.
pub fn qr_decode_prefix(gray: &[u8], width: usize, height: usize, prefix: &str) -> Option<String> {
    if width == 0 || height == 0 || width.checked_mul(height)? != gray.len() || width > 4096 || height > 4096 { return None; }
    let mut image = rqrr::PreparedImage::prepare_from_greyscale(width, height, |x, y| gray[y * width + x]);
    for grid in image.detect_grids() {
        if let Ok((_, content)) = grid.decode() {
            let trimmed = content.trim();
            if trimmed.len() > prefix.len()
                && trimmed.get(..prefix.len()).is_some_and(|head| head.eq_ignore_ascii_case(prefix))
            {
                return Some(trimmed.to_owned());
            }
        }
    }
    None
}

/// Known-answer self-test for Diagnostics: X25519 (RFC 7748 §6.1 vector), ML-KEM-768 round trip, and QR round trip.
/// In memory only.
pub fn self_test() -> Vec<(&'static str, bool)> {
    fn bytes(text: &str) -> [u8; 32] {
        let mut out = [0u8; 32];
        for (i, chunk) in text.as_bytes().chunks(2).enumerate().take(32) {
            out[i] = u8::from_str_radix(std::str::from_utf8(chunk).unwrap_or("00"), 16).unwrap_or(0);
        }
        out
    }
    let alice = bytes("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
    let bob_public = bytes("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f");
    let x25519 = x25519_dalek::x25519(alice, x25519_dalek::X25519_BASEPOINT_BYTES) == bytes("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
        && x25519_dalek::x25519(alice, bob_public) == bytes("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");
    let ml_kem_768 = (|| {
        let (dk, ek) = MlKem768::generate(&mut OsRng);
        let (ct, ss1) = ek.encapsulate(&mut OsRng).ok()?;
        let ss2 = dk.decapsulate(&ct).ok()?;
        Some(ss1.as_slice() == ss2.as_slice() && ss1.as_slice().len() == 32)
    })()
    .unwrap_or(false);
    let payload = format!("{SCHEME}:{PROTOCOL_VERSION}:r:4242:{}:192.168.1.2", "A".repeat(43));
    let qr = qr_matrix(&payload).ok().is_some_and(|(size, modules)| {
        let (scale, border) = (4usize, 4usize);
        let side = (size as usize + 2 * border) * scale;
        let mut gray = vec![255u8; side * side];
        for y in 0..size as usize { for x in 0..size as usize { if modules[y * size as usize + x] {
            for dy in 0..scale { for dx in 0..scale { gray[((y + border) * scale + dy) * side + (x + border) * scale + dx] = 0; } } } } }
        qr_decode(&gray, side, side).as_deref() == Some(payload.as_str())
    });
    vec![("x25519", x25519), ("ml_kem_768", ml_kem_768), ("qr", qr)]
}
