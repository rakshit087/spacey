import AppKit
import SwiftUI
import SpaceyKit

/// The two screens, switched from the toolbar (⌘1, ⌘2).
enum Screen: String, CaseIterable, Identifiable {
    case clean, activity
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String { self == .clean ? "sparkles" : "chart.bar" }
}

/// Where the Clean screen is: idle → scanning → review → cleaning → done → idle.
enum CleanPhase: Equatable {
    case idle
    case scanning(ScanProgress?)
    case review
    case cleaning(CleanProgress?)
    case done(CleanResult)

    var isBusy: Bool {
        switch self {
        case .scanning, .cleaning: true
        default: false
        }
    }
}

/// App-wide state: the backend, the clean flow, and lifetime stats for Activity.
@MainActor
@Observable
final class AppModel {
    let backend: any CleanerBackend

    var screen: Screen = .clean
    /// The main window is the key window (scopes the ⌘1 / ⌘2 menu items).
    var mainWindowIsKey = false
    private(set) var phase: CleanPhase = .idle
    /// Last scan, while reviewing or cleaning.
    private(set) var report: CleanReport?
    var selection = ReviewSelection(categories: [])
    /// Categories opened in review.
    var expanded: Set<String> = []
    private(set) var state = SpaceyState()
    /// A failed scan or clean, shown quietly on the Clean screen.
    var errorMessage: String?

    private var task: Task<Void, Never>?
    /// Bumped on every scan and clean; progress from an older run is dropped.
    private var run = 0
    /// When the report under review arrived. The core forgets a scan after `scanLifetime`.
    private var scannedAt = Date.distantPast
    /// A little under the core's SCAN_TTL (10 minutes), so a clean never races its expiry.
    private static let scanLifetime: TimeInterval = 9 * 60

    init(backend: any CleanerBackend) {
        self.backend = backend
    }

    /// The real app uses the Rust core; `SPACEY_MOCK=1` (or `empty`, no history) uses sample data.
    static func live() -> AppModel {
        let env = ProcessInfo.processInfo.environment
        let model: AppModel
        if let mock = env["SPACEY_MOCK"], !mock.isEmpty {
            // Dev aid: SPACEY_SCAN_SECONDS=60 makes the sample scan last that long (CPU checks).
            let seconds = env["SPACEY_SCAN_SECONDS"].flatMap(Double.init) ?? 2
            model = AppModel(backend: MockBackend(scanDuration: seconds, history: mock != "empty"))
        } else {
            model = AppModel(backend: LiveBackend.make())
        }
        if let screen = env["SPACEY_SCREEN"].flatMap(Screen.init(rawValue:)) { model.screen = screen }
        Task { await model.loadState() }
        // Dev aid for screenshots: SPACEY_PHASE=scanning|review|cleaning|done walks there on launch.
        if let target = env["SPACEY_PHASE"] { model.walk(to: target) }
        return model
    }

    static func preview(history: Bool = true) -> AppModel {
        AppModel(backend: MockBackend(history: history))
    }

    func loadState() async {
        if let state = try? await backend.state() { self.state = state }
    }

    // MARK: - Clean flow

    /// `keepingUnticked`: paths the person had unticked, kept unticked in the new report.
    func scan(keepingUnticked unticked: Set<String> = [], notice: String? = nil) {
        guard !phase.isBusy else { return }
        errorMessage = nil
        report = nil
        phase = .scanning(nil)
        Haptics.tap()
        run += 1
        let backend = backend, run = run
        // A cancelled run may still be unwinding in the core, which refuses a second one
        // ("already running"); wait for it, staying in .scanning meanwhile.
        let previous = task
        task = Task {
            _ = await previous?.value
            // Cancelled while waiting: never start a core scan nobody will see (a cancel sent
            // before the core starts is lost, so it would run to the end).
            guard !Task.isCancelled, run == self.run else { return }
            do {
                let report = try await backend.scan { progress in
                    Task { @MainActor in
                        guard run == self.run, case .scanning = self.phase else { return }
                        self.phase = .scanning(progress)
                    }
                }
                guard run == self.run, case .scanning = phase else { return }
                self.report = report
                scannedAt = Date()
                var selection = ReviewSelection(categories: report.categories.filter { !$0.items.isEmpty })
                for category in selection.categories {
                    for item in category.items where unticked.contains(item.path) {
                        selection.set(item, in: category, selected: false)
                    }
                }
                self.selection = selection
                expanded = []
                errorMessage = notice
                phase = .review
                Haptics.done()
            } catch let error as CleanerError where error.isCancelled {
                // Cancelled: `cancel()` already went back to idle.
            } catch {
                guard run == self.run, case .scanning = phase else { return }
                errorMessage = error.localizedDescription
                phase = .idle
            }
        }
    }

    /// Esc: stops a scan, or leaves review without cleaning.
    func cancel() {
        switch phase {
        case .scanning:
            backend.cancel()
            task?.cancel()
            phase = .idle
        case .review:
            backend.cancel()
            report = nil
            errorMessage = nil
            phase = .idle
        default:
            break
        }
    }

    func clean() {
        guard phase == .review, !selection.isEmpty else { return }
        let excluded = selection.excludedPaths
        // The core has forgotten an old scan and would refuse to clean it: scan again, keep the
        // person's choices, and let them look once more. Nothing unreviewed is ever deleted.
        if Date().timeIntervalSince(scannedAt) > Self.scanLifetime {
            phase = .idle
            scan(keepingUnticked: excluded,
                 notice: "That list was over 10 minutes old, so Spacey looked again. Check it, then clean.")
            return
        }
        errorMessage = nil  // a rescan notice belongs to the review, not to what comes after
        phase = .cleaning(nil)
        Haptics.tap()
        run += 1
        let backend = backend, run = run
        task = Task {
            do {
                let result = try await backend.clean(excluding: excluded) { progress in
                    Task { @MainActor in
                        guard run == self.run, case .cleaning = self.phase else { return }
                        self.phase = .cleaning(progress)
                    }
                }
                state = SpaceyState(lifetimeBytes: result.lifetimeBytes, totalCleans: result.totalCleans,
                                    history: result.history)
                report = nil
                phase = .done(result)
                Haptics.done()
            } catch {
                errorMessage = error.localizedDescription
                report = nil
                phase = .idle
            }
        }
    }

    /// Back to the start after a clean.
    func finish() {
        guard case .done = phase else { return }
        phase = .idle
    }

    /// Selected bytes while reviewing, otherwise nil.
    var reviewTotal: UInt64? { phase == .review ? selection.selectedBytes : nil }

    private func walk(to target: String) {
        guard ["scanning", "review", "review-mixed", "cleaning", "done"].contains(target) else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            scan()
            if target == "scanning" { return }
            while phase != .review { try? await Task.sleep(for: .milliseconds(50)) }
            if target == "review" { return }
            if target == "review-mixed", let first = selection.categories.first {
                // Partly selected first category, opened, and one category off.
                expanded = [first.id]
                for item in first.items.prefix(2) { selection.set(item, in: first, selected: false) }
                if let logs = selection.categories.first(where: { $0.name == "Logs" }) { selection.set(logs, selected: false) }
                return
            }
            clean()
        }
    }
}

/// The backend the shipped app uses: the Rust core, with state in the old Tauri app's folder so
/// history carries over. `SPACEY_MOCK=1` switches to sample data (see `AppModel.live`).
enum LiveBackend {
    static func make() -> any CleanerBackend { RustBackend() }
}
