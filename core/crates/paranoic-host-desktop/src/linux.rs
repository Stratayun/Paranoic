//! Linux: Secret Service through libsecret (loaded at run time, nothing linked), else a private key file.

use super::{fresh_key, ESTABLISHED, FILE_MAGIC, SECRET_MAGIC};
use base64::Engine;
use std::ffi::{c_char, c_int, c_void, CStr};
use std::io::Write;
use std::os::unix::fs::{MetadataExt, OpenOptionsExt, PermissionsExt};
use std::path::PathBuf;
use zeroize::Zeroizing;

/// The device key and the magic of records sealed with it.
pub(crate) fn key() -> Option<(&'static [u8], Zeroizing<[u8; 32]>)> {
    if let Some(k) = secret_with_timeout(true) { return Some((SECRET_MAGIC, k)); }
    key_file().map(|k| (FILE_MAGIC, k))
}

/// The key for records of the other kind (never creates one).
pub(crate) fn key_for(magic: &[u8]) -> Option<Zeroizing<[u8; 32]>> {
    if magic == SECRET_MAGIC { secret_with_timeout(false) } else if magic == FILE_MAGIC { existing_key_file() } else { None }
}

/// The keyring is asked on its own thread: a keyring that does not answer (no session bus, a hung daemon) must not
/// hold up the start. An unlock prompt gets time for the owner to type the password.
fn secret_with_timeout(create: bool) -> Option<Zeroizing<[u8; 32]>> {
    let (send, receive) = std::sync::mpsc::channel();
    std::thread::Builder::new().name("paranoic-keyring".into())
        .spawn(move || { let _ = send.send(if create { secret::load_or_create() } else { secret::lookup_only() }); }).ok()?;
    receive.recv_timeout(std::time::Duration::from_secs(45)).ok().flatten()
}

/// The key file only if it already exists (used to open older records).
fn existing_key_file() -> Option<Zeroizing<[u8; 32]>> {
    let file = config_dir()?.join("device-key-v1");
    if std::fs::symlink_metadata(&file).is_err() { return None; }
    key_file()
}

// ------------------------------------------------------------------ key file

fn config_dir() -> Option<PathBuf> {
    let config = std::env::var("XDG_CONFIG_HOME").ok().filter(|p| p.starts_with('/')).map(PathBuf::from)
        .or_else(|| std::env::var("HOME").ok().filter(|p| p.starts_with('/')).map(|h| PathBuf::from(h).join(".config")))?;
    Some(config.join("paranoic"))
}

/// A real entry (not a link) of this user with exactly `mode` permissions.
fn private(path: &std::path::Path, mode: u32, directory: bool) -> bool {
    let Ok(meta) = std::fs::symlink_metadata(path) else { return false };
    if meta.file_type().is_symlink() || (directory && !meta.is_dir()) || (!directory && !meta.is_file()) { return false; }
    // SAFETY: getuid has no preconditions and cannot fail.
    #[allow(unsafe_code)]
    let uid = unsafe { libc_getuid() };
    meta.uid() == uid && meta.permissions().mode() & 0o777 == mode
}

#[allow(unsafe_code)]
unsafe extern "C" { #[link_name = "getuid"] fn libc_getuid() -> u32; }

/// `$XDG_CONFIG_HOME/paranoic/device-key-v1`, created once with create-new and owner-only permissions; used only
/// while it is still a regular file of this user with exactly those permissions (nothing is weakened silently).
fn key_file() -> Option<Zeroizing<[u8; 32]>> {
    let dir = config_dir()?;
    if std::fs::symlink_metadata(&dir).is_err() {
        std::fs::create_dir_all(&dir).ok()?;
        std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(0o700)).ok()?;
    }
    if !private(&dir, 0o700, true) { return None; }
    let file = dir.join("device-key-v1");
    let existed = std::fs::symlink_metadata(&file).is_ok();
    if !existed {
        let fresh = fresh_key();
        if let Ok(mut f) = std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(&file) {
            f.write_all(fresh.as_slice()).ok()?;
            f.sync_all().ok()?;
        }
    }
    if !private(&file, 0o600, false) { return None; }
    let bytes = Zeroizing::new(std::fs::read(&file).ok()?);
    if bytes.len() != 32 { return None; }
    let mut key = Zeroizing::new([0u8; 32]);
    key.copy_from_slice(&bytes);
    let _ = ESTABLISHED.set(existed);
    Some(key)
}

// ------------------------------------------------------------------ Secret Service

mod secret {
    use super::*;

    #[repr(C)]
    struct Attribute { name: *const c_char, kind: c_int }
    /// libsecret's `SecretSchema`.
    #[repr(C)]
    struct Schema {
        name: *const c_char, flags: c_int, attributes: [Attribute; 32],
        reserved: c_int, reserved1: *mut c_void, reserved2: *mut c_void, reserved3: *mut c_void, reserved4: *mut c_void,
        reserved5: *mut c_void, reserved6: *mut c_void, reserved7: *mut c_void,
    }

