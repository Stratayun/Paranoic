//! Jobs that need the owner's decision.

use super::app::app;
use super::model::{Job, Result, Spot};

#[derive(Clone, Debug)]
pub struct Attention { pub job: Job, pub reason: u8, pub backup: Option<Spot>, pub can_restore: bool, pub can_discard: bool, pub can_finish: bool, pub can_accept: bool }

pub fn attention() -> Result<Vec<Attention>> {
    Ok(app()?.attention()?.into_iter().map(|a| Attention { job: a.job.into(), reason: a.reason, backup: a.backup.map(Into::into),
        can_restore: a.can_restore, can_discard: a.can_discard, can_finish: a.can_finish, can_accept: a.can_accept }).collect())
}
pub fn attention_reviewed(id: String) -> Result<()> { Ok(app()?.attention_reviewed(id)?) }
pub fn attention_restore(id: String) -> Result<Job> { Ok(app()?.attention_restore(id)?.into()) }
pub fn attention_finish(id: String) -> Result<Job> { Ok(app()?.attention_finish(id)?.into()) }
pub fn attention_discard(id: String) -> Result<Job> { Ok(app()?.attention_discard(id)?.into()) }
pub fn attention_accept(id: String) -> Result<()> { Ok(app()?.attention_accept(id)?) }
