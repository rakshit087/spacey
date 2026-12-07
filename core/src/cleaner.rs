//! Cleaner implementation for Spacey.
//!
//! Provenance:
//! - The macOS cleanup behavior in this module is a Rust port and adaptation of
//!   ideas and path coverage from the GPL-licensed Mole project by tw93 and
//!   contributors: https://github.com/tw93/Mole
//! - This code is not presented as wholly original work; it reimplements and
//!   adapts upstream cleanup behavior for Spacey's Rust architecture, reporting
//!   model, and GUI flow.
//! - Repository-level attribution and licensing details are documented in
//!   `ATTRIBUTION.md` and `LICENSE`.

use std::{
    collections::{HashMap, HashSet},
    env, fs, io,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::atomic::AtomicBool,
    time::{Duration, SystemTime},
};

use serde::Serialize;

use crate::scan_config::{self, BaseDir, ScanRule};
use crate::walker::{self, ScanProgress, ScanSignals};

#[derive(Debug, Clone, Default, Serialize)]
pub struct CleanOptions {
    pub dry_run: bool,
}

#[derive(Debug, Clone, Default, Serialize)]
pub struct CleanReport {
    pub dry_run: bool,
    pub freed_bytes: u64,
    pub items_removed: usize,
    pub categories: Vec<CleanCategoryReport>,
    pub warnings: Vec<String>,
}

/// A single scanned/deleted filesystem entry: its path and byte size.
#[derive(Debug, Clone, Serialize)]
pub struct CleanItem {
    pub path: String,
    pub bytes: u64,
}

#[derive(Debug, Clone, Default, Serialize)]
pub struct CleanCategoryReport {
    pub name: String,
    pub bytes: u64,
    pub item_count: usize,
    pub items: Vec<CleanItem>,
}

/// Emitted by `apply_clean_with_progress` after each item is dealt with, so a
/// caller can drive a progress bar. `total` is known up front because deletion
/// only ever walks the items a previous scan already found.
#[derive(Debug, Clone, Serialize)]
pub struct CleanProgress {
    pub done: usize,
    pub total: usize,
    pub freed_bytes: u64,
    pub category: String,
    pub path: String,
}

impl CleanReport {
    pub fn summary(&self) -> String {
        let action = if self.dry_run {
            "Potential cleanup"
        } else {
            "Cleaned"
        };
        format!(
            "{action}: {} across {} items in {} categories",
            human_bytes(self.freed_bytes),
            self.items_removed,
            self.categories.len()
        )
    }
}

#[derive(Debug, Clone, Default)]
struct CategoryTotals {
    bytes: u64,
    items: Vec<CleanItem>,
}

/// A path that passed every safety check, found by a rule of `category`.
/// It is sized (and, outside a dry run, deleted) only after every category's
/// rules have run and overlaps between rules are resolved.
struct Candidate {
    path: PathBuf,
    category: usize,
    /// Depth of what the rule targeted: the folder whose contents it lists, or
    /// the path itself for rules that pick paths one by one (by name, prefix,
    /// suffix or age). Deeper means more specific.
    specificity: usize,
    allowed_roots: Vec<PathBuf>,
}

impl CategoryTotals {
    fn add(&mut self, path: &Path, bytes: u64) {
        self.bytes = self.bytes.saturating_add(bytes);
        self.items.push(CleanItem {
            path: path.to_string_lossy().to_string(),
            bytes,
        });
    }
}

/// Returned by [`scan`] when the caller's cancel flag was raised mid-scan.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Cancelled;

/// Optional hooks for [`scan`]: a cancel flag polled by the walker and a
/// progress callback (category starts plus throttled byte totals). The
/// callback may run on any scan thread, but never concurrently with itself.
#[derive(Default, Clone, Copy)]
pub struct ScanHooks<'a> {
    pub cancel: Option<&'a AtomicBool>,
    pub progress: Option<&'a (dyn Fn(&ScanProgress) + Sync)>,
}

pub fn run_clean() -> CleanReport {
    run_clean_with_options(CleanOptions::default())
}

pub fn run_clean_with_options(options: CleanOptions) -> CleanReport {
    let never = AtomicBool::new(false);
    scan(
        options,
        ScanHooks {
            cancel: Some(&never),
            progress: None,
        },
    )
    .unwrap_or_default()
}

/// Runs every rule for this platform. With `dry_run` nothing is deleted and the
/// report lists what would be. Returns `Err(Cancelled)` if `hooks.cancel` was
/// raised before the scan finished.
pub fn scan(options: CleanOptions, hooks: ScanHooks<'_>) -> Result<CleanReport, Cancelled> {
    let never = AtomicBool::new(false);
    let signals = ScanSignals::new(hooks.cancel.unwrap_or(&never), hooks.progress);
    let mut cleaner = Cleaner::new(options, &signals);
    cleaner.run();
    if signals.is_cancelled() {
        return Err(Cancelled);
    }
    Ok(cleaner.report)
}

/// Whether `path` is one of `exclusions` or lies under one of them.
fn is_excluded(path: &str, exclusions: &HashSet<String>) -> bool {
    if exclusions.is_empty() {
        return false;
    }
    if exclusions.contains(path) {
        return true;
    }
    Path::new(path)
        .ancestors()
        .skip(1)
        .any(|ancestor| exclusions.contains(ancestor.to_string_lossy().as_ref()))
}

/// Delete exactly the paths recorded in a previous scan (`scan`, typically the
/// cached result of a `dry_run` `run_clean_with_options` call), skipping any
/// path present in `exclusions`. This performs NO filesystem re-walk — it
/// only touches paths the scan already found, so it is fast and its results
/// can never drift from what the user was shown in the preview.
pub fn apply_clean(scan: &CleanReport, exclusions: &HashSet<String>) -> CleanReport {
    apply_clean_with_progress(scan, exclusions, |_| {})
}