    type Store = unsafe extern "C" fn(*const Schema, *const c_char, *const c_char, *const c_char, *mut c_void, *mut *mut c_void, ...) -> c_int;
    type Lookup = unsafe extern "C" fn(*const Schema, *mut c_void, *mut *mut c_void, ...) -> *mut c_char;
    type Free = unsafe extern "C" fn(*mut c_char);

    const NAME: &CStr = c"io.github.stratayun.paranoic.DeviceKey";
    const APPLICATION: &CStr = c"application";
    const PURPOSE: &CStr = c"purpose";
    const PARANOIC: &CStr = c"paranoic";
    const DEVICE_KEY: &CStr = c"device-key-v1";

    fn schema() -> Schema {
        let empty = || Attribute { name: std::ptr::null(), kind: 0 };
        let mut attributes: [Attribute; 32] = std::array::from_fn(|_| empty());
        attributes[0] = Attribute { name: APPLICATION.as_ptr(), kind: 0 };
        attributes[1] = Attribute { name: PURPOSE.as_ptr(), kind: 0 };
        let null = std::ptr::null_mut();
        Schema { name: NAME.as_ptr(), flags: 0, attributes, reserved: 0, reserved1: null, reserved2: null, reserved3: null,
            reserved4: null, reserved5: null, reserved6: null, reserved7: null }
    }

    /// The keyring's device key (one item: application=paranoic, purpose=device-key-v1), created on first use and
    /// read back, so only a key the keyring really holds is used. None without a Secret Service.
    /// The keyring's device key if it holds one; never creates.
    pub(super) fn lookup_only() -> Option<Zeroizing<[u8; 32]>> { run(false) }
    pub(super) fn load_or_create() -> Option<Zeroizing<[u8; 32]>> { run(true) }

    fn run(create: bool) -> Option<Zeroizing<[u8; 32]>> {
        // SAFETY: loading the system libsecret runs its initialisers, which have no preconditions.
        #[allow(unsafe_code)]
        let lib = unsafe { libloading::Library::new("libsecret-1.so.0") }.ok()?;
        // SAFETY: the symbols have these C signatures in libsecret 0.18+ (secret/secret-password.h).
        #[allow(unsafe_code)]
        let (store, lookup, free) = unsafe {
            (*lib.get::<Store>(b"secret_password_store_sync\0").ok()?, *lib.get::<Lookup>(b"secret_password_lookup_sync\0").ok()?,
             *lib.get::<Free>(b"secret_password_free\0").ok()?)
        };
        let schema = schema();
        let read = || -> Option<Zeroizing<[u8; 32]>> {
            let mut error = std::ptr::null_mut();
            // SAFETY: valid schema, NULL-terminated name/value attribute pairs; the result is freed with secret_password_free.
            #[allow(unsafe_code)]
            let text = unsafe { lookup(&schema, std::ptr::null_mut(), &mut error, APPLICATION.as_ptr(), PARANOIC.as_ptr(),
                PURPOSE.as_ptr(), DEVICE_KEY.as_ptr(), std::ptr::null::<c_char>()) };
            if text.is_null() { return None; }
            // SAFETY: libsecret returns a NUL-terminated string it owns until freed.
            #[allow(unsafe_code)]
            let decoded = base64::engine::general_purpose::STANDARD.decode(unsafe { CStr::from_ptr(text) }.to_bytes()).ok().map(Zeroizing::new);
            // SAFETY: `text` came from secret_password_lookup_sync.
            #[allow(unsafe_code)]
            unsafe { free(text) };
            let bytes = decoded.as_ref()?;
            if bytes.len() != 32 { return None; }
            let mut key = Zeroizing::new([0u8; 32]);
            key.copy_from_slice(bytes);
            Some(key)
        };
        if let Some(key) = read() { if create { let _ = ESTABLISHED.set(true); } return Some(key); }
        if !create { return None; }
        let fresh = fresh_key();
        let text = Zeroizing::new(base64::engine::general_purpose::STANDARD.encode(fresh.as_slice()));
        let text = Zeroizing::new(std::ffi::CString::new(text.as_str()).ok()?.into_bytes_with_nul());
        let mut error = std::ptr::null_mut();
        // SAFETY: as above; "default" collection, a fixed label, the key as base64 text.
        #[allow(unsafe_code)]
        let stored = unsafe { store(&schema, c"default".as_ptr(), c"Paranoic device key".as_ptr(), text.as_ptr().cast(),
            std::ptr::null_mut(), &mut error, APPLICATION.as_ptr(), PARANOIC.as_ptr(), PURPOSE.as_ptr(), DEVICE_KEY.as_ptr(),
            std::ptr::null::<c_char>()) };
        if stored == 0 { return None; }
        let key = read()?;
        let _ = ESTABLISHED.set(false);
        Some(key)
    }
}
