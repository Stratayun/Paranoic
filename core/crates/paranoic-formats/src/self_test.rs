//! Known-answer self-test of every primitive the formats use (Diagnostics).
//!
//! Runs in memory with fixed inputs: no key, password or file of the user is involved, nothing
//! is written. A wrong answer means a broken build, a miscompiled library or faulty hardware —
//! better found here than in a vault. Expected values: BLAKE3 of "" from the BLAKE3 spec; SHA-256,
//! HMAC, HKDF, scrypt, AES-256-GCM, ChaCha20-Poly1305 and AES-KW cross-checked with Python's hashlib
//! and `cryptography`; XChaCha20-Poly1305, AES-SIV, Argon2id and keyed BLAKE3 recorded from the same
//! build (regression answers).
use aes_gcm::{aead::{Aead, KeyInit, Payload}, Aes256Gcm};
use chacha20poly1305::{ChaCha20Poly1305, XChaCha20Poly1305};
use hmac::Mac;
use sha2::Digest;

/// One check: a stable id (for the UI text) and whether it passed.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SelfTestItem { pub id: &'static str, pub ok: bool }

fn hex(bytes: &[u8]) -> String { bytes.iter().map(|b| format!("{b:02x}")).collect() }

const KEY: [u8; 32] = [0x42; 32];
const MESSAGE: &[u8] = b"Paranoic self-test: known answer";

fn aead_ok<C: Aead>(cipher: &C, nonce: &[u8], expected: &str) -> bool {
    let Ok(sealed) = cipher.encrypt(nonce.into(), Payload { msg: MESSAGE, aad: b"pnc" }) else { return false };
    if hex(&sealed) != expected { return false; }
    let opened = cipher.decrypt(nonce.into(), Payload { msg: &sealed, aad: b"pnc" });
    let mut tampered = sealed.clone();
    if let Some(last) = tampered.last_mut() { *last ^= 1; }
    let refused = cipher.decrypt(nonce.into(), Payload { msg: &tampered, aad: b"pnc" }).is_err();
    opened.as_deref() == Ok(MESSAGE) && refused
}

pub fn run() -> Vec<SelfTestItem> {
    let mut items = Vec::new();
    let mut check = |id: &'static str, ok: bool| items.push(SelfTestItem { id, ok });

    check("blake3", hex(blake3::hash(b"").as_bytes()) == "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"
        && hex(blake3::keyed_hash(&KEY, MESSAGE).as_bytes()) == KAT_BLAKE3_KEYED);
    check("sha256", hex(&sha2::Sha256::digest(MESSAGE)) == KAT_SHA256);
    check("hmac_sha256", <hmac::Hmac<sha2::Sha256> as Mac>::new_from_slice(&KEY)
        .map(|mut m| { m.update(MESSAGE); hex(&m.finalize().into_bytes()) == KAT_HMAC }).unwrap_or(false));
    check("hkdf_sha256", {
        let mut out = [0u8; 32];
        hkdf::Hkdf::<sha2::Sha256>::new(Some(b"salt"), &KEY).expand(b"info", &mut out).is_ok() && hex(&out) == KAT_HKDF
    });
    check("chacha20poly1305", aead_ok(&ChaCha20Poly1305::new((&KEY).into()), &[7u8; 12], KAT_CHACHA));
    check("xchacha20poly1305", aead_ok(&XChaCha20Poly1305::new((&KEY).into()), &[7u8; 24], KAT_XCHACHA));
    check("aes256gcm", aead_ok(&Aes256Gcm::new((&KEY).into()), &[7u8; 12], KAT_AESGCM));
    check("aes_siv", {
        use aes_siv::{siv::Aes256Siv, KeyInit as _};
        let mut siv = Aes256Siv::new(&[0x24u8; 64].into());
        match siv.encrypt([b"pnc".as_slice()], MESSAGE) {
            Ok(sealed) => {
                let mut tampered = sealed.clone(); tampered[0] ^= 1;
                hex(&sealed) == KAT_SIV && siv.decrypt([b"pnc".as_slice()], &sealed).as_deref() == Ok(MESSAGE)
                    && siv.decrypt([b"pnc".as_slice()], &tampered).is_err()
            }
            Err(_) => false,
        }
    });
    check("aes_kw", {
        let kek = aes_kw::KekAes256::from(KEY);
        let mut wrapped = [0u8; 40];
        let mut unwrapped = [0u8; 32];
        kek.wrap(&[0x11u8; 32], &mut wrapped).is_ok() && hex(&wrapped) == KAT_AESKW
            && kek.unwrap(&wrapped, &mut unwrapped).is_ok() && unwrapped == [0x11u8; 32]
            && { let mut bad = wrapped; bad[5] ^= 1; kek.unwrap(&bad, &mut unwrapped).is_err() }
    });
    check("scrypt", {
        let mut out = [0u8; 32];
        scrypt::Params::new(10, 8, 1, 32).ok()
            .is_some_and(|p| scrypt::scrypt(MESSAGE, b"salt", &p, &mut out).is_ok() && hex(&out) == KAT_SCRYPT)
    });
    check("argon2id", {
        let mut out = [0u8; 32];
        argon2::Params::new(1024, 1, 1, Some(32)).ok().is_some_and(|p|
            argon2::Argon2::new(argon2::Algorithm::Argon2id, argon2::Version::V0x13, p)
                .hash_password_into(MESSAGE, b"saltsaltsaltsalt", &mut out).is_ok() && hex(&out) == KAT_ARGON2)
    });
    check("random", {
        use rand_core::RngCore;
        let (mut a, mut b) = ([0u8; 32], [0u8; 32]);
        rand_core::OsRng.fill_bytes(&mut a); rand_core::OsRng.fill_bytes(&mut b);
        a != b && a != [0u8; 32] && b != [0u8; 32]
    });
    items
}

const KAT_BLAKE3_KEYED: &str = "af535c817881f43fee1119441a554877bfb38f43dfff47c3faea9c7deee5390d";
const KAT_SHA256: &str = "1ea48c2fc6a239ed121bb7c0db547ff094260f0abdc590c32379e839200d0927";
const KAT_HMAC: &str = "cd148fbcf6fe7b01a464685dc0fd185c85c4eaa4bf646a177ae1f4c1902f4692";
const KAT_HKDF: &str = "2922fc7af3950d9a54a8d0a2ff54a92401dad376eea82963e6072029f7498b38";
const KAT_CHACHA: &str = "800a87c5cf5e27fb643e05c7c992a05a82fac6bae37bc05907842032d0f6d9d87d18f2f4b00da38321a30b587e3e7a65";
const KAT_XCHACHA: &str = "a76df7090d2ef7c069d7982723e07449ebaf4506010308a018974a5e906cda66da48a4f5363b496c94d09868454582e4";
const KAT_AESGCM: &str = "28832fcddb9e1b980327895cbb765219862e351d96bb27320e545e3d695a7d06248c272428e26ca7370a66f1b1bd2528";
const KAT_SIV: &str = "f956fefafb5160bb1e1bf1c2eadc7835d39d1b284898d8d2489898cea9529339a57da9b7f32fdd42fd5c1b466db6bc1d";
const KAT_AESKW: &str = "7e629af37078cd8f5be9923637e1c683224506bca4424e157d31800a451072720459f96c33d7fe44";
const KAT_SCRYPT: &str = "3a9d0ad4f6677ec119f01779c48c889919a76fdee405d1f9f15af6b8649c1e35";
const KAT_ARGON2: &str = "c89bbdc4854654efd7c6cda71dab789336b5c9a5c301a14143f625fc8836b2cb";

