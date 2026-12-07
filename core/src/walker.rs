//! Parallel size walker plus the scan's progress and cancellation signals.
//!
//! Scans are bound by filesystem latency, not CPU: one thread spends most of
//! its time waiting on `readdir`/`lstat`. Sizing directories on several
//! threads at once keeps the SSD busy and cuts wall time several-fold.

use std::{
    fs,
    path::{Path, PathBuf},
    sync::{
        Condvar, Mutex,
        atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
    },
    thread,
    time::{Duration, Instant},
};

use serde::Serialize;

/// How often byte-count progress is reported, at most.
pub const PROGRESS_INTERVAL: Duration = Duration::from_millis(40);

/// Threads used to size directories. Filesystem metadata calls block, so
/// this is deliberately more than the CPU count.
const WALK_THREADS: usize = 8;

/// Scan progress, serialised as the header documents.
#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct ScanProgress {
    pub category: String,
    pub categories_done: usize,
    pub categories_total: usize,
    pub bytes_found: u64,
}

type ProgressFn<'a> = &'a (dyn Fn(&ScanProgress) + Sync);

/// Shared between the scanner and its walker threads.
pub struct ScanSignals<'a> {
    cancel: &'a AtomicBool,
    progress: Option<ProgressFn<'a>>,
    started: Instant,
    bytes_found: AtomicU64,
    categories_done: AtomicUsize,
    categories_total: AtomicUsize,
    /// Milliseconds since `started` of the last byte-count report.
    last_report_ms: AtomicU64,
    /// Serialises progress calls and holds the current category name.
    report_lock: Mutex<String>,
}

impl<'a> ScanSignals<'a> {
    pub fn new(cancel: &'a AtomicBool, progress: Option<ProgressFn<'a>>) -> Self {
        Self {
            cancel,
            progress,
            started: Instant::now(),
            bytes_found: AtomicU64::new(0),
            categories_done: AtomicUsize::new(0),
            categories_total: AtomicUsize::new(0),
            last_report_ms: AtomicU64::new(0),
            report_lock: Mutex::new(String::new()),
        }
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancel.load(Ordering::Relaxed)
    }

    pub fn set_categories_total(&self, total: usize) {
        self.categories_total.store(total, Ordering::Relaxed);
    }

    /// Reports the start of a category (always, not throttled).
    pub fn begin_category(&self, name: &str) {
        let mut current = self
            .report_lock
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        name.clone_into(&mut current);
        self.last_report_ms
            .store(self.elapsed_ms(), Ordering::Relaxed);
        self.emit(&current);
    }

    pub fn categories_done(&self) -> usize {
        self.categories_done.load(Ordering::Relaxed)
    }

    pub fn end_category(&self) {
        self.categories_done.fetch_add(1, Ordering::Relaxed);
    }

    /// Adds sizing results and reports them if the last report is old enough.
    pub fn add_bytes(&self, bytes: u64) {
        if bytes == 0 {
            return;
        }
        self.bytes_found.fetch_add(bytes, Ordering::Relaxed);
        if self.progress.is_none() {
            return;
        }
        let now = self.elapsed_ms();
        let last = self.last_report_ms.load(Ordering::Relaxed);
        if now.saturating_sub(last) < PROGRESS_INTERVAL.as_millis() as u64 {
            return;
        }
        // One thread wins the slot; the others skip this report.
        if self
            .last_report_ms
            .compare_exchange(last, now, Ordering::AcqRel, Ordering::Relaxed)
            .is_err()
        {
            return;
        }
        let Ok(current) = self.report_lock.try_lock() else {
            return;
        };
        self.emit(&current);
    }

    fn emit(&self, category: &str) {
        let Some(progress) = self.progress else {
            return;
        };
        progress(&ScanProgress {
            category: category.to_string(),
            categories_done: self.categories_done.load(Ordering::Relaxed),
            categories_total: self.categories_total.load(Ordering::Relaxed),
            bytes_found: self.bytes_found.load(Ordering::Relaxed),
        });
    }

    fn elapsed_ms(&self) -> u64 {
        u64::try_from(self.started.elapsed().as_millis()).unwrap_or(u64::MAX)
    }
}

struct Queue {
    /// Directories still to read, tagged with the index of the item they count toward.
    dirs: Vec<(usize, PathBuf)>,
    /// Directories taken by a worker and not finished yet.
    in_flight: usize,
}

