import AppKit
import Observation

/// Full Disk Access: one grant in System Settings that covers every folder Spacey looks in, so
/// macOS stops asking about Desktop, Documents, Downloads and app containers one at a time.
///
/// An app cannot grant this to itself. Spacey can only check whether it has it and open the
/// right pane. The grant is tied to the app's code signature: a build signed with the same
/// Developer ID keeps it across updates; an ad-hoc build loses it on every rebuild.
@MainActor
@Observable
final class DiskAccess {
    static let shared = DiskAccess()

    private(set) var granted = DiskAccess.check()
    private var token: NSObjectProtocol?

    private init() {
        // The person flips the switch in System Settings, then comes back: check again.
        token = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                       object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DiskAccess.shared.refresh() }
        }
    }

    func refresh() { granted = Self.check() }

    /// Opens System Settings › Privacy & Security › Full Disk Access.
    func openSettings() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }

    /// The system TCC database exists on every Mac and only opens with Full Disk Access. Trying
    /// to open it never shows a prompt, and it also puts Spacey in the Full Disk Access list.
    nonisolated static func check() -> Bool {
        let fd = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }
}

/// Trackpad taps for the moments that matter. Felt only on a Force Touch trackpad, and only
/// while a finger is on it; silent everywhere else.
enum Haptics {
    /// A light tap: something started (scan, clean).
    static func tap() { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
    /// A firmer tap: something finished (review ready, clean done).
    static func done() { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    /// A small click: a box ticked or unticked.
    static func tick() { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
}