/// As `apply_clean`, but calls `on_progress` once per item — including items
/// that turn out to be already gone or that fail to delete, so the count always
/// reaches `total` and a progress bar can't stall short of the end.
pub fn apply_clean_with_progress(
    scan: &CleanReport,
    exclusions: &HashSet<String>,
    mut on_progress: impl FnMut(CleanProgress),
) -> CleanReport {
    let mut report = CleanReport {
        dry_run: false,
        ..CleanReport::default()
    };

    let total = scan
        .categories
        .iter()
        .flat_map(|category| &category.items)
        .filter(|item| !is_excluded(&item.path, exclusions))
        .count();
    let mut done = 0_usize;
    let mut freed = 0_u64;

    for category in &scan.categories {
        let mut bytes = 0_u64;
        let mut items = Vec::new();

        for item in &category.items {
            if is_excluded(&item.path, exclusions) {
                continue;
            }

            let path = Path::new(&item.path);
            if path.exists() {
                if !is_intrinsically_safe_target(path) {
                    report
                        .warnings
                        .push(format!("Skipped unsafe path: {}", item.path));
                } else {
                    let size = path_size(path).unwrap_or(item.bytes);
                    match remove_existing_path(path) {
                        Ok(()) => {
                            bytes = bytes.saturating_add(size);
                            freed = freed.saturating_add(size);
                            items.push(CleanItem {
                                path: item.path.clone(),
                                bytes: size,
                            });
                        }
                        Err(error) => report
                            .warnings
                            .push(format!("Could not remove {}: {error}", item.path)),
                    }
                }
            }

            done += 1;
            on_progress(CleanProgress {
                done,
                total,
                freed_bytes: freed,
                category: category.name.clone(),
                path: item.path.clone(),
            });
        }

        if !items.is_empty() {
            report.freed_bytes = report.freed_bytes.saturating_add(bytes);
            report.items_removed += items.len();
            report.categories.push(CleanCategoryReport {
                name: category.name.clone(),
                bytes,
                item_count: items.len(),
                items,
            });
        }
    }

    report
}

const MACOS_CATEGORY_COUNT: usize = 9;
const LINUX_CATEGORY_COUNT: usize = 5;

struct Cleaner<'s> {
    home: PathBuf,
    options: CleanOptions,
    whitelist: Vec<PathBuf>,
    report: CleanReport,
    signals: &'s ScanSignals<'s>,
    /// Category names in run order; `candidates` refer to them by index.
    categories: Vec<String>,
    candidates: Vec<Candidate>,
    /// Depth of the folder whose contents are being listed right now, if any.
    contents_target: Option<usize>,
    /// `pgrep` answers for this run; asking again within one scan is wasted work.
    running: HashMap<String, bool>,
}

impl<'s> Cleaner<'s> {
    fn new(options: CleanOptions, signals: &'s ScanSignals<'s>) -> Self {
        let home = dirs::home_dir()
            .filter(|path| path.is_absolute() && path != Path::new("/"))
            .unwrap_or_default();
        let whitelist = load_whitelist(&home);
        Self {
            home,
            report: CleanReport {
                dry_run: options.dry_run,
                ..CleanReport::default()
            },
            options,
            whitelist,
            signals,
            categories: Vec::new(),
            candidates: Vec::new(),
            contents_target: None,
            running: HashMap::new(),
        }
    }

    fn process_running(&mut self, name: &str) -> bool {
        if let Some(running) = self.running.get(name) {
            return *running;
        }
        let running = process_running(name);
        self.running.insert(name.to_string(), running);
        running
    }

    fn run(&mut self) {
        if self.home.as_os_str().is_empty() {
            self.report
                .warnings
                .push("Home directory could not be resolved; no files were scanned.".into());
            return;
        }

        if cfg!(target_os = "macos") {
            self.signals.set_categories_total(MACOS_CATEGORY_COUNT);
            self.run_macos();
        } else if cfg!(target_os = "linux") {
            self.signals.set_categories_total(LINUX_CATEGORY_COUNT);
            self.run_linux();
        } else if cfg!(target_os = "windows") {
            self.signals
                .set_categories_total(scan_config::WINDOWS_CATEGORIES.len());
            self.run_windows();
        } else {
            self.report
                .warnings
                .push("This platform is not supported; no files were scanned.".into());
        }
        self.finish();
    }

    fn run_windows(&mut self) {
        for category in scan_config::WINDOWS_CATEGORIES {
            self.run_category(category.name, |cleaner, totals| {
                for rule in category.rules {
                    cleaner.run_configured_rule(totals, *rule);
                }
            });
        }
    }

    fn run_configured_rule(&mut self, totals: &mut CategoryTotals, rule: ScanRule) {
        match rule {
            ScanRule::Contents { base, path } => {
                let root = self.base_dir(base);
                self.remove_contents_with_root(totals, root.join(path), &root);
            }
            ScanRule::FilePrefixes {
                base,
                path,
                prefixes,
            } => {
                let root = self.base_dir(base);
                let parent = root.join(path);
                let Ok(entries) = fs::read_dir(parent) else {
                    return;
                };
                for entry in entries.flatten() {
                    let name = entry.file_name().to_string_lossy().to_ascii_lowercase();
                    if entry.path().is_file()
                        && prefixes
                            .iter()
                            .any(|prefix| name.starts_with(&prefix.to_ascii_lowercase()))
                    {
                        self.remove_path_with_roots(
                            totals,
                            entry.path(),
                            std::slice::from_ref(&root),
                        );
                    }
                }
            }
            ScanRule::DownloadSuffixes(suffixes) => {
                for suffix in suffixes {
                    self.clean_download_suffix(totals, suffix);
                }
            }
            ScanRule::ChromiumProfiles {
                base,
                path,
                processes,
            } => {
                if processes.iter().any(|name| self.process_running(name)) {
                    return;
                }
                let base_root = self.base_dir(base);
                self.clean_chromium_profiles_at(totals, base_root.join(path), &base_root);
            }
            ScanRule::FirefoxProfiles {
                base,
                path,
                processes,
            } => {
                if processes.iter().any(|name| self.process_running(name)) {
                    return;
                }
                let base_root = self.base_dir(base);
                self.clean_firefox_profiles_at(totals, base_root.join(path), &base_root);
            }
        }
    }

    fn run_macos(&mut self) {
        self.run_category("User essentials", |cleaner, totals| {
            cleaner.clean_user_essentials(totals)
        });
        self.run_category("App caches", |cleaner, totals| {
            cleaner.clean_app_caches(totals)
        });
        self.run_category("Browsers", |cleaner, totals| cleaner.clean_browsers(totals));
        self.run_category("Cloud & Office", |cleaner, totals| {
            cleaner.clean_cloud_and_office(totals)
        });
        self.run_category("Developer tools", |cleaner, totals| {
            cleaner.clean_developer_tools(totals)
        });
        self.run_category("Applications", |cleaner, totals| {
            cleaner.clean_application_caches(totals)
        });
        self.run_category("Virtualization", |cleaner, totals| {
            cleaner.clean_virtualization(totals)
        });
        self.run_category("Application Support", |cleaner, totals| {
            cleaner.clean_application_support(totals)
        });
        self.run_category("Device firmware", |cleaner, totals| {
            cleaner.clean_cached_device_firmware(totals)
        });
    }

