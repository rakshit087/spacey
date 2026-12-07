import SwiftUI
import SpaceyKit

/// Sheet that explains the $5 supporter licence, links to checkout and takes a key.
/// Owned by the licensing work; the rest of the app only presents it.
struct SupporterSheet: View {
    @Environment(LicenseStore.self) private var license
    var body: some View {
        Text("Support Spacey")
            .padding()
    }
}

/// "Supporter" pane in Settings: licence status, enter or remove a key.
struct SupporterSettingsView: View {
    @Environment(LicenseStore.self) private var license
    var body: some View {
        Text("Supporter")
    }
}
