//! The stop switch of long work the journal does not see yet: packing, unpacking, backup, encrypting one file.
use crate::*;
use std::sync::atomic::{AtomicBool, Ordering};

#[derive(Default)]
struct Switch { stopped: AtomicBool, job: Mutex<Option<JobId>> }

#[derive(Default)]
pub(crate) struct StopSwitches(Mutex<Vec<Arc<Switch>>>);

/// The work can be stopped while this lives.
pub(crate) struct Stoppable<'a> { owner: &'a StopSwitches, core: &'a Core, switch: Arc<Switch> }

impl Stoppable<'_> {
    pub(crate) fn stopped(&self) -> bool { self.switch.stopped.load(Ordering::Acquire) }
    pub(crate) fn check(&self) -> Result<()> { if self.stopped() { Err(BridgeError::Cancelled) } else { Ok(()) } }
    pub(crate) fn check_core(&self) -> paranoic_core::Result<()> {
        if self.stopped() { Err(paranoic_core::CoreError::new(paranoic_core::ErrorCode::Cancelled, "stopped by the owner")) } else { Ok(()) }
    }
    pub(crate) fn check_crypto(&self) -> paranoic_crypto::Result<()> {
        if self.stopped() { Err(paranoic_crypto::CryptoError::Cancelled) } else { Ok(()) }
    }
    /// The result is being put in its place by this job: from now on a stop cancels the job.
    pub(crate) fn publishing(&self, job: JobId) {
        *self.switch.job.lock().unwrap_or_else(|e| e.into_inner()) = Some(job);
        if self.stopped() { let _ = self.core.cancel(job); }
    }
}
impl Drop for Stoppable<'_> {
    fn drop(&mut self) {
        self.owner.0.lock().unwrap_or_else(|e| e.into_inner()).retain(|s| !Arc::ptr_eq(s, &self.switch));
    }
}
impl NativeRuntime {
    pub(crate) fn stoppable(&self) -> Stoppable<'_> {
        let switch = Arc::new(Switch::default());
        self.stops.0.lock().unwrap_or_else(|e| e.into_inner()).push(Arc::clone(&switch));
        Stoppable { owner: &self.stops, core: &self.core, switch }
    }
    /// Stops everything of this kind that runs now. What is already in place stays, the unfinished leaves nothing behind.
    pub fn stop_long_work(&self) {
        self.archive_work.cancel_all();
        let switches = self.stops.0.lock().unwrap_or_else(|e| e.into_inner()).clone();
        for switch in switches {
            switch.stopped.store(true, Ordering::Release);
            let job = *switch.job.lock().unwrap_or_else(|e| e.into_inner());
            if let Some(job) = job { let _ = self.core.cancel(job); }
        }
    }
}