    fn run_linux(&mut self) {
        self.run_category("User caches", |cleaner, totals| {
            cleaner.clean_linux_user_caches(totals)
        });
        self.run_category("Browsers", |cleaner, totals| {
            cleaner.clean_linux_browsers(totals)
        });
        self.run_category("Developer tools", |cleaner, totals| {
            cleaner.clean_linux_developer_tools(totals)
        });
        self.run_category("Applications", |cleaner, totals| {
            cleaner.clean_linux_application_caches(totals)
        });
        self.run_category("Trash & leftovers", |cleaner, totals| {
            cleaner.clean_linux_trash_and_leftovers(totals)
        });
    }

    /// Runs a category's rules, which only collect candidates. Sizing and
    /// deletion happen in [`Cleaner::finish`], once every rule has run.
    fn run_category(&mut self, name: &str, f: impl FnOnce(&mut Self, &mut CategoryTotals)) {
        if self.signals.is_cancelled() {
            return;
        }
        if self.categories.is_empty() {
            // Something to show while rules are collected.
            self.signals.begin_category(name);
        }
        self.categories.push(name.to_string());
        let mut totals = CategoryTotals::default();
        f(self, &mut totals);
    }

    /// Resolves overlaps, then per category: sizes its paths in parallel and
    /// records them (dry run) or deletes them, in category order.
    fn finish(&mut self) {
        if self.signals.is_cancelled() {
            return;
        }
        let mut per_category = self.resolve_overlaps();
        let names = std::mem::take(&mut self.categories);
        for (index, name) in names.into_iter().enumerate() {
            if self.signals.is_cancelled() {
                return;
            }
            self.signals.begin_category(&name);
            let mut totals = CategoryTotals::default();
            self.size_and_apply(&mut totals, std::mem::take(&mut per_category[index]));
            self.signals.end_category();
            if self.signals.is_cancelled() {
                return;
            }
            if !totals.items.is_empty() {
                self.report.freed_bytes = self.report.freed_bytes.saturating_add(totals.bytes);
                self.report.items_removed += totals.items.len();
                self.report.categories.push(CleanCategoryReport {
                    name,
                    bytes: totals.bytes,
                    item_count: totals.items.len(),
                    items: totals.items,
                });
            }
        }
    }

    /// Makes every path count once, in the most specific category:
    /// - the same path from two rules goes to the more specific rule (the
    ///   earlier one on a tie);
    /// - a path inside another candidate is dropped unless its rule is more
    ///   specific; then the outer candidate is split, keeping only its
    ///   contents that no more specific rule claimed.
    ///
    /// Returns each category's paths, in the order its rules found them.
    fn resolve_overlaps(&mut self) -> Vec<Vec<PathBuf>> {
        let candidates = std::mem::take(&mut self.candidates);
        let mut by_path: HashMap<&Path, usize> = HashMap::new();
        for (index, candidate) in candidates.iter().enumerate() {
            by_path
                .entry(candidate.path.as_path())
                .and_modify(|current| {
                    if candidate.specificity > candidates[*current].specificity {
                        *current = index;
                    }
                })
                .or_insert(index);
        }
        let mut kept: Vec<usize> = by_path.values().copied().collect();
        kept.sort_unstable();

        let ancestors_of = |index: usize| {
            candidates[index]
                .path
                .ancestors()
                .skip(1)
                .filter_map(|ancestor| by_path.get(ancestor).copied())
        };
        let dropped: HashSet<usize> = kept
            .iter()
            .copied()
            .filter(|&index| {
                ancestors_of(index)
                    .any(|outer| candidates[outer].specificity >= candidates[index].specificity)
            })
            .collect();

        // Each surviving nested candidate is a hole in its nearest surviving
        // ancestor, which must then be split around it.
        let mut holes: HashMap<usize, Vec<PathBuf>> = HashMap::new();
        for &index in kept.iter().filter(|index| !dropped.contains(index)) {
            if let Some(outer) = ancestors_of(index).find(|outer| !dropped.contains(outer)) {
                holes
                    .entry(outer)
                    .or_default()
                    .push(candidates[index].path.clone());
            }
        }

        let mut per_category = vec![Vec::new(); self.categories.len()];
        for &index in kept.iter().filter(|index| !dropped.contains(index)) {
            let candidate = &candidates[index];
            let out = &mut per_category[candidate.category];
            match holes.get(&index) {
                None => out.push(candidate.path.clone()),
                Some(holes) => {
                    self.split_around(&candidate.path, holes, &candidate.allowed_roots, out);
                }
            }
        }
        per_category
    }

    /// Lists the contents of `dir` except `holes` (paths inside it that a more
    /// specific rule owns), descending only into folders that contain a hole.
    /// Every listed path passes the same safety checks as any rule's path.
    fn split_around(
        &self,
        dir: &Path,
        holes: &[PathBuf],
        allowed_roots: &[PathBuf],
        out: &mut Vec<PathBuf>,
    ) {
        if !is_plain_dir(dir) {
            return;
        }
        let Ok(entries) = fs::read_dir(dir) else {
            return;
        };
        for entry in entries.flatten() {
            let child = entry.path();
            if holes.contains(&child) {
                continue;
            }
            let inner: Vec<PathBuf> = holes
                .iter()
                .filter(|hole| hole.starts_with(&child))
                .cloned()
                .collect();
            if !inner.is_empty() {
                self.split_around(&child, &inner, allowed_roots, out);
            } else if self.is_allowed(&child, allowed_roots) {
                out.push(child);
            }
        }
    }

    fn clean_user_essentials(&mut self, totals: &mut CategoryTotals) {
        for path in scan_config::MACOS_USER_CONTENTS {
            self.clean_contents(totals, path);
        }

        let recent_dir = self.path(scan_config::MACOS_RECENT_DIR);
        for file_name in scan_config::MACOS_RECENT_FILES {
            self.remove_path(totals, recent_dir.join(file_name));
        }
        self.remove_path(totals, self.path(scan_config::MACOS_RECENT_PREFERENCES));

        for suffix in scan_config::INCOMPLETE_DOWNLOAD_SUFFIXES {
            self.clean_download_suffix(totals, suffix);
        }

        if !self.process_running("Mail") {
            for path in scan_config::MACOS_MAIL_DOWNLOADS {
                self.clean_old_files(totals, self.path(path), 30);
            }
        }

        self.clean_darwin_runtime(totals);
    }

