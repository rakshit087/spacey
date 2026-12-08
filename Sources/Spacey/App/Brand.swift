import AppKit
import SwiftUI

/// Spacey's colours, type and spacing. Views use these tokens instead of literal numbers.
///
/// The person picks only the accent (see `AccentTheme`); everything tinted derives from it.
enum Brand {
    /// Neutral tile behind cards and monochrome glyphs.
    static let tile = Color.primary.opacity(0.06)
    /// Faint highlight under a hovered row or button.
    static let hover = Color.primary.opacity(0.06)
    /// Track behind progress rings and size bars.
    static let track = Color.primary.opacity(0.08)
    /// Quiet warnings: amber, darkened in light mode so it reads on white.
    static let warning = Color(nsColor: dynamic(light: 0xA85100, dark: 0xFFB340))

    /// Fill under a selected item: the accent at low strength (both modes keep primary text
    /// above 4.5:1 on it, whatever the accent).
    static func selection(_ accent: Color) -> Color { accent.opacity(Opacity.selection) }

    /// Contrast targets (WCAG ratios) and the backgrounds they are measured against.
    enum Contrast {
        /// White text on a filled accent; below this, text on it turns dark.
        static let onFill: CGFloat = 3
        /// Accent-coloured text and symbols on the window background.
        static let ink: CGFloat = 3.5
        static let lightBackground = NSColor.white
        static let darkBackground = NSColor(hex: 0x1E1E1E)
    }

    enum Opacity {
        static let selection: Double = 0.16
        static let barFill: Double = 0.85
        static let pressed: Double = 0.55
        static let primaryPressed: Double = 0.8
        static let disabled: Double = 0.4
        static let ringTrack: Double = 0.14
        static let glow: Double = 0.35
        /// White wash over a hovered primary button.
        static let hoverLift: Double = 0.12
    }

    /// Text styles beyond the system ones.
    enum Typography {
        /// The big figure on the Clean screen ("4.2").
        static let hero = Font.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit()
        /// Its unit ("GB").
        static let heroUnit = Font.system(size: 26, weight: .medium, design: .rounded)
        /// Figure inside the progress ring.
        static let ring = Font.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit()
        /// Label inside the Scan orb.
        static let orb = Font.system(size: 22, weight: .semibold, design: .rounded)
        /// Total in the review header.
        static let total = Font.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit()
        /// Values on stat cards.
        static let stat = Font.system(.title2, design: .rounded).weight(.semibold).monospacedDigit()
        /// Sizes in rows.
        static let size = Font.body.monospacedDigit()
        static let sizeSmall = Font.callout.monospacedDigit()
        /// Paths in item rows.
        static let path = Font.callout
        static let pathDetail = Font.caption
    }

    /// Spacing and size tokens shared by every screen.
    enum Metrics {
        /// Window.
        static let windowMin = CGSize(width: 620, height: 560)
        static let windowIdeal = CGSize(width: 700, height: 640)
        /// Outer padding of a screen and the widest its content grows.
        static let screenPadding: CGFloat = 24
        static let contentMaxWidth: CGFloat = 680
        /// Gaps between blocks on a screen, and inside a block.
        static let sectionSpacing: CGFloat = 20
        static let stackSpacing: CGFloat = 10
        static let tightSpacing: CGFloat = 4
        /// Scan orb and the progress ring it turns into.
        static let orb: CGFloat = 176
        static let ringWidth: CGFloat = 6
        static let orbHoverScale: CGFloat = 1.03
        static let orbPressScale: CGFloat = 0.96
        /// Bottom action bar.
        static let barPaddingH: CGFloat = 24
        static let barPaddingV: CGFloat = 12
        static let barSpacing: CGFloat = 10
        /// Primary (accent capsule) button.
        static let primaryHeight: CGFloat = 30
        static let primaryPaddingH: CGFloat = 16
        static let primaryPressScale: CGFloat = 0.97
        /// Review rows.
        static let rowHeight: CGFloat = 40
        static let itemRowHeight: CGFloat = 34
        static let rowPaddingH: CGFloat = 10
        static let rowRadius: CGFloat = 8
        static let rowSpacing: CGFloat = 2
        static let itemIndent: CGFloat = 34
        static let iconBox: CGFloat = 22
        static let checkbox: CGFloat = 16
        static let checkboxRadius: CGFloat = 4.5
        static let checkboxBorder: CGFloat = 1.2
        static let checkmark: CGFloat = 10
        static let chevron: CGFloat = 10
        /// Size bar in a category row.
        static let barWidth: CGFloat = 96
        static let barHeight: CGFloat = 4
        static let sizeColumn: CGFloat = 76
        /// Cards and small boxes.
        static let cornerRadius: CGFloat = 10
        static let cardPadding: CGFloat = 14
        static let cardMinWidth: CGFloat = 140
        /// Activity chart.
        static let chartHeight: CGFloat = 150
        static let chartBarRadius: CGFloat = 3
        /// Theme swatches.
        static let swatch: CGFloat = 26
        static let swatchRing: CGFloat = 34
        static let swatchRingWidth: CGFloat = 2
        static let swatchSpacing: CGFloat = 8
        static let swatchHoverScale: CGFloat = 1.08
        /// Settings panes.
        static let settingsWidth: CGFloat = 460
        /// Settings tab bar: each tab's size, gap and icon size.
        static let settingsTab = CGSize(width: 76, height: 50)
        static let settingsTabSpacing: CGFloat = 4
        static let settingsTabIcon: CGFloat = 18
        static let generalHeight: CGFloat = 200
        static let appearanceHeight: CGFloat = 320
        /// Quiet warning line.
        static let warningMaxWidth: CGFloat = 420
        static let popoverWidth: CGFloat = 360
        static let popoverPadding: CGFloat = 14
    }

