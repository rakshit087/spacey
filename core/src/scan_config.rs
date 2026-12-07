//! Declarative scan targets.
//!
//! Keep platform-specific, regenerable cache locations here instead of
//! scattering them through the scanner.  Rules intentionally describe only
//! user-owned files: Spacey can preview and clean these without elevation.

#[derive(Debug, Clone, Copy)]
pub(crate) enum BaseDir {
    Home,
    LocalAppData,
    RoamingAppData,
    Temp,
}

#[derive(Debug, Clone, Copy)]
pub(crate) enum ScanRule {
    /// Preview every direct child of the configured directory.
    Contents { base: BaseDir, path: &'static str },
    /// Preview files directly inside the directory whose names start with one
    /// of the supplied prefixes.
    FilePrefixes {
        base: BaseDir,
        path: &'static str,
        prefixes: &'static [&'static str],
    },
    /// Preview incomplete files in the user's Downloads directory.
    DownloadSuffixes(&'static [&'static str]),
    /// Clean only regenerable cache folders from Chromium profile trees.
    ChromiumProfiles {
        base: BaseDir,
        path: &'static str,
        processes: &'static [&'static str],
    },
    /// Clean only cache directories from Firefox profiles.
    FirefoxProfiles {
        base: BaseDir,
        path: &'static str,
        processes: &'static [&'static str],
    },
}

pub(crate) struct ScanCategory {
    pub(crate) name: &'static str,
    pub(crate) rules: &'static [ScanRule],
}

pub(crate) struct GuardedPaths {
    pub(crate) processes: &'static [&'static str],
    pub(crate) paths: &'static [&'static str],
}

pub(crate) struct BrowserProfiles {
    pub(crate) processes: &'static [&'static str],
    pub(crate) paths: &'static [&'static str],
}

pub(crate) struct OldVersionRoot {
    pub(crate) process: &'static str,
    pub(crate) path: &'static str,
}

// macOS and Linux use the same shared deletion engine as Windows. Their
// straightforward path sets live here; code remains in `cleaner.rs` only for
// scans that need traversal, age checks, or operating-system commands.
pub(crate) const MACOS_RECENT_FILES: &[&str] = &[
    "com.apple.LSSharedFileList.RecentApplications.sfl2",
    "com.apple.LSSharedFileList.RecentDocuments.sfl2",
    "com.apple.LSSharedFileList.RecentServers.sfl2",
    "com.apple.LSSharedFileList.RecentHosts.sfl2",
    "com.apple.LSSharedFileList.RecentApplications.sfl",
    "com.apple.LSSharedFileList.RecentDocuments.sfl",
    "com.apple.LSSharedFileList.RecentServers.sfl",
    "com.apple.LSSharedFileList.RecentHosts.sfl",
];

pub(crate) const INCOMPLETE_DOWNLOAD_SUFFIXES: &[&str] =
    &[".download", ".crdownload", ".part", ".tmp"];