    fn clean_linux_user_caches(&mut self, totals: &mut CategoryTotals) {
        for path in scan_config::LINUX_HOME_USER_CONTENTS {
            self.clean_contents_at(totals, self.path(path));
        }
        for path in scan_config::LINUX_XDG_CACHE_CONTENTS {
            self.clean_contents_at(totals, self.xdg_cache_home().join(path));
        }

        for suffix in scan_config::INCOMPLETE_DOWNLOAD_SUFFIXES {
            self.clean_download_suffix(totals, suffix);
        }
    }

    fn clean_app_caches(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::MACOS_APP_CACHES {
            self.clean_contents(totals, relative);
        }

        self.clean_children_with_prefix(
            totals,
            self.path(scan_config::MACOS_LIBRARY_CACHES_DIR),
            "com.apple.iconservices",
        );
        self.clean_container_caches(totals);
        self.clean_group_container_caches(totals);
    }

    fn clean_linux_browsers(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::LINUX_BROWSER_CACHES {
            self.clean_contents(totals, relative);
        }

        for browser in scan_config::LINUX_CHROMIUM_PROFILES {
            if !browser
                .processes
                .iter()
                .any(|name| self.process_running(name))
            {
                for path in browser.paths {
                    self.clean_chromium_profiles(totals, path);
                }
            }
        }
        if !self.process_running("firefox") {
            self.clean_profile_cache2(totals, scan_config::LINUX_FIREFOX_PROFILES);
        }
    }

    fn clean_browsers(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::MACOS_BROWSER_CACHES {
            self.clean_contents(totals, relative);
        }

        for browser in scan_config::MACOS_CHROMIUM_PROFILES {
            if !browser
                .processes
                .iter()
                .any(|name| self.process_running(name))
            {
                for path in browser.paths {
                    self.clean_chromium_profiles(totals, path);
                }
            }
        }
        if !self.process_running("Firefox") {
            self.clean_profile_cache2(totals, scan_config::MACOS_FIREFOX_PROFILES);
        }

        for versions in scan_config::MACOS_OLD_CHROMIUM_VERSIONS {
            self.clean_old_chromium_versions(totals, versions.path, versions.process);
        }
    }

    fn clean_cloud_and_office(&mut self, totals: &mut CategoryTotals) {
        for app in scan_config::MACOS_GUARDED_CLOUD_CACHES {
            if !app.processes.iter().any(|name| self.process_running(name)) {
                for path in app.paths {
                    self.clean_contents(totals, path);
                }
            }
        }
        if !self.process_running("Dropbox") {
            self.clean_children_with_prefix(
                totals,
                self.path(scan_config::MACOS_LIBRARY_CACHES_DIR),
                "com.dropbox.",
            );
        }

        for relative in scan_config::MACOS_CLOUD_OFFICE_CACHES {
            self.clean_contents(totals, relative);
        }
        self.clean_children_with_prefix(
            totals,
            self.path(scan_config::MACOS_LIBRARY_CACHES_DIR),
            "com.apple.iWork.",
        );
    }

    fn clean_developer_tools(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::MACOS_DEVELOPER_CACHES {
            self.clean_contents(totals, relative);
        }
        self.clean_children_with_prefix(
            totals,
            self.path(scan_config::GRADLE_CACHE_DIR),
            "build-cache-",
        );
        self.clean_children_with_suffix(totals, self.path(scan_config::GRADLE_LOCK_DIR), ".lock");
    }

    fn clean_linux_developer_tools(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::LINUX_DEVELOPER_CACHES {
            self.clean_contents(totals, relative);
        }
    }

    fn clean_application_caches(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::MACOS_APPLICATION_CACHES {
            self.clean_contents(totals, relative);
        }
    }

    fn clean_linux_application_caches(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::LINUX_APPLICATION_CACHES {
            self.clean_contents(totals, relative);
        }

        self.clean_linux_flatpak_caches(totals);
    }

    fn clean_linux_trash_and_leftovers(&mut self, totals: &mut CategoryTotals) {
        self.clean_contents_at(totals, self.xdg_state_home().join("Trash/files"));
        self.clean_contents_at(totals, self.xdg_state_home().join("Trash/info"));
        self.remove_path(totals, self.path(scan_config::LINUX_RECENT_FILE));
        self.clean_old_files(totals, self.path(scan_config::LINUX_TRASH_FILES), 30);
    }

    fn clean_virtualization(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::MACOS_VIRTUALIZATION_CACHES {
            self.clean_contents(totals, relative);
        }
        self.clean_children_with_prefix(
            totals,
            self.path(scan_config::MACOS_LIBRARY_CACHES_DIR),
            "com.parallels.",
        );
    }

    fn clean_application_support(&mut self, totals: &mut CategoryTotals) {
        let root = self.path(scan_config::MACOS_APPLICATION_SUPPORT_DIR);
        let Ok(entries) = fs::read_dir(root) else {
            return;
        };

        for entry in entries.flatten() {
            let app_dir = entry.path();
            if !is_plain_dir(&app_dir) || self.is_whitelisted(&app_dir) {
                continue;
            }

            let app_name = entry.file_name().to_string_lossy().to_string();
            if is_critical_or_data_protected(&app_name) {
                continue;
            }

            let has_regenerable_marker = scan_config::APPLICATION_SUPPORT_CACHE_MARKERS
                .iter()
                .any(|marker| app_dir.join(marker).exists());
            for marker in scan_config::APPLICATION_SUPPORT_CACHE_MARKERS {
                self.remove_contents_of_path(totals, app_dir.join(marker));
            }

            if has_regenerable_marker {
                self.remove_contents_of_path(totals, app_dir.join("Cache"));
                self.remove_contents_of_path(totals, app_dir.join("CachedData"));
            }
        }
    }

