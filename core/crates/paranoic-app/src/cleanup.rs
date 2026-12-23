use crate::{
    search::{walk_files_with_budget, OperationBudget},
    trash::ExpectedLocalIdentity,
    App, AppError, Entry, EntryKind, JobPhase, Result, Spot, TrashSupport,
};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::time::{Duration, Instant};

const LARGE: u64 = 32 << 20;

const QUICK_MAX_FOLDERS: usize = 4_000;
const QUICK_MAX_FILES: usize = 30_000;
const QUICK_SAMPLES: usize = 1_024;
const QUICK_SAMPLE_BYTES_BUDGET: u64 = 128 << 20;
const QUICK_HASH_BUDGET: u64 = 512 << 20;
const QUICK_MAX_GROUPS: usize = 50;
const QUICK_WALL_BUDGET: Duration = Duration::from_secs(12);

const DEEP_MAX_FOLDERS: usize = 16_000;
const DEEP_MAX_FILES: usize = 120_000;
const DEEP_SAMPLES: usize = 8_192;
const DEEP_SAMPLE_BYTES_BUDGET: u64 = 512 << 20;
const DEEP_HASH_BUDGET: u64 = 4 << 30;
const DEEP_MAX_GROUPS: usize = 250;
const DEEP_WALL_BUDGET: Duration = Duration::from_secs(60);

const SAMPLE_READ_PER_FILE: u64 = 128 << 10;

#[derive(Clone, Debug, Default)]
pub struct CleanupReport {
    pub duplicates: Vec<Vec<Entry>>,
    /// Canonical lowercase hex BLAKE3 digest for each group in `duplicates` (1:1 index alignment).
    pub duplicate_hashes: Vec<String>,
    pub large_files: Vec<Entry>,
    pub partial: bool,
    pub deep: bool,
    pub scanned_files: u64,
    /// Deduplicated reclaimable bytes across unique non-keeper duplicate copies.
    pub reclaimable_bytes: u64,
}

/// One duplicate file scheduled for verified deletion.
/// Rust re-verifies BOTH `keeper` and `target` immediately before deleting `target`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DuplicateDeleteCandidate {
    pub target: Spot,
    pub keeper: Spot,
    pub expected_size: u64,
    /// Expected hex digest recorded during scan (`"blake3"` or `"sha256"`).
    pub expected_hash: String,
    /// Digest algorithm of `expected_hash`: `"blake3"` or `"sha256"`.
    pub hash_kind: String,
}

/// Honest outcome of verified duplicate deletion, separating Trash from permanent deletion.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct DuplicateDeleteResult {
    pub trashed: Vec<Spot>,
    pub deleted_permanently: Vec<Spot>,
    pub skipped_changed: Vec<Spot>,
    pub failed: Vec<Spot>,
    pub trashed_bytes: u64,
    pub freed_bytes: u64,
}

impl App {
    /// Local and SAF places (never remote servers). Matches require a full BLAKE3 digest after the size and sample pass.
    pub fn cleanup_scan(&self, place_id: String) -> Result<CleanupReport> {
        self.cleanup_scan_with_mode(place_id, false)
    }

    /// Bounded storage cleanup scan with explicit Quick (`deep = false`) or Deep (`deep = true`) budgets.
    /// Sets `partial = true` whenever any walk, sample, hash, group, or time budget is hit.
    pub fn cleanup_scan_with_mode(&self, place_id: String, deep: bool) -> Result<CleanupReport> {
        let budget = OperationBudget::new(
            if deep { DEEP_WALL_BUDGET } else { QUICK_WALL_BUDGET },
            if deep { DEEP_HASH_BUDGET } else { QUICK_HASH_BUDGET },
            if deep { DEEP_MAX_FILES } else { QUICK_MAX_FILES },
            if deep { DEEP_MAX_FOLDERS } else { QUICK_MAX_FOLDERS },
        );
        self.cleanup_scan_with_budget(place_id, deep, &budget)
    }