/// Returns the size of each path (same rules as a sequential walk: symlinks
/// count 0 and are never followed; unreadable entries are skipped). Stops
/// early, with partial sizes, if the scan is cancelled.
pub fn sizes(paths: &[PathBuf], signals: &ScanSignals<'_>) -> Vec<u64> {
    let totals: Vec<AtomicU64> = paths.iter().map(|_| AtomicU64::new(0)).collect();
    let mut dirs = Vec::new();
    for (index, path) in paths.iter().enumerate() {
        let Ok(metadata) = fs::symlink_metadata(path) else {
            continue;
        };
        if metadata.file_type().is_symlink() {
            continue;
        }
        if metadata.is_file() {
            totals[index].store(metadata.len(), Ordering::Relaxed);
            signals.add_bytes(metadata.len());
        } else if metadata.is_dir() {
            dirs.push((index, path.clone()));
        }
    }

    if !dirs.is_empty() {
        let workers = WALK_THREADS.min(dirs.len().max(1) * 4);
        let queue = Mutex::new(Queue { dirs, in_flight: 0 });
        let ready = Condvar::new();
        thread::scope(|scope| {
            for _ in 0..workers {
                scope.spawn(|| walk_worker(&queue, &ready, &totals, signals));
            }
        });
    }

    totals.into_iter().map(AtomicU64::into_inner).collect()
}

fn walk_worker(
    queue: &Mutex<Queue>,
    ready: &Condvar,
    totals: &[AtomicU64],
    signals: &ScanSignals<'_>,
) {
    let mut subdirs = Vec::new();
    loop {
        let (index, dir) = {
            let mut state = queue
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            loop {
                if let Some(next) = state.dirs.pop() {
                    state.in_flight += 1;
                    break next;
                }
                if state.in_flight == 0 {
                    ready.notify_all();
                    return;
                }
                state = ready
                    .wait(state)
                    .unwrap_or_else(|poisoned| poisoned.into_inner());
            }
        };

        let bytes = if signals.is_cancelled() {
            0
        } else {
            read_dir_sizes(&dir, &mut |path| subdirs.push((index, path)))
        };
        if bytes > 0 {
            totals[index].fetch_add(bytes, Ordering::Relaxed);
            signals.add_bytes(bytes);
        }

        let mut state = queue
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        state.in_flight -= 1;
        let pushed = !subdirs.is_empty();
        state.dirs.append(&mut subdirs);
        if pushed || state.in_flight == 0 {
            ready.notify_all();
        }
    }
}

/// Sums the sizes of the regular files directly inside `dir` and hands each
/// real subdirectory (never a symlink) to `subdir`. Unreadable entries are skipped.
fn read_dir_sizes(dir: &Path, subdir: &mut dyn FnMut(PathBuf)) -> u64 {
    #[cfg(target_os = "macos")]
    if let Some(bytes) = bulk::read_dir_sizes(dir, subdir) {
        return bytes;
    }
    read_dir_sizes_portable(dir, subdir)
}

fn read_dir_sizes_portable(dir: &Path, subdir: &mut dyn FnMut(PathBuf)) -> u64 {
    let Ok(entries) = fs::read_dir(dir) else {
        return 0;
    };
    let mut bytes = 0_u64;
    for entry in entries.flatten() {
        let Ok(file_type) = entry.file_type() else {
            continue;
        };
        if file_type.is_symlink() {
            continue;
        }
        if file_type.is_dir() {
            subdir(entry.path());
        } else if file_type.is_file()
            && let Ok(metadata) = entry.metadata()
        {
            bytes = bytes.saturating_add(metadata.len());
        }
    }
    bytes
}

/// `getattrlistbulk(2)`: one system call returns the type and size of many
/// directory entries, instead of one `lstat` per file.
#[cfg(target_os = "macos")]
mod bulk {
    use std::{
        ffi::{CStr, CString, OsStr},
        mem::size_of,
        os::unix::ffi::OsStrExt,
        path::{Path, PathBuf},
        ptr,
    };

    const ATTR_CMN_ERROR: u32 = 0x2000_0000;
    const VREG: u32 = 1;
    const VDIR: u32 = 2;
    const BUFFER_BYTES: usize = 128 * 1024;

