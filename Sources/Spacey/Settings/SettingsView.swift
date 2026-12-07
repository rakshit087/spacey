import SwiftUI

/// Standard Settings scene content: General and Appearance.
struct SettingsView: View {
    enum Pane: String { case general, appearance }
    @State private var pane: Pane = ProcessInfo.processInfo.environment["SPACEY_SETTINGS"].flatMap(Pane.init) ?? .general

    var body: some View {
        TabView(selection: $pane) {
            GeneralSettingsView()
                .frame(width: Brand.Metrics.settingsWidth, height: Brand.Metrics.generalHeight)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(Pane.general)
            AppearanceSettingsView()
                .frame(width: Brand.Metrics.settingsWidth, height: Brand.Metrics.appearanceHeight)
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
                .tag(Pane.appearance)
        }
    }
}

#Preview {
    SettingsView().themed()
}
