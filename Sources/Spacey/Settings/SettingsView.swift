import AppKit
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
    @State private var window: NSWindow?
    /// The panes' current on-screen height, measured, so a resize moves by exactly the difference.
    @State private var paneArea: CGFloat = 0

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
            // Panes overlap while they cross-fade. Their area follows the window, which resizes
            // itself (see `resize`): SwiftUI would snap the window in one step and animate only
            // the content inside it, which reads as a jump.
            ZStack(alignment: .top) {
                switch pane {
                case .general:
                    GeneralSettingsView().frame(height: Pane.general.height).transition(.opacity)
                case .appearance:
                    AppearanceSettingsView().frame(height: Pane.appearance.height).transition(.opacity)
                }
            }
            .frame(minHeight: Brand.Metrics.generalHeight, idealHeight: pane.height, maxHeight: .infinity, alignment: .top)
            .clipped()
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                let first = paneArea == 0
                paneArea = height
                // The window can open at a remembered size: fit it to the pane once, unanimated.
                if first { resize(to: pane, animated: false) }
            }
        }
        .frame(width: Brand.Metrics.settingsWidth)
        .background {
            WindowReader { found in
                guard window !== found else { return }
                window = found
                // The window's size is ours to set: no resizing by hand, no snapping by SwiftUI.
                found?.styleMask.remove(.resizable)
                resize(to: pane, animated: false)
            }
        }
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
        withAnimation(Brand.Motion.fade) { pane = item }
        resize(to: item, animated: !reduceMotion)
    }

    /// Grows or shrinks the window by the pane's change in height, keeping its top edge still,
    /// with AppKit's own resize animation (smooth, no overshoot).
    private func resize(to item: Pane, animated: Bool) {
        guard let window, paneArea > 0 else { return }
        let delta = item.height - paneArea
        // The width is the content's too: a window remembered at another width (an older
        // build let it be resized) would otherwise reopen with the panes floating in it.
        let width = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: Brand.Metrics.settingsWidth,
                                                            height: 1)).width
        let widthDelta = width - window.frame.width
        guard abs(delta) > 0.5 || abs(widthDelta) > 0.5 else { return }
        var frame = window.frame
        frame.size.height += delta
        frame.origin.y -= delta
        frame.size.width = width
        frame.origin.x -= widthDelta / 2
        guard animated else { window.setFrame(frame, display: true); return }
        // The animator proxy runs alongside SwiftUI's cross-fade (setFrame(_:display:animate:)
        // would block the main thread and freeze it).
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Brand.Motion.resizeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        }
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

/// Hands back the window hosting this view, once it is in one.
private struct WindowReader: NSViewRepresentable {
    let found: (NSWindow?) -> Void

    func makeNSView(context: Context) -> Reader { Reader(found: found) }
    func updateNSView(_ view: Reader, context: Context) { view.found = found }

    final class Reader: NSView {
        var found: (NSWindow?) -> Void
        init(found: @escaping (NSWindow?) -> Void) {
            self.found = found
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            found(window)
        }
    }
}
