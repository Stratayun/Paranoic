//! Plan 1.3: jobs that need attention — Core could neither finish nor cleanly
//! undo them, so the user decides. Nothing here resolves anything by itself:
//! every action is an explicit call, file actions are journaled Core jobs, and
//! a backup copy is never deleted while it is the only version of the file.
use crate::*;
use paranoic_core::{JobRecord, JobState, Operation};

/// Why the job needs attention (UI chooses the localized explanation).
/// 1 interrupted by a crash/stop while writing; 2 file replacement left the old
/// version in a hidden backup; 3 folder copy/move/delete or cross-storage
/// transfer stopped part-way; 4 prepared publication (archive extraction,
/// encrypted folder) interrupted; 5 Cryptomator rename/reorganisation
/// interrupted; 6 staged Cryptomator file rename interrupted, finished when the vault is
/// opened; 0 other.
#[derive(Clone)]
pub struct NativeAttention {
    pub job: NativeJob,
    pub reason: u8,
    /// Core's technical message (English); for details only, not the main text.
    pub detail: String,
    /// Hidden backup of a replaced file, when one exists.
    pub backup: Option<NativeLocation>,
    /// Backup present and the target name free: the old version can go back.
    pub can_restore: bool,
    /// Backup present and the new file in place: the backup can be deleted.
    pub can_discard: bool,
    /// Interrupted Cryptomator rename whose entry is kept in staging: it can be finished
    /// (`attention_finish`) or put back under the old name (`can_restore`).
    pub can_finish: bool,
    /// The result can be checked and accepted: a prepared publication, or a Cryptomator
    /// rename whose entry is in place under one of its names.
    pub can_accept: bool,
}

const LIST_LIMIT: usize = 1000;

fn reason(record: &JobRecord) -> u8 {
    let interrupted = record.error.as_ref().is_some_and(|e| e.message.starts_with("interrupted operation"));
    if backup_of(record).is_some() { return 2; }
    match &record.operation {
        Operation::PublishTree { .. } | Operation::PublishLinkedTrees { .. } | Operation::CopyExpected { .. }
        | Operation::CopyExpectedBundle { .. } | Operation::ReplaceExpected { .. } | Operation::ReplaceContentExpected { .. }
        | Operation::MoveDirectoryExpected { .. } => 4,
        Operation::RenameMapped { .. } | Operation::ReshapeDirectory { .. } | Operation::RecoverMapped { .. }
        | Operation::RecoverReshape { .. } => 5,
        operation if in_reshape_staging(operation) => 6,
        _ if interrupted => 1,
        Operation::CopyDirectory { .. } | Operation::MoveDirectoryAcross { .. }
        | Operation::DeleteDirectory { .. } | Operation::DeleteDirectoryChecked { .. }
        | Operation::MoveFileAcross { .. } | Operation::CopyVerified { .. } => 3,
        _ => 0,
    }
}

/// A step of a staged Cryptomator file rename (`.pnc-reshape-…`).
fn in_reshape_staging(operation: &Operation) -> bool {
    let staged = |path: &paranoic_core::ResourcePath| path.as_str().split('/').any(|part| part.starts_with(".pnc-reshape-"));
    match operation {
        Operation::Move { source, target } => staged(&source.path) || staged(&target.path),
        Operation::PublishTree { target, .. } | Operation::DeleteFile { target } | Operation::DeleteEmptyDirectory { target } => staged(&target.path),
        _ => false,
    }
}

/// The hidden sibling Core moved the old file to during a Replace copy.
fn backup_of(record: &JobRecord) -> Option<Location> {
    let target = match &record.operation {
        Operation::CopyFile { target, conflict: paranoic_core::ConflictPolicy::Replace, .. }
        | Operation::ReplaceExpected { target, .. } | Operation::ReplaceContentExpected { target, .. } => target,
        _ => return None,
    };
    let entry = record.active_entry.as_ref()?;
    let (parent, name) = entry.path.parent_and_name().ok()?;
    let (target_parent, _) = target.path.parent_and_name().ok()?;
    (entry.storage == target.storage && parent == target_parent && name.starts_with(".pnc-replaced-")).then(|| entry.clone())
}

