//! C interface; see `Sources/CSpaceyCore/include/spacey_core.h`.
//!
//! Every exported function catches panics and never trusts its pointers:
//! a null or non-UTF-8 argument becomes `{"error": ...}`, not a crash.

use std::{
    ffi::{CStr, CString, c_char, c_void},
    panic::{AssertUnwindSafe, catch_unwind},
    path::Path,
};

use serde::Serialize;
use serde_json::{Value, json};

use crate::engine::Engine;
use crate::walker::ScanProgress;

static ENGINE: Engine = Engine::new();

/// `typedef void (*spacey_progress_cb)(const char *json, void *ctx);`
pub type ProgressCallback = Option<unsafe extern "C" fn(json: *const c_char, ctx: *mut c_void)>;

/// The caller's callback plus context. The header lets the callback run on
/// any thread; the caller's context is responsible for its own thread safety.
#[derive(Clone, Copy)]
struct Progress {
    callback: ProgressCallback,
    ctx: *mut c_void,
}

// SAFETY: the pointer is only passed back to the caller's callback, which the
// header documents may be invoked from scan threads.
unsafe impl Send for Progress {}
unsafe impl Sync for Progress {}

impl Progress {
    fn send(&self, value: &impl Serialize) {
        let Some(callback) = self.callback else {
            return;
        };
        let Ok(json) = serde_json::to_string(value) else {
            return;
        };
        let Ok(json) = CString::new(json) else {
            return;
        };
        // SAFETY: `json` lives until the call returns, as the header promises.
        unsafe { callback(json.as_ptr(), self.ctx) };
    }
}

fn into_c_string(value: &Value) -> *mut c_char {
    let text = serde_json::to_string(value)
        .unwrap_or_else(|_| r#"{"error":"could not encode the result"}"#.to_string());
    // serde_json escapes NUL, so this cannot fail; fall back defensively anyway.
    CString::new(text)
        .unwrap_or_else(|_| CString::from(c"{\"error\":\"invalid result\"}"))
        .into_raw()
}

fn envelope<T: Serialize>(result: Result<T, String>) -> Value {
    match result {
        Ok(value) => match serde_json::to_value(value) {
            Ok(value) => json!({ "ok": value }),
            Err(error) => json!({ "error": format!("could not encode the result: {error}") }),
        },
        Err(error) => json!({ "error": error }),
    }
}

fn panic_message(payload: &(dyn std::any::Any + Send)) -> String {
    let detail = payload
        .downcast_ref::<&str>()
        .map(|text| (*text).to_string())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "unknown panic".to_string());
    format!("internal error: {detail}")
}

/// Runs `body`, turning a panic into an error envelope.
fn guarded<T: Serialize>(body: impl FnOnce() -> Result<T, String>) -> *mut c_char {
    let value = match catch_unwind(AssertUnwindSafe(body)) {
        Ok(result) => envelope(result),
        Err(payload) => json!({ "error": panic_message(payload.as_ref()) }),
    };
    into_c_string(&value)
}

/// Reads a C string argument.
///
/// # Safety
/// `ptr` must be null or point to a NUL-terminated string.
unsafe fn read_str<'a>(ptr: *const c_char, what: &str) -> Result<&'a str, String> {
    if ptr.is_null() {
        return Err(format!("{what} is missing"));
    }
    // SAFETY: non-null and NUL-terminated per this function's contract.
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map_err(|_| format!("{what} is not valid UTF-8"))
}

/// # Safety
/// `state_dir` must be null or a NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spacey_init(state_dir: *const c_char) -> i32 {
    let result = catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: forwarded from this function's contract.
        let dir = unsafe { read_str(state_dir, "state directory") }?;
        if dir.is_empty() {
            return Err("state directory is empty".to_string());
        }
        ENGINE.init(Path::new(dir))
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(error)) => {
            eprintln!("spacey_init: {error}");
            1
        }
        Err(_) => 2,
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn spacey_get_state() -> *mut c_char {
    guarded(|| ENGINE.state())
}

/// # Safety
/// `progress`, if not null, must be safe to call from any thread with `ctx`
/// until this function returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spacey_scan(progress: ProgressCallback, ctx: *mut c_void) -> *mut c_char {
    let sink = Progress {
        callback: progress,
        ctx,
    };
    guarded(move || {
        let report = |event: &ScanProgress| sink.send(event);
        let hook: Option<&(dyn Fn(&ScanProgress) + Sync)> = sink
            .callback
            .map(|_| &report as &(dyn Fn(&ScanProgress) + Sync));
        ENGINE.scan(hook)
    })
}

