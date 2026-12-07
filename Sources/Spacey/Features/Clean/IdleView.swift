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
                Text("Spacey finds caches, logs and other files that are safe to remove.\nYou review everything before anything is deleted.")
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
            .foregroundStyle(.tertiary)
            .contentTransition(.numericText())
            if let error = model.errorMessage {
                QuietMessage(text: error)
            }
            Spacer(minLength: 0)
        }
        .padding(Brand.Metrics.screenPadding)
    }
}

/// The round Scan button. Liquid Glass tinted with the accent on macOS 26, a solid accent
/// disc before that. Grows a little on hover, gives on press.
struct ScanOrb: View {
    let orb: Namespace.ID
    let action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("Scan")
                .font(Brand.Typography.orb)
                .foregroundStyle(theme.onAccent)
                .frame(width: Brand.Metrics.orb, height: Brand.Metrics.orb)
                .background { disc }
                .contentShape(Circle())
        }
        .buttonStyle(OrbButtonStyle(hovering: hovering, reduceMotion: reduceMotion))
        .onHover { hovering = $0 }
        .accessibilityLabel("Scan")
        .accessibilityHint("Looks for files that are safe to remove. Nothing is deleted yet.")
        .help("Scan for clutter (⌘R)")
    }

    @ViewBuilder private var disc: some View {
        if #available(macOS 26, *) {
            Circle()
                .fill(theme.color.opacity(Brand.Opacity.barFill))
                .glassEffect(.regular.tint(theme.color).interactive(), in: Circle())
                .matchedGeometryEffect(id: OrbID.id, in: orb)
                .shadow(color: theme.color.opacity(hovering ? Brand.Opacity.glow : 0), radius: Brand.Metrics.sectionSpacing)
        } else {
            Circle()
                .fill(theme.color.gradient)
                .matchedGeometryEffect(id: OrbID.id, in: orb)
                .shadow(color: theme.color.opacity(hovering ? Brand.Opacity.glow : 0), radius: Brand.Metrics.sectionSpacing)
        }
    }
}

private struct OrbButtonStyle: ButtonStyle {
    let hovering: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let scale = reduceMotion ? 1
            : (configuration.isPressed ? Brand.Metrics.orbPressScale : (hovering ? Brand.Metrics.orbHoverScale : 1))
        configuration.label
            .scaleEffect(scale)
            .animation(Brand.Motion.spring(reduceMotion), value: scale)
    }
}