    /// Clean screen orb (preview of four research directions).
    enum Orb {
        /// 30 fps cap: the flow is slow, so more frames only cost CPU.
        static let frameInterval: Double = 1.0 / 30
        /// The moment the orb freezes at under Reduce Motion.
        static let stillTime: Double = 3.2
        static let hoverSpring = Animation.spring(response: 0.35, dampingFraction: 0.85)
        /// Room above and below the orb.
        static let padding: CGFloat = 10
        /// Size of the orb's drawing canvas relative to the orb: room for the hover swell only.
        /// The canvas is clipped to a circle, so nothing renders beyond the disc.
        static let canvasScale: CGFloat = 1.04
    }

    /// Animation tokens. Every one falls back to a short fade under Reduce Motion.
    enum Motion {
        static func spring(_ reduce: Bool) -> Animation {
            reduce ? .easeInOut(duration: 0.18) : .spring(response: 0.32, dampingFraction: 0.82)
        }
        /// The freed figure landing on the done screen.
        static func land(_ reduce: Bool) -> Animation {
            reduce ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.62)
        }
        static func quick(_ reduce: Bool) -> Animation? { reduce ? nil : .easeOut(duration: 0.12) }
        /// A window or pane changing size: no overshoot, so the edge never bounces.
        static func resize(_ reduce: Bool) -> Animation {
            reduce ? .easeInOut(duration: 0.18) : .smooth(duration: 0.25)
        }
        static let fade = Animation.easeInOut(duration: 0.22)
        static let theme = Animation.easeInOut(duration: 0.35)
        /// Rolling counters.
        static let counter = Animation.smooth(duration: 0.25)
        /// Pause before the freed figure lands, so the ring settles into the badge first.
        static let landDelay = Duration.milliseconds(180)
        /// Starting scale of the landing figure.
        static let landFrom: CGFloat = 0.86
    }

    static func dynamic(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(hex: hex)
        }
    }
}

extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// WCAG relative luminance (0 black ... 1 white).
    var luminance: CGFloat {
        guard let c = usingColorSpace(.sRGB) else { return 0.5 }
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }

    /// Contrast ratio against white.
    var contrastWithWhite: CGFloat { contrast(with: .white) }

    func contrast(with other: NSColor) -> CGFloat {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// This colour, darkened or lightened in small steps (keeping its hue) until it reaches
    /// `ratio` against `background`. Unchanged when it already does.
    func adjusted(toContrast ratio: CGFloat, against background: NSColor) -> NSColor {
        guard let c = usingColorSpace(.sRGB) else { return self }
        if c.contrast(with: background) >= ratio { return c }
        let darken = background.luminance > 0.5
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        var candidate = c
        for _ in 0..<40 {
            if darken { b = max(0, b - 0.025) } else { b = min(1, b + 0.025); s = max(0, s - 0.02) }
            candidate = NSColor(hue: h, saturation: s, brightness: b, alpha: a).usingColorSpace(.sRGB) ?? c
            if candidate.contrast(with: background) >= ratio { break }
        }
        return candidate
    }

    var hexValue: Int {
        guard let c = usingColorSpace(.sRGB) else { return 0 }
        // A Display P3 pick can land outside 0...1 in sRGB; clamp so no channel spills into the next.
        func channel(_ v: CGFloat) -> Int { Int(round(min(1, max(0, v)) * 255)) }
        return (channel(c.redComponent) << 16) | (channel(c.greenComponent) << 8) | channel(c.blueComponent)
    }
}
