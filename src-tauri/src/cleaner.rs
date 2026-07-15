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
    collections::HashSet,
    env, fs, io,
    path::{Path, PathBuf},
    process::Command,
    time::{Duration, SystemTime},
};

use serde::Serialize;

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

impl CategoryTotals {
    fn add(&mut self, path: &Path, bytes: u64) {
        self.bytes = self.bytes.saturating_add(bytes);
        self.items.push(CleanItem {
            path: path.to_string_lossy().to_string(),
            bytes,
        });
    }
}

pub fn run_clean() -> CleanReport {
    run_clean_with_options(CleanOptions::default())
}

pub fn run_clean_with_options(options: CleanOptions) -> CleanReport {
    let mut cleaner = Cleaner::new(options);
    cleaner.run();
    cleaner.report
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
        .filter(|item| !exclusions.contains(&item.path))
        .count();
    let mut done = 0_usize;
    let mut freed = 0_u64;

    for category in &scan.categories {
        let mut bytes = 0_u64;
        let mut items = Vec::new();

        for item in &category.items {
            if exclusions.contains(&item.path) {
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

struct Cleaner {
    home: PathBuf,
    options: CleanOptions,
    whitelist: Vec<PathBuf>,
    report: CleanReport,
}

impl Cleaner {
    fn new(options: CleanOptions) -> Self {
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
        }
    }

    fn run(&mut self) {
        if self.home.as_os_str().is_empty() {
            self.report
                .warnings
                .push("Home directory could not be resolved; no files were scanned.".into());
            return;
        }

        if cfg!(target_os = "macos") {
            self.run_macos();
        } else if cfg!(target_os = "linux") {
            self.run_linux();
        } else {
            self.report
                .warnings
                .push("This platform is not supported; no files were scanned.".into());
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

    fn run_category(&mut self, name: &str, f: impl FnOnce(&mut Self, &mut CategoryTotals)) {
        let mut totals = CategoryTotals::default();
        f(self, &mut totals);
        if !totals.items.is_empty() {
            self.report.freed_bytes = self.report.freed_bytes.saturating_add(totals.bytes);
            self.report.items_removed += totals.items.len();
            self.report.categories.push(CleanCategoryReport {
                name: name.to_string(),
                bytes: totals.bytes,
                item_count: totals.items.len(),
                items: totals.items,
            });
        }
    }

    fn clean_user_essentials(&mut self, totals: &mut CategoryTotals) {
        self.clean_contents(totals, "Library/Caches");
        self.clean_contents(totals, "Library/Logs");
        self.clean_contents(totals, ".Trash");

        let recent_dir = self.path("Library/Application Support/com.apple.sharedfilelist");
        for file_name in [
            "com.apple.LSSharedFileList.RecentApplications.sfl2",
            "com.apple.LSSharedFileList.RecentDocuments.sfl2",
            "com.apple.LSSharedFileList.RecentServers.sfl2",
            "com.apple.LSSharedFileList.RecentHosts.sfl2",
            "com.apple.LSSharedFileList.RecentApplications.sfl",
            "com.apple.LSSharedFileList.RecentDocuments.sfl",
            "com.apple.LSSharedFileList.RecentServers.sfl",
            "com.apple.LSSharedFileList.RecentHosts.sfl",
        ] {
            self.remove_path(totals, recent_dir.join(file_name));
        }
        self.remove_path(
            totals,
            self.path("Library/Preferences/com.apple.recentitems.plist"),
        );

        self.clean_download_suffix(totals, ".download");
        self.clean_download_suffix(totals, ".crdownload");
        self.clean_download_suffix(totals, ".part");

        if !process_running("Mail") {
            self.clean_old_files(totals, self.path("Library/Mail Downloads"), 30);
            self.clean_old_files(
                totals,
                self.path("Library/Containers/com.apple.mail/Data/Library/Mail Downloads"),
                30,
            );
        }

        self.clean_darwin_runtime(totals);
    }

    fn clean_linux_user_caches(&mut self, totals: &mut CategoryTotals) {
        self.clean_contents_at(totals, self.path(".thumbnails"));
        self.clean_contents_at(totals, self.xdg_cache_home().join("thumbnails"));
        self.clean_contents_at(totals, self.xdg_cache_home().join("fontconfig"));
        self.clean_contents_at(totals, self.xdg_cache_home().join("mesa_shader_cache"));
        self.clean_contents_at(totals, self.xdg_cache_home().join("tracker"));
        self.clean_contents_at(totals, self.xdg_cache_home().join("tracker3"));
        self.clean_contents_at(totals, self.path(".local/share/Trash/files"));
        self.clean_contents_at(totals, self.path(".local/share/Trash/info"));

        self.clean_download_suffix(totals, ".download");
        self.clean_download_suffix(totals, ".crdownload");
        self.clean_download_suffix(totals, ".part");
        self.clean_download_suffix(totals, ".tmp");
    }

    fn clean_app_caches(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            "Library/Saved Application State",
            "Library/Caches/com.apple.photoanalysisd",
            "Library/Caches/com.apple.akd",
            "Library/Caches/com.apple.WebKit.Networking",
            "Library/DiagnosticReports",
            "Library/Caches/com.apple.QuickLook.thumbnailcache",
            "Library/Caches/Quick Look",
            "Library/IdentityCaches",
            "Library/Suggestions",
            "Library/Calendars/Calendar Cache",
            "Library/Messages/StickerCache",
            "Library/Messages/Caches/Previews/Attachments",
            "Library/Messages/Caches/Previews/StickerCache",
            "Library/Containers/com.apple.wallpaper.agent/Data/Library/Caches",
            "Library/Containers/com.apple.mediaanalysisd/Data/Library/Caches",
            "Library/Containers/com.apple.mediaanalysisd/Data/tmp",
            "Library/Containers/com.apple.AppStore/Data/Library/Caches",
            "Library/Containers/com.apple.configurator.xpc.InternetService/Data/tmp",
            "Library/Containers/com.apple.wallpaper.extension.aerials/Data/tmp",
            "Library/Containers/com.apple.geod/Data/tmp",
            "Library/Containers/com.apple.stocks/Data/Library/Caches",
            "Library/Caches/com.apple.helpd",
            "Library/Caches/GeoServices",
            "Library/Caches/com.apple.AppleMediaServices",
            "Library/Caches/com.apple.duetexpertd",
            "Library/Caches/com.apple.parsecd",
            "Library/Caches/com.apple.python",
            "Library/Caches/com.apple.e5rt.e5bundlecache",
        ] {
            self.clean_contents(totals, relative);
        }

        self.clean_children_with_prefix(
            totals,
            self.path("Library/Caches"),
            "com.apple.iconservices",
        );
        self.clean_container_caches(totals);
        self.clean_group_container_caches(totals);
    }

    fn clean_linux_browsers(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            ".cache/mozilla/firefox",
            ".cache/google-chrome",
            ".cache/google-chrome-beta",
            ".cache/chromium",
            ".cache/BraveSoftware/Brave-Browser",
            ".cache/microsoft-edge",
            ".cache/vivaldi",
            ".cache/opera",
            ".cache/zen",
            ".cache/qutebrowser",
            ".cache/puppeteer",
        ] {
            self.clean_contents(totals, relative);
        }

        if !process_running("chrome") && !process_running("google-chrome") {
            self.clean_chromium_profiles(totals, ".config/google-chrome");
            self.clean_chromium_profiles(totals, ".config/google-chrome-beta");
            self.clean_chromium_profiles(totals, ".config/chromium");
        }
        if !process_running("brave") && !process_running("brave-browser") {
            self.clean_chromium_profiles(totals, ".config/BraveSoftware/Brave-Browser");
        }
        if !process_running("microsoft-edge") {
            self.clean_chromium_profiles(totals, ".config/microsoft-edge");
        }
        if !process_running("vivaldi") {
            self.clean_chromium_profiles(totals, ".config/vivaldi");
        }
        if !process_running("firefox") {
            self.clean_profile_cache2(totals, ".mozilla/firefox");
        }
    }

    fn clean_browsers(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            "Library/Caches/com.apple.Safari",
            "Library/Caches/Google/Chrome",
            "Library/Application Support/Google/GoogleUpdater/crx_cache",
            "Library/Caches/Chromium",
            ".cache/puppeteer",
            "Library/Caches/com.microsoft.edgemac",
            "Library/Caches/company.thebrowser.Browser",
            "Library/Caches/company.thebrowser.dia",
            "Library/Caches/BraveSoftware/Brave-Browser",
            "Library/Caches/net.imput.helium",
            "Library/Caches/Yandex/YandexBrowser",
            "Library/Caches/Firefox",
            "Library/Caches/com.operasoftware.Opera",
            "Library/Caches/com.vivaldi.Vivaldi",
            "Library/Caches/Comet",
            "Library/Caches/com.kagi.kagimacOS",
            "Library/Caches/zen",
            "Library/Caches/com.tencent.QQBrowser3",
        ] {
            self.clean_contents(totals, relative);
        }

        if !process_running("Google Chrome") {
            self.clean_chromium_profiles(totals, "Library/Application Support/Google/Chrome");
        }
        if !process_running("Arc") {
            self.clean_chromium_profiles(totals, "Library/Application Support/Arc");
            self.clean_chromium_profiles(totals, "Library/Application Support/Arc/User Data");
        }
        if !process_running("Brave Browser") {
            self.clean_chromium_profiles(
                totals,
                "Library/Application Support/BraveSoftware/Brave-Browser",
            );
        }
        if !process_running("Vivaldi") {
            self.clean_chromium_profiles(totals, "Library/Application Support/Vivaldi");
        }
        if !process_running("Firefox") {
            self.clean_profile_cache2(totals, "Library/Application Support/Firefox/Profiles");
        }

        self.clean_old_chromium_versions(
            totals,
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions",
            "Google Chrome",
        );
        self.clean_old_chromium_versions(
            totals,
            "/Applications/Microsoft Edge.app/Contents/Frameworks/Microsoft Edge Framework.framework/Versions",
            "Microsoft Edge",
        );
        self.clean_old_chromium_versions(
            totals,
            "/Applications/Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Versions",
            "Brave Browser",
        );
    }

    fn clean_cloud_and_office(&mut self, totals: &mut CategoryTotals) {
        if !process_running("Dropbox") {
            self.clean_children_with_prefix(totals, self.path("Library/Caches"), "com.dropbox.");
            self.clean_contents(totals, "Library/Caches/com.getdropbox.dropbox");
        }
        if !process_running("Google Drive") {
            self.clean_contents(totals, "Library/Caches/com.google.GoogleDrive");
        }
        if !process_running("OneDrive") {
            self.clean_contents(totals, "Library/Caches/com.microsoft.OneDrive");
        }

        for relative in [
            "Library/Caches/com.baidu.netdisk",
            "Library/Caches/com.alibaba.teambitiondisk",
            "Library/Caches/com.box.desktop",
            "Library/Caches/com.microsoft.Word",
            "Library/Containers/com.microsoft.Word/Data/Library/Caches",
            "Library/Containers/com.microsoft.Word/Data/tmp",
            "Library/Containers/com.microsoft.Word/Data/Library/Logs",
            "Library/Caches/com.microsoft.Excel",
            "Library/Containers/com.microsoft.Excel/Data/Library/Caches",
            "Library/Containers/com.microsoft.Excel/Data/tmp",
            "Library/Containers/com.microsoft.Excel/Data/Library/Logs",
            "Library/Caches/com.microsoft.Powerpoint",
            "Library/Caches/com.microsoft.Outlook",
            "Library/Caches/com.kingsoft.wpsoffice.mac",
            "Library/Caches/org.mozilla.thunderbird",
            "Library/Caches/com.apple.mail",
        ] {
            self.clean_contents(totals, relative);
        }
        self.clean_children_with_prefix(totals, self.path("Library/Caches"), "com.apple.iWork.");
    }

    fn clean_developer_tools(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            "Library/Developer/Xcode/DerivedData",
            "Library/Developer/Xcode/iOS Device Logs",
            "Library/Developer/Xcode/Products",
            "Library/Developer/Xcode/DocumentationCache",
            "Library/Developer/CoreSimulator/Caches",
            "Library/Caches/org.swift.swiftpm",
            "Library/Caches/pip",
            "Library/Caches/go-build",
            ".npm/_cacache",
            ".cache/yarn",
            ".cache/pip",
            ".cache/go-build",
            ".cache/huggingface/hub/.locks",
            ".cargo/registry/cache",
            ".cargo/git/checkouts",
            ".dartServer/.analysis-driver",
            ".pub-cache/_temp",
        ] {
            self.clean_contents(totals, relative);
        }
        self.clean_children_with_prefix(totals, self.path(".gradle/caches"), "build-cache-");
        self.clean_children_with_suffix(
            totals,
            self.path(".gradle/caches/modules-2/files-2.1"),
            ".lock",
        );
    }

    fn clean_linux_developer_tools(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            ".cache/pip",
            ".cache/pypoetry",
            ".cache/go-build",
            ".cache/yarn",
            ".cache/npm",
            ".npm/_cacache",
            ".cache/pnpm",
            ".cache/huggingface/hub/.locks",
            ".cargo/registry/cache",
            ".cargo/git/checkouts",
            ".gradle/caches",
            ".gradle/daemon",
            ".m2/repository/.cache",
            ".dartServer/.analysis-driver",
            ".pub-cache/_temp",
            ".cache/sccache",
            ".cache/pre-commit",
        ] {
            self.clean_contents(totals, relative);
        }
    }

    fn clean_application_caches(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            "Library/Caches/com.spotify.client",
            "Library/Caches/com.tinyspeck.slackmacgap",
            "Library/Caches/com.discordapp.Discord",
            "Library/Caches/com.figma.Desktop",
            "Library/Caches/com.raycast.macos",
            "Library/Caches/com.runningwithcrayons.Alfred",
            "Library/Caches/com.adobe.acc.AdobeCreativeCloud",
            "Library/Caches/com.apple.dt.Xcode",
            "Library/Caches/com.jetbrains.toolbox",
            "Library/Caches/JetBrains",
            "Library/Caches/com.electron.docker-frontend",
            "Library/Caches/com.docker.docker",
        ] {
            self.clean_contents(totals, relative);
        }
    }

    fn clean_linux_application_caches(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            ".cache/discord",
            ".config/discord/Cache",
            ".config/discord/Code Cache",
            ".config/discord/GPUCache",
            ".cache/Slack",
            ".config/Slack/Cache",
            ".config/Slack/Code Cache",
            ".config/Slack/GPUCache",
            ".cache/Code",
            ".config/Code/Cache",
            ".config/Code/CachedData",
            ".config/Code/Code Cache",
            ".config/Code/GPUCache",
            ".cache/spotify",
            ".cache/JetBrains",
            ".cache/teams-for-linux",
            ".cache/libreoffice",
            ".cache/thunderbird",
        ] {
            self.clean_contents(totals, relative);
        }

        self.clean_linux_flatpak_caches(totals);
    }

    fn clean_linux_trash_and_leftovers(&mut self, totals: &mut CategoryTotals) {
        self.clean_contents_at(totals, self.xdg_state_home().join("Trash/files"));
        self.clean_contents_at(totals, self.xdg_state_home().join("Trash/info"));
        self.remove_path(totals, self.path(".local/share/recently-used.xbel"));
        self.clean_old_files(totals, self.path(".local/share/Trash/files"), 30);
    }

    fn clean_virtualization(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            "Library/Caches/com.vmware.fusion",
            "Library/Caches/com.utmapp.UTM",
            "Library/Containers/com.utmapp.UTM/Data/Library/Caches",
            "Library/Containers/com.utmapp.UTM/Data/tmp",
            "VirtualBox VMs/.cache",
            "Library/Caches/lima/download/by-url-sha256",
            ".vagrant.d/tmp",
        ] {
            self.clean_contents(totals, relative);
        }
        self.clean_children_with_prefix(totals, self.path("Library/Caches"), "com.parallels.");
    }

    fn clean_application_support(&mut self, totals: &mut CategoryTotals) {
        let root = self.path("Library/Application Support");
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

            let markers = [
                "Code Cache",
                "GPUCache",
                "DawnCache",
                "GrShaderCache",
                "GraphiteDawnCache",
                "DawnGraphiteCache",
                "DawnWebGPUCache",
                "Crashpad/completed",
            ];

            let has_regenerable_marker = markers.iter().any(|marker| app_dir.join(marker).exists());
            for marker in markers {
                self.remove_contents_of_path(totals, app_dir.join(marker));
            }

            if has_regenerable_marker {
                self.remove_contents_of_path(totals, app_dir.join("Cache"));
                self.remove_contents_of_path(totals, app_dir.join("CachedData"));
            }
        }
    }

    fn clean_cached_device_firmware(&mut self, totals: &mut CategoryTotals) {
        for relative in [
            "Library/iTunes/iPhone Software Updates",
            "Library/iTunes/iPad Software Updates",
            "Library/iTunes/iPod Software Updates",
        ] {
            self.clean_files_with_suffix(totals, self.path(relative), ".ipsw");
        }

        let group_containers = self.path("Library/Group Containers");
        let Ok(entries) = fs::read_dir(group_containers) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if !is_plain_dir(&path) {
                continue;
            }
            let name = entry.file_name().to_string_lossy().to_string();
            if name.ends_with(".group.com.apple.configurator") {
                self.clean_tree_files_with_suffix(totals, path, ".ipsw");
            }
        }
    }

    fn clean_container_caches(&mut self, totals: &mut CategoryTotals) {
        let containers_dir = self.path("Library/Containers");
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
            self.remove_contents_of_path(totals, container_dir.join("Data/Library/Caches"));
        }
    }

    fn clean_group_container_caches(&mut self, totals: &mut CategoryTotals) {
        let group_containers_dir = self.path("Library/Group Containers");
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

            self.remove_contents_of_path(totals, container_dir.join("Logs"));
            self.remove_contents_of_path(totals, container_dir.join("Library/Logs"));

            if !is_critical_or_data_protected(&container_id) {
                self.remove_contents_of_path(totals, container_dir.join("tmp"));
                self.remove_contents_of_path(totals, container_dir.join("Library/tmp"));
                self.remove_contents_of_path(totals, container_dir.join("Caches"));
                self.remove_contents_of_path(totals, container_dir.join("Library/Caches"));
            }
        }
    }

    fn clean_chromium_profiles(&mut self, totals: &mut CategoryTotals, relative_root: &str) {
        let root = self.path(relative_root);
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
            self.remove_contents_of_path(totals, root.join(relative));
        }

        let Ok(entries) = fs::read_dir(root) else {
            return;
        };
        for entry in entries.flatten() {
            let profile = entry.path();
            if !is_plain_dir(&profile) {
                continue;
            }
            for relative in [
                "Application Cache",
                "Code Cache",
                "GPUCache",
                "DawnCache",
                "GrShaderCache",
                "GraphiteDawnCache",
                "Service Worker/CacheStorage",
                "Crashpad/completed",
            ] {
                self.remove_contents_of_path(totals, profile.join(relative));
            }
        }
    }

    fn clean_profile_cache2(&mut self, totals: &mut CategoryTotals, relative_root: &str) {
        let root = self.path(relative_root);
        let Ok(entries) = fs::read_dir(root) else {
            return;
        };
        for entry in entries.flatten() {
            self.remove_contents_of_path(totals, entry.path().join("cache2"));
        }
    }

    fn clean_old_chromium_versions(
        &mut self,
        totals: &mut CategoryTotals,
        versions_dir: &str,
        process_name: &str,
    ) {
        if process_running(process_name) {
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
            self.remove_path_with_roots(totals, path, &[PathBuf::from("/Applications")]);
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
        self.clean_files_with_suffix(totals, self.path("Downloads"), suffix);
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
        if !is_plain_dir(&path) {
            return;
        }
        let Ok(entries) = fs::read_dir(path) else {
            return;
        };
        for entry in entries.flatten() {
            self.remove_path(totals, entry.path());
        }
    }

    fn remove_path(&mut self, totals: &mut CategoryTotals, path: PathBuf) {
        let roots = [self.home.clone()];
        self.remove_path_with_roots(totals, path, &roots);
    }

    fn remove_path_with_roots(
        &mut self,
        totals: &mut CategoryTotals,
        path: PathBuf,
        allowed_roots: &[PathBuf],
    ) {
        if !path.exists() || self.is_whitelisted(&path) || !is_safe_target(&path, allowed_roots) {
            return;
        }

        let size = path_size(&path).unwrap_or(0);
        if self.options.dry_run {
            totals.add(&path, size);
            return;
        }

        match remove_existing_path(&path) {
            Ok(()) => totals.add(&path, size),
            Err(error) => self
                .report
                .warnings
                .push(format!("Could not remove {}: {error}", path.display())),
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
            .unwrap_or_else(|| self.path(".cache"))
    }

    fn xdg_state_home(&self) -> PathBuf {
        env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| self.path(".local/state"))
    }

    fn clean_linux_flatpak_caches(&mut self, totals: &mut CategoryTotals) {
        let root = self.path(".var/app");
        let Ok(entries) = fs::read_dir(root) else {
            return;
        };

        for entry in entries.flatten() {
            let app_dir = entry.path();
            if !is_plain_dir(&app_dir) {
                continue;
            }

            self.remove_contents_of_path(totals, app_dir.join("cache"));
            self.remove_contents_of_path(totals, app_dir.join(".cache"));
            self.remove_contents_of_path(totals, app_dir.join("config").join("Code Cache"));
            self.remove_contents_of_path(totals, app_dir.join("config").join("GPUCache"));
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

fn process_running(name: &str) -> bool {
    Command::new("pgrep")
        .args(["-x", name])
        .status()
        .map(|status| status.success())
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
    fn human_bytes_uses_binary_units() {
        assert_eq!(human_bytes(512), "512B");
        assert_eq!(human_bytes(1_536), "1.50KB");
    }
}
