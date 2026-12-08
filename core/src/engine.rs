//! The app-facing engine: one scan or clean at a time, a short-lived scan
//! cache that clean works from, and durable lifetime stats.
//!
//! Ported from the Tauri app's `commands.rs`; the FFI layer (`ffi.rs`) is a
//! thin JSON wrapper over these methods.

use std::{
    collections::HashSet,
    path::{Path, PathBuf},
    sync::{
        Mutex, MutexGuard,
        atomic::{AtomicBool, Ordering},
    },
    time::{Duration, Instant},
};

use serde::Serialize;

use crate::cleaner::{
    self, CleanOptions, CleanProgress, CleanReport, ScanHooks, apply_clean_with_progress,
};
use crate::persist::{self, CleanHistoryEntry, PersistedState};
use crate::walker::{PROGRESS_INTERVAL, ScanProgress};

/// A scan older than this must be redone before cleaning.
pub const SCAN_TTL: Duration = Duration::from_secs(10 * 60);
/// Oldest history entries are dropped past this many.
pub const MAX_HISTORY_ENTRIES: usize = 1_000;

pub const CANCELLED: &str = "cancelled";
const BUSY: &str = "another scan or clean is already running";
const NOT_INITIALISED: &str = "the cleaner is not initialised";

struct CachedScan {
    report: CleanReport,
    created_at: Instant,
}

struct PersistStore {
    state: PersistedState,
    path: PathBuf,
}

/// Result of a clean, as the header documents.
#[derive(Debug, Clone, Serialize)]
pub struct CleanResponse {
    pub report: CleanReport,
    pub lifetime_bytes: u64,
    pub total_cleans: u64,
    pub history: Vec<CleanHistoryEntry>,
    pub persistence_warning: Option<String>,
}

#[derive(Default)]
pub struct Engine {
    scan: Mutex<Option<CachedScan>>,
    operation_active: AtomicBool,
    cancel: AtomicBool,
    persist: Mutex<Option<PersistStore>>,
}

struct OperationGuard<'a>(&'a AtomicBool);

impl Drop for OperationGuard<'_> {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Release);
    }
}

/// Locks a mutex, recovering the data if a panic poisoned it: every value
/// guarded here stays valid even if an operation panicked halfway.
fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

impl Engine {
    pub const fn new() -> Self {
        Self {
            scan: Mutex::new(None),
            operation_active: AtomicBool::new(false),
            cancel: AtomicBool::new(false),
            persist: Mutex::new(None),
        }
    }

    /// Loads state.json from `state_dir`, creating the directory. If there is
    /// no state yet, migrates the legacy `~/.config/spacey/state.json`.
    pub fn init(&self, state_dir: &Path) -> Result<(), String> {
        std::fs::create_dir_all(state_dir)
            .map_err(|error| format!("could not create {}: {error}", state_dir.display()))?;
        let legacy = dirs::home_dir().map(|home| home.join(".config/spacey/state.json"));
        let store = load_store(state_dir.join("state.json"), legacy.as_deref());
        *lock(&self.persist) = Some(store);
        Ok(())
    }

    pub fn state(&self) -> Result<PersistedState, String> {
        lock(&self.persist)
            .as_ref()
            .map(|store| store.state.clone())
            .ok_or_else(|| NOT_INITIALISED.to_string())
    }

    /// Dry-run scan; the result is cached for [`Engine::clean`].
    pub fn scan(
        &self,
        progress: Option<&(dyn Fn(&ScanProgress) + Sync)>,
    ) -> Result<CleanReport, String> {
        let _operation = self.begin_operation()?;
        self.cancel.store(false, Ordering::Release);
        *lock(&self.scan) = None;

        let report = cleaner::scan(
            CleanOptions { dry_run: true },
            ScanHooks {
                cancel: Some(&self.cancel),
                progress,
            },
        )
        .map_err(|_| CANCELLED.to_string())?;

        let mut cached = lock(&self.scan);
        // A cancel that lands after the walk finished still wins.
        if self.cancel.load(Ordering::Acquire) {
            *cached = None;
            return Err(CANCELLED.to_string());
        }
        *cached = Some(CachedScan {
            report: report.clone(),
            created_at: Instant::now(),
        });
        Ok(report)
    }

    /// Stops a running scan and drops the cached one. Safe at any time.
    pub fn cancel(&self) {
        self.cancel.store(true, Ordering::Release);
        *lock(&self.scan) = None;
    }

