//! Windows: DPAPI for the current user (the same blobs as v3's Crypt32Util: no entropy, no prompt).

use paranoic_bridge::{HostBytes, RecordSealer};
use windows_sys::Win32::Foundation::LocalFree;
use windows_sys::Win32::Security::Cryptography::{CryptProtectData, CryptUnprotectData, CRYPTPROTECT_UI_FORBIDDEN, CRYPT_INTEGER_BLOB};

pub(crate) struct Dpapi;

fn call(data: &[u8], protect: bool) -> Option<Vec<u8>> {
    let input = CRYPT_INTEGER_BLOB { cbData: u32::try_from(data.len()).ok()?, pbData: data.as_ptr().cast_mut() };
    let mut output = CRYPT_INTEGER_BLOB { cbData: 0, pbData: std::ptr::null_mut() };
    // SAFETY: valid input blob for the call's duration; the output is allocated by DPAPI and freed with LocalFree.
    #[allow(unsafe_code)]
    let ok = unsafe {
        if protect {
            CryptProtectData(&input, std::ptr::null(), std::ptr::null(), std::ptr::null(), std::ptr::null(), CRYPTPROTECT_UI_FORBIDDEN, &mut output)
        } else {
            CryptUnprotectData(&input, std::ptr::null_mut(), std::ptr::null(), std::ptr::null(), std::ptr::null(), CRYPTPROTECT_UI_FORBIDDEN, &mut output)
        }
    };
    if ok == 0 || output.pbData.is_null() { return None; }
    // SAFETY: DPAPI returned `cbData` bytes at `pbData`.
    #[allow(unsafe_code)]
    let out = unsafe { std::slice::from_raw_parts(output.pbData, output.cbData as usize) }.to_vec();
    // SAFETY: the buffer was allocated by DPAPI with LocalAlloc.
    #[allow(unsafe_code)]
    unsafe {
        std::ptr::write_bytes(output.pbData, 0, output.cbData as usize);
        LocalFree(output.pbData.cast());
    }
    Some(out)
}

impl RecordSealer for Dpapi {
    fn available(&self) -> bool { true }
    fn seal(&self, data: Vec<u8>) -> HostBytes {
        let data = zeroize::Zeroizing::new(data);
        match call(&data, true) { Some(out) => HostBytes { error: 0, data: out }, None => HostBytes { error: 3, data: Vec::new() } }
    }
    fn open(&self, data: Vec<u8>) -> HostBytes {
        match call(&data, false) { Some(out) => HostBytes { error: 0, data: out }, None => HostBytes { error: 1, data: Vec::new() } }
    }
    /// DPAPI's key belongs to the Windows account and always exists.
    fn established(&self) -> bool { true }
}
