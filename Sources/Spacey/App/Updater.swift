import SwiftUI
import Sparkle

/// In-app updates through Sparkle. The feed URL and the public EdDSA key come from Info.plist
/// (`SUFeedURL`, `SUPublicEDKey`, written by scripts/bundle.sh).
///
/// The updater only starts in a bundled app that has a feed URL. `swift run`, previews and
/// tests get an inert updater, so they never show update prompts.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// False while a check is running, or when updates are not available in this build.
    @Published private(set) var canCheckForUpdates = false

    let isAvailable: Bool
    private let controller: SPUStandardUpdaterController?

    private init() {
        let bundled = Bundle.main.bundleURL.pathExtension == "app"
        let hasFeed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
        isAvailable = bundled && hasFeed
        guard isAvailable else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil,
                                                      userDriverDelegate: nil)
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// Mirrors Sparkle's own setting, which it keeps in the app's user defaults.
    var automaticallyChecksForUpdates: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set {
            controller?.updater.automaticallyChecksForUpdates = newValue
            objectWillChange.send()
        }
    }
}

/// "Check for Updates…", for the app menu.
struct CheckForUpdatesButton: View {
    @ObservedObject var updater = Updater.shared

    var body: some View {
        if updater.isAvailable {
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
    }
}

/// The app's version as people see it, for example "0.1.0 (143)".
enum AppVersion {
    static var display: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(short) (\($0))" } ?? short
    }
}