/// Where the entry of an interrupted Cryptomator rename is now.
#[derive(Clone, Copy, PartialEq)]
enum RenameEntry { Staged, InPlace, Unclear }

impl NativeRuntime {
    fn rename_entry(&self, record: &JobRecord) -> RenameEntry {
        use paranoic_core::MappedEntryObservation as O;
        let never = std::sync::atomic::AtomicBool::new(false);
        let seen = match &record.operation {
            Operation::RenameMapped { .. } => self.core.inspect_mapped_rename(record.id, &never),
            Operation::ReshapeDirectory { .. } => self.core.inspect_directory_reshape(record.id, &never),
            Operation::RecoverMapped { .. } => self.core.inspect_mapped_recovery(record.id, &never),
            Operation::RecoverReshape { .. } => self.core.inspect_reshape_recovery(record.id, &never),
            _ => return RenameEntry::Unclear,
        };
        let Ok(seen) = seen else { return RenameEntry::Unclear };
        let known = |o: O| matches!(o, O::OldMapping | O::NewMapping | O::BothMappings);
        if seen.source == O::Missing && seen.target == O::Missing && known(seen.staged_entry) { return RenameEntry::Staged; }
        let (old, new) = (matches!(seen.source, O::OldMapping | O::BothMappings), matches!(seen.target, O::NewMapping | O::BothMappings));
        if seen.staged_entry == O::Missing && ((old && seen.target == O::Missing) || (new && seen.source == O::Missing)) {
            return RenameEntry::InPlace;
        }
        RenameEntry::Unclear
    }
    /// Wait for a job the user chose; once it succeeded the item is closed.
    fn settle(&self, record: &JobRecord, job: JobRecord) -> Result<NativeJob> {
        let job = features::run_wait(&self.core, job.id)?.pop().unwrap_or(job);
        if job.state != JobState::Succeeded { return Err(BridgeError::Attention); }
        self.core.mark_reviewed(record.id)?;
        Ok(job.into())
    }
    fn recover_rename(&self, record: &JobRecord, request_id: &str, action: paranoic_core::MappedRecoveryAction) -> Result<NativeJob> {
        if self.rename_entry(record) != RenameEntry::Staged { return Err(BridgeError::Changed); }
        let request = JobId(grant_id(request_id)?.0);
        let job = match record.operation {
            Operation::RenameMapped { .. } => self.core.recover_mapped_rename(record.id, request, action)?,
            Operation::ReshapeDirectory { .. } => self.core.recover_directory_reshape(record.id, request, action)?,
            _ => return Err(BridgeError::Unsupported),
        };
        self.settle(record, job)
    }
    fn attention_record(&self, id: &str) -> Result<JobRecord> {
        let record = self.core.job(JobId(grant_id(id)?.0))?;
        if record.state != JobState::NeedsAttention || record.reviewed_unix_ms.is_some() { return Err(BridgeError::Invalid); }
        Ok(record)
    }
    fn exists(&self, location: &Location) -> Result<bool> {
        match self.core.metadata(location) {
            Ok(_) => Ok(true),
            Err(e) if e.code == paranoic_core::ErrorCode::NotFound => Ok(false),
            Err(e) => Err(e.into()),
        }
    }
    fn describe(&self, record: JobRecord) -> Result<NativeAttention> {
        let backup = backup_of(&record);
        let (mut can_restore, mut can_discard) = (false, false);
        if let Some(backup) = &backup {
            if self.exists(backup)? {
                let target_present = self.exists(record.operation.target())?;
                can_restore = !target_present;
                can_discard = target_present;
            }
        }
        let entry = self.rename_entry(&record);
        // An interrupted recovery is decided through the original rename, which is listed too.
        let can_finish = entry == RenameEntry::Staged
            && matches!(record.operation, Operation::RenameMapped { .. } | Operation::ReshapeDirectory { .. });
        can_restore |= can_finish;
        let never = std::sync::atomic::AtomicBool::new(false);
        let can_accept = entry == RenameEntry::InPlace || record.effects_started
            && record.bootstrap_acceptance.is_none()
            && record.linked_trees_acceptance.is_none()
            && match &record.operation {
                Operation::PublishTree { .. } => self.core.inspect_prepared_tree(record.id, &never)
                    .is_ok_and(|obs| obs == paranoic_core::PreparedTreeObservation::Matches),
                Operation::PublishLinkedTrees { .. } => self.core.inspect_linked_trees(record.id, &never)
                    .is_ok_and(|obs| obs.data == paranoic_core::PreparedTreeObservation::Matches
                        && obs.entry == paranoic_core::PreparedTreeObservation::Matches),
                _ => false,
            };
        Ok(NativeAttention { reason: reason(&record), detail: record.error.as_ref().map(|e| e.message.clone()).unwrap_or_default(),
            backup: backup.map(Into::into), can_restore, can_discard, can_finish, can_accept, job: record.into() })
    }
}

