import AppKit
import SwiftUI

/// The one colour the person chooses. Presets have a light and a dark shade, each dark enough
/// for white text on a prominent button (at least 3.5:1); a custom colour is used as picked,
/// with dark text on it when white would not read.
enum AccentTheme: String, CaseIterable, Identifiable {
    case spacey, blue, indigo, pink, orange, graphite, custom

    var id: String { rawValue }
    static let presets: [AccentTheme] = allCases.filter { $0 != .custom }

    /// `@AppStorage` keys.
    static let storageKey = "accentTheme"
    static let customKey = "accentCustomHex"
    /// Custom colour before one is picked.
    static let defaultCustomHex = 0x8E5BD8

    var title: String {
        switch self {
        case .spacey: "Spacey"
        case .graphite: "Graphite"
        default: rawValue.capitalized
        }
    }

    /// Light-mode and dark-mode shades.
    private var shades: (light: Int, dark: Int) {
        switch self {
        case .spacey: (0x0B7A86, 0x0E8390)
        case .blue: (0x0A63CE, 0x1A73E8)
        case .indigo: (0x4C47C4, 0x5E5CE6)
        case .pink: (0xC21E5E, 0xD12F6E)
        case .orange: (0xB9530A, 0xC9600F)
        case .graphite: (0x5A5E66, 0x6B7079)
        case .custom: (Self.defaultCustomHex, Self.defaultCustomHex)
        }
    }

    func nsColor(customHex: Int) -> NSColor {
        if self == .custom { return NSColor(hex: customHex) }
        return Brand.dynamic(light: shades.light, dark: shades.dark)
    }

    func color(customHex: Int) -> Color { Color(nsColor: nsColor(customHex: customHex)) }

    /// Text and symbols drawn on top of a filled accent.
    func onAccent(customHex: Int) -> Color {
        guard self == .custom else { return .white }
        return NSColor(hex: customHex).contrastWithWhite >= Brand.Contrast.onFill ? .white : Color.black.opacity(0.85)
    }

    /// The accent as ink: text, symbols, strokes and bars drawn on the window background.
    /// Each shade is darkened (light mode) or lightened (dark mode) just enough to reach
    /// `Brand.Contrast.ink` against the background. Most presets already do; the dark indigo,
    /// pink and graphite fills sit just under it, so their ink is a touch lighter than the fill.
    func ink(customHex: Int) -> NSColor {
        let (lightBase, darkBase) = self == .custom ? (customHex, customHex) : shades
        let light = NSColor(hex: lightBase).adjusted(toContrast: Brand.Contrast.ink, against: Brand.Contrast.lightBackground)
        let dark = NSColor(hex: darkBase).adjusted(toContrast: Brand.Contrast.ink, against: Brand.Contrast.darkBackground)
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}

/// The current accent and its derived colours, read from user defaults. Injected once at the
/// root so every screen reads the same values.
struct Theme: Equatable {
    var accent: AccentTheme
    var customHex: Int

    /// The picked colour, for fills that carry `onAccent` text (buttons, checkboxes, the orb).
    var color: Color { accent.color(customHex: customHex) }
    /// Readable accent for text, symbols, strokes and bars on the background; also the tint.
    var ink: Color { Color(nsColor: accent.ink(customHex: customHex)) }
    var onAccent: Color { accent.onAccent(customHex: customHex) }
    /// The accent as the app icon shows it: its dark-mode shade, which sits on the dark tile.
    var iconColor: NSColor {
        var resolved = NSColor.systemTeal
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            resolved = accent.nsColor(customHex: customHex).usingColorSpace(.sRGB) ?? resolved
        }
        return resolved
    }
    var selection: Color { Brand.selection(color) }
    /// Changes whenever the visible colour changes, to drive the theme animation.
    var key: String { accent == .custom ? "custom-\(customHex)" : accent.rawValue }

    static let standard = Theme(accent: .spacey, customHex: AccentTheme.defaultCustomHex)
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.standard
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Reads the stored accent and applies it as the tint and `\.theme` below, cross-fading on change.
struct Themed: ViewModifier {
    @AppStorage(AccentTheme.storageKey) private var accent: AccentTheme = .spacey
    @AppStorage(AccentTheme.customKey) private var customHex = AccentTheme.defaultCustomHex

    func body(content: Content) -> some View {
        let theme = Theme(accent: accent, customHex: customHex)
        content
            .tint(theme.ink)
            .environment(\.theme, theme)
            .animation(Brand.Motion.theme, value: theme.key)
            .modifier(MotionPreference())
    }
}

/// The system's Reduce Motion setting, or SPACEY_REDUCE_MOTION=1 (dev aid, to check the
/// fallbacks without changing the system). Views read `\.reduceMotion`, set here.
private struct MotionPreference: ViewModifier {
    private static let forced = ProcessInfo.processInfo.environment["SPACEY_REDUCE_MOTION"] == "1"
    @Environment(\.accessibilityReduceMotion) private var system
    func body(content: Content) -> some View {
        content.environment(\.reduceMotion, system || Self.forced)
    }
}

private struct ReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var reduceMotion: Bool {
        get { self[ReduceMotionKey.self] }
        set { self[ReduceMotionKey.self] = newValue }
    }
}

extension View {
    func themed() -> some View { modifier(Themed()) }
}
