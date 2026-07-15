//! Durable application-state storage.

use std::{fs, io, path::Path};

use chrono::Local;
use serde::{Deserialize, Serialize};
use tempfile::NamedTempFile;

#[derive(Debug, Clone, Serialize, Deserialize, Default, PartialEq, Eq)]
pub struct CleanHistoryEntry {
    pub date: String,
    pub bytes: u64,
    pub categories: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default, PartialEq, Eq)]
pub struct PersistedState {
    #[serde(default)]
    pub lifetime_bytes: u64,
    #[serde(default)]
    pub total_cleans: u64,
    #[serde(default)]
    pub history: Vec<CleanHistoryEntry>,
}

pub fn load_state(path: &Path) -> io::Result<PersistedState> {
    match fs::read(path) {
        Ok(contents) => serde_json::from_slice(&contents)
            .map_err(|error| io::Error::new(io::ErrorKind::InvalidData, error)),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(PersistedState::default()),
        Err(error) => Err(error),
    }
}

/// Writes state to a temporary file in the destination directory and atomically
/// replaces the previous file, preventing partial JSON after a crash.
pub fn save_state(path: &Path, state: &PersistedState) -> io::Result<()> {
    let parent = path
        .parent()
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "state path has no parent"))?;
    fs::create_dir_all(parent)?;

    let mut temporary = NamedTempFile::new_in(parent)?;
    serde_json::to_writer_pretty(temporary.as_file_mut(), state).map_err(io::Error::other)?;
    temporary.as_file_mut().sync_all()?;
    temporary.persist(path).map_err(|error| error.error)?;
    Ok(())
}

pub fn today_iso() -> String {
    Local::now().format("%Y-%m-%d").to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn state_round_trips_atomically() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let path = directory.path().join("nested/state.json");
        let expected = PersistedState {
            lifetime_bytes: 42,
            total_cleans: 1,
            history: vec![CleanHistoryEntry {
                date: "2026-07-15".into(),
                bytes: 42,
                categories: vec!["Caches".into()],
            }],
        };

        save_state(&path, &expected).expect("save state");
        assert_eq!(load_state(&path).expect("load state"), expected);
    }

    #[test]
    fn missing_state_uses_defaults() {
        let directory = tempfile::tempdir().expect("temporary directory");
        assert_eq!(
            load_state(&directory.path().join("missing.json")).expect("load missing state"),
            PersistedState::default()
        );
    }
}
