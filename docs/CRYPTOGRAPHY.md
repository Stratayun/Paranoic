# Cryptography overview

What Paranoic uses and why. The byte layout of an encrypted folder is in the
[format specification](../core/docs/format/paranoic-v1.md); reference vectors are in
[`core/docs/format/vectors/`](../core/docs/format/vectors/).

## Algorithms

| Purpose | Algorithm |
|---|---|
| Password → key | Argon2id, 128 MiB (standard) or 256 MiB (strong), 3 passes |
| Derived keys | HKDF-SHA256 |
| File contents and metadata | XChaCha20-Poly1305 in 64 KiB chunks |
| Object names, header authentication | HMAC-SHA256 |
| Key exchange for QR transfer | X25519 + ML-KEM-768 |
| Transfer channel | ChaCha20-Poly1305, BLAKE3 |
| Randomness | The system's secure generator only |

Cryptomator vaults (formats 7 and 8) use the algorithms of their own format.

## Encrypted folders (`PRNVLT01`)

- A random master key encrypts the folder. The password only wraps this key, so a password change is fast, while
  **Re-key** creates a new folder with new keys and re-encrypts everything.
- Every file has its own key and is bound to its folder and name: swapping, moving, cutting or reordering is detected.
- File sizes can be padded, so the stored size does not give away the exact one.
- A sealed manifest records the current version of each file. The device remembers the newest version it has seen, so an
  older copy of the folder put in its place is noticed on that device.

**Ways to unlock**

| Mode | Key-wrapping key |
|---|---|
| Password | `HKDF(Argon2id(password))` |
| Password and key file | `HKDF(Argon2id(password) ‖ key)`, where the key is 256 random bits |
| Bound to the device | The same, plus an HMAC computed by a key inside StrongBox or TEE; the folder does not open elsewhere without the recovery key |
| Recovery key | A separate random 256-bit key, shown once |

A fingerprint does not replace the password: it releases a derived key sealed by the Android Keystore. Adding a new
fingerprint to the phone makes that key invalid.

## Single files (`PRNFIL01`, `.paranoic`)

The same primitives in one file: an authenticated header, encrypted name and dates, content in chunks. The outer file
name can be replaced by a random one; the real name is restored on opening.

## Transfer by QR code (`PNXF2`)

The QR code carries a random 256-bit one-time key. Both devices prove that they know it before anything else is
processed, then agree on session keys with X25519 and ML-KEM-768 together: to read a recorded transfer later, one would
have to break both. Older protocol versions are refused.

## Your own server

HTTPS only. A self-signed certificate is accepted after you confirm its SHA-256 fingerprint, and from then on only that
certificate is. Files outside an encrypted folder are visible to the server's owner, and the app says so.

## In memory

Keys and password buffers are wiped after use. Quick Lock closes every open folder, stops playback of encrypted media
and clears the picture cache. Encrypted video and audio reach the player through the device's own loopback address with
a one-time random token.

---

© 2026 Stratayun. This document and the format it describes are free to implement: [MIT license](../LICENSE-MIT).