    /// Runs cleanup scan governed end-to-end (walk + sample + full hash) by a single `OperationBudget`.
    pub fn cleanup_scan_with_budget(
        &self,
        place_id: String,
        deep: bool,
        budget: &OperationBudget,
    ) -> Result<CleanupReport> {
        if self.runtime.place_saf_uri(&place_id).is_none() {
            self.local_path(Spot { place_id: place_id.clone(), path: String::new() })?;
        }
        let max_samples = if deep { DEEP_SAMPLES } else { QUICK_SAMPLES };
        let sample_bytes_budget = if deep { DEEP_SAMPLE_BYTES_BUDGET } else { QUICK_SAMPLE_BYTES_BUDGET };
        let hash_budget = budget.max_bytes;
        let max_groups = if deep { DEEP_MAX_GROUPS } else { QUICK_MAX_GROUPS };

        let mut sizes: BTreeMap<u64, Vec<Entry>> = BTreeMap::new();
        let mut large = Vec::new();
        let (walk_partial, scanned_files) = walk_files_with_budget(self, &place_id, true, budget, |entry| {
            if entry.bytes >= LARGE { large.push(entry.clone()); }
            if entry.bytes > 0 { sizes.entry(entry.bytes).or_default().push(entry); }
        });
        let mut partial = walk_partial;

        large.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.at.path.cmp(&b.at.path)));
        large.truncate(if deep { 150 } else { 50 });

        let mut samples = 0usize;
        let mut sample_bytes = 0u64;
        let mut full_bytes = 0u64;
        let mut duplicates = Vec::new();
        let mut duplicate_hashes = Vec::new();
        let mut unique_reclaimable: HashMap<String, u64> = HashMap::new();

        'groups: for (size, candidates) in sizes.into_iter().rev().filter(|(_, group)| group.len() > 1) {
            if budget.should_stop() {
                partial = true;
                break 'groups;
            }
            if size > hash_budget / 2 {
                partial = true;
                continue;
            }
            let mut possible: BTreeMap<String, Vec<Entry>> = BTreeMap::new();
            for entry in candidates {
                if samples >= max_samples
                    || sample_bytes >= sample_bytes_budget
                    || budget.should_stop()
                {
                    partial = true;
                    break 'groups;
                }
                samples += 1;
                sample_bytes = sample_bytes.saturating_add(size.min(SAMPLE_READ_PER_FILE));
                match self.runtime.file_sample_hash(entry.at.clone().into()) {
                    Ok(hash) => possible.entry(hash).or_default().push(entry),
                    Err(_) => partial = true,
                }
            }
            for group in possible.into_values().filter(|group| group.len() > 1) {
                let mut exact: BTreeMap<String, Vec<Entry>> = BTreeMap::new();
                for entry in group {
                    if size > hash_budget.saturating_sub(full_bytes) || budget.should_stop() {
                        partial = true;
                        break;
                    }
                    full_bytes = full_bytes.saturating_add(size);
                    match self.runtime.file_hash(entry.at.clone().into()) {
                        Ok(hash) => exact.entry(hash).or_default().push(entry),
                        Err(_) => partial = true,
                    }
                }
                for (hash, mut matches) in exact.into_iter().filter(|(_, group)| group.len() > 1) {
                    // Canonical order: oldest file first (index 0 = keeper), tie-break by path.
                    matches.sort_by(|a, b| {
                        a.modified_ms
                            .unwrap_or(u64::MAX)
                            .cmp(&b.modified_ms.unwrap_or(u64::MAX))
                            .then_with(|| a.at.path.cmp(&b.at.path))
                    });
                    if duplicates.len() < max_groups {
                        for copy in matches.iter().skip(1) {
                            unique_reclaimable.entry(copy.at.path.clone()).or_insert(copy.bytes);
                        }
                        duplicates.push(matches);
                        duplicate_hashes.push(hash);
                    } else {
                        partial = true;
                    }
                }
            }
            if samples >= max_samples || full_bytes >= hash_budget {
                partial = true;
                break 'groups;
            }
        }
        let reclaimable_bytes = unique_reclaimable.values().copied().fold(0u64, u64::saturating_add);
        Ok(CleanupReport {
            duplicates,
            duplicate_hashes,
            large_files: large,
            partial,
            deep,
            scanned_files,
            reclaimable_bytes,
        })
    }

    /// Authoritative Rust-side verified duplicate deletion.
    ///
    /// Before moving a single duplicate to Trash or deleting permanently:
    /// 1. Refuses any candidate where `target == keeper`, where canonical local paths match, or
    ///    where `keeper` itself is also targeted in this batch (at least one verified copy survives).
    /// 2. Captures strong filesystem identity (`dev`, `ino`, `size`, `mtime_ns`) before and after
    ///    single-pass digest verification of BOTH `keeper` and `target`, and refuses hardlinks
    ///    pointing to the exact same inode as `keeper`.
    /// 3. For local Trash moves, re-verifies BOTH `target` and `keeper` inode identities inside the
    ///    serialized trash mutation lock immediately before moving (`trash_move_verified_file`).
    /// 4. Never silently converts Trash errors/unavailability into permanent deletion.
    pub fn cleanup_delete_verified_duplicates(
        &self,
        candidates: Vec<DuplicateDeleteCandidate>,
        permanent: bool,
    ) -> Result<DuplicateDeleteResult> {
        let mut result = DuplicateDeleteResult::default();
        if candidates.is_empty() {
            return Ok(result);
        }

        // Collect all logical + canonical target identities so no keeper can ever be deleted in the same batch.
        let mut requested_targets: HashSet<(String, String)> = HashSet::with_capacity(candidates.len());
        let mut requested_canonical: HashSet<std::path::PathBuf> = HashSet::with_capacity(candidates.len());
        for cand in &candidates {
            requested_targets.insert((cand.target.place_id.clone(), cand.target.path.clone()));
            if let Some(canon) = self.canonical_spot_path(&cand.target) {
                requested_canonical.insert(canon);
            }
        }

        let mut seen_targets: HashSet<(String, String)> = HashSet::with_capacity(candidates.len());
        // Cache verified keeper (digest + strong local identity) within this batch.
        type KeeperCacheVal = Option<(paranoic_bridge::VerifiedFileDigest, Option<ExpectedLocalIdentity>)>;
        let mut verified_keepers: HashMap<(String, String, u64, String, String), KeeperCacheVal> =
            HashMap::new();

        for cand in candidates {
            let target_key = (cand.target.place_id.clone(), cand.target.path.clone());
            if !seen_targets.insert(target_key.clone()) {
                continue;
            }
            let keeper_key = (cand.keeper.place_id.clone(), cand.keeper.path.clone());

            // Invariant 2.3: target must never equal keeper, and keeper must never be in the deletion set.
            if target_key == keeper_key || requested_targets.contains(&keeper_key) {
                result.skipped_changed.push(cand.target);
                continue;
            }
            let target_canon = self.canonical_spot_path(&cand.target);
            let keeper_canon = self.canonical_spot_path(&cand.keeper);
            if let Some(kc) = &keeper_canon {
                if target_canon.as_ref() == Some(kc) || requested_canonical.contains(kc) {
                    result.skipped_changed.push(cand.target);
                    continue;
                }
            }

            // Step 1: Verify keeper still exists, matches expected size & digest,
            // and pin its strong local filesystem identity across the read pass.
            let cache_key = (
                cand.keeper.place_id.clone(),
                cand.keeper.path.clone(),
                cand.expected_size,
                cand.expected_hash.clone(),
                cand.hash_kind.clone(),
            );
            let keeper_verified = match verified_keepers.entry(cache_key) {
                std::collections::hash_map::Entry::Occupied(e) => e.get().clone(),
                std::collections::hash_map::Entry::Vacant(v) => {
                    let before_id = self.capture_local_identity(&cand.keeper);
                    let verified = self
                        .runtime
                        .verify_file_digest(
                            cand.keeper.clone().into(),
                            cand.expected_size,
                            &cand.expected_hash,
                            &cand.hash_kind,
                        )
                        .ok()
                        .and_then(|digest| {
                            let after_id = self.capture_local_identity(&cand.keeper);
                            if before_id != after_id {
                                return None;
                            }
                            Some((digest, after_id))
                        });
                    v.insert(verified).clone()
                }
            };
            let Some((keeper_digest, keeper_local_id)) = keeper_verified else {
                result.skipped_changed.push(cand.target);
                continue;
            };

            // Step 2: Verify target digest and pin its strong local identity.
            let target_before_id = self.capture_local_identity(&cand.target);
            let Ok(target_digest) = self.runtime.verify_file_digest(
                cand.target.clone().into(),
                cand.expected_size,
                &cand.expected_hash,
                &cand.hash_kind,
            ) else {
                result.skipped_changed.push(cand.target);
                continue;
            };
            let target_after_id = self.capture_local_identity(&cand.target);
            if target_before_id != target_after_id || target_digest.blake3 != keeper_digest.blake3 {
                result.skipped_changed.push(cand.target);
                continue;
            }
            if let (Some(tid), Some(kid)) = (&target_after_id, &keeper_local_id) {
                if tid.same_inode(kid) {
                    result.skipped_changed.push(cand.target);
                    continue;
                }
            }

            // Final check on keeper right before deleting target.
            let keeper_fresh = match &keeper_local_id {
                Some(kid) => self.local_identity_matches(&cand.keeper, kid),
                None => self.runtime.file_metadata_matches(cand.keeper.clone().into(), &keeper_digest),
            };
            if !keeper_fresh {
                result.skipped_changed.push(cand.target);
                continue;
            }

            // Execute removal: Trash (default) or explicit permanent delete.
            if !permanent {
                match self.trash_support(cand.target.place_id.clone()) {
                    TrashSupport::Supported => {
                        let (Some(tid), Some(kid)) = (&target_after_id, &keeper_local_id) else {
                            // Local trash requires stable local identities for both target and keeper.
                            result.skipped_changed.push(cand.target);
                            continue;
                        };
                        match self.trash_move_verified_file(cand.target.clone(), tid, &cand.keeper, kid) {
                            Ok(report) if !report.items.is_empty() && report.failed.is_empty() => {
                                result.trashed.push(cand.target);
                                result.trashed_bytes =
                                    result.trashed_bytes.saturating_add(cand.expected_size);
                            }
                            Ok(report)
                                if report
                                    .failed
                                    .iter()
                                    .any(|f| matches!(f.error, AppError::Changed)) =>
                            {
                                result.skipped_changed.push(cand.target);
                            }
                            _ => result.failed.push(cand.target),
                        }
                    }
                    // Fail-closed: NEVER silently downgrade to permanent delete when permanent == false!
                    TrashSupport::Unsupported | TrashSupport::Unavailable => {
                        result.failed.push(cand.target);
                    }
                }
            } else {
                // Re-verify target & keeper local identities immediately prior to permanent delete.
                if let (Some(tid), Some(kid)) = (&target_after_id, &keeper_local_id) {
                    if !self.local_identity_matches(&cand.target, tid)
                        || !self.local_identity_matches(&cand.keeper, kid)
                    {
                        result.skipped_changed.push(cand.target);
                        continue;
                    }
                }
                match self.delete(cand.target.clone(), false, App::new_request_id()) {
                    Ok(job) => match self.wait_cleanup_job(&job.id) {
                        Ok(()) => {
                            result.deleted_permanently.push(cand.target);
                            result.freed_bytes =
                                result.freed_bytes.saturating_add(cand.expected_size);
                        }
                        Err(_) => result.failed.push(cand.target),
                    },
                    Err(_) => result.failed.push(cand.target),
                }
            }
        }

        Ok(result)
    }

    fn capture_local_identity(&self, spot: &Spot) -> Option<ExpectedLocalIdentity> {
        let raw = self.local_path(spot.clone()).ok()?;
        ExpectedLocalIdentity::capture(std::path::Path::new(&raw))
    }

    fn local_identity_matches(&self, spot: &Spot, expected: &ExpectedLocalIdentity) -> bool {
        let Ok(raw) = self.local_path(spot.clone()) else { return false };
        let Ok(meta) = std::fs::symlink_metadata(raw) else { return false };
        expected.matches(&meta)
    }

    fn canonical_spot_path(&self, spot: &Spot) -> Option<std::path::PathBuf> {
        let raw = self.local_path(spot.clone()).ok()?;
        std::fs::canonicalize(raw).ok()
    }

    fn wait_cleanup_job(&self, id: &str) -> Result<()> {
        let deadline = Instant::now() + Duration::from_secs(30);
        loop {
            match self.job(id.to_owned())?.map(|j| j.phase) {
                Some(JobPhase::Done) => return Ok(()),
                Some(JobPhase::Queued | JobPhase::Running) | None if Instant::now() < deadline => {
                    std::thread::sleep(Duration::from_millis(20));
                }
                _ => return Err(AppError::Unavailable),
            }
        }
    }

    pub(crate) fn find_file(&self, at: &Spot) -> Result<Entry> {
        let parent = at.path.rsplit_once('/').map_or("", |(parent, _)| parent);
        let listing = self.list(Spot { place_id: at.place_id.clone(), path: parent.to_owned() })?;
        listing.entries.into_iter().find(|e| e.kind == EntryKind::File && e.at == *at).ok_or(AppError::Unavailable)
    }
}

