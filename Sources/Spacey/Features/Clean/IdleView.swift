import SwiftUI
import SpaceyKit

/// Start of the Clean screen: one round Scan button and a line of context.
struct IdleView: View {
    let orb: Namespace.ID
    @Environment(AppModel.self) private var model
    private let access = DiskAccess.shared

    var body: some View {
        VStack(spacing: Brand.Metrics.sectionSpacing) {
            Spacer(minLength: 0)
            VStack(spacing: Brand.Metrics.tightSpacing) {
                Text("Make some space")
                    .font(.title2.weight(.semibold))
                // Two sentences, two lines; each wraps on its own at large text sizes.
                Group {
                    Text("Spacey finds caches, logs and other files that are safe to remove.")
                    Text("You review everything before anything is deleted.")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            ScanOrb(orb: orb) { model.scan() }
                .padding(.vertical, Brand.Metrics.stackSpacing)
            Group {
                if model.state.lifetimeBytes > 0 {
                    Text("\(Fmt.bytes(model.state.lifetimeBytes)) freed so far")
                } else {
                    Text("Press ⌘R to scan")
                }
            }
            .font(.callout.monospacedDigit())
            .foregroundStyle(.secondary)
            .contentTransition(.identity)
            if let error = model.errorMessage {
                QuietMessage(text: error)
            }
            if !access.granted {
                FullDiskAccessNote(access: access)
            }
            Spacer(minLength: 0)
        }
        .padding(Brand.Metrics.screenPadding)
    }
}

/// Asks once for Full Disk Access, so macOS stops asking folder by folder. Gone once granted.
private struct FullDiskAccessNote: View {
    let access: DiskAccess

    var body: some View {
        HStack(spacing: Brand.Metrics.tightSpacing) {
            Image(systemName: "lock.open")
            Text("Give Spacey Full Disk Access so macOS stops asking about each folder.")
            Button("Open Settings") { access.openSettings() }
                .buttonStyle(.link)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .help("System Settings › Privacy & Security › Full Disk Access: switch Spacey on")
    }
}

/// The Scan button: the orb. Gives on press; its inner layers follow the pointer.
struct ScanOrb: View {
    let orb: Namespace.ID
    let action: () -> Void
    @Environment(\.reduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var tilt: CGSize = .zero

    var body: some View {
        Button(action: action) {
            OrbView(phase: .idle, hover: hovering ? 1 : 0, tilt: tilt) {
                Text("Scan").font(Brand.Typography.orb)
            }
            .contentShape(Circle())
        }
        .buttonStyle(OrbButtonStyle(reduceMotion: reduceMotion))
        .orbGeometry(orb)
        .onHover { hovering = $0 }
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                let r = Brand.Metrics.orb / 2
                tilt = CGSize(width: max(-1, min(1, (p.x - r) / r)), height: max(-1, min(1, (p.y - r) / r)))
            case .ended:
                tilt = .zero
            }
        }
        .accessibilityLabel("Scan")
        .accessibilityHint("Looks for files that are safe to remove. Nothing is deleted yet.")
        .help("Scan for clutter (⌘R)")
    }
}

private struct OrbButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let scale = reduceMotion || !configuration.isPressed ? 1 : Brand.Metrics.orbPressScale
        configuration.label
            .scaleEffect(scale)
            .animation(Brand.Motion.spring(reduceMotion), value: scale)
    }
}
