// C interface of the Rust core (core/, crate `spacey-core`). This header is the contract between
// the Rust library and the Swift app: change both sides together.
//
// Every function that returns `char *` returns a UTF-8 JSON envelope owned by the caller, which
// must release it with spacey_string_free:
//   {"ok": <value>}        on success
//   {"error": "<message>"} on failure (message is user-presentable)
// JSON keys are snake_case (serde defaults); Swift decodes with .convertFromSnakeCase.
//
// Functions block. Call them off the main thread. Only one scan or clean runs at a time; a
// second call while one is active returns {"error": ...}.
#ifndef SPACEY_CORE_H
#define SPACEY_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Progress callback. `json` is valid only during the call; copy it. `ctx` is passed through.
typedef void (*spacey_progress_cb)(const char *json, void *ctx);

/// Sets the directory that holds state.json (created if missing). Call once before anything
/// else. Returns 0 on success. The app passes
/// ~/Library/Application Support/com.rakshit087.spacey (the old Tauri location, so history
/// carries over).
int32_t spacey_init(const char *state_dir);

/// {"ok": PersistedState} = {"lifetime_bytes": u64, "total_cleans": u64,
///                            "history": [{"date": "YYYY-MM-DD", "bytes": u64, "categories": [str]}]}
char *spacey_get_state(void);

/// Dry-run scan. Caches the result for spacey_clean (expires after 10 minutes).
/// Progress JSON, at most every ~40 ms and once per category start:
///   {"category": str, "categories_done": usize, "categories_total": usize, "bytes_found": u64}
/// Result: {"ok": CleanReport} = {"dry_run": true, "freed_bytes": u64, "items_removed": usize,
///   "categories": [{"name": str, "bytes": u64, "item_count": usize,
///                   "items": [{"path": str, "bytes": u64}]}],
///   "warnings": [str]}
/// (In a dry run, freed_bytes/items_removed are what *would* be freed/removed.)
char *spacey_scan(spacey_progress_cb progress, void *ctx);

/// Deletes the cached scan's items except `exclusions_json` (a JSON array of paths; a
/// path excludes itself and everything under it). Updates and saves state.json.
/// Progress JSON: {"done": usize, "total": usize, "freed_bytes": u64, "category": str, "path": str}
/// Result: {"ok": {"report": CleanReport, "lifetime_bytes": u64, "total_cleans": u64,
///                 "history": [...], "persistence_warning": str|null}}
char *spacey_clean(const char *exclusions_json, spacey_progress_cb progress, void *ctx);

/// Asks a running scan to stop early (the scan then returns {"error": "cancelled"}) and
/// drops any cached scan. Safe to call from any thread at any time.
void spacey_cancel(void);

/// Core version, e.g. "0.2.0". Static string; do NOT free.
const char *spacey_core_version(void);

void spacey_string_free(char *s);

#ifdef __cplusplus
}
#endif

#endif