    /// Deletes the cached scan's items except `exclusions` (each excludes
    /// itself and everything under it), then records and saves the stats.
    pub fn clean(
        &self,
        exclusions: Vec<String>,
        mut progress: impl FnMut(&CleanProgress),
    ) -> Result<CleanResponse, String> {
        let _operation = self.begin_operation()?;
        if lock(&self.persist).is_none() {
            return Err(NOT_INITIALISED.to_string());
        }
        let cached = lock(&self.scan)
            .take()
            .ok_or_else(|| "no active scan; run a fresh scan first".to_string())?;
        if cached.created_at.elapsed() > SCAN_TTL {
            return Err("the scan expired; run a fresh scan before cleaning".to_string());
        }

        let exclusions: HashSet<String> = exclusions
            .into_iter()
            .map(|path| normalise_exclusion(&path))
            .collect();
        let mut last_emit: Option<Instant> = None;
        let report = apply_clean_with_progress(&cached.report, &exclusions, |event| {
            let is_last = event.done == event.total;
            let due = last_emit.is_none_or(|last| last.elapsed() >= PROGRESS_INTERVAL);
            if is_last || due {
                last_emit = Some(Instant::now());
                progress(&event);
            }
        });

        let mut persist = lock(&self.persist);
        let store = persist
            .as_mut()
            .ok_or_else(|| NOT_INITIALISED.to_string())?;
        record_clean(&mut store.state, &report, persist::today_iso());
        let persistence_warning = persist::save_state(&store.path, &store.state)
            .err()
            .map(|error| format!("stats could not be saved: {error}"));

        Ok(CleanResponse {
            lifetime_bytes: store.state.lifetime_bytes,
            total_cleans: store.state.total_cleans,
            history: store.state.history.clone(),
            persistence_warning,
            report,
        })
    }

    fn begin_operation(&self) -> Result<OperationGuard<'_>, String> {
        self.operation_active
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .map(|_| OperationGuard(&self.operation_active))
            .map_err(|_| BUSY.to_string())
    }

    #[cfg(test)]
    fn cache_scan(&self, report: CleanReport, age: Duration) {
        *lock(&self.scan) = Some(CachedScan {
            report,
            created_at: Instant::now().checked_sub(age).unwrap_or_else(Instant::now),
        });
    }
}

fn normalise_exclusion(path: &str) -> String {
    let trimmed = path.trim_end_matches('/');
    if trimmed.is_empty() {
        path.to_string()
    } else {
        trimmed.to_string()
    }
}

fn load_store(path: PathBuf, legacy: Option<&Path>) -> PersistStore {
    let state = if path.exists() {
        persist::load_state(&path)
    } else {
        match legacy.filter(|legacy| legacy.exists()) {
            Some(legacy) => persist::load_state(legacy).and_then(|state| {
                persist::save_state(&path, &state)?;
                Ok(state)
            }),
            None => Ok(PersistedState::default()),
        }
    }
    .unwrap_or_else(|error| {
        eprintln!("spacey: failed to load {}: {error}", path.display());
        PersistedState::default()
    });
    PersistStore { state, path }
}

fn record_clean(state: &mut PersistedState, report: &CleanReport, date: String) {
    if report.items_removed == 0 {
        return;
    }
    state.lifetime_bytes = state.lifetime_bytes.saturating_add(report.freed_bytes);
    state.total_cleans = state.total_cleans.saturating_add(1);
    state.history.push(CleanHistoryEntry {
        date,
        bytes: report.freed_bytes,
        categories: report
            .categories
            .iter()
            .map(|category| category.name.clone())
            .collect(),
    });
    if state.history.len() > MAX_HISTORY_ENTRIES {
        let excess = state.history.len() - MAX_HISTORY_ENTRIES;
        state.history.drain(..excess);
    }
}

#[cfg(test)]
mod tests {
    use std::fs;

    use super::*;
    use crate::cleaner::{CleanCategoryReport, CleanItem};

    fn report_for(paths: &[&Path]) -> CleanReport {
        let items: Vec<CleanItem> = paths
            .iter()
            .map(|path| CleanItem {
                path: path.to_string_lossy().into_owned(),
                bytes: 5,
            })
            .collect();
        CleanReport {
            dry_run: true,
            freed_bytes: 5 * items.len() as u64,
            items_removed: items.len(),
            categories: vec![CleanCategoryReport {
                name: "Test".into(),
                bytes: 5 * items.len() as u64,
                item_count: items.len(),
                items,
            }],
            warnings: Vec::new(),
        }
    }

    fn engine_in(dir: &Path) -> Engine {
        let engine = Engine::new();
        let store = load_store(dir.join("state/state.json"), None);
        *lock(&engine.persist) = Some(store);
        engine
    }

    #[test]
    fn uninitialised_engine_reports_error() {
        let engine = Engine::new();
        assert_eq!(engine.state().unwrap_err(), NOT_INITIALISED);
    }