    fn clean_cached_device_firmware(&mut self, totals: &mut CategoryTotals) {
        for relative in scan_config::MACOS_FIRMWARE_DIRS {
            self.clean_files_with_suffix(totals, self.path(relative), ".ipsw");
        }

        let group_containers = self.path(scan_config::MACOS_GROUP_CONTAINERS_DIR);
        let Ok(entries) = fs::read_dir(group_containers) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if !is_plain_dir(&path) {
                continue;
            }
            let name = entry.file_name().to_string_lossy().to_string();
            if name.ends_with(scan_config::MACOS_CONFIGURATOR_GROUP_SUFFIX) {
                self.clean_tree_files_with_suffix(totals, path, ".ipsw");
            }
        }
    }

    fn clean_container_caches(&mut self, totals: &mut CategoryTotals) {
        let containers_dir = self.path(scan_config::MACOS_CONTAINERS_DIR);
        let Ok(entries) = fs::read_dir(containers_dir) else {
            return;
        };
        for entry in entries.flatten() {
            let container_dir = entry.path();
            if !is_plain_dir(&container_dir) {
                continue;
            }
            let bundle_id = entry.file_name().to_string_lossy().to_string();
            if is_critical_or_data_protected(&bundle_id) {
                continue;
            }
            self.remove_contents_of_path(
                totals,
                container_dir.join(scan_config::MACOS_CONTAINER_CACHE_DIR),
            );
        }
    }

    fn clean_group_container_caches(&mut self, totals: &mut CategoryTotals) {
        let group_containers_dir = self.path(scan_config::MACOS_GROUP_CONTAINERS_DIR);
        let Ok(entries) = fs::read_dir(group_containers_dir) else {
            return;
        };
        for entry in entries.flatten() {
            let container_dir = entry.path();
            if !is_plain_dir(&container_dir) || self.is_whitelisted(&container_dir) {
                continue;
            }
            let container_id = entry.file_name().to_string_lossy().to_string();
            if container_id.starts_with("com.apple.")
                || container_id.starts_with("group.com.apple.")
                || container_id.starts_with("systemgroup.com.apple.")
            {
                continue;
            }

            for path in &scan_config::MACOS_GROUP_CACHE_DIRS[..2] {
                self.remove_contents_of_path(totals, container_dir.join(path));
            }

            if !is_critical_or_data_protected(&container_id) {
                for path in &scan_config::MACOS_GROUP_CACHE_DIRS[2..] {
                    self.remove_contents_of_path(totals, container_dir.join(path));
                }
            }
        }
    }

    fn clean_chromium_profiles(&mut self, totals: &mut CategoryTotals, relative_root: &str) {
        let root = self.path(relative_root);
        let home = self.home.clone();
        self.clean_chromium_profiles_at(totals, root, &home);
    }

    fn clean_chromium_profiles_at(
        &mut self,
        totals: &mut CategoryTotals,
        root: PathBuf,
        allowed_root: &Path,
    ) {
        if !is_plain_dir(&root) {
            return;
        }

        for relative in [
            "component_crx_cache",
            "extensions_crx_cache",
            "ShaderCache",
            "GrShaderCache",
            "GraphiteDawnCache",
            "Crashpad/completed",
        ] {
            self.remove_contents_with_root(totals, root.join(relative), allowed_root);
        }

        let Ok(entries) = fs::read_dir(root) else {
            return;
        };
        for entry in entries.flatten() {
            let profile = entry.path();
            if !is_plain_dir(&profile) {
                continue;
            }
            for relative in scan_config::CHROMIUM_CACHE_MARKERS {
                self.remove_contents_with_root(totals, profile.join(relative), allowed_root);
            }
        }
    }

    fn clean_profile_cache2(&mut self, totals: &mut CategoryTotals, relative_root: &str) {
        let root = self.path(relative_root);
        let home = self.home.clone();
        self.clean_firefox_profiles_at(totals, root, &home);
    }

    fn clean_firefox_profiles_at(
        &mut self,
        totals: &mut CategoryTotals,
        root: PathBuf,
        allowed_root: &Path,
    ) {
        let Ok(entries) = fs::read_dir(root) else {
            return;
        };
        for entry in entries.flatten() {
            for relative in ["cache2", "jumpListCache", "OfflineCache", "thumbnails"] {
                self.remove_contents_with_root(totals, entry.path().join(relative), allowed_root);
            }
        }
    }

    fn clean_old_chromium_versions(
        &mut self,
        totals: &mut CategoryTotals,
        versions_dir: &str,
        process_name: &str,
    ) {
        if self.process_running(process_name) {
            return;
        }

        let versions_dir = PathBuf::from(versions_dir);
        if !is_plain_dir(&versions_dir) {
            return;
        }

        let current = fs::read_link(versions_dir.join("Current"))
            .ok()
            .and_then(|path| path.file_name().map(|name| name.to_os_string()));
        let Some(current) = current else {
            return;
        };
        if !versions_dir.join(&current).is_dir() {
            return;
        }

        let Ok(entries) = fs::read_dir(&versions_dir) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let name = entry.file_name();
            if name == "Current" || name == current || !is_plain_dir(&path) {
                continue;
            }
            self.remove_path_with_roots(
                totals,
                path,
                &[PathBuf::from(scan_config::MACOS_APPLICATIONS_ROOT)],
            );
        }
    }

    fn clean_darwin_runtime(&mut self, totals: &mut CategoryTotals) {
        for key in ["DARWIN_USER_TEMP_DIR", "DARWIN_USER_CACHE_DIR"] {
            let Ok(output) = Command::new("getconf").arg(key).output() else {
                continue;
            };
            if !output.status.success() {
                continue;
            }
            let dir = String::from_utf8_lossy(&output.stdout).trim().to_string();
            if dir.is_empty() {
                continue;
            }
            let root = PathBuf::from(dir);
            if !is_plain_dir(&root) || !is_darwin_runtime_dir(&root) {
                continue;
            }
            self.clean_old_children_with_roots(totals, root.clone(), 7, &[root]);
        }
    }

    fn clean_download_suffix(&mut self, totals: &mut CategoryTotals, suffix: &str) {
        self.clean_files_with_suffix(totals, self.path(scan_config::DOWNLOADS_DIR), suffix);
    }

    fn clean_contents_at(&mut self, totals: &mut CategoryTotals, path: PathBuf) {
        self.remove_contents_of_path(totals, path);
    }

    fn clean_contents(&mut self, totals: &mut CategoryTotals, relative: &str) {
        self.remove_contents_of_path(totals, self.path(relative));
    }

    fn clean_children_with_prefix(
        &mut self,
        totals: &mut CategoryTotals,
        parent: PathBuf,
        prefix: &str,
    ) {
        let Ok(entries) = fs::read_dir(parent) else {
            return;
        };
        for entry in entries.flatten() {
            let name = entry.file_name().to_string_lossy().to_string();
            if name.starts_with(prefix) {
                self.remove_path(totals, entry.path());
            }
        }
    }

    fn clean_children_with_suffix(
        &mut self,
        totals: &mut CategoryTotals,
        parent: PathBuf,
        suffix: &str,
    ) {
        let Ok(entries) = fs::read_dir(parent) else {
            return;
        };
        for entry in entries.flatten() {
            let name = entry.file_name().to_string_lossy().to_string();
            if name.ends_with(suffix) {
                self.remove_path(totals, entry.path());
            }
        }
    }

    fn clean_files_with_suffix(
        &mut self,
        totals: &mut CategoryTotals,
        parent: PathBuf,
        suffix: &str,
    ) {
        let Ok(entries) = fs::read_dir(parent) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_file() {
                let name = entry.file_name().to_string_lossy().to_string();
                if name.ends_with(suffix) {
                    self.remove_path(totals, path);
                }
            }
        }
    }

    fn clean_tree_files_with_suffix(
        &mut self,
        totals: &mut CategoryTotals,
        root: PathBuf,
        suffix: &str,
    ) {
        let mut stack = vec![root];
        while let Some(dir) = stack.pop() {
            let Ok(entries) = fs::read_dir(dir) else {
                continue;
            };
            for entry in entries.flatten() {
                let path = entry.path();
                if is_plain_dir(&path) {
                    stack.push(path);
                } else if path.is_file() {
                    let name = entry.file_name().to_string_lossy().to_string();
                    if name.ends_with(suffix) {
                        self.remove_path(totals, path);
                    }
                }
            }
        }
    }

    fn clean_old_files(&mut self, totals: &mut CategoryTotals, root: PathBuf, age_days: u64) {
        let mut stack = vec![root];
        while let Some(dir) = stack.pop() {
            let Ok(entries) = fs::read_dir(dir) else {
                continue;
            };
            for entry in entries.flatten() {
                let path = entry.path();
                if is_plain_dir(&path) {
                    stack.push(path);
                } else if path.is_file() && is_older_than(&path, age_days) {
                    self.remove_path(totals, path);
                }
            }
        }
    }

    fn clean_old_children_with_roots(
        &mut self,
        totals: &mut CategoryTotals,
        root: PathBuf,
        age_days: u64,
        allowed_roots: &[PathBuf],
    ) {
        let Ok(entries) = fs::read_dir(root) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if is_older_than(&path, age_days) {
                self.remove_path_with_roots(totals, path, allowed_roots);
            }
        }
    }

    fn remove_contents_of_path(&mut self, totals: &mut CategoryTotals, path: PathBuf) {
        let home = self.home.clone();
        self.remove_contents_with_root(totals, path, &home);
    }

    fn remove_contents_with_root(
        &mut self,
        totals: &mut CategoryTotals,
        path: PathBuf,
        allowed_root: &Path,
    ) {
        if !is_plain_dir(&path) {
            return;
        }
        let target = path.components().count();
        let Ok(entries) = fs::read_dir(path) else {
            return;
        };
        let outer = self.contents_target.replace(target);
        for entry in entries.flatten() {
            self.remove_path_with_roots(
                totals,
                entry.path(),
                std::slice::from_ref(&allowed_root.to_path_buf()),
            );
        }
        self.contents_target = outer;
    }

    fn remove_path(&mut self, totals: &mut CategoryTotals, path: PathBuf) {
        let roots = [self.home.clone()];
        self.remove_path_with_roots(totals, path, &roots);
    }

    fn remove_path_with_roots(
        &mut self,
        _totals: &mut CategoryTotals,
        path: PathBuf,
        allowed_roots: &[PathBuf],
    ) {
        if self.signals.is_cancelled() || !self.is_allowed(&path, allowed_roots) {
            return;
        }
        let specificity = self
            .contents_target
            .unwrap_or_else(|| path.components().count());
        self.candidates.push(Candidate {
            path,
            category: self.categories.len().saturating_sub(1),
            specificity,
            allowed_roots: allowed_roots.to_vec(),
        });
    }

    /// The safety checks every path must pass before it is listed.
    fn is_allowed(&self, path: &Path, allowed_roots: &[PathBuf]) -> bool {
        path.exists() && !self.is_whitelisted(path) && is_safe_target(path, allowed_roots)
    }

    /// Sizes the paths in parallel, then records each (dry run) or deletes it.
    /// Deletion stays sequential and keeps the original order.
    fn size_and_apply(&mut self, totals: &mut CategoryTotals, pending: Vec<PathBuf>) {
        if pending.is_empty() {
            return;
        }
        let sizes = walker::sizes(&pending, self.signals);
        if self.signals.is_cancelled() {
            return;
        }
        for (path, size) in pending.into_iter().zip(sizes) {
            if self.options.dry_run {
                totals.add(&path, size);
                continue;
            }
            // An earlier item in this category may have contained this one.
            if fs::symlink_metadata(&path).is_err() {
                continue;
            }
            match remove_existing_path(&path) {
                Ok(()) => totals.add(&path, size),
                Err(error) => self
                    .report
                    .warnings
                    .push(format!("Could not remove {}: {error}", path.display())),
            }
        }
    }

    fn is_whitelisted(&self, path: &Path) -> bool {
        self.whitelist
            .iter()
            .any(|rule| path == rule || path.starts_with(rule))
    }

    fn xdg_cache_home(&self) -> PathBuf {
        env::var_os("XDG_CACHE_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| self.path(scan_config::LINUX_DEFAULT_CACHE_DIR))
    }

    fn base_dir(&self, base: BaseDir) -> PathBuf {
        match base {
            BaseDir::Home => self.home.clone(),
            BaseDir::LocalAppData => env::var_os("LOCALAPPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|| self.path("AppData/Local")),
            BaseDir::RoamingAppData => env::var_os("APPDATA")
                .map(PathBuf::from)
                .unwrap_or_else(|| self.path("AppData/Roaming")),
            BaseDir::Temp => {
                let temp = env::temp_dir();
                if temp.starts_with(&self.home) {
                    temp
                } else {
                    env::var_os("LOCALAPPDATA")
                        .map(PathBuf::from)
                        .unwrap_or_else(|| self.path("AppData/Local"))
                        .join("Temp")
                }
            }
        }
    }

    fn xdg_state_home(&self) -> PathBuf {
        env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| self.path(scan_config::LINUX_DEFAULT_STATE_DIR))
    }

    fn clean_linux_flatpak_caches(&mut self, totals: &mut CategoryTotals) {
        let root = self.path(scan_config::LINUX_FLATPAK_ROOT);
        let Ok(entries) = fs::read_dir(root) else {
            return;
        };

        for entry in entries.flatten() {
            let app_dir = entry.path();
            if !is_plain_dir(&app_dir) {
                continue;
            }

            for path in scan_config::LINUX_FLATPAK_CACHE_DIRS {
                self.remove_contents_of_path(totals, app_dir.join(path));
            }
        }
    }

    fn path(&self, relative: &str) -> PathBuf {
        self.home.join(relative)
    }
}

