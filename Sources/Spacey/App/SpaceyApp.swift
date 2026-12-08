import SwiftUI
import SpaceyKit

@main
struct SpaceyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.live()

    var body: some Scene {
        WindowGroup("Spacey", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .task { appDelegate.model = model }
                .frame(minWidth: Brand.Metrics.windowMin.width, minHeight: Brand.Metrics.windowMin.height)
        }
        .defaultSize(width: Brand.Metrics.windowIdeal.width, height: Brand.Metrics.windowIdeal.height)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton()
            }
            CommandGroup(replacing: .newItem) {}
            // ⌘1 / ⌘2 switch screens. In Settings the same keys switch its panes, but the menu sees
            // them first, so a key press there is handed back to that window. (Disabling the items
            // instead does not work: their enabled state does not follow the model.)
            CommandGroup(after: .sidebar) {
                ForEach(Array(Screen.allCases.enumerated()), id: \.element) { index, screen in
                    Button(screen.title) { showScreen(screen) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
            }
            CommandMenu("Clean") {
                Button(model.phase == .review ? "Scan Again" : "Scan") {
                    model.screen = .clean
                    if model.phase == .review { model.cancel() }
                    if case .done = model.phase { model.finish() }
                    model.scan()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.phase.isBusy)
                // Clean and Cancel act on what the Clean screen shows, so never from Activity:
                // ⌘↩ there would delete a selection nobody can see.
                Button("Clean Selected") { model.clean() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.screen != .clean || model.phase != .review || model.selection.isEmpty)
                Button("Cancel") { model.cancel() }
                    .disabled(model.screen != .clean || !(model.phase == .review || isScanning))
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        // The Settings window sizes itself per pane (SettingsView.resize), animated.
        .windowResizability(.contentMinSize)
    }

    private func showScreen(_ screen: Screen) {
        if !model.mainWindowIsKey, let event = NSApp.currentEvent, event.type == .keyDown,
           let window = NSApp.keyWindow, window.performKeyEquivalent(with: event) {
            return
        }
        model.screen = screen
    }

    private var isScanning: Bool {
        if case .scanning = model.phase { return true } else { return false }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// For quitting: a clean in progress finishes first.
    weak var model: AppModel?

    /// Dev aid: SPACEY_WRITE_ICONSET=<dir> writes the icon (default accent) as an .iconset and quits.
    /// scripts/make-icon.sh turns it into Resources/Icon/icon.icns and the site's icons.
    @MainActor
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let dir = ProcessInfo.processInfo.environment["SPACEY_WRITE_ICONSET"] else { return }
        do {
            try AppIcon.writeIconset(to: URL(fileURLWithPath: dir), accent: Theme.standard.iconColor)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("iconset: \(error)\n".utf8))
            exit(1)
        }
    }

    /// ⌘Q while cleaning waits for the clean to end: the core saves history and lifetime
    /// stats only once it finishes, so quitting mid-way would lose them for files already gone.
    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, case .cleaning = model.phase else { return .terminateNow }
        Task { @MainActor in
            while case .cleaning = model.phase { try? await Task.sleep(for: .milliseconds(100)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Running from `swift run` has no bundle; make sure we still get a Dock icon and focus.
        NSApp.setActivationPolicy(.regular)
        // One window; no "Show Tab Bar" / "Show All Tabs" in the View menu.
        NSWindow.allowsAutomaticWindowTabbing = false
        // Dev aid: SPACEY_APPEARANCE=light|dark forces the app's appearance (for screenshots).
        switch ProcessInfo.processInfo.environment["SPACEY_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        // Dev aid: SPACEY_ACCENT=<preset> picks a theme on launch (for screenshots).
        if let accent = ProcessInfo.processInfo.environment["SPACEY_ACCENT"], AccentTheme(rawValue: accent) != nil {
            UserDefaults.standard.set(accent, forKey: AccentTheme.storageKey)
        }
        // Dev aid: SPACEY_CUSTOM_HEX=F5E27A sets the custom accent colour.
        if let hex = ProcessInfo.processInfo.environment["SPACEY_CUSTOM_HEX"].flatMap({ Int($0, radix: 16) }) {
            UserDefaults.standard.set(hex, forKey: AccentTheme.customKey)
        }
        // Starts Sparkle's scheduled checks (no-op outside a bundled release build).
        _ = Updater.shared
        NSApp.activate(ignoringOtherApps: true)
    }
}
