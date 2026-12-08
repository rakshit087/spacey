import SwiftUI

/// Settings: General and Appearance. Its own tab bar instead of `TabView`, whose toolbar tabs
/// always highlight in the system accent and ignore the theme.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general, appearance
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var symbol: String { self == .general ? "gearshape" : "paintpalette" }
        var height: CGFloat { self == .general ? Brand.Metrics.generalHeight : Brand.Metrics.appearanceHeight }
    }

    @State private var pane: Pane = ProcessInfo.processInfo.environment["SPACEY_SETTINGS"].flatMap(Pane.init) ?? .general
    @Environment(\.reduceMotion) private var reduceMotion
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Brand.Metrics.settingsTabSpacing) {
                ForEach(Pane.allCases) { item in
                    SettingsTab(pane: item, isSelected: pane == item, namespace: tabs) {
                        select(item)
                    }
                }
            }
            .padding(.vertical, Brand.Metrics.barPaddingV)
            // The highlight glides with a spring; the window resize below must not overshoot.
            .animation(Brand.Motion.spring(reduceMotion), value: pane)
            Divider()
            // Panes overlap while they cross-fade, so the window never holds both heights at once.
            ZStack(alignment: .top) {
                switch pane {
                case .general:
                    GeneralSettingsView().transition(.opacity)
                case .appearance:
                    AppearanceSettingsView().transition(.opacity)
                }
            }
            .frame(height: pane.height, alignment: .top)
            .clipped()
        }
        .frame(width: Brand.Metrics.settingsWidth)
        .navigationTitle(pane.title)
        // ⌘1 / ⌘2 switch panes, hidden buttons so they need no menu.
        .background {
            ForEach(Array(Pane.allCases.enumerated()), id: \.element) { index, item in
                Button(item.title) { select(item) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .hidden()
            }
        }
    }

    private func select(_ item: Pane) {
        guard item != pane else { return }
        withAnimation(Brand.Motion.resize(reduceMotion)) { pane = item }
    }
}

/// One tab: icon over title, in the accent with a soft accent fill when selected. The fill
/// glides between tabs.
private struct SettingsTab: View {
    let pane: SettingsView.Pane
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.reduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: Brand.Metrics.tightSpacing) {
                Image(systemName: pane.symbol)
                    .font(.system(size: Brand.Metrics.settingsTabIcon, weight: .regular))
                    .symbolVariant(isSelected ? .fill : .none)
                Text(pane.title).font(.caption)
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.secondary))
            .frame(width: Brand.Metrics.settingsTab.width, height: Brand.Metrics.settingsTab.height)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: Brand.Metrics.rowRadius, style: .continuous)
                        .fill(theme.selection)
                        .matchedGeometryEffect(id: "tab", in: namespace)
                } else {
                    RowFill(isHovering: hovering)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDimButtonStyle())
        .onHover { hovering = $0 }
        .animation(Brand.Motion.quick(reduceMotion), value: hovering)
        .accessibilityLabel(pane.title)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}

#Preview {
    SettingsView().themed()
}