pub(crate) const DOWNLOADS_DIR: &str = "Downloads";
pub(crate) const MACOS_APPLICATIONS_ROOT: &str = "/Applications";
pub(crate) const LINUX_DEFAULT_CACHE_DIR: &str = ".cache";
pub(crate) const LINUX_DEFAULT_STATE_DIR: &str = ".local/state";
pub(crate) const MACOS_LIBRARY_CACHES_DIR: &str = "Library/Caches";
pub(crate) const MACOS_RECENT_DIR: &str = "Library/Application Support/com.apple.sharedfilelist";
pub(crate) const MACOS_RECENT_PREFERENCES: &str = "Library/Preferences/com.apple.recentitems.plist";
pub(crate) const MACOS_APPLICATION_SUPPORT_DIR: &str = "Library/Application Support";
pub(crate) const MACOS_CONTAINERS_DIR: &str = "Library/Containers";
pub(crate) const MACOS_GROUP_CONTAINERS_DIR: &str = "Library/Group Containers";
pub(crate) const MACOS_CONTAINER_CACHE_DIR: &str = "Data/Library/Caches";
pub(crate) const MACOS_GROUP_CACHE_DIRS: &[&str] = &[
    "Logs",
    "Library/Logs",
    "tmp",
    "Library/tmp",
    "Caches",
    "Library/Caches",
];
pub(crate) const MACOS_CONFIGURATOR_GROUP_SUFFIX: &str = ".group.com.apple.configurator";
pub(crate) const LINUX_FIREFOX_PROFILES: &str = ".mozilla/firefox";
pub(crate) const MACOS_FIREFOX_PROFILES: &str = "Library/Application Support/Firefox/Profiles";
pub(crate) const LINUX_RECENT_FILE: &str = ".local/share/recently-used.xbel";
pub(crate) const LINUX_TRASH_FILES: &str = ".local/share/Trash/files";
pub(crate) const LINUX_FLATPAK_ROOT: &str = ".var/app";
pub(crate) const LINUX_FLATPAK_CACHE_DIRS: &[&str] =
    &["cache", ".cache", "config/Code Cache", "config/GPUCache"];
pub(crate) const GRADLE_CACHE_DIR: &str = ".gradle/caches";
pub(crate) const GRADLE_LOCK_DIR: &str = ".gradle/caches/modules-2/files-2.1";
pub(crate) const MACOS_USER_CONTENTS: &[&str] = &["Library/Caches", "Library/Logs", ".Trash"];
pub(crate) const MACOS_MAIL_DOWNLOADS: &[&str] = &[
    "Library/Mail Downloads",
    "Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
];
pub(crate) const LINUX_HOME_USER_CONTENTS: &[&str] = &[
    ".thumbnails",
    ".local/share/Trash/files",
    ".local/share/Trash/info",
];
pub(crate) const LINUX_XDG_CACHE_CONTENTS: &[&str] = &[
    "thumbnails",
    "fontconfig",
    "mesa_shader_cache",
    "tracker",
    "tracker3",
];

pub(crate) const MACOS_APP_CACHES: &[&str] = &[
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
];

pub(crate) const MACOS_BROWSER_CACHES: &[&str] = &[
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
];

pub(crate) const MACOS_CHROMIUM_PROFILES: &[BrowserProfiles] = &[
    BrowserProfiles {
        processes: &["Google Chrome"],
        paths: &["Library/Application Support/Google/Chrome"],
    },
    BrowserProfiles {
        processes: &["Arc"],
        paths: &[
            "Library/Application Support/Arc",
            "Library/Application Support/Arc/User Data",
        ],
    },
    BrowserProfiles {
        processes: &["Brave Browser"],
        paths: &["Library/Application Support/BraveSoftware/Brave-Browser"],
    },
    BrowserProfiles {
        processes: &["Vivaldi"],
        paths: &["Library/Application Support/Vivaldi"],
    },
];

pub(crate) const LINUX_CHROMIUM_PROFILES: &[BrowserProfiles] = &[
    BrowserProfiles {
        processes: &["chrome", "google-chrome"],
        paths: &[
            ".config/google-chrome",
            ".config/google-chrome-beta",
            ".config/chromium",
        ],
    },
    BrowserProfiles {
        processes: &["brave", "brave-browser"],
        paths: &[".config/BraveSoftware/Brave-Browser"],
    },
    BrowserProfiles {
        processes: &["microsoft-edge"],
        paths: &[".config/microsoft-edge"],
    },
    BrowserProfiles {
        processes: &["vivaldi"],
        paths: &[".config/vivaldi"],
    },
];

pub(crate) const MACOS_OLD_CHROMIUM_VERSIONS: &[OldVersionRoot] = &[
    OldVersionRoot {
        process: "Google Chrome",
        path: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions",
    },
    OldVersionRoot {
        process: "Microsoft Edge",
        path: "/Applications/Microsoft Edge.app/Contents/Frameworks/Microsoft Edge Framework.framework/Versions",
    },
    OldVersionRoot {
        process: "Brave Browser",
        path: "/Applications/Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Versions",
    },
];