fn load_whitelist(home: &Path) -> Vec<PathBuf> {
    let mut whitelist = vec![
        home.join("Library/Application Support/MobileSync/Backup"),
        home.join("Library/Mail"),
        home.join("Library/Messages/Attachments"),
        home.join(".ssh"),
        home.join(".gnupg"),
        home.join(".password-store"),
    ];

    for config in [
        home.join(".config/spacey/whitelist"),
        home.join(".config/mole/whitelist"),
    ] {
        let Ok(contents) = fs::read_to_string(config) else {
            continue;
        };
        for line in contents.lines() {
            let trimmed = line.trim();
            if trimmed.is_empty() || trimmed.starts_with('#') || trimmed.contains("..") {
                continue;
            }
            let expanded = if let Some(rest) = trimmed.strip_prefix("~/") {
                home.join(rest)
            } else if trimmed == "~" {
                home.to_path_buf()
            } else {
                PathBuf::from(trimmed)
            };
            if expanded.is_absolute() {
                whitelist.push(expanded);
            }
        }
    }

    whitelist
}

fn is_safe_target(path: &Path, allowed_roots: &[PathBuf]) -> bool {
    let Some(canonical) = canonical_safe_target(path) else {
        return false;
    };

    allowed_roots.iter().any(|root| {
        root.canonicalize()
            .map(|canonical_root| {
                canonical.starts_with(&canonical_root) && canonical != canonical_root
            })
            .unwrap_or(false)
    })
}

