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
                .frame(minWidth: Brand.Metrics.windowMin.width, minHeight: Brand.Metrics.windowMin.height)
        }
        .defaultSize(width: Brand.Metrics.windowIdeal.width, height: Brand.Metrics.windowIdeal.height)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton()
            }
            CommandGroup(replacing: .newItem) {}
            // ⌘1 / ⌘2 switch screens.
            CommandGroup(after: .sidebar) {
                ForEach(Array(Screen.allCases.enumerated()), id: \.element) { index, screen in
                    Button(screen.title) { model.screen = screen }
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
    }

    private var isScanning: Bool {
        if case .scanning = model.phase { return true } else { return false }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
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
        OrbRender.runIfAsked()
        // SPACEY_ORB=noise|metal picks the orb style for this run only (OrbStyle.override).
        // Dev aid: SPACEY_CUSTOM_HEX=F5E27A sets the custom accent colour.
        if let hex = ProcessInfo.processInfo.environment["SPACEY_CUSTOM_HEX"].flatMap({ Int($0, radix: 16) }) {
            UserDefaults.standard.set(hex, forKey: AccentTheme.customKey)
        }
        // Starts Sparkle's scheduled checks (no-op outside a bundled release build).
        _ = Updater.shared
        NSApp.activate(ignoringOtherApps: true)
    }
}
