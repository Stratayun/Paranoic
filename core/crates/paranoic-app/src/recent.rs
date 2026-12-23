use crate::{search::VAULT_MARKERS, App, Entry, Result, Spot};

impl App {
    fn active_place_ids(&self) -> std::collections::HashSet<String> {
        self.runtime
            .spaces()
            .unwrap_or_default()
            .into_iter()
            .map(|s| s.id)
            .collect()
    }

    /// Resolve saved locations against the current place. Missing files and disconnected places are omitted.
    pub fn recent_files(&self) -> Result<Vec<Entry>> {
        if !self.settings.history_enabled()? { return Ok(Vec::new()); }
        let active = self.active_place_ids();
        Ok(self
            .private
            .recent()?
            .iter()
            .filter(|at| active.contains(&at.place_id))
            .filter_map(|at| self.recent_entry(at))
            .collect())
    }

    pub fn remember_file(&self, at: Spot) -> Result<()> {
        if self.settings.history_enabled()? && self.recent_entry(&at).is_some() { self.private.remember(at)?; }
        Ok(())
    }

    pub fn clear_recent_files(&self) -> Result<()> { self.private.clear_recent() }

    // ------------------------------------------------------------------ labels

    /// The owner's labels of a file ("Избранное" is one of them), sealed with the device key.
    pub fn file_labels(&self, at: Spot) -> Result<Vec<String>> { self.private.labels(&at) }

    /// Replaces a file's labels; an empty list removes them.
    pub fn set_file_labels(&self, at: Spot, labels: Vec<String>) -> Result<()> { self.private.set_labels(&at, labels) }

    /// Files with `label` that still exist.
    pub fn labelled_files(&self, label: String) -> Result<Vec<Entry>> {
        let active = self.active_place_ids();
        Ok(self
            .private
            .labelled(&label)?
            .iter()
            .filter(|at| active.contains(&at.place_id))
            .filter_map(|at| self.find_file(at).ok())
            .collect())
    }

    /// Every label in use with the number of files carrying it.
    pub fn all_labels(&self) -> Result<Vec<(String, u32)>> { self.private.all_labels() }

    fn recent_entry(&self, at: &Spot) -> Option<Entry> {
        if at.path.split('/').any(|part| part.starts_with('.')) { return None; }
        let entry = self.find_file(at).ok()?;
        let mut parent = at.path.rsplit_once('/').map_or("", |(parent, _)| parent);
        if VAULT_MARKERS.contains(&entry.name.as_str()) { return None; }
        loop {
            let listing = self.list(Spot { place_id: at.place_id.clone(), path: parent.to_owned() }).ok()?;
            if listing.entries.iter().any(|e| VAULT_MARKERS.contains(&e.name.as_str())) { return None; }
            if parent.is_empty() { break; }
            parent = parent.rsplit_once('/').map_or("", |(next, _)| next);
        }
        Some(entry)
    }
}