    #[test]
    fn only_one_operation_runs_at_a_time() {
        let engine = Engine::new();
        let _first = engine.begin_operation().expect("first operation");
        assert_eq!(engine.scan(None).unwrap_err(), BUSY);
        assert_eq!(engine.clean(Vec::new(), |_| {}).unwrap_err(), BUSY);
    }

    #[test]
    fn clean_without_scan_fails() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let engine = engine_in(directory.path());
        assert!(
            engine
                .clean(Vec::new(), |_| {})
                .unwrap_err()
                .contains("no active scan")
        );
    }

    #[test]
    fn expired_scan_is_refused() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let engine = engine_in(directory.path());
        engine.cache_scan(report_for(&[]), SCAN_TTL + Duration::from_secs(1));
        assert!(
            engine
                .clean(Vec::new(), |_| {})
                .unwrap_err()
                .contains("expired")
        );
    }

    #[test]
    fn cancel_drops_cached_scan() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let engine = engine_in(directory.path());
        engine.cache_scan(report_for(&[]), Duration::ZERO);
        engine.cancel();
        assert!(
            engine
                .clean(Vec::new(), |_| {})
                .unwrap_err()
                .contains("no active scan")
        );
    }

    #[test]
    fn clean_deletes_records_and_persists_with_directory_exclusions() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let cache = directory.path().join("home/cache");
        let keep_dir = cache.join("keep");
        fs::create_dir_all(&keep_dir).expect("create");
        let doomed = cache.join("doomed.bin");
        let kept = keep_dir.join("kept.bin");
        fs::write(&doomed, [0_u8; 5]).expect("write");
        fs::write(&kept, [0_u8; 5]).expect("write");

        let engine = engine_in(directory.path());
        engine.cache_scan(report_for(&[&doomed, &kept]), Duration::ZERO);
        let mut events = Vec::new();
        let exclusion = format!("{}/", keep_dir.display());
        let response = engine
            .clean(vec![exclusion], |event| events.push(event.clone()))
            .expect("clean");

        assert!(!doomed.exists());
        assert!(kept.exists());
        assert_eq!(response.report.items_removed, 1);
        assert_eq!(response.lifetime_bytes, 5);
        assert_eq!(response.total_cleans, 1);
        assert_eq!(response.history.len(), 1);
        assert!(response.persistence_warning.is_none());
        assert_eq!(events.last().map(|event| event.done), Some(1));

        let saved = persist::load_state(&directory.path().join("state/state.json")).expect("load");
        assert_eq!(saved.lifetime_bytes, 5);
        // The scan was consumed.
        assert!(engine.clean(Vec::new(), |_| {}).is_err());
    }

    #[test]
    fn persistence_failure_becomes_warning() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let blocker = directory.path().join("blocker");
        fs::write(&blocker, b"file, not a directory").expect("write");
        let target = directory.path().join("doomed.bin");
        fs::write(&target, [0_u8; 5]).expect("write");

        let engine = Engine::new();
        *lock(&engine.persist) = Some(PersistStore {
            state: PersistedState::default(),
            path: blocker.join("state.json"),
        });
        engine.cache_scan(report_for(&[&target]), Duration::ZERO);
        let response = engine.clean(Vec::new(), |_| {}).expect("clean");
        assert!(
            response
                .persistence_warning
                .is_some_and(|warning| warning.starts_with("stats could not be saved"))
        );
        assert_eq!(response.lifetime_bytes, 5);
    }

    #[test]
    fn history_is_capped() {
        let mut state = PersistedState::default();
        let directory = tempfile::tempdir().expect("temporary directory");
        let report = report_for(&[directory.path()]);
        for day in 0..(MAX_HISTORY_ENTRIES + 5) {
            record_clean(&mut state, &report, format!("day-{day}"));
        }
        assert_eq!(state.history.len(), MAX_HISTORY_ENTRIES);
        assert_eq!(state.history[0].date, "day-5");
        assert_eq!(state.total_cleans, (MAX_HISTORY_ENTRIES + 5) as u64);
    }

    #[test]
    fn legacy_state_is_migrated() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let legacy = directory.path().join("legacy/state.json");
        let expected = PersistedState {
            lifetime_bytes: 99,
            total_cleans: 3,
            history: Vec::new(),
        };
        persist::save_state(&legacy, &expected).expect("save legacy");

        let path = directory.path().join("new/state.json");
        let store = load_store(path.clone(), Some(&legacy));
        assert_eq!(store.state, expected);
        assert_eq!(persist::load_state(&path).expect("migrated"), expected);

        // An existing new-location file wins over the legacy one.
        persist::save_state(&legacy, &PersistedState::default()).expect("save legacy");
        assert_eq!(load_store(path, Some(&legacy)).state, expected);
    }
}