pub(crate) const MACOS_CLOUD_OFFICE_CACHES: &[&str] = &[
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
];

pub(crate) const MACOS_GUARDED_CLOUD_CACHES: &[GuardedPaths] = &[
    GuardedPaths {
        processes: &["Dropbox"],
        paths: &["Library/Caches/com.getdropbox.dropbox"],
    },
    GuardedPaths {
        processes: &["Google Drive"],
        paths: &["Library/Caches/com.google.GoogleDrive"],
    },
    GuardedPaths {
        processes: &["OneDrive"],
        paths: &["Library/Caches/com.microsoft.OneDrive"],
    },
];

pub(crate) const MACOS_DEVELOPER_CACHES: &[&str] = &[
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
];

pub(crate) const MACOS_APPLICATION_CACHES: &[&str] = &[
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
];

pub(crate) const MACOS_VIRTUALIZATION_CACHES: &[&str] = &[
    "Library/Caches/com.vmware.fusion",
    "Library/Caches/com.utmapp.UTM",
    "Library/Containers/com.utmapp.UTM/Data/Library/Caches",
    "Library/Containers/com.utmapp.UTM/Data/tmp",
    "VirtualBox VMs/.cache",
    "Library/Caches/lima/download/by-url-sha256",
    ".vagrant.d/tmp",
];

pub(crate) const MACOS_FIRMWARE_DIRS: &[&str] = &[
    "Library/iTunes/iPhone Software Updates",
    "Library/iTunes/iPad Software Updates",
    "Library/iTunes/iPod Software Updates",
];

pub(crate) const LINUX_BROWSER_CACHES: &[&str] = &[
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
];

pub(crate) const LINUX_DEVELOPER_CACHES: &[&str] = &[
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
];

pub(crate) const LINUX_APPLICATION_CACHES: &[&str] = &[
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
];

pub(crate) const CHROMIUM_CACHE_MARKERS: &[&str] = &[
    "Application Cache",
    "Code Cache",
    "GPUCache",
    "DawnCache",
    "GrShaderCache",
    "GraphiteDawnCache",
    "Service Worker/CacheStorage",
    "Crashpad/completed",
];

pub(crate) const APPLICATION_SUPPORT_CACHE_MARKERS: &[&str] = &[
    "Code Cache",
    "GPUCache",
    "DawnCache",
    "GrShaderCache",
    "GraphiteDawnCache",
    "DawnGraphiteCache",
    "DawnWebGPUCache",
    "Crashpad/completed",
];

