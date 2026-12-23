//! Starting the core. The platform host decides where state and the app's own folder live.

use super::model::{CoreError, Result};
use paranoic_app::{App, StartConfig};
/// Android: Keystore through JNI. Desktop: DPAPI (Windows), Secret Service or a private key file (Linux).
fn platform_keys() -> paranoic_app::PlatformKeys {
    if cfg!(target_os = "android") { paranoic_host_android::platform_keys() } else { paranoic_host_desktop::platform_keys() }
}
use std::sync::{Arc, OnceLock};

static APP: OnceLock<Arc<App>> = OnceLock::new();

pub(crate) fn app() -> Result<&'static Arc<App>> { APP.get().ok_or(CoreError::NotStarted) }

#[flutter_rust_bridge::frb(init)]
pub fn init_bridge() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// The document worker and PDFium as installed with the app in `lib_dir`; empty when not packaged
/// (documents then report "unavailable" instead of decoding in the app process).
fn packaged(lib_dir: &str) -> (String, String) {
    let dir = std::path::Path::new(lib_dir);
    let (worker, pdfium) = if cfg!(target_os = "android") { ("libparanoic_pdf_worker.so", "libpdfium.so") }
        else if cfg!(windows) { ("paranoic-pdf-worker.exe", "pdfium.dll") }
        else { ("paranoic-pdf-worker", "libpdfium.so") };
    let found = |name: &str| {
        let path = dir.join(name);
        if dir.is_absolute() && path.is_file() { path.display().to_string() } else { String::new() }
    };
    (found(worker), found(pdfium))
}

/// Starts the core once; later calls return without restarting it. `lib_dir` is where the app's native
/// libraries are installed (Android: nativeLibraryDir; desktop: next to the executable).
pub fn start(state_root: String, workspace_root: String, lib_dir: String) -> Result<()> {
    if APP.get().is_some() { return Ok(()); }
    let (pdf_worker, pdfium_library) = packaged(&lib_dir);
    let app = App::start_with(StartConfig { state_root, workspace_root, pdfium_library, pdf_worker }, platform_keys())?;
    let _ = APP.set(app);
    paranoic_host_android::register_emergency_lock(Arc::new(|| {
        if let Some(running) = APP.get() {
            running.lock_all();
            true
        } else {
            false
        }
    }));
    Ok(())
}

/// Plain-text diagnostics for the current core instance.
pub fn diagnostics_report_text() -> Result<String> { Ok(app()?.diagnostics_report_text()) }

