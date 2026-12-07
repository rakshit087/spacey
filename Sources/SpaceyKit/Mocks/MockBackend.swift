import Foundation

/// In-memory cleaner with realistic sample data, for previews, tests and `SPACEY_MOCK=1`.
/// A scan ticks through eight categories over about two seconds and can be cancelled; a clean
/// takes about a second and a half and updates the lifetime stats. Nothing on disk is touched.
public final class MockBackend: CleanerBackend, @unchecked Sendable {
    /// Rough length of a scan and a clean, in seconds. Tests pass 0.
    public let scanDuration: Double
    public let cleanDuration: Double

    private let lock = NSLock()
    private var persisted: SpaceyState
    private var lastScan: CleanReport?
    private var cancelled = false
    /// Paths cleaned before; they come back much smaller on the next scan.
    private var cleaned: Set<String> = []
    private let home: String

    /// `history: false` starts with no past cleans (a first launch).
    public init(scanDuration: Double = 2, cleanDuration: Double = 1.5, history: Bool = true,
                home: String = NSHomeDirectory()) {
        self.scanDuration = scanDuration
        self.cleanDuration = cleanDuration
        self.home = home
        persisted = history ? Self.sampleState() : SpaceyState()
    }

    public func state() async throws -> SpaceyState {
        locked { persisted }
    }

    public func scan(progress: @escaping @Sendable (ScanProgress) -> Void) async throws -> CleanReport {
        locked { cancelled = false; lastScan = nil }
        let categories = locked { Self.sampleCategories(home: home, cleaned: cleaned) }
        let tick = 0.04
        let perCategory = scanDuration / Double(categories.count)
        var found: UInt64 = 0
        for (index, category) in categories.enumerated() {
            let steps = max(1, Int(perCategory / tick))
            for step in 0..<steps {
                try checkCancelled()
                let part = category.bytes * UInt64(step) / UInt64(steps)
                progress(ScanProgress(category: category.name, categoriesDone: index,
                                      categoriesTotal: categories.count, bytesFound: found + part))
                if perCategory > 0 { try await Task.sleep(for: .seconds(tick)) }
            }
            found += category.bytes
        }
        try checkCancelled()
        progress(ScanProgress(category: categories.last?.name ?? "", categoriesDone: categories.count,
                              categoriesTotal: categories.count, bytesFound: found))
        let report = CleanReport(dryRun: true, freedBytes: found,
                                 itemsRemoved: categories.reduce(0) { $0 + $1.itemCount },
                                 categories: categories, warnings: Self.sampleWarnings(home: home))
        locked { lastScan = report }
        return report
    }

    public func clean(excluding: Set<String>, progress: @escaping @Sendable (CleanProgress) -> Void) async throws -> CleanResult {
        guard let scan = locked({ lastScan }) else { throw CleanerError("Scan again before cleaning.") }
        let kept = scan.categories.compactMap { category -> CleanCategory? in
            let items = category.items.filter { item in
                !excluding.contains { item.path == $0 || item.path.hasPrefix($0 + "/") }
            }
            guard !items.isEmpty else { return nil }
            return CleanCategory(name: category.name, bytes: items.reduce(0) { $0 + $1.bytes },
                                 itemCount: items.count, items: items)
        }
        let total = kept.reduce(0) { $0 + $1.items.count }
        let pause = total > 0 ? cleanDuration / Double(total) : 0
        var done = 0
        var freed: UInt64 = 0
        for category in kept {
            for item in category.items {
                done += 1
                freed += item.bytes
                progress(CleanProgress(done: done, total: total, freedBytes: freed,
                                       category: category.name, path: item.path))
                if pause > 0 { try await Task.sleep(for: .seconds(pause)) }
            }
        }
        let report = CleanReport(dryRun: false, freedBytes: freed, itemsRemoved: total, categories: kept, warnings: [])
        return locked {
            lastScan = nil
            cleaned.formUnion(kept.flatMap { $0.items.map(\.path) })
            persisted.lifetimeBytes += freed
            persisted.totalCleans += 1
            persisted.history.append(HistoryEntry(date: Fmt.historyString(Date()), bytes: freed,
                                                  categories: kept.map(\.name)))
            return CleanResult(report: report, lifetimeBytes: persisted.lifetimeBytes,
                               totalCleans: persisted.totalCleans, history: persisted.history,
                               persistenceWarning: nil)
        }
    }

    public func cancel() {
        locked { cancelled = true; lastScan = nil }
    }

