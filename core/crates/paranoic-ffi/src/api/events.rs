//! Events from the core: the interface listens instead of polling.

use super::app::app;
use super::model::{Job, Result};
use crate::frb_generated::StreamSink;

/// One event: either a new job list or a change in places. A plain struct keeps the Dart side free of
/// code generators.
pub struct CoreEvent {
    /// The recent job list, whenever it changes.
    pub jobs: Option<Vec<Job>>,
    pub places_changed: bool,
}

/// Streams events until the interface stops listening.
pub fn events(sink: StreamSink<CoreEvent>) -> Result<()> {
    let subscription = app()?.subscribe();
    std::thread::Builder::new().name("paranoic-event-sink".into()).spawn(move || {
        while let Some(event) = subscription.next() {
            let event = match event {
                paranoic_app::AppEvent::Jobs(jobs) =>
                    CoreEvent { jobs: Some(jobs.into_iter().map(Into::into).collect()), places_changed: false },
                paranoic_app::AppEvent::PlacesChanged => CoreEvent { jobs: None, places_changed: true },
            };
            if sink.add(event).is_err() { return; }
        }
    }).map_err(|_| super::model::CoreError::Unavailable)?;
    Ok(())
}
