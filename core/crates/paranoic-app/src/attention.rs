//! Jobs that need the owner's decision: the core could neither finish nor cleanly undo them.
//! Nothing here resolves anything by itself; every action is the owner's explicit choice.

use crate::{App, Job, Result, Spot};

/// `reason`: 1 interrupted while writing, 2 replacement left the old version in a hidden backup,
/// 3 folder copy/move/delete or cross-place transfer stopped part-way, 4 prepared publication (archive
/// extraction, vault) interrupted, 5 Cryptomator rename interrupted, 6 Cryptomator file rename interrupted between steps (finished when that folder is opened), 0 other.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Attention { pub job: Job, pub reason: u8, pub backup: Option<Spot>, pub can_restore: bool, pub can_discard: bool, pub can_finish: bool, pub can_accept: bool }

impl App {
    pub fn attention(&self) -> Result<Vec<Attention>> {
        Ok(self.runtime.attention_list()?.into_iter().map(|a| Attention { job: a.job.into(), reason: a.reason,
            backup: a.backup.map(Into::into), can_restore: a.can_restore, can_discard: a.can_discard, can_finish: a.can_finish, can_accept: a.can_accept }).collect())
    }
    /// The owner looked at both locations and closes the item; no file changes.
    pub fn attention_reviewed(&self, id: String) -> Result<()> { Ok(self.runtime.attention_reviewed(id)?) }
    /// Puts the previous version back under the original name (never replacing).
    pub fn attention_restore(&self, id: String) -> Result<Job> { Ok(self.runtime.attention_restore(id, App::new_request_id())?.into()) }
    /// Finishes an interrupted Cryptomator rename under the new name.
    pub fn attention_finish(&self, id: String) -> Result<Job> { Ok(self.runtime.attention_finish(id, App::new_request_id())?.into()) }
    /// Deletes the hidden backup, only when the new file is in place.
    pub fn attention_discard(&self, id: String) -> Result<Job> { Ok(self.runtime.attention_discard(id, App::new_request_id())?.into()) }
    /// Accepts a prepared result only if it matches exactly what was prepared.
    pub fn attention_accept(&self, id: String) -> Result<()> { Ok(self.runtime.attention_accept(id)?) }
}