    /// Returns `None` if the directory cannot be opened this way (the caller
    /// then falls back to `read_dir`).
    pub(super) fn read_dir_sizes(dir: &Path, subdir: &mut dyn FnMut(PathBuf)) -> Option<u64> {
        let c_dir = CString::new(dir.as_os_str().as_bytes()).ok()?;
        // SAFETY: valid NUL-terminated path; O_NOFOLLOW refuses a directory
        // swapped for a symlink since it was listed.
        let fd = unsafe {
            libc::open(
                c_dir.as_ptr(),
                libc::O_RDONLY | libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC,
            )
        };
        if fd < 0 {
            return None;
        }
        let _close = CloseOnDrop(fd);

        let mut request = libc::attrlist {
            bitmapcount: libc::ATTR_BIT_MAP_COUNT,
            reserved: 0,
            commonattr: libc::ATTR_CMN_RETURNED_ATTRS
                | libc::ATTR_CMN_NAME
                | libc::ATTR_CMN_OBJTYPE
                | ATTR_CMN_ERROR,
            volattr: 0,
            dirattr: 0,
            fileattr: libc::ATTR_FILE_DATALENGTH,
            forkattr: 0,
        };
        // u64 storage keeps the buffer 8-byte aligned.
        let mut buffer = vec![0_u64; BUFFER_BYTES / 8];
        let mut bytes = 0_u64;
        loop {
            // SAFETY: fd is an open directory; request and buffer outlive the call.
            let count = unsafe {
                libc::getattrlistbulk(
                    fd,
                    ptr::from_mut(&mut request).cast(),
                    buffer.as_mut_ptr().cast(),
                    BUFFER_BYTES,
                    u64::from(libc::FSOPT_NOFOLLOW | libc::FSOPT_PACK_INVAL_ATTRS),
                )
            };
            if count <= 0 {
                // 0: done. -1: error mid-way; keep what was read.
                return Some(bytes);
            }
            let raw: &[u8] = bytemuck_bytes(&buffer);
            let mut offset = 0_usize;
            for _ in 0..count {
                let Some(entry_len) = read_u32(raw, offset) else {
                    return Some(bytes);
                };
                let entry_len = entry_len as usize;
                if entry_len == 0 || offset + entry_len > raw.len() {
                    return Some(bytes);
                }
                if let Some(entry) = parse_entry(&raw[offset..offset + entry_len]) {
                    match entry.kind {
                        Kind::File(size) => bytes = bytes.saturating_add(size),
                        Kind::Dir => subdir(dir.join(OsStr::from_bytes(entry.name))),
                    }
                }
                offset += entry_len;
            }
        }
    }

    enum Kind {
        File(u64),
        Dir,
    }

