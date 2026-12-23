//! Interface preferences: theme, text size, sorting and the like. No secrets live here.

use crate::{store, AppError, Result, Spot};
use serde_json::{Map, Value};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// At most this many keys and this many bytes per value: settings are small by design.
const MAX_KEYS: usize = 256;
const MAX_VALUE: usize = 16 * 1024;
const RECENT: &str = "recentFiles";

fn history_enabled(values: &Map<String, Value>) -> bool {
    values.get("prefs").and_then(|prefs| prefs.get("home.history")).and_then(Value::as_bool).unwrap_or(true)
}
fn recent(values: &Map<String, Value>) -> Vec<Spot> {
    values.get(RECENT).and_then(|settings| serde_json::from_value(settings.clone()).ok()).unwrap_or_default()
}

pub(crate) struct Settings { file: PathBuf, values: Mutex<Map<String, Value>> }

impl Settings {
    pub(crate) fn open(state: &Path) -> Result<Self> {
        let file = state.join("settings.json");
        // Unreadable settings start from defaults instead of stopping the app.
        let values = store::read(&file)?
            .and_then(|text| serde_json::from_str::<Value>(&text).ok())
            .and_then(|value| if let Value::Object(map) = value { Some(map) } else { None })
            .unwrap_or_default();
        Ok(Self { file, values: Mutex::new(values) })
    }

    pub(crate) fn read(&self) -> Result<String> {
        let values = self.values.lock().map_err(|_| AppError::Unavailable)?;
        serde_json::to_string(&*values).map_err(|_| AppError::Unavailable)
    }

    pub(crate) fn history_enabled(&self) -> Result<bool> {
        let values = self.values.lock().map_err(|_| AppError::Unavailable)?;
        Ok(history_enabled(&values))
    }

    /// Recent files an earlier version kept here, removed from this file (they now live sealed in `private`).
    pub(crate) fn take_recent(&self) -> Result<Vec<Spot>> {
        let list = { let values = self.values.lock().map_err(|_| AppError::Unavailable)?; recent(&values) };
        self.update(|values| Ok(values.remove(RECENT).is_some()))?;
        Ok(list)
    }

    fn update(&self, change: impl FnOnce(&mut Map<String, Value>) -> Result<bool>) -> Result<()> {
        let mut current = self.values.lock().map_err(|_| AppError::Unavailable)?;
        let mut next = current.clone();
        if !change(&mut next)? { return Ok(()); }
        let text = serde_json::to_string(&next).map_err(|_| AppError::Unavailable)?;
        store::write(&self.file, &text)?;
        *current = next;
        Ok(())
    }

    pub(crate) fn set(&self, key: &str, json_value: &str) -> Result<()> {
        if key.is_empty() || key == RECENT || key.len() > 64 || json_value.len() > MAX_VALUE { return Err(AppError::Invalid); }
        let value: Value = serde_json::from_str(json_value).map_err(|_| AppError::Invalid)?;
        self.update(|values| {
            let limit = if values.contains_key(RECENT) { MAX_KEYS } else { MAX_KEYS - 1 };
            if !values.contains_key(key) && values.len() >= limit {
                return Err(AppError::Limit);
            }
            values.insert(key.to_owned(), value);
            Ok(true)
        })
    }
}
