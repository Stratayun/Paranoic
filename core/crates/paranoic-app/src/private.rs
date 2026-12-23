//! Private metadata that names files — recent files and file labels — sealed with the device key when the
//! platform has one (as the journal). Never in settings.json, never in plain text where a key exists.

use crate::{store, AppError, Result, Spot};
use paranoic_bridge::RecordSealer;
use serde_json::{Map, Value};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

const SEALED: &[u8] = b"PPS1";
const PLAIN: &[u8] = b"PPJ1";
const RECENT_LIMIT: usize = 30;
const LABELLED_LIMIT: usize = 20_000;
const LABELS_PER_FILE: usize = 16;
const LABEL_LEN: usize = 40;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum PrivateOpenError {
    DeviceKeyUnavailable,
    Corrupt,
}

pub(crate) struct Private {
    file: PathBuf,
    sealer: Arc<dyn RecordSealer>,
    values: Mutex<Map<String, Value>>,
    load_error: Option<PrivateOpenError>,
}

fn key(at: &Spot) -> String { format!("{}\u{0}{}", at.place_id, at.path) }
fn spot(key: &str) -> Option<Spot> { key.split_once('\u{0}').map(|(p, path)| Spot { place_id: p.to_owned(), path: path.to_owned() }) }

pub(crate) fn classify_sealer_failure(sealer: &dyn RecordSealer, err_code: u32) -> PrivateOpenError {
    if !sealer.available() || err_code == 2 || err_code == 3 {
        return PrivateOpenError::DeviceKeyUnavailable;
    }
    let probe = sealer.seal(b"pfm-lock-probe".to_vec());
    if probe.error != 0 {
        return PrivateOpenError::DeviceKeyUnavailable;
    }
    let reopened = sealer.open(probe.data);
    if reopened.error != 0 {
        return PrivateOpenError::DeviceKeyUnavailable;
    }
    PrivateOpenError::Corrupt
}

impl Private {
    pub(crate) fn open(state: &Path, sealer: Arc<dyn RecordSealer>) -> Result<Self> {
        let file = state.join("private.bin");
        let bytes = store::read_bytes(&file)?;
        let Some(bytes) = bytes else {
            return Ok(Self { file, sealer, values: Mutex::new(Map::new()), load_error: None });
        };
        if bytes.is_empty() {
            return Ok(Self { file, sealer, values: Mutex::new(Map::new()), load_error: Some(PrivateOpenError::Corrupt) });
        }
        let text = if let Some(body) = bytes.strip_prefix(SEALED) {
            let opened = sealer.open(body.to_vec());
            if opened.error == 0 {
                opened.data
            } else {
                let err = classify_sealer_failure(sealer.as_ref(), opened.error);
                return Ok(Self { file, sealer, values: Mutex::new(Map::new()), load_error: Some(err) });
            }
        } else if let Some(body) = bytes.strip_prefix(PLAIN) {
            if sealer.established() {
                return Ok(Self { file, sealer, values: Mutex::new(Map::new()), load_error: Some(PrivateOpenError::Corrupt) });
            }
            body.to_vec()
        } else {
            return Ok(Self { file, sealer, values: Mutex::new(Map::new()), load_error: Some(PrivateOpenError::Corrupt) });
        };
        match serde_json::from_slice::<Value>(&text) {
            Ok(Value::Object(m)) => Ok(Self { file, sealer, values: Mutex::new(m), load_error: None }),
            _ => Ok(Self { file, sealer, values: Mutex::new(Map::new()), load_error: Some(PrivateOpenError::Corrupt) }),
        }
    }

    pub(crate) fn load_error(&self) -> Option<PrivateOpenError> { self.load_error }

