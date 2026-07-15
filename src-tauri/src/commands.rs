use std::{
    collections::HashSet,
    path::PathBuf,
    sync::{
        Mutex,
        atomic::{AtomicBool, Ordering},
    },
    time::{Duration, Instant},
};

use serde::Serialize;
use tauri::{AppHandle, Emitter, State};

use crate::cleaner::{
    CleanOptions, CleanReport, apply_clean_with_progress, run_clean_with_options,
};
use crate::persist::{self, CleanHistoryEntry, PersistedState};

const CLEAN_PROGRESS_EVENT: &str = "clean-progress";
const PROGRESS_EMIT_INTERVAL: Duration = Duration::from_millis(40);
const SCAN_TTL: Duration = Duration::from_secs(10 * 60);
const MAX_HISTORY_ENTRIES: usize = 1_000;

struct CachedScan {
    report: CleanReport,
    created_at: Instant,
}

#[derive(Default)]
pub(crate) struct CleanerState {
    scan: Mutex<Option<CachedScan>>,
    operation_active: AtomicBool,
}

pub(crate) struct PersistStore {
    state: Mutex<PersistedState>,
    path: PathBuf,
}

impl PersistStore {
    pub(crate) fn load(path: PathBuf) -> Self {
        let state = if path.exists() {
            persist::load_state(&path)
        } else {
            let legacy_path = dirs::home_dir()
                .map(|home| home.join(".config/spacey/state.json"))
                .filter(|legacy| legacy.exists());
            legacy_path.map_or_else(
                || Ok(PersistedState::default()),
                |legacy| {
                    let state = persist::load_state(&legacy)?;
                    persist::save_state(&path, &state)?;
                    Ok(state)
                },
            )
        }
        .unwrap_or_else(|error| {
            eprintln!("failed to load {}: {error}", path.display());
            PersistedState::default()
        });
        Self {
            state: Mutex::new(state),
            path,
        }
    }
}

struct OperationGuard<'a>(&'a AtomicBool);

impl Drop for OperationGuard<'_> {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Release);
    }
}

impl CleanerState {
    fn begin_operation(&self) -> Result<OperationGuard<'_>, String> {
        self.operation_active
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .map(|_| OperationGuard(&self.operation_active))
            .map_err(|_| "another cleaner operation is already running".to_string())
    }
}

#[derive(Debug, Clone, Serialize)]
pub(crate) struct ConfirmCleanResponse {
    report: CleanReport,
    lifetime_bytes: u64,
    total_cleans: u64,
    xp: u64,
    history: Vec<CleanHistoryEntry>,
    persistence_warning: Option<String>,
}

#[tauri::command]
pub(crate) async fn get_state(persist: State<'_, PersistStore>) -> Result<PersistedState, String> {
    persist
        .state
        .lock()
        .map(|state| state.clone())
        .map_err(|_| "application state is unavailable".to_string())
}

#[tauri::command]
pub(crate) async fn preview_clean(cleaner: State<'_, CleanerState>) -> Result<CleanReport, String> {
    let _operation = cleaner.begin_operation()?;
    let report = tauri::async_runtime::spawn_blocking(|| {
        run_clean_with_options(CleanOptions { dry_run: true })
    })
    .await
    .map_err(|error| format!("scanner task failed: {error}"))?;

    *cleaner
        .scan
        .lock()
        .map_err(|_| "scan cache is unavailable".to_string())? = Some(CachedScan {
        report: report.clone(),
        created_at: Instant::now(),
    });

    Ok(report)
}

#[tauri::command]
pub(crate) async fn cancel_clean(cleaner: State<'_, CleanerState>) -> Result<(), String> {
    let _operation = cleaner.begin_operation()?;
    *cleaner
        .scan
        .lock()
        .map_err(|_| "scan cache is unavailable".to_string())? = None;
    Ok(())
}

#[tauri::command]
pub(crate) async fn confirm_clean(
    exclusions: Vec<String>,
    app: AppHandle,
    cleaner: State<'_, CleanerState>,
    persist: State<'_, PersistStore>,
) -> Result<ConfirmCleanResponse, String> {
    let _operation = cleaner.begin_operation()?;
    let cached = cleaner
        .scan
        .lock()
        .map_err(|_| "scan cache is unavailable".to_string())?
        .take()
        .ok_or_else(|| "no active scan; run a fresh scan first".to_string())?;

    if cached.created_at.elapsed() > SCAN_TTL {
        return Err("the scan expired; run a fresh scan before cleaning".to_string());
    }

    let exclusion_set: HashSet<String> = exclusions.into_iter().collect();
    let report = tauri::async_runtime::spawn_blocking(move || {
        let mut last_emit: Option<Instant> = None;
        apply_clean_with_progress(&cached.report, &exclusion_set, |progress| {
            let is_last = progress.done == progress.total;
            let due = last_emit.is_none_or(|last| last.elapsed() >= PROGRESS_EMIT_INTERVAL);
            if is_last || due {
                last_emit = Some(Instant::now());
                let _ = app.emit(CLEAN_PROGRESS_EVENT, progress);
            }
        })
    })
    .await
    .map_err(|error| format!("cleaner task failed: {error}"))?;

    let (lifetime_bytes, total_cleans, history, persistence_warning) = {
        let mut state = persist
            .state
            .lock()
            .map_err(|_| "application state is unavailable".to_string())?;

        if report.items_removed > 0 {
            state.lifetime_bytes = state.lifetime_bytes.saturating_add(report.freed_bytes);
            state.total_cleans = state.total_cleans.saturating_add(1);
            state.history.push(CleanHistoryEntry {
                date: persist::today_iso(),
                bytes: report.freed_bytes,
                categories: report
                    .categories
                    .iter()
                    .map(|category| category.name.clone())
                    .collect(),
            });
            if state.history.len() > MAX_HISTORY_ENTRIES {
                let remove_count = state.history.len() - MAX_HISTORY_ENTRIES;
                state.history.drain(..remove_count);
            }
        }

        let persistence_warning = persist::save_state(&persist.path, &state)
            .err()
            .map(|error| format!("stats could not be saved: {error}"));

        (
            state.lifetime_bytes,
            state.total_cleans,
            state.history.clone(),
            persistence_warning,
        )
    };

    Ok(ConfirmCleanResponse {
        report,
        lifetime_bytes,
        total_cleans,
        xp: lifetime_bytes,
        history,
        persistence_warning,
    })
}