impl NativeRuntime {
    /// Open NeedsAttention jobs (not yet reviewed or accepted), oldest first.
    pub fn attention_list(&self) -> Result<Vec<NativeAttention>> {
        let mut out = Vec::new();
        let mut after = 0;
        loop {
            let page = self.core.unacknowledged_attention(after, 200)?;
            for record in page.jobs { out.push(self.describe(record)?); }
            match page.next_cursor { Some(next) if out.len() < LIST_LIMIT => after = next, _ => return Ok(out) }
        }
    }
    /// The user looked at both locations and closes the job. Changes no files.
    pub fn attention_reviewed(&self, id: String) -> Result<()> {
        self.attention_record(&id)?;
        self.core.mark_reviewed(JobId(grant_id(&id)?.0))?;
        Ok(())
    }
    /// Put the previous version back under the original name (a Core move,
    /// never replacing), or an interrupted Cryptomator rename back under its old name. Only
    /// while that name is free. Blocking; closes the item once the file is back.
    pub fn attention_restore(&self, id: String, request_id: String) -> Result<NativeJob> {
        let record = self.attention_record(&id)?;
        if matches!(record.operation, Operation::RenameMapped { .. } | Operation::ReshapeDirectory { .. }) {
            return self.recover_rename(&record, &request_id, paranoic_core::MappedRecoveryAction::RestoreSource);
        }
        let Some(backup) = backup_of(&record) else { return Err(BridgeError::Unsupported) };
        let target = record.operation.target();
        if !self.exists(&backup)? { return Err(BridgeError::Changed); }
        if self.exists(target)? { return Err(BridgeError::Conflict); }
        let job = self.core.submit_with_id(JobId(grant_id(&request_id)?.0), Operation::Move { source: backup, target: target.clone() })?;
        self.settle(&record, job)
    }
    /// Finish an interrupted Cryptomator rename under the new name. Blocking.
    pub fn attention_finish(&self, id: String, request_id: String) -> Result<NativeJob> {
        let record = self.attention_record(&id)?;
        self.recover_rename(&record, &request_id, paranoic_core::MappedRecoveryAction::Complete)
    }
    /// Delete the hidden backup — only when the new file is in place, and only
    /// the exact backup seen now (a changed backup is not deleted). Blocking; closes the item.
    pub fn attention_discard(&self, id: String, request_id: String) -> Result<NativeJob> {
        let record = self.attention_record(&id)?;
        let Some(backup) = backup_of(&record) else { return Err(BridgeError::Unsupported) };
        let target = record.operation.target();
        if !self.exists(target)? { return Err(BridgeError::Denied); }
        let expected = self.core.metadata(&backup)?;
        let job = self.core.submit_with_id(JobId(grant_id(&request_id)?.0), Operation::DeleteFileExpected { target: backup, expected, expected_revision: None })?;
        self.settle(&record, job)
    }
    /// Re-read a prepared publication and accept it only if it matches exactly
    /// what was prepared (Integrity otherwise). Blocking: call off the UI thread.
    pub fn attention_accept(&self, id: String) -> Result<()> {
        let record = self.attention_record(&id)?;
        let never = std::sync::atomic::AtomicBool::new(false);
        match &record.operation {
            Operation::PublishTree { .. } => { self.core.accept_prepared_tree(record.id, &never)?; }
            Operation::PublishLinkedTrees { .. } => { self.core.accept_linked_trees(record.id, &never)?; }
            _ if self.rename_entry(&record) == RenameEntry::InPlace => { self.core.mark_reviewed(record.id)?; }
            _ => return Err(BridgeError::Unsupported),
        }
        Ok(())
    }
}