    fn update<T>(&self, change: impl FnOnce(&mut Map<String, Value>) -> Result<T>) -> Result<T> {
        if let Some(err) = self.load_error {
            return Err(match err {
                PrivateOpenError::DeviceKeyUnavailable => AppError::DeviceKey,
                PrivateOpenError::Corrupt => AppError::Damaged,
            });
        }
        let mut current = self.values.lock().map_err(|_| AppError::Unavailable)?;
        let mut next = current.clone();
        let result = change(&mut next)?;
        let json = serde_json::to_vec(&next).map_err(|_| AppError::Unavailable)?;
        let bytes = if self.sealer.available() || self.sealer.established() {
            if !self.sealer.available() {
                return Err(AppError::DeviceKey);
            }
            let sealed = self.sealer.seal(json);
            if sealed.error != 0 { return Err(AppError::DeviceKey); }
            [SEALED, &sealed.data].concat()
        } else { [PLAIN, &json].concat() };
        store::write_bytes(&self.file, &bytes)?;
        *current = next;
        Ok(result)
    }

    fn get(&self, name: &str) -> Result<Value> {
        Ok(self.values.lock().map_err(|_| AppError::Unavailable)?.get(name).cloned().unwrap_or(Value::Null))
    }

    // ------------------------------------------------------------------ legacy app_lock migration

    /// Returns any legacy `"app_lock"` record still sitting in `private.bin` (before migration to `app-lock.bin`).
    pub(crate) fn legacy_app_lock(&self) -> Option<Value> {
        if self.load_error.is_some() { return None; }
        self.values.lock().ok()?.get("app_lock").filter(|v| !v.is_null()).cloned()
    }

    /// Removes the migrated legacy `"app_lock"` field from `private.bin` once safely stored in `app-lock.bin`.
    pub(crate) fn clear_legacy_app_lock(&self) -> Result<()> {
        self.update(|values| {
            values.remove("app_lock");
            Ok(())
        })
    }

    // ------------------------------------------------------------------ recent files

    pub(crate) fn recent(&self) -> Result<Vec<Spot>> { Ok(serde_json::from_value(self.get("recent")?).unwrap_or_default()) }

    pub(crate) fn remember(&self, at: Spot) -> Result<()> {
        self.update(|values| {
            let mut list: Vec<Spot> = values.get("recent").and_then(|v| serde_json::from_value(v.clone()).ok()).unwrap_or_default();
            list.retain(|entry| *entry != at);
            list.insert(0, at);
            list.truncate(RECENT_LIMIT);
            values.insert("recent".into(), serde_json::to_value(list).map_err(|_| AppError::Unavailable)?);
            Ok(())
        })
    }

    pub(crate) fn clear_recent(&self) -> Result<()> { self.update(|values| { values.remove("recent"); Ok(()) }) }

    /// Moves recent files left in settings.json by an earlier version here (once).
    pub(crate) fn adopt_recent(&self, list: Vec<Spot>) -> Result<()> {
        if list.is_empty() { return Ok(()); }
        self.update(|values| {
            if !values.contains_key("recent") { values.insert("recent".into(), serde_json::to_value(list).map_err(|_| AppError::Unavailable)?); }
            Ok(())
        })
    }

    // ------------------------------------------------------------------ labels

    fn labels_map(values: &Map<String, Value>) -> BTreeMap<String, Vec<String>> {
        values.get("labels").and_then(|v| serde_json::from_value(v.clone()).ok()).unwrap_or_default()
    }

    pub(crate) fn labels(&self, at: &Spot) -> Result<Vec<String>> {
        let values = self.values.lock().map_err(|_| AppError::Unavailable)?;
        Ok(Self::labels_map(&values).remove(&key(at)).unwrap_or_default())
    }

    /// Replaces a file's labels (empty removes them).
    pub(crate) fn set_labels(&self, at: &Spot, labels: Vec<String>) -> Result<()> {
        let mut clean: Vec<String> = Vec::new();
        for l in labels {
            let l = l.trim().to_owned();
            if l.is_empty() || l.chars().count() > LABEL_LEN || l.contains('\u{0}') { return Err(AppError::Invalid); }
            if !clean.contains(&l) { clean.push(l); }
        }
        if clean.len() > LABELS_PER_FILE { return Err(AppError::Limit); }
        self.update(|values| {
            let mut map = Self::labels_map(values);
            if clean.is_empty() { map.remove(&key(at)); } else {
                if !map.contains_key(&key(at)) && map.len() >= LABELLED_LIMIT { return Err(AppError::Limit); }
                map.insert(key(at), clean);
            }
            values.insert("labels".into(), serde_json::to_value(map).map_err(|_| AppError::Unavailable)?);
            Ok(())
        })
    }

