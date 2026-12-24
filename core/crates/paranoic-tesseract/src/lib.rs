//! Text recognition with a Tesseract 5 library that comes with the app and is loaded at run time.
//!
//! Only for the confined document worker: [`Library::load`] runs before the confinement, everything after it needs
//! no files at all. Language models come from memory. Tesseract's C interface can take one model from memory, not
//! two, and two are needed for a page with Russian and English on it, so the C++ `Init` with a file reader is called:
//! it asks [`read_model`] for `<language>.traineddata` by name.
#![cfg(unix)]
use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::path::Path;
use std::sync::OnceLock;

/// `TessBaseAPI::Init(data, size, language, mode, configs, configs_size, vars, values, bool, FileReader)` as named by
/// the Android NDK's C++ library and by the one of desktop Linux.
const INIT: [&[u8]; 2] = [
    b"_ZN9tesseract11TessBaseAPI4InitEPKciS2_NS_13OcrEngineModeEPPciPKNSt6__ndk16vectorINS6_12basic_stringIcNS6_11char_traitsIcEENS6_9allocatorIcEEEENSB_ISD_EEEESH_bPFbS2_PNS7_IcSC_EEE\0",
    b"_ZN9tesseract11TessBaseAPI4InitEPKciS2_NS_13OcrEngineModeEPPciPKSt6vectorINSt7__cxx1112basic_stringIcSt11char_traitsIcESaIcEEESaISC_EESG_bPFbS2_PS6_IcSB_EE\0",
];
const LSTM_ONLY: c_int = 1;
const PAGE_AUTO: c_int = 3;

/// `std::vector<char>`: three pointers in both C++ libraries, the memory from `operator new`, which is `malloc`.
#[repr(C)]
struct CharVector { begin: *mut c_char, end: *mut c_char, capacity: *mut c_char }

type Handle = *mut c_void;
type FileReader = unsafe extern "C" fn(*const c_char, *mut CharVector) -> bool;
type Create = unsafe extern "C" fn() -> Handle;
type Init = unsafe extern "C" fn(Handle, *const c_char, c_int, *const c_char, c_int, *mut *mut c_char, c_int,
    *const c_void, *const c_void, bool, FileReader) -> c_int;
type SetPageMode = unsafe extern "C" fn(Handle, c_int);
type SetImage = unsafe extern "C" fn(Handle, *const u8, c_int, c_int, c_int, c_int);
type GetText = unsafe extern "C" fn(Handle) -> *mut c_char;
type DeleteText = unsafe extern "C" fn(*const c_char);
type Delete = unsafe extern "C" fn(Handle);

