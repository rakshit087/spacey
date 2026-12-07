import AppKit
import SwiftUI

/// Dims a plain button's label while pressed.
struct PressDimButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? Brand.Opacity.pressed : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Main action of a screen: a solid accent capsule. Text on it follows the theme so a light
/// custom accent stays readable.
struct PrimaryActionStyle: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        // Solid accent, not prominent glass: the glass tints its label towards the accent,
        // which leaves pale text on darker green. A solid capsule keeps white text crisp.
        content
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .foregroundStyle(theme.onAccent)
    }
}

/// Secondary action beside a primary one: plain glass on macOS 26, bordered before that.
/// Neutral, so it does not look like an "on" state.
struct SecondaryActionStyle: ViewModifier {
    func body(content: Content) -> some View {
        let base = content.controlSize(.large).tint(nil)
        if #available(macOS 26, *) {
            base.buttonStyle(.glass)
        } else {
            base.buttonStyle(.bordered)
        }
    }
}

extension View {
    func primaryAction() -> some View { modifier(PrimaryActionStyle()) }
    func secondaryAction() -> some View { modifier(SecondaryActionStyle()) }
}

/// Small text button that shows a faint capsule on hover ("Select All", "Reveal").
struct HoverTextButtonStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .foregroundStyle(isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            .padding(.horizontal, Brand.Metrics.rowPaddingH)
            .padding(.vertical, Brand.Metrics.tightSpacing)
            .background(Capsule().fill(hovering && isEnabled ? Brand.hover : .clear))
            .opacity(configuration.isPressed ? Brand.Opacity.pressed : 1)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(Brand.Motion.quick(reduceMotion), value: hovering)
    }
}

/// Rounded hover / selection fill behind a row.
struct RowFill: View {
    var isHovering: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: Brand.Metrics.rowRadius, style: .continuous)
            .fill(isHovering ? Brand.hover : .clear)
    }
}

/// A three-state checkbox drawn in the accent, animating between states.
struct CheckBox: View {
    enum Mark: Equatable { case on, off, mixed }
    let mark: Mark
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Metrics.checkboxRadius, style: .continuous)
        ZStack {
            shape.fill(mark == .off ? AnyShapeStyle(.background) : AnyShapeStyle(theme.color))
            shape.strokeBorder(mark == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.clear),
                               lineWidth: Brand.Metrics.checkboxBorder)
            if mark != .off {
                Image(systemName: mark == .on ? "checkmark" : "minus")
                    .font(.system(size: Brand.Metrics.checkmark, weight: .bold))
                    .foregroundStyle(theme.onAccent)
                    .contentTransition(.symbolEffect(.replace))
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
            }
        }
        .frame(width: Brand.Metrics.checkbox, height: Brand.Metrics.checkbox)
        .animation(Brand.Motion.spring(reduceMotion), value: mark)
        .accessibilityHidden(true)
    }
}

extension CheckBox.Mark {
    var accessibilityValue: String {
        switch self {
        case .on: "Selected"
        case .off: "Not selected"
        case .mixed: "Partly selected"
        }
    }
}

/// Shows a file or folder in Finder, or its nearest existing parent when it has gone.
enum Finder {
    static func reveal(_ path: String) {
        var url = URL(fileURLWithPath: path)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        while url.path != "/" && !fm.fileExists(atPath: url.path) { url.deleteLastPathComponent() }
        NSWorkspace.shared.open(url)
    }
}

/// SF Symbol for a cleaner category name.
enum CategorySymbol {
    static func named(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("browser") { return "globe" }
        if n.contains("xcode") || n.contains("simulator") { return "hammer" }
        if n.contains("developer") || n.contains("package") { return "chevron.left.forwardslash.chevron.right" }
        if n.contains("log") { return "doc.text" }
        if n.contains("trash") { return "trash" }
        if n.contains("temp") { return "clock.arrow.circlepath" }
        if n.contains("application") || n.contains("app") { return "square.grid.2x2" }
        if n.contains("virtual") { return "shippingbox" }
        if n.contains("cache") { return "archivebox" }
        return "folder"
    }
}
