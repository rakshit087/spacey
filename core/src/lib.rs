//! Spacey's cleaning engine: scan rules, scanner, deletion and persisted state,
//! exposed to the Swift app through the C interface in `ffi`.

pub mod cleaner;
pub mod engine;
pub mod ffi;
pub mod persist;
mod scan_config;
pub mod walker;