// Windows coverage is derived from the conservative cache portions of
// BleachBit's CleanerML definitions and FluentCleaner's Winapp2-based scanner.
// Browser history, cookies, credentials, registry keys, Defender quarantine,
// Windows Update, and other user data are deliberately out of scope.
pub(crate) const WINDOWS_CATEGORIES: &[ScanCategory] = &[
    ScanCategory {
        name: "Temporary files",
        rules: &[
            ScanRule::Contents {
                base: BaseDir::Temp,
                path: "",
            },
            ScanRule::Contents {
                base: BaseDir::LocalAppData,
                path: "CrashDumps",
            },
            ScanRule::Contents {
                base: BaseDir::LocalAppData,
                path: "D3DSCache",
            },
            ScanRule::Contents {
                base: BaseDir::LocalAppData,
                path: "Microsoft/Windows/INetCache",
            },
            ScanRule::DownloadSuffixes(INCOMPLETE_DOWNLOAD_SUFFIXES),
        ],
    },
    ScanCategory {
        name: "Explorer caches",
        rules: &[ScanRule::FilePrefixes {
            base: BaseDir::LocalAppData,
            path: "Microsoft/Windows/Explorer",
            prefixes: &["thumbcache_", "iconcache_"],
        }],
    },
    ScanCategory {
        name: "Browsers",
        rules: &[
            ScanRule::ChromiumProfiles {
                base: BaseDir::LocalAppData,
                path: "Google/Chrome/User Data",
                processes: &["chrome"],
            },
            ScanRule::ChromiumProfiles {
                base: BaseDir::LocalAppData,
                path: "Microsoft/Edge/User Data",
                processes: &["msedge"],
            },
            ScanRule::ChromiumProfiles {
                base: BaseDir::LocalAppData,
                path: "BraveSoftware/Brave-Browser/User Data",
                processes: &["brave"],
            },
            ScanRule::ChromiumProfiles {
                base: BaseDir::LocalAppData,
                path: "Chromium/User Data",
                processes: &["chromium"],
            },
            ScanRule::ChromiumProfiles {
                base: BaseDir::LocalAppData,
                path: "Vivaldi/User Data",
                processes: &["vivaldi"],
            },
            ScanRule::FirefoxProfiles {
                base: BaseDir::LocalAppData,
                path: "Mozilla/Firefox/Profiles",
                processes: &["firefox"],
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Opera Software/Opera Stable/Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Opera Software/Opera Stable/Code Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Opera Software/Opera Stable/GPUCache",
            },
        ],
    },
    ScanCategory {
        name: "Developer tools",
        rules: &[
            ScanRule::Contents {
                base: BaseDir::Home,
                path: ".npm/_cacache",
            },
            ScanRule::Contents {
                base: BaseDir::Home,
                path: ".cache/yarn",
            },
            ScanRule::Contents {
                base: BaseDir::Home,
                path: ".cargo/registry/cache",
            },
            ScanRule::Contents {
                base: BaseDir::Home,
                path: ".cargo/git/checkouts",
            },
            ScanRule::Contents {
                base: BaseDir::Home,
                path: ".gradle/caches",
            },
            ScanRule::Contents {
                base: BaseDir::LocalAppData,
                path: "pip/Cache",
            },
            ScanRule::Contents {
                base: BaseDir::LocalAppData,
                path: "NuGet/v3-cache",
            },
            ScanRule::Contents {
                base: BaseDir::LocalAppData,
                path: "NuGet/plugins-cache",
            },
        ],
    },
    ScanCategory {
        name: "Application caches",
        rules: &[
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "discord/Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "discord/Code Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "discord/GPUCache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Slack/Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Slack/Code Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Slack/GPUCache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Code/Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Code/CachedData",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Code/Code Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Code/GPUCache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Cursor/Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Cursor/CachedData",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Cursor/Code Cache",
            },
            ScanRule::Contents {
                base: BaseDir::RoamingAppData,
                path: "Cursor/GPUCache",
            },
            ScanRule::Contents {
                base: BaseDir::LocalAppData,
                path: "Microsoft/Teams/Cache",
            },
            ScanRule::Contents {
                base: BaseDir::LocalAppData,
                path: "Spotify/Storage",
            },
        ],
    },
];

#[cfg(test)]
mod tests {
    use std::path::Path;

    use super::*;

    #[test]
    fn windows_rules_are_relative_and_named() {
        assert!(!WINDOWS_CATEGORIES.is_empty());
        for category in WINDOWS_CATEGORIES {
            assert!(!category.name.trim().is_empty());
            assert!(!category.rules.is_empty());
            for rule in category.rules {
                let path = match rule {
                    ScanRule::Contents { path, .. }
                    | ScanRule::FilePrefixes { path, .. }
                    | ScanRule::ChromiumProfiles { path, .. }
                    | ScanRule::FirefoxProfiles { path, .. } => Some(*path),
                    ScanRule::DownloadSuffixes(_) => None,
                };
                if let Some(path) = path {
                    assert!(!Path::new(path).is_absolute(), "absolute scan rule: {path}");
                    assert!(
                        !Path::new(path)
                            .components()
                            .any(|part| matches!(part, std::path::Component::ParentDir)),
                        "parent traversal in scan rule: {path}"
                    );
                }
            }
        }
    }
}