fn is_intrinsically_safe_target(path: &Path) -> bool {
    canonical_safe_target(path).is_some()
}

fn canonical_safe_target(path: &Path) -> Option<PathBuf> {
    if !path.is_absolute() || path == Path::new("/") || is_symlink(path) {
        return None;
    }

    let canonical = path.canonicalize().ok()?;
    if canonical.components().count() < 4 {
        return None;
    }

    if [
        "Documents",
        "Desktop",
        "Downloads",
        "Pictures",
        "Movies",
        "Music",
        "Library",
        "Applications",
        ".config",
        ".local",
        ".mozilla",
    ]
    .iter()
    .any(|name| {
        canonical
            .file_name()
            .is_some_and(|file_name| file_name == *name)
    }) {
        return None;
    }

    Some(canonical)
}

fn remove_existing_path(path: &Path) -> io::Result<()> {
    if path.is_dir() && !is_symlink(path) {
        fs::remove_dir_all(path)
    } else {
        fs::remove_file(path)
    }
}

fn path_size(path: &Path) -> io::Result<u64> {
    let metadata = fs::symlink_metadata(path)?;
    if metadata.file_type().is_symlink() {
        return Ok(0);
    }
    if metadata.is_file() {
        return Ok(metadata.len());
    }
    if !metadata.is_dir() {
        return Ok(0);
    }

    let mut total = 0_u64;
    let mut stack = vec![path.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let Ok(entries) = fs::read_dir(dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let child = entry.path();
            let Ok(metadata) = fs::symlink_metadata(&child) else {
                continue;
            };
            if metadata.file_type().is_symlink() {
                continue;
            }
            if metadata.is_dir() {
                stack.push(child);
            } else if metadata.is_file() {
                total = total.saturating_add(metadata.len());
            }
        }
    }
    Ok(total)
}

fn is_plain_dir(path: &Path) -> bool {
    path.is_dir() && !is_symlink(path)
}

fn is_symlink(path: &Path) -> bool {
    fs::symlink_metadata(path)
        .map(|metadata| metadata.file_type().is_symlink())
        .unwrap_or(false)
}

fn is_older_than(path: &Path, days: u64) -> bool {
    let Ok(metadata) = fs::metadata(path) else {
        return false;
    };
    let Ok(modified) = metadata.modified() else {
        return false;
    };
    SystemTime::now()
        .duration_since(modified)
        .map(|age| age >= Duration::from_secs(days.saturating_mul(86_400)))
        .unwrap_or(false)
}

fn is_darwin_runtime_dir(path: &Path) -> bool {
    let text = path.to_string_lossy();
    text.starts_with("/private/var/folders/") || text.starts_with("/var/folders/")
}

#[cfg(not(target_os = "windows"))]
fn process_running(name: &str) -> bool {
    Command::new("pgrep")
        .args(["-x", name])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|status| status.success())
        .unwrap_or(false)
}

#[cfg(target_os = "windows")]
fn process_running(name: &str) -> bool {
    let image_name = if name.to_ascii_lowercase().ends_with(".exe") {
        name.to_string()
    } else {
        format!("{name}.exe")
    };
    Command::new("tasklist")
        .args([
            "/FI",
            &format!("IMAGENAME eq {image_name}"),
            "/FO",
            "CSV",
            "/NH",
        ])
        .output()
        .map(|output| {
            output.status.success()
                && String::from_utf8_lossy(&output.stdout)
                    .to_ascii_lowercase()
                    .contains(&format!("\"{}\"", image_name.to_ascii_lowercase()))
        })
        .unwrap_or(false)
}

fn is_critical_or_data_protected(identifier: &str) -> bool {
    let id = identifier.to_ascii_lowercase();
    id.starts_with("com.apple.security")
        || id.starts_with("com.apple.tcc")
        || id.starts_with("com.apple.safari")
        || id.contains("keychain")
        || id.contains("1password")
        || id.contains("bitwarden")
        || id.contains("keepass")
        || id.contains("signal")
        || id.contains("whatsapp")
        || id.contains("telegram")
        || id.contains("mail")
        || id.contains("messages")
        || id.contains("photos")
        || id.contains("notes")
        || id.contains("calendar")
        || id.contains("contacts")
        || id.contains("mobilebackup")
}