/// A language and its model file.
pub struct Model { pub language: &'static str, pub data: Vec<u8> }

static MODELS: OnceLock<Vec<Model>> = OnceLock::new();

/// Tesseract's file reader: only the models given to [`Library::recognize`], nothing from the disk.
unsafe extern "C" fn read_model(name: *const c_char, out: *mut CharVector) -> bool {
    if name.is_null() || out.is_null() { return false; }
    // SAFETY: Tesseract passes the C string of a live `std::string`.
    let name = unsafe { CStr::from_ptr(name) }.to_bytes();
    let name = name.rsplit(|b| *b == b'/').next().unwrap_or(name);
    let Some(language) = name.strip_suffix(b".traineddata") else { return false };
    let Some(model) = MODELS.get().and_then(|all| all.iter().find(|m| m.language.as_bytes() == language)) else { return false };
    // SAFETY: `out` is the caller's own, freshly made vector (see `TessdataManager::Init`).
    let vector = unsafe { &mut *out };
    if !vector.begin.is_null() || model.data.is_empty() { return false; }
    // SAFETY: plain allocation; the result is checked before use.
    let memory = unsafe { libc::malloc(model.data.len()) }.cast::<c_char>();
    if memory.is_null() { return false; }
    // SAFETY: `memory` is a new block of exactly `len` bytes, so it does not overlap the model.
    unsafe { std::ptr::copy_nonoverlapping(model.data.as_ptr().cast::<c_char>(), memory, model.data.len()) };
    vector.begin = memory;
    // SAFETY: one past the end of the block allocated above.
    vector.end = unsafe { memory.add(model.data.len()) };
    vector.capacity = vector.end;
    true
}

pub struct Library {
    create: Create, init: Init, page_mode: SetPageMode, set_image: SetImage, text: GetText, delete_text: DeleteText,
    delete: Delete,
    // Never unloaded: the C++ libraries keep global state.
    _libraries: std::mem::ManuallyDrop<Vec<libloading::os::unix::Library>>,
}

impl Library {
    /// Loads the libraries in the given order, each after the ones it needs; Tesseract is the last.
    pub fn load(paths: &[impl AsRef<Path>]) -> Option<Self> {
        use libloading::os::unix::{Library as Dl, RTLD_GLOBAL, RTLD_NOW};
        let mut libraries = Vec::new();
        for path in paths {
            let path = path.as_ref();
            if !path.is_absolute() { return None; }
            // SAFETY: the libraries of the signed installation; their initialisers only set up their own state.
            libraries.push(unsafe { Dl::open(Some(path), RTLD_NOW | RTLD_GLOBAL) }.ok()?);
        }
        let tesseract = libraries.last()?;
        // SAFETY: the types are those of Tesseract 5's public headers (capi.h, baseapi.h), the same since 5.0.
        unsafe {
            Some(Self {
                create: *tesseract.get(b"TessBaseAPICreate\0").ok()?,
                init: INIT.iter().find_map(|name| tesseract.get::<Init>(name).ok()).map(|symbol| *symbol)?,
                page_mode: *tesseract.get(b"TessBaseAPISetPageSegMode\0").ok()?,
                set_image: *tesseract.get(b"TessBaseAPISetImage\0").ok()?,
                text: *tesseract.get(b"TessBaseAPIGetUTF8Text\0").ok()?,
                delete_text: *tesseract.get(b"TessDeleteText\0").ok()?,
                delete: *tesseract.get(b"TessBaseAPIDelete\0").ok()?,
                _libraries: std::mem::ManuallyDrop::new(libraries),
            })
        }
    }

    /// Text of an 8-bit grey page. The models stay for the life of the process, so this works once per process.
    pub fn recognize(&self, models: Vec<Model>, width: u32, height: u32, grey: &[u8]) -> Option<zeroize::Zeroizing<String>> {
        let (columns, rows) = (c_int::try_from(width).ok()?, c_int::try_from(height).ok()?);
        if columns == 0 || rows == 0 || grey.len() as u64 != u64::from(width) * u64::from(height) { return None; }
        let languages = CString::new(models.iter().map(|m| m.language).collect::<Vec<_>>().join("+")).ok()?;
        if models.is_empty() || MODELS.set(models).is_err() { return None; }
        // SAFETY: no arguments; returns a new object or null.
        let api = Api { handle: unsafe { (self.create)() }, delete: self.delete };
        if api.handle.is_null() { return None; }
        let null = std::ptr::null::<c_void>();
        // SAFETY: a live object; size 0 means "models by name through the reader"; no configs and no variables.
        let failed = unsafe { (self.init)(api.handle, c"".as_ptr(), 0, languages.as_ptr(), LSTM_ONLY,
            std::ptr::null_mut(), 0, null, null, false, read_model) };
        if failed != 0 { return None; }
        // SAFETY: an initialised object and a buffer of width × height one-byte pixels, checked above; Tesseract copies it.
        let text = unsafe {
            (self.page_mode)(api.handle, PAGE_AUTO);
            (self.set_image)(api.handle, grey.as_ptr(), columns, rows, 1, columns);
            (self.text)(api.handle)
        };
        if text.is_null() { return None; }
        // SAFETY: Tesseract returned a C string that belongs to us until `delete_text`.
        let copy = zeroize::Zeroizing::new(unsafe { CStr::from_ptr(text) }.to_string_lossy().into_owned());
        // SAFETY: the pointer from `text`, freed once.
        unsafe { (self.delete_text)(text) };
        Some(copy)
    }
}

struct Api { handle: Handle, delete: Delete }
impl Drop for Api {
    fn drop(&mut self) {
        // SAFETY: created by `create`, deleted once.
        if !self.handle.is_null() { unsafe { (self.delete)(self.handle) } }
    }
}