    private func checkCancelled() throws {
        if locked({ cancelled }) || Task.isCancelled { throw CleanerError("cancelled") }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: - Sample data

    private static let mb: UInt64 = 1_000_000

    /// Eight categories with plausible macOS paths. Sizes vary a little between scans.
    static func sampleCategories(home: String, cleaned: Set<String>) -> [CleanCategory] {
        let tmp = "/private/var/folders/7x/k2m9q_4n1bd3_hw0000gn/T"
        let spec: [(String, [(String, UInt64)])] = [
            ("User caches", [
                ("~/Library/Caches/com.spotify.client", 1_240), ("~/Library/Caches/Homebrew", 642),
                ("~/Library/Caches/com.microsoft.VSCode.ShipIt", 212), ("~/Library/Caches/com.tinyspeck.slackmacgap", 184),
                ("~/Library/Caches/com.figma.Desktop", 96), ("~/Library/Caches/com.apple.textunderstandingd", 41),
                ("~/Library/Caches/com.raycast.macos", 28), ("~/Library/Caches/com.openai.chat", 17),
            ]),
            ("Browsers", [
                ("~/Library/Caches/Google/Chrome/Default/Cache", 824), ("~/Library/Caches/Google/Chrome/Default/Code Cache", 318),
                ("~/Library/Caches/Firefox/Profiles/x8k2.default-release/cache2", 402),
                ("~/Library/Caches/company.thebrowser.Browser", 266), ("~/Library/Caches/com.apple.Safari/WebKitCache", 151),
            ]),
            ("Developer tools", [
                ("~/.npm/_cacache", 1_412), ("~/.gradle/caches", 905), ("~/.cargo/registry/cache", 611),
                ("~/Library/Caches/pip", 302), ("~/Library/Caches/Yarn/v6", 274), ("~/Library/pnpm/store/v3", 488),
                ("~/go/pkg/mod/cache/download", 233),
            ]),
            ("Xcode", [
                ("~/Library/Developer/Xcode/DerivedData/Spacey-fhqzkqxbwrj", 1_830),
                ("~/Library/Developer/Xcode/DerivedData/Cove-dmsyyqgvtnp", 1_120),
                ("~/Library/Developer/Xcode/iOS DeviceSupport/iPhone16,1 18.5 (22F76)", 4_100),
                ("~/Library/Developer/CoreSimulator/Caches/dyld", 1_060),
                ("~/Library/Developer/Xcode/DocumentationCache", 214),
            ]),
            ("Applications", [
                ("~/Library/Application Support/Slack/Cache", 388), ("~/Library/Application Support/discord/Cache", 290),
                ("~/Library/Application Support/Code/CachedData", 176), ("~/Library/Application Support/Microsoft/Teams/Cache", 147),
                ("~/Library/Application Support/Notion/Partitions/notion/Cache", 121),
            ]),
            ("Logs", [
                ("~/Library/Logs/DiagnosticReports", 48), ("~/Library/Logs/JetBrains/IntelliJIdea2026.2", 122),
                ("~/Library/Logs/CoreSimulator", 91), ("~/Library/Logs/Homebrew", 12), ("~/Library/Logs/Zoom", 9),
            ]),
            ("Temporary files", [
                ("\(tmp)/com.apple.Safari", 63), ("\(tmp)/TemporaryItems", 210), ("\(tmp)/node-compile-cache", 34),
                ("\(tmp)/swift-generated-sources", 57),
            ]),
            ("Trash", [
                ("~/.Trash/Xcode_26.1.xip", 3_210), ("~/.Trash/Screen Recording 2026-11-28.mov", 840),
                ("~/.Trash/old-builds", 412),
            ]),
        ]
        return spec.map { name, items in
            let cleanItems = items.map { path, size -> CleanItem in
                let full = path.hasPrefix("~") ? home + path.dropFirst() : path
                let jitter = UInt64.random(in: 94...106)
                var bytes = size * mb * jitter / 100 + UInt64.random(in: 0..<mb)
                if cleaned.contains(full) { bytes /= 20 }
                return CleanItem(path: full, bytes: bytes)
            }
            .sorted { $0.bytes > $1.bytes }
            return CleanCategory(name: name, bytes: cleanItems.reduce(0) { $0 + $1.bytes },
                                 itemCount: cleanItems.count, items: cleanItems)
        }
    }

    static func sampleWarnings(home: String) -> [String] {
        ["Skipped \(home)/Library/Containers/com.apple.mail: Spacey needs Full Disk Access to read it."]
    }

    /// About two months of past cleans.
    static func sampleState(now: Date = Date()) -> SpaceyState {
        let days: [(Int, UInt64, [String])] = [
            (62, 3_400, ["User caches", "Browsers", "Logs"]), (55, 1_200, ["Browsers"]),
            (47, 8_900, ["Xcode", "Developer tools"]), (40, 2_100, ["User caches", "Applications"]),
            (33, 640, ["Logs", "Temporary files"]), (26, 5_300, ["Trash", "Xcode"]),
            (18, 1_850, ["User caches", "Browsers"]), (11, 4_200, ["Developer tools", "Applications"]),
            (4, 2_750, ["User caches", "Browsers", "Trash"]),
        ]
        let calendar = Calendar.current
        let history = days.compactMap { ago, size, categories -> HistoryEntry? in
            guard let date = calendar.date(byAdding: .day, value: -ago, to: now) else { return nil }
            return HistoryEntry(date: Fmt.historyString(date), bytes: size * mb, categories: categories)
        }
        return SpaceyState(lifetimeBytes: history.reduce(0) { $0 + $1.bytes }, totalCleans: UInt64(history.count),
                           history: history)
    }
}
