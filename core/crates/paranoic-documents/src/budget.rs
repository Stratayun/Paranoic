//! Unified process-wide memory budget for heavy document operations:
//! coordinates concurrent PDF rendering, Office parsing, Archive inspection, Image decoding,
//! and Metadata processing so overlapping operations never OOM-crash the app on mobile devices.

use std::sync::{Condvar, Mutex, OnceLock};
use std::time::{Duration, Instant};

use crate::{CoreError, ErrorCode, Result};

/// Categories of heavy document work governed by [`DocumentResourceBudget`].
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DocumentOpKind {
    Pdf,
    Office,
    Archive,
    Image,
    Metadata,
}

const DEFAULT_BUDGET_BYTES: u64 = if cfg!(target_os = "android") {
    256 << 20
} else {
    512 << 20
};

const ACQUIRE_WAIT: Duration = Duration::from_secs(5);

struct BudgetState {
    limit_bytes: u64,
    used_bytes: u64,
    active_ops: usize,
}

pub struct DocumentResourceBudget {
    state: Mutex<BudgetState>,
    changed: Condvar,
}

impl DocumentResourceBudget {
    fn new(limit_bytes: u64) -> Self {
        Self {
            state: Mutex::new(BudgetState {
                limit_bytes,
                used_bytes: 0,
                active_ops: 0,
            }),
            changed: Condvar::new(),
        }
    }

    /// Creates a budget with an explicit byte limit (useful for isolated tests).
    pub fn with_limit(limit_bytes: u64) -> Self {
        Self::new(limit_bytes.max(16 << 20))
    }

    /// Global process-wide budget manager shared across all document pipelines.
    /// Auto-calibrates on Linux/Android from `/proc/meminfo` (`MemTotal`).
    pub fn global() -> &'static Self {
        static GLOBAL: OnceLock<DocumentResourceBudget> = OnceLock::new();
        GLOBAL.get_or_init(|| Self::new(detect_host_budget_bytes()))
    }

    /// Calibrates the total heavy-operation memory ceiling from host RAM (MiB):
    /// - <= 4 GiB RAM -> 128 MiB
    /// - <= 8 GiB RAM -> 256 MiB
    /// - > 8 GiB RAM  -> 512 MiB
    pub fn configure_for_ram_mib(&self, total_ram_mib: u64) {
        self.set_limit_bytes(ram_ceiling_bytes(total_ram_mib));
    }

    /// Sets an explicit ceiling in bytes (used by host calibration and tests).
    pub fn set_limit_bytes(&self, limit_bytes: u64) {
        if let Ok(mut guard) = self.state.lock() {
            guard.limit_bytes = limit_bytes.max(16 << 20);
            self.changed.notify_all();
        }
    }

    /// Current snapshot `(used_bytes, limit_bytes, active_ops)` for diagnostics and tests.
    pub fn snapshot(&self) -> (u64, u64, usize) {
        self.state
            .lock()
            .map(|g| (g.used_bytes, g.limit_bytes, g.active_ops))
            .unwrap_or((0, DEFAULT_BUDGET_BYTES, 0))
    }

    /// Reserves `bytes` for a heavy operation of `kind`, waiting up to 5 seconds if another
    /// heavy operation is momentarily finishing. Rejects immediately if `bytes > limit_bytes`
    /// or returns `ErrorCode::Busy` if the combined budget stays exhausted.
    pub fn acquire(&'static self, kind: DocumentOpKind, bytes: u64) -> Result<BudgetLease> {
        self.acquire_timeout(kind, bytes, ACQUIRE_WAIT)
    }

    /// Like [`Self::acquire`], with a caller-specified wait duration.
    pub fn acquire_timeout(&'static self, kind: DocumentOpKind, bytes: u64, wait: Duration) -> Result<BudgetLease> {
        let need = bytes.max(1 << 20);
        let deadline = Instant::now() + wait;
        let mut guard = self
            .state
            .lock()
            .map_err(|_| CoreError::new(ErrorCode::Internal, "document budget lock poisoned"))?;
        loop {
            if need > guard.limit_bytes {
                return Err(CoreError::new(
                    ErrorCode::LimitExceeded,
                    format!("{kind:?} operation exceeds device memory budget"),
                ));
            }
            if guard.used_bytes.saturating_add(need) <= guard.limit_bytes {
                guard.used_bytes = guard.used_bytes.saturating_add(need);
                guard.active_ops = guard.active_ops.saturating_add(1);
                return Ok(BudgetLease {
                    budget: self,
                    bytes: need,
                });
            }
            let now = Instant::now();
            if now >= deadline {
                return Err(CoreError::new(
                    ErrorCode::Busy,
                    "device memory budget busy with other heavy document operations",
                ));
            }
            guard = self
                .changed
                .wait_timeout(guard, deadline - now)
                .map_err(|_| CoreError::new(ErrorCode::Internal, "document budget wait failed"))?
                .0;
        }
    }
}

/// Maps total host RAM (MiB) to the conservative heavy-document budget ceiling.
pub fn ram_ceiling_bytes(total_ram_mib: u64) -> u64 {
    if total_ram_mib <= 4096 {
        128 << 20
    } else if total_ram_mib <= 8192 {
        256 << 20
    } else {
        512 << 20
    }
}

fn detect_host_budget_bytes() -> u64 {
    #[cfg(any(target_os = "linux", target_os = "android"))]
    {
        if let Ok(text) = std::fs::read_to_string("/proc/meminfo") {
            for line in text.lines() {
                if let Some(rest) = line.strip_prefix("MemTotal:") {
                    if let Some(kb) = rest
                        .split_whitespace()
                        .next()
                        .and_then(|v| v.parse::<u64>().ok())
                    {
                        return ram_ceiling_bytes(kb / 1024);
                    }
                }
            }
        }
    }
    DEFAULT_BUDGET_BYTES
}

/// RAII lease releasing reserved heavy-operation memory back to [`DocumentResourceBudget`].
pub struct BudgetLease {
    budget: &'static DocumentResourceBudget,
    bytes: u64,
}

impl Drop for BudgetLease {
    fn drop(&mut self) {
        if let Ok(mut guard) = self.budget.state.lock() {
            guard.used_bytes = guard.used_bytes.saturating_sub(self.bytes);
            guard.active_ops = guard.active_ops.saturating_sub(1);
            self.budget.changed.notify_all();
        }
    }
}
