//! Saved places (folder grants). Stored as JSON in the state folder; sealing with the platform key comes with
//! the platform hosts.

use crate::{store, AppError, Result};
use paranoic_bridge::NativeGrant;
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

#[derive(Serialize, Deserialize)]
struct Saved { id: String, reference: String, #[serde(default, skip_serializing_if = "Option::is_none")] name: Option<String> }

pub(crate) struct Places { file: PathBuf, lock: Mutex<()> }

impl Places {
    pub(crate) fn open(state: &Path) -> Result<Self> {
        Ok(Self { file: state.join("places.json"), lock: Mutex::new(()) })
    }

    fn read(&self) -> Result<Vec<Saved>> {
        let Some(text) = store::read(&self.file)? else { return Ok(Vec::new()) };
        serde_json::from_str(&text).map_err(|_| AppError::Unavailable)
    }

    pub(crate) fn saved(&self) -> Result<Vec<NativeGrant>> {
        Ok(self.read()?.into_iter().map(|s| NativeGrant { id: s.id, reference: s.reference }).collect())
    }

    /// The name the owner or the platform gave a place, by its ID.
    pub(crate) fn names(&self) -> std::collections::HashMap<String, String> {
        self.read().unwrap_or_default().into_iter().filter_map(|s| s.name.map(|n| (s.id, n))).collect()
    }

    pub(crate) fn set_name(&self, id: &str, name: String) -> Result<()> {
        let _guard = self.lock.lock().map_err(|_| AppError::Unavailable)?;
        let mut saved = self.read()?;
        for s in saved.iter_mut().filter(|s| s.id == id) { s.name = Some(name.clone()); }
        let text = serde_json::to_string(&saved).map_err(|_| AppError::Unavailable)?;
        store::write(&self.file, &text)
    }

    /// A grant for a picked folder: the saved one when it is already known, otherwise a new ID.
    pub(crate) fn grant_for(&self, path: &str) -> Result<NativeGrant> {
        if path.is_empty() || !Path::new(path).is_absolute() { return Err(AppError::Invalid); }
        let known = self.saved()?.into_iter().find(|g| g.reference == path);
        Ok(known.unwrap_or_else(|| NativeGrant { id: uuid::Uuid::new_v4().to_string(), reference: path.to_owned() }))
    }

    /// A grant for a SAF tree URI (`saf:content://...`): reuses existing ID when already known.
    pub(crate) fn grant_for_saf(&self, tree_uri: &str) -> Result<NativeGrant> {
        if tree_uri.is_empty() { return Err(AppError::Invalid); }
        let reference = format!("{}{tree_uri}", paranoic_bridge::saf::SAF_PREFIX);
        let known = self.saved()?.into_iter().find(|g| g.reference == reference);
        Ok(known.unwrap_or_else(|| NativeGrant { id: uuid::Uuid::new_v4().to_string(), reference }))
    }

    pub(crate) fn save(&self, grants: Vec<NativeGrant>) -> Result<()> {
        let names = self.names();
        let _guard = self.lock.lock().map_err(|_| AppError::Unavailable)?;
        let saved: Vec<Saved> = grants.into_iter().map(|g| Saved { name: names.get(&g.id).cloned(), id: g.id, reference: g.reference }).collect();
        let text = serde_json::to_string(&saved).map_err(|_| AppError::Unavailable)?;
        store::write(&self.file, &text)
    }
}