    /// Files carrying `label`, and every label with its count.
    pub(crate) fn labelled(&self, label: &str) -> Result<Vec<Spot>> {
        let values = self.values.lock().map_err(|_| AppError::Unavailable)?;
        Ok(Self::labels_map(&values).into_iter().filter(|(_, l)| l.iter().any(|x| x == label)).filter_map(|(k, _)| spot(&k)).collect())
    }

    pub(crate) fn all_labels(&self) -> Result<Vec<(String, u32)>> {
        let values = self.values.lock().map_err(|_| AppError::Unavailable)?;
        let mut counts: BTreeMap<String, u32> = BTreeMap::new();
        for labels in Self::labels_map(&values).into_values() { for l in labels { *counts.entry(l).or_default() += 1; } }
        Ok(counts.into_iter().collect())
    }

    /// Follows a rename or move made in the app: labels stay with the file.
    pub(crate) fn moved(&self, from: &Spot, to: &Spot) -> Result<()> {
        let has = { let v = self.values.lock().map_err(|_| AppError::Unavailable)?; Self::labels_map(&v).contains_key(&key(from)) };
        if !has { return Ok(()); }
        self.update(|values| {
            let mut map = Self::labels_map(values);
            if let Some(l) = map.remove(&key(from)) { map.insert(key(to), l); }
            values.insert("labels".into(), serde_json::to_value(map).map_err(|_| AppError::Unavailable)?);
            Ok(())
        })
    }

    /// Erases traces of a deleted file (or an entire deleted folder subtree when `recursive`)
    /// from both recent files and file labels without touching `private.bin` if nothing matched.
    pub(crate) fn forget(&self, at: &Spot, recursive: bool) -> Result<()> {
        self.forget_many(&[(at.clone(), recursive)])
    }

    /// Batch variant of `forget`: writes `private.bin` at most once for an entire batch of removed spots.
    pub(crate) fn forget_many(&self, targets: &[(Spot, bool)]) -> Result<()> {
        if targets.is_empty() {
            return Ok(());
        }
        let specs: Vec<(&Spot, Option<String>, String, Option<String>)> = targets
            .iter()
            .map(|(at, recursive)| {
                let prefix = if *recursive && !at.path.is_empty() {
                    Some(format!("{}/", at.path))
                } else {
                    None
                };
                let exact_key = key(at);
                let key_prefix = prefix.as_ref().map(|p| format!("{}\u{0}{p}", at.place_id));
                (at, prefix, exact_key, key_prefix)
            })
            .collect();
        let matches_spot = |s: &Spot| {
            specs.iter().any(|(at, prefix, _, _)| {
                s.place_id == at.place_id
                    && (s.path == at.path || prefix.as_deref().is_some_and(|p| s.path.starts_with(p)))
            })
        };
        let matches_key = |k: &str| {
            specs.iter().any(|(_, _, exact_key, key_prefix)| {
                k == exact_key || key_prefix.as_deref().is_some_and(|p| k.starts_with(p))
            })
        };
        let has_any = {
            let v = self.values.lock().map_err(|_| AppError::Unavailable)?;
            let in_recent = v
                .get("recent")
                .and_then(|r| serde_json::from_value::<Vec<Spot>>(r.clone()).ok())
                .is_some_and(|list| list.iter().any(&matches_spot));
            let in_labels = Self::labels_map(&v).keys().any(|k| matches_key(k));
            in_recent || in_labels
        };
        if !has_any {
            return Ok(());
        }
        self.update(|values| {
            if let Some(mut list) = values.get("recent").and_then(|r| serde_json::from_value::<Vec<Spot>>(r.clone()).ok()) {
                let before = list.len();
                list.retain(|entry| !matches_spot(entry));
                if list.len() != before {
                    values.insert("recent".into(), serde_json::to_value(list).map_err(|_| AppError::Unavailable)?);
                }
            }
            let mut map = Self::labels_map(values);
            let before = map.len();
            map.retain(|k, _| !matches_key(k));
            if map.len() != before {
                values.insert("labels".into(), serde_json::to_value(map).map_err(|_| AppError::Unavailable)?);
            }
            Ok(())
        })
    }
}