    struct Entry<'a> {
        name: &'a [u8],
        kind: Kind,
    }

    /// Layout (FSOPT_PACK_INVAL_ATTRS keeps every slot): u32 length,
    /// attribute_set_t returned, u32 error (packed first, see the man page),
    /// attrreference_t name, u32 objtype, off_t data length; then the name.
    fn parse_entry(entry: &[u8]) -> Option<Entry<'_>> {
        let mut at = size_of::<u32>();
        let returned_common = read_u32(entry, at)?;
        let returned_file = read_u32(entry, at + 12)?;
        at += size_of::<libc::attribute_set_t>();

        let error = read_u32(entry, at)?;
        at += 4;
        let name_ref_at = at;
        let name_offset = i32::from_ne_bytes(entry.get(at..at + 4)?.try_into().ok()?);
        let name_len = read_u32(entry, at + 4)? as usize;
        at += size_of::<libc::attrreference_t>();
        let objtype = read_u32(entry, at)?;
        at += 4;
        let data_length = i64::from_ne_bytes(entry.get(at..at + 8)?.try_into().ok()?);

        if returned_common & libc::ATTR_CMN_NAME == 0
            || returned_common & libc::ATTR_CMN_OBJTYPE == 0
            || (returned_common & ATTR_CMN_ERROR != 0 && error != 0)
        {
            return None;
        }
        let start = usize::try_from(name_ref_at as i64 + i64::from(name_offset)).ok()?;
        let raw_name = entry.get(start..start.checked_add(name_len)?)?;
        let name = CStr::from_bytes_until_nul(raw_name).ok()?.to_bytes();
        if name.is_empty() || name == b"." || name == b".." {
            return None;
        }
        let kind = match objtype {
            VREG if returned_file & libc::ATTR_FILE_DATALENGTH != 0 => {
                Kind::File(u64::try_from(data_length).unwrap_or(0))
            }
            VREG => Kind::File(0),
            VDIR => Kind::Dir,
            _ => return None,
        };
        Some(Entry { name, kind })
    }

    fn read_u32(raw: &[u8], at: usize) -> Option<u32> {
        Some(u32::from_ne_bytes(raw.get(at..at + 4)?.try_into().ok()?))
    }

    fn bytemuck_bytes(buffer: &[u64]) -> &[u8] {
        // SAFETY: u64 has no padding; any byte pattern is a valid u8.
        unsafe { std::slice::from_raw_parts(buffer.as_ptr().cast(), buffer.len() * 8) }
    }

    struct CloseOnDrop(libc::c_int);

    impl Drop for CloseOnDrop {
        fn drop(&mut self) {
            // SAFETY: we own this descriptor.
            unsafe { libc::close(self.0) };
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sizes_match_tree_contents_and_skip_symlinks() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let root = directory.path();
        let tree = root.join("tree");
        fs::create_dir_all(tree.join("a/b/c")).expect("create tree");
        fs::write(tree.join("one.bin"), [0_u8; 10]).expect("write");
        fs::write(tree.join("a/two.bin"), [0_u8; 20]).expect("write");
        fs::write(tree.join("a/b/c/three.bin"), [0_u8; 30]).expect("write");
        let file = root.join("file.bin");
        fs::write(&file, [0_u8; 7]).expect("write");
        #[cfg(unix)]
        std::os::unix::fs::symlink(&file, tree.join("link")).expect("symlink");

        let cancel = AtomicBool::new(false);
        let signals = ScanSignals::new(&cancel, None);
        let missing = root.join("missing");
        let result = sizes(&[tree, file, missing], &signals);

        assert_eq!(result, vec![60, 7, 0]);
        assert_eq!(signals.bytes_found.load(Ordering::Relaxed), 67);
    }

    #[test]
    fn progress_is_throttled_and_reports_categories() {
        let cancel = AtomicBool::new(false);
        let events = Mutex::new(Vec::new());
        let record = |progress: &ScanProgress| {
            events.lock().expect("events").push(progress.clone());
        };
        let signals = ScanSignals::new(&cancel, Some(&record));
        signals.set_categories_total(2);
        signals.begin_category("First");
        for _ in 0..1_000 {
            signals.add_bytes(1);
        }
        signals.end_category();
        signals.begin_category("Second");

        let events = events.into_inner().expect("events");
        assert_eq!(events.first().map(|e| e.category.as_str()), Some("First"));
        let last = events.last().expect("last event");
        assert_eq!(last.category, "Second");
        assert_eq!(last.categories_done, 1);
        assert_eq!(last.categories_total, 2);
        assert_eq!(last.bytes_found, 1_000);
        // 1,000 additions in well under 40 ms must not produce 1,000 reports.
        assert!(events.len() < 10, "{} reports", events.len());
    }

    #[test]
    fn cancelled_walk_stops_early() {
        let directory = tempfile::tempdir().expect("temporary directory");
        fs::create_dir_all(directory.path().join("a")).expect("create");
        fs::write(directory.path().join("a/x.bin"), [0_u8; 5]).expect("write");
        let cancel = AtomicBool::new(true);
        let signals = ScanSignals::new(&cancel, None);
        assert_eq!(sizes(&[directory.path().to_path_buf()], &signals), vec![0]);
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn bulk_listing_matches_portable_listing() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let root = directory.path();
        // Enough entries to need several getattrlistbulk calls.
        for index in 0..3_000_u32 {
            let name = format!("fichier-é-{index:05}-{}.bin", "x".repeat(40));
            fs::write(root.join(name), vec![0_u8; (index % 97) as usize]).expect("write");
        }
        for name in ["sub dir", "日本語", ".hidden"] {
            fs::create_dir(root.join(name)).expect("create");
        }
        std::os::unix::fs::symlink(root.join("sub dir"), root.join("link-to-dir"))
            .expect("symlink");
        std::os::unix::fs::symlink(root.join("missing"), root.join("dangling")).expect("symlink");

        let mut bulk_dirs = Vec::new();
        let bulk_bytes =
            bulk::read_dir_sizes(root, &mut |path| bulk_dirs.push(path)).expect("bulk listing");
        let mut portable_dirs = Vec::new();
        let portable_bytes = read_dir_sizes_portable(root, &mut |path| portable_dirs.push(path));
        bulk_dirs.sort();
        portable_dirs.sort();

        assert_eq!(bulk_bytes, portable_bytes);
        assert_eq!(bulk_dirs, portable_dirs);
        assert_eq!(bulk_dirs.len(), 3);
    }
}
