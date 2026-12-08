import AppKit
import SwiftUI

/// Accent colour: preset swatches with a ring that glides to the chosen one, plus a custom
/// colour. Light and dark follow the system.
struct AppearanceSettingsView: View {
    @AppStorage(AccentTheme.storageKey) private var accent: AccentTheme = .spacey
    @AppStorage(AccentTheme.customKey) private var customHex = AccentTheme.defaultCustomHex
    @Environment(\.reduceMotion) private var reduceMotion
    @AppStorage(OrbStyle.storageKey) private var orbStyle: OrbStyle = .standard
    @Namespace private var ring

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: Brand.Metrics.stackSpacing) {
                    Text("Accent colour")
                    HStack(spacing: Brand.Metrics.swatchSpacing) {
                        ForEach(AccentTheme.presets) { theme in
                            Swatch(fill: AnyShapeStyle(theme.color(customHex: customHex)), title: theme.title,
                                   isSelected: accent == theme, ring: ring) { pick(theme) }
                        }
                        CustomSwatch(isSelected: accent == .custom, ring: ring, hex: $customHex) { pick(.custom) }
                    }
                    .frame(height: Brand.Metrics.swatchRing)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Accent colour")
                }
            } footer: {
                Text("Spacey follows your Mac’s light or dark appearance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // Temporary, to choose an orb direction.
            Section {
                Picker("Orb style", selection: $orbStyle) {
                    ForEach(OrbStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Preview") {
                HStack(spacing: Brand.Metrics.stackSpacing) {
                    CheckBox(mark: .on)
                    CheckBox(mark: .mixed)
                    Spacer()
                    Button("Clean 4.20 GB") {}.primaryAction().allowsHitTesting(false)
                }
                .accessibilityHidden(true)
            }
        }
        .formStyle(.grouped)
    }

    private func pick(_ theme: AccentTheme) {
        withAnimation(Brand.Motion.spring(reduceMotion)) { accent = theme }
    }
}

/// A round colour button; the selection ring is one shape that moves between swatches.
private struct Swatch: View {
    let fill: AnyShapeStyle
    let title: String
    let isSelected: Bool
    let ring: Namespace.ID
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.reduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                if isSelected {
                    Circle()
                        .strokeBorder(.primary.opacity(Brand.Opacity.barFill), lineWidth: Brand.Metrics.swatchRingWidth)
                        .matchedGeometryEffect(id: "ring", in: ring)
                }
                Circle()
                    .fill(fill)
                    .overlay(Circle().strokeBorder(.primary.opacity(Brand.Opacity.ringTrack)))
                    .frame(width: Brand.Metrics.swatch, height: Brand.Metrics.swatch)
                    .scaleEffect(hovering && !reduceMotion ? Brand.Metrics.swatchHoverScale : 1)
            }
            .frame(width: Brand.Metrics.swatchRing, height: Brand.Metrics.swatchRing)
            .contentShape(Circle())
        }
        .buttonStyle(PressDimButtonStyle())
        .onHover { hovering = $0 }
        .animation(Brand.Motion.quick(reduceMotion), value: hovering)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Rainbow swatch that picks the custom colour; a colour well appears beside it once chosen.
private struct CustomSwatch: View {
    let isSelected: Bool
    let ring: Namespace.ID
    @Binding var hex: Int
    let select: () -> Void

    var body: some View {
        HStack(spacing: Brand.Metrics.tightSpacing) {
            Swatch(fill: AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                                       center: .center)),
                   title: "Custom colour", isSelected: isSelected, ring: ring, action: select)
            if isSelected {
                ColorPicker("Custom colour", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .focusEffectDisabled()
                    .transition(.opacity.combined(with: .scale))
            }
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(get: { Color(nsColor: NSColor(hex: hex)) },
                set: { hex = NSColor($0).hexValue })
    }
}

#Preview {
    AppearanceSettingsView().themed()
        .frame(width: Brand.Metrics.settingsWidth, height: Brand.Metrics.appearanceHeight)
}