/// # Safety
/// `exclusions_json` must be null or a NUL-terminated string. `progress`, if
/// not null, must be safe to call with `ctx` until this function returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spacey_clean(
    exclusions_json: *const c_char,
    progress: ProgressCallback,
    ctx: *mut c_void,
) -> *mut c_char {
    let sink = Progress {
        callback: progress,
        ctx,
    };
    guarded(move || {
        let exclusions: Vec<String> = if exclusions_json.is_null() {
            Vec::new()
        } else {
            // SAFETY: non-null and NUL-terminated per this function's contract.
            let text = unsafe { read_str(exclusions_json, "exclusions") }?;
            serde_json::from_str(text)
                .map_err(|error| format!("exclusions must be a JSON array of paths: {error}"))?
        };
        ENGINE.clean(exclusions, |event| sink.send(event))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn spacey_cancel() {
    let _ = catch_unwind(|| ENGINE.cancel());
}

#[unsafe(no_mangle)]
pub extern "C" fn spacey_core_version() -> *const c_char {
    const VERSION: &CStr =
        match CStr::from_bytes_with_nul(concat!(env!("CARGO_PKG_VERSION"), "\0").as_bytes()) {
            Ok(version) => version,
            Err(_) => c"unknown",
        };
    VERSION.as_ptr()
}

/// # Safety
/// `s` must be null or a pointer returned by this library and not yet freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spacey_string_free(s: *mut c_char) {
    if !s.is_null() {
        // SAFETY: allocated by `CString::into_raw` in this library.
        drop(unsafe { CString::from_raw(s) });
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use super::*;

    fn take(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null());
        // SAFETY: returned by this library.
        let text = unsafe { CStr::from_ptr(ptr) }
            .to_str()
            .expect("utf8")
            .to_string();
        unsafe { spacey_string_free(ptr) };
        serde_json::from_str(&text).expect("json")
    }

    #[test]
    fn version_matches_crate() {
        // SAFETY: static NUL-terminated string.
        let version = unsafe { CStr::from_ptr(spacey_core_version()) };
        assert_eq!(version.to_str().expect("utf8"), env!("CARGO_PKG_VERSION"));
    }

    #[test]
    fn bad_pointers_do_not_crash() {
        assert_ne!(unsafe { spacey_init(std::ptr::null()) }, 0);
        let invalid = [0xff_u8, 0xfe, 0];
        assert_ne!(unsafe { spacey_init(invalid.as_ptr().cast()) }, 0);
        let response =
            take(unsafe { spacey_clean(invalid.as_ptr().cast(), None, std::ptr::null_mut()) });
        assert!(
            response["error"]
                .as_str()
                .is_some_and(|e| e.contains("UTF-8"))
        );
        let response =
            take(unsafe { spacey_clean(c"{not json".as_ptr(), None, std::ptr::null_mut()) });
        assert!(
            response["error"]
                .as_str()
                .is_some_and(|e| e.contains("JSON array"))
        );
        unsafe { spacey_string_free(std::ptr::null_mut()) };
    }

    #[test]
    fn panics_become_error_envelopes() {
        let value = take(guarded::<()>(|| panic!("boom")));
        assert_eq!(value["error"], "internal error: boom");
        let value = take(guarded(|| Ok(1)));
        assert_eq!(value["ok"], 1);
    }

    unsafe extern "C" fn collect(json: *const c_char, ctx: *mut c_void) {
        // SAFETY: ctx is the Mutex below; json is valid for this call.
        let events = unsafe { &*ctx.cast::<Mutex<Vec<String>>>() };
        let text = unsafe { CStr::from_ptr(json) }
            .to_str()
            .expect("utf8")
            .to_string();
        events.lock().expect("events").push(text);
    }

    #[test]
    fn progress_reaches_the_callback() {
        let events = Mutex::new(Vec::<String>::new());
        let sink = Progress {
            callback: Some(collect),
            ctx: std::ptr::from_ref(&events).cast_mut().cast(),
        };
        sink.send(&ScanProgress {
            category: "Caches".into(),
            categories_done: 0,
            categories_total: 9,
            bytes_found: 42,
        });
        let events = events.into_inner().expect("events");
        assert_eq!(
            events,
            vec![
                r#"{"category":"Caches","categories_done":0,"categories_total":9,"bytes_found":42}"#
            ]
        );
    }
}