pub fn human_bytes(bytes: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
    let mut value = bytes as f64;
    let mut unit = 0;
    while value >= 1024.0 && unit < UNITS.len() - 1 {
        value /= 1024.0;
        unit += 1;
    }
    if unit == 0 {
        format!("{}{}", bytes, UNITS[unit])
    } else {
        format!("{value:.2}{}", UNITS[unit])
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn report_with(path: &Path, bytes: u64) -> CleanReport {
        CleanReport {
            dry_run: true,
            freed_bytes: bytes,
            items_removed: 1,
            categories: vec![CleanCategoryReport {
                name: "Test caches".into(),
                bytes,
                item_count: 1,
                items: vec![CleanItem {
                    path: path.to_string_lossy().into_owned(),
                    bytes,
                }],
            }],
            warnings: Vec::new(),
        }
    }

    #[test]
    fn safe_targets_must_be_descendants_of_an_allowed_root() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let root = directory.path().join("home");
        let target = root.join("Library/Caches/app/cache.bin");
        fs::create_dir_all(target.parent().expect("target parent")).expect("create cache path");
        fs::write(&target, b"cache").expect("write cache");

        assert!(is_safe_target(&target, std::slice::from_ref(&root)));
        assert!(!is_safe_target(&target, &[directory.path().join("other")]));
        assert!(!is_safe_target(Path::new("/"), std::slice::from_ref(&root)));
    }

    #[test]
    fn apply_clean_deletes_selected_items_and_reports_progress() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let target = directory.path().join("nested/cache/cache.bin");
        fs::create_dir_all(target.parent().expect("target parent")).expect("create cache path");
        fs::write(&target, b"cache").expect("write cache");
        let scan = report_with(&target, 5);
        let mut progress = Vec::new();

        let report =
            apply_clean_with_progress(&scan, &HashSet::new(), |event| progress.push(event));

        assert!(!target.exists());
        assert_eq!(report.items_removed, 1);
        assert_eq!(report.freed_bytes, 5);
        assert_eq!(progress.len(), 1);
        assert_eq!(progress[0].done, progress[0].total);
    }

    #[test]
    fn apply_clean_preserves_excluded_items() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let target = directory.path().join("nested/cache/cache.bin");
        fs::create_dir_all(target.parent().expect("target parent")).expect("create cache path");
        fs::write(&target, b"cache").expect("write cache");
        let scan = report_with(&target, 5);
        let exclusions = HashSet::from([target.to_string_lossy().into_owned()]);

        let report = apply_clean(&scan, &exclusions);

        assert!(target.exists());
        assert_eq!(report.items_removed, 0);
    }

    #[test]
    fn raised_cancel_flag_cancels_scan() {
        let cancel = AtomicBool::new(true);
        let result = scan(
            CleanOptions { dry_run: true },
            ScanHooks {
                cancel: Some(&cancel),
                progress: None,
            },
        );
        assert_eq!(result.unwrap_err(), Cancelled);
    }

    #[test]
    fn exclusions_cover_descendants_only() {
        let exclusions = HashSet::from(["/a/b".to_string()]);
        assert!(is_excluded("/a/b", &exclusions));
        assert!(is_excluded("/a/b/c/d", &exclusions));
        assert!(!is_excluded("/a/bc", &exclusions));
        assert!(!is_excluded("/a", &exclusions));
    }

    #[test]
    fn most_specific_category_wins_and_each_path_counts_once() {
        let directory = tempfile::tempdir().expect("temporary directory");
        let home = directory.path().canonicalize().expect("canonical");
        let caches = home.join("Library/Caches");
        for (path, size) in [
            ("Google/Chrome/Default/cache.bin", 9),
            ("Google/Update/update.bin", 4),
            ("pip/wheel.bin", 7),
            ("other/other.bin", 5),
        ] {
            let file = caches.join(path);
            fs::create_dir_all(file.parent().expect("parent")).expect("create");
            fs::write(&file, vec![0_u8; size]).expect("write");
        }

        let never = AtomicBool::new(false);
        let signals = ScanSignals::new(&never, None);
        let mut cleaner = Cleaner::new(CleanOptions { dry_run: true }, &signals);
        cleaner.home = home.clone();
        cleaner.whitelist.clear();
        // Broad: everything in Library/Caches.
        cleaner.run_category("Broad", |c, t| c.remove_contents_of_path(t, caches.clone()));
        // Specific: a folder nested two levels inside a broad item.
        cleaner.run_category("Browsers", |c, t| {
            c.remove_contents_of_path(t, caches.join("Google/Chrome"));
        });
        cleaner.run_category("Developer", |c, t| {
            c.remove_contents_of_path(t, caches.join("pip"));
        });
        // Same rule again later: ties go to the earlier category.
        cleaner.run_category("Broad again", |c, t| {
            c.remove_contents_of_path(t, caches.clone());
        });
        // A path picked by name beats the broad listing of its parent...
        cleaner.run_category("Named", |c, t| c.remove_path(t, caches.join("other")));
        // ...and ties with listing that path's own contents, so it keeps them.
        cleaner.run_category("Inside named", |c, t| {
            c.remove_contents_of_path(t, caches.join("other"));
        });
        cleaner.finish();

        let report = cleaner.report;
        let by_name: HashMap<&str, Vec<(String, u64)>> = report
            .categories
            .iter()
            .map(|category| {
                let items = category
                    .items
                    .iter()
                    .map(|item| {
                        let relative = Path::new(&item.path)
                            .strip_prefix(&caches)
                            .expect("under caches");
                        (relative.to_string_lossy().into_owned(), item.bytes)
                    })
                    .collect();
                (category.name.as_str(), items)
            })
            .collect();

        assert_eq!(by_name["Broad"], vec![("Google/Update".to_string(), 4)]);
        assert_eq!(
            by_name["Browsers"],
            vec![("Google/Chrome/Default".to_string(), 9)]
        );
        assert_eq!(by_name["Developer"], vec![("pip/wheel.bin".to_string(), 7)]);
        assert_eq!(by_name["Named"], vec![("other".to_string(), 5)]);
        assert_eq!(by_name.len(), 4, "{:?}", by_name.keys());
        assert_eq!(report.freed_bytes, 25);
        assert_eq!(report.items_removed, 4);
        assert_eq!(signals.categories_done(), 6);
    }

    #[test]
    fn human_bytes_uses_binary_units() {
        assert_eq!(human_bytes(512), "512B");
        assert_eq!(human_bytes(1_536), "1.50KB");
    }
}
