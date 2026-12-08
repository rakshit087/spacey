import SwiftUI
import SpaceyKit

/// Start of the Clean screen: one round Scan button and a line of context.
struct IdleView: View {
    let orb: Namespace.ID
    @Environment(AppModel.self) private var model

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
            .contentTransition(.numericText())
            if let error = model.errorMessage {
                QuietMessage(text: error)
            }
            Spacer(minLength: 0)
        }
        .padding(Brand.Metrics.screenPadding)
    }
}

/// The Scan button: the orb in the chosen style. Swells a little on hover, gives on press.
struct ScanOrb: View {
    let orb: Namespace.ID
    let action: () -> Void
    @Environment(\.reduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            StyledOrb(phase: .idle, hover: hovering ? 1 : 0) {
                Text("Scan").font(Brand.Typography.orb)
            }
            .contentShape(Circle())
        }
        .buttonStyle(OrbButtonStyle(reduceMotion: reduceMotion))
        .orbGeometry(orb)
        .onHover { hovering = $0 }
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
