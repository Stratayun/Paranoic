//! Full self-check for Diagnostics. Built so that it cannot become a weakness:
//! - no password, no unlock, no file contents: only states and counts;
//! - writes nothing except what existing probes already do (a pair of probe files, removed);
//! - network only when the caller asks for it (a separate button);
//! - results are ids, statuses and numbers — no free text, names or paths — so a copied report
//!   cannot carry personal data; the UI maps a place's id to its name only on screen.
use crate::*;

/// `group`: 1 cryptography, 2 device key, 3 journal, 4 places, 5 process, 6 documents, 7 server.
/// `status`: 0 ok, 1 warning, 2 failure, 3 information. `subject`: a storage id for places and
/// servers (shown as the place's name on screen, as "place N" in the report), otherwise empty.
#[derive(Clone)]
pub struct NativeCheck { pub group: u8, pub id: String, pub status: u8, pub count: u64, pub subject: String }

const OK: u8 = 0;
const WARN: u8 = 1;
const FAIL: u8 = 2;
const INFO: u8 = 3;

fn item(group: u8, id: &str, status: u8, count: u64, subject: &str) -> NativeCheck {
    NativeCheck { group, id: id.to_owned(), status, count, subject: subject.to_owned() }
}

impl NativeRuntime {
    /// Runs every local check; `network` adds the server checks. Blocking (seconds: the KDF tests).
    pub fn self_check(&self, network: bool) -> Vec<NativeCheck> {
        let mut out = Vec::new();
        // 1. Cryptography: known answers in memory.
        for test in paranoic_formats::self_test::run() {
            out.push(item(1, &format!("crypto.{}", test.id), if test.ok { OK } else { FAIL }, 0, ""));
        }
        for (id, ok) in paranoic_transfer::self_test() {
            out.push(item(1, &format!("crypto.{id}"), if ok { OK } else { FAIL }, 0, ""));
        }
        // 2. Device key: seal and open random bytes (never a stored record).
        out.push(if !self.sealer.available() { item(2, "device_key", WARN, 0, "") } else {
            let mut probe = [0u8; 32];
            probe[..16].copy_from_slice(Uuid::new_v4().as_bytes());
            probe[16..].copy_from_slice(Uuid::new_v4().as_bytes());
            let sealed = self.sealer.seal(probe.to_vec());
            let ok = sealed.error == 0 && sealed.data != probe && {
                let opened = self.sealer.open(sealed.data);
                opened.error == 0 && opened.data == probe
            };
            item(2, "device_key", if ok { OK } else { FAIL }, 0, "")
        });
        // 3. Journal.
        match self.core.journal_health() {
            Ok(health) => {
                out.push(item(3, "journal.intact", if health.intact { OK } else { FAIL }, 0, ""));
                out.push(item(3, "journal.sealed", match health.sealed { Some(true) => OK, Some(false) => WARN, None => FAIL }, 0, ""));
                out.push(item(3, "journal.unfinished", if health.unfinished == 0 { OK } else { INFO }, health.unfinished, ""));
                out.push(item(3, "journal.attention", if health.attention == 0 { OK } else { WARN }, health.attention, ""));
            }
            Err(_) => out.push(item(3, "journal.intact", FAIL, 0, "")),
        }
        // 4. Places (local; servers are group 7).
        let grants = self.grants.lock().map(|g| g.clone()).unwrap_or_default();
        let spaces = self.spaces.lock().map(|s| s.clone()).unwrap_or_default();
        for grant in grants.iter().filter(|g| !features::is_cloud(g)) {
            let Some(space) = spaces.iter().find(|s| s.id == grant.id) else {
                // A saved drive or card that is not inserted now: normal, not a fault.
                out.push(item(4, "place.connected", INFO, 0, &grant.id));
                continue;
            };
            out.push(item(4, "place.connected", OK, 0, &grant.id));
            out.push(item(4, "place.writable", if space.writable { OK } else { INFO }, 0, &grant.id));
            if space.writable {
                if let Ok(probe) = self.rename_probe(grant.id.clone()) {
                    out.push(item(4, "place.no_replace", match probe { 0 => OK, 1 => WARN, 2 => FAIL, _ => INFO }, 0, &grant.id));
                }
            }
            // Leftovers of interrupted operations at the top of the place (names only counted).
            let leftovers = if crate::saf::is_saf(grant) {
                0
            } else {
                std::fs::read_dir(&grant.reference).map(|entries| entries.flatten()
                    .filter(|e| e.file_name().to_string_lossy().starts_with(".paranoic-")).count() as u64).unwrap_or(0)
            };
            out.push(item(4, "place.leftovers", if leftovers == 0 { OK } else { INFO }, leftovers, &grant.id));
        }
        let spools = std::fs::read_dir(&self.workspace_root).map(|entries| entries.flatten()
            .filter(|e| features::is_spool(&e.file_name().to_string_lossy())).count() as u64).unwrap_or(0);
        out.push(item(4, "app.spools", if spools == 0 { OK } else { INFO }, spools, ""));
        // 5. Process protection.
        #[cfg(any(target_os = "linux", target_os = "android"))]
        {
            let core_limit = rustix::process::getrlimit(rustix::process::Resource::Core).current == Some(0);
            out.push(item(5, "process.no_core_dumps", if core_limit { OK } else { WARN }, 0, ""));
            let dumpable = rustix::process::dumpable_behavior().map(|b| b == rustix::process::DumpableBehavior::NotDumpable).unwrap_or(false);
            out.push(item(5, "process.not_dumpable", if dumpable { OK } else { WARN }, 0, ""));
        }
        // 6. Documents: the isolated PDF worker is where it should be and can run.
        out.push(item(6, "pdf.worker", if worker_runnable(&self.pdf_worker) { OK } else if self.pdf_worker.as_os_str().is_empty() { INFO } else { FAIL }, 0, ""));
        // 7. Servers: only on request.
        if network {
            for grant in grants.iter().filter(|g| features::is_cloud(g)) {
                let https = features::cloud_url(grant).is_some_and(|url| url.starts_with("https://"));
                out.push(item(7, "server.https", if https { OK } else { INFO }, 0, &grant.id));
                let reachable = spaces.iter().find(|s| s.id == grant.id)
                    .is_some_and(|space| space.root.core().ok().is_some_and(|root| self.core.metadata(&root).is_ok()));
                out.push(item(7, "server.reachable", if reachable { OK } else { WARN }, 0, &grant.id));
            }
        }
        out
    }
}

fn worker_runnable(path: &Path) -> bool {
    let Ok(meta) = std::fs::metadata(path) else { return false };
    if !meta.is_file() { return false; }
    #[cfg(unix)]
    { use std::os::unix::fs::PermissionsExt; meta.permissions().mode() & 0o111 != 0 }
    #[cfg(not(unix))]
    { true }
}
