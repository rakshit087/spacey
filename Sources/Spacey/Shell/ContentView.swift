import SwiftUI
import SpaceyKit

/// Main window: two screens, switched by a segmented control in the toolbar. No sidebar:
/// Spacey has one job, and a sidebar for two items would be furniture.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.theme) private var theme
    @State private var orbVisible = true

    var body: some View {
        @Bindable var model = model
        ZStack {
            switch model.screen {
            case .clean: CleanView().transition(.opacity)
            case .activity: ActivityView().transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .animation(Brand.Motion.fade, value: model.screen)
        // The orb stops animating while nobody can see it.
        .environment(\.orbVisible, orbVisible)
        .background { WindowVisibilityReader { orbVisible = $0 } }
        .navigationTitle("Spacey")
        .background { WindowKeyReader { model.mainWindowIsKey = $0 } }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Screen", selection: $model.screen) {
                    ForEach(Screen.allCases) { screen in
                        Text(screen.title).tag(screen)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Switch between Clean (⌘1) and Activity (⌘2)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { openSettings() } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings (⌘,)")
            }
        }
        // The Dock icon is the orb in the chosen accent.
        .onChange(of: theme.key, initial: true) { AppIcon.apply(accent: theme.iconColor) }
        .task {
            // Dev aid: SPACEY_SETTINGS=general|appearance opens Settings on that pane.
            if ProcessInfo.processInfo.environment["SPACEY_SETTINGS"] != nil { openSettings() }
        }
    }
}

#Preview {
    ContentView()
        .environment(AppModel.preview())
        .themed()
        .frame(width: 700, height: 620)
}
