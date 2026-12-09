import SwiftUI
import ServiceManagement

struct GeneralSettingsView: View {
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @ObservedObject private var updater = Updater.shared
    private let access = DiskAccess.shared

    var body: some View {
        Form {
            Section {
                Toggle("Launch Spacey at login", isOn: launchBinding)
                    .help("Open Spacey automatically when you log in")
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent("Full Disk Access") {
                    HStack {
                        Text(access.granted ? "On" : "Off").foregroundStyle(.secondary)
                        if !access.granted {
                            Button("Open Settings") { access.openSettings() }
                        }
                    }
                }
                .help("One permission for every folder Spacey looks in, so macOS stops asking each time")
            }
            Section {
                if updater.isAvailable {
                    Toggle("Automatically check for updates", isOn: $updater.automaticallyChecksForUpdates)
                        .help("Check for a new version of Spacey once a day")
                }
                LabeledContent("Version") {
                    HStack {
                        Text(AppVersion.display).foregroundStyle(.secondary)
                        if updater.isAvailable {
                            Button("Check Now") { updater.checkForUpdates() }
                                .disabled(!updater.canCheckForUpdates)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            access.refresh()
        }
    }

    private var launchBinding: Binding<Bool> {
        Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) })
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            // Fails when the app is not a signed, installed bundle (for example `swift run`).
            loginError = "Could not change the login item: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        // register() can succeed yet leave the item waiting for the person's approval.
        if enabled, SMAppService.mainApp.status == .requiresApproval {
            loginError = "Allow Spacey in System Settings > General > Login Items."
        }
    }
}

#Preview {
    GeneralSettingsView().frame(width: Brand.Metrics.settingsWidth, height: Brand.Metrics.generalHeight)
}
