import Foundation

/// What the app needs from the cleaner. `RustBackend` talks to the Rust core through
/// spacey_core.h; `MockBackend` serves sample data for previews, tests and `SPACEY_MOCK=1`.
public protocol CleanerBackend: Sendable {
    /// Lifetime stats and clean history.
    func state() async throws -> SpaceyState
    /// Dry-run scan. Nothing is deleted. The result is cached for `clean`.
    func scan(progress: @escaping @Sendable (ScanProgress) -> Void) async throws -> CleanReport
    /// Deletes the last scan's items, except `excluding` (a path excludes everything under it).
    func clean(excluding: Set<String>, progress: @escaping @Sendable (CleanProgress) -> Void) async throws -> CleanResult
    /// Stops a running scan and drops the cached one.
    func cancel()
}

public struct CleanItem: Codable, Hashable, Sendable {
    public var path: String
    public var bytes: UInt64
    public init(path: String, bytes: UInt64) { self.path = path; self.bytes = bytes }
}

public struct CleanCategory: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var bytes: UInt64
    public var itemCount: Int
    public var items: [CleanItem]
    public var id: String { name }
    public init(name: String, bytes: UInt64, itemCount: Int, items: [CleanItem]) {
        self.name = name; self.bytes = bytes; self.itemCount = itemCount; self.items = items
    }
}

public struct CleanReport: Codable, Hashable, Sendable {
    public var dryRun: Bool
    /// In a dry run: what would be freed.
    public var freedBytes: UInt64
    public var itemsRemoved: Int
    public var categories: [CleanCategory]
    public var warnings: [String]
    public init(dryRun: Bool, freedBytes: UInt64, itemsRemoved: Int, categories: [CleanCategory], warnings: [String]) {
        self.dryRun = dryRun; self.freedBytes = freedBytes; self.itemsRemoved = itemsRemoved
        self.categories = categories; self.warnings = warnings
    }
}

public struct ScanProgress: Codable, Hashable, Sendable {
    public var category: String
    public var categoriesDone: Int
    public var categoriesTotal: Int
    public var bytesFound: UInt64
    public init(category: String, categoriesDone: Int, categoriesTotal: Int, bytesFound: UInt64) {
        self.category = category; self.categoriesDone = categoriesDone
        self.categoriesTotal = categoriesTotal; self.bytesFound = bytesFound
    }
}

public struct CleanProgress: Codable, Hashable, Sendable {
    public var done: Int
    public var total: Int
    public var freedBytes: UInt64
    public var category: String
    public var path: String
    public init(done: Int, total: Int, freedBytes: UInt64, category: String, path: String) {
        self.done = done; self.total = total; self.freedBytes = freedBytes; self.category = category; self.path = path
    }
}

public struct HistoryEntry: Codable, Hashable, Sendable {
    /// "YYYY-MM-DD", local time.
    public var date: String
    public var bytes: UInt64
    public var categories: [String]
    public init(date: String, bytes: UInt64, categories: [String]) {
        self.date = date; self.bytes = bytes; self.categories = categories
    }
}

public struct SpaceyState: Codable, Hashable, Sendable {
    public var lifetimeBytes: UInt64
    public var totalCleans: UInt64
    public var history: [HistoryEntry]
    public init(lifetimeBytes: UInt64 = 0, totalCleans: UInt64 = 0, history: [HistoryEntry] = []) {
        self.lifetimeBytes = lifetimeBytes; self.totalCleans = totalCleans; self.history = history
    }
}

public struct CleanResult: Codable, Hashable, Sendable {
    public var report: CleanReport
    public var lifetimeBytes: UInt64
    public var totalCleans: UInt64
    public var history: [HistoryEntry]
    public var persistenceWarning: String?
}

public struct CleanerError: LocalizedError, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
    public var isCancelled: Bool { message == "cancelled" }
}
