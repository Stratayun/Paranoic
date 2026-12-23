//! Events from the core to the interface. Job changes are noticed by a light watcher while jobs are
//! active; a core event channel will replace the watcher without changing this API.

use crate::{App, Job};
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex, Weak};
use std::time::Duration;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AppEvent {
    /// The whole recent job list, sent whenever it changes.
    Jobs(Vec<Job>),
    PlacesChanged,
}

#[derive(Default)]
pub(crate) struct Hub { senders: Mutex<Vec<Sender<AppEvent>>>, wake: Mutex<Option<Sender<()>>> }

/// One listener's events, in order. Dropping it unsubscribes.
pub struct Subscription(Receiver<AppEvent>);

impl Subscription {
    /// The next event; `None` once the app is gone.
    pub fn next(&self) -> Option<AppEvent> { self.0.recv().ok() }

    /// The next event within `timeout`, or `None` on timeout / shutdown.
    pub fn next_timeout(&self, timeout: Duration) -> Option<AppEvent> { self.0.recv_timeout(timeout).ok() }
}

impl Hub {
    pub(crate) fn subscribe(&self) -> Subscription {
        let (tx, rx) = channel();
        if let Ok(mut senders) = self.senders.lock() { senders.push(tx); }
        Subscription(rx)
    }

    pub(crate) fn send(&self, event: AppEvent) {
        if let Ok(mut senders) = self.senders.lock() { senders.retain(|s| s.send(event.clone()).is_ok()); }
        if matches!(event, AppEvent::Jobs(_)) {
            if let Ok(wake) = self.wake.lock() { if let Some(w) = wake.as_ref() { let _ = w.send(()); } }
        }
    }
}

/// Polls the journal every 250 ms while jobs are active and sleeps otherwise until a new job is sent.
pub(crate) fn watch_jobs(app: &Arc<App>) {
    let (tx, rx) = channel::<()>();
    if let Ok(mut wake) = app.events.wake.lock() { *wake = Some(tx); }
    let weak: Weak<App> = Arc::downgrade(app);
    let _ = std::thread::Builder::new().name("paranoic-events".into()).spawn(move || {
        // The first look at the history waits until the first screen is up: it reads up to 128 sealed records.
        if rx.recv_timeout(Duration::from_secs(1)) == Err(RecvTimeoutError::Disconnected) { return; }
        let mut active = weak.upgrade().is_some_and(|app| app.publish_jobs());
        loop {
            let wait = if active { Duration::from_millis(250) } else { Duration::from_secs(5) };
            match rx.recv_timeout(wait) {
                Ok(()) | Err(RecvTimeoutError::Timeout) => {},
                Err(RecvTimeoutError::Disconnected) => return,
            }
            let Some(app) = weak.upgrade() else { return };
            active = app.publish_jobs();
        }
    });
}
