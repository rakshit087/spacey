import AppKit
import SwiftUI

// Preview of the four orb directions from the research (orb-notes.md): Halo, Matte aurora,
// Lens and Gather. Temporary: Settings › Appearance › Orb style picks one so we can choose.

/// The orb direction. `SPACEY_ORB=halo|matte|lens|gather` sets it on launch.
enum OrbStyle: String, CaseIterable, Identifiable {
    case halo, matte, lens, gather
    var id: String { rawValue }
    static let storageKey = "orbStyle"

    var title: String {
        switch self {
        case .halo: "Halo"
        case .matte: "Matte"
        case .lens: "Lens"
        case .gather: "Gather"
        }
    }

    /// Matte keeps the figure on its calm centre; the others put it under the orb.
    var figureOnOrb: Bool { self == .matte }
}

/// What the orb shows.
enum OrbPhase: Equatable {
    case idle
    /// Scanning or cleaning, with progress 0...1.
    case working(Double)
    case done

    var isWorking: Bool { if case .working = self { true } else { false } }
    var progress: Double { if case .working(let p) = self { p } else { 0 } }
}

/// One orb in the chosen style. Draws at most 30 fps from one clock, freezes under Reduce
/// Motion and stops while the window is hidden or the app is in the background.
/// `label` is drawn on the orb (Scan, the Matte figure, the done check).
struct StyledOrb<Label: View>: View {
    var phase: OrbPhase
    var hover: Double = 0
    @ViewBuilder var label: Label

    @AppStorage(OrbStyle.storageKey) private var style: OrbStyle = .matte
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.reduceMotion) private var reduceMotion
    @Environment(\.orbVisible) private var visible

    var body: some View {
        let palette = OrbColors(theme.color, dark: colorScheme == .dark)
        TimelineView(.animation(minimumInterval: Brand.Orb.frameInterval, paused: reduceMotion || !visible)) { context in
            // Frozen at a pleasant moment under Reduce Motion.
            let t = reduceMotion ? Brand.Orb.stillTime : context.date.timeIntervalSinceReferenceDate
            let input = OrbFrame(p: palette, t: t, phase: phase, hover: reduceMotion ? 0 : hover)
            ZStack {
                switch style {
                case .halo: HaloOrb(i: input)
                case .matte: MatteOrb(i: input)
                case .lens: LensOrb(i: input)
                case .gather: GatherOrb(i: input)
                }
            }
            // One Metal-rendered layer instead of many CPU-composited ones, on a canvas big
            // enough for the glow and Gather's scattered dots (it clips to its bounds).
            .frame(width: Brand.Metrics.orb * Brand.Orb.canvasScale, height: Brand.Metrics.orb * Brand.Orb.canvasScale)
            .drawingGroup()
            .id(style)
            .transition(.opacity)
        }
        .overlay { label.foregroundStyle(style == .gather ? palette.ink : .white) }
        .frame(width: Brand.Metrics.orb, height: Brand.Metrics.orb)
        .animation(Brand.Motion.theme, value: style)
        .animation(reduceMotion ? nil : Brand.Orb.hoverSpring, value: hover)
    }
}

// MARK: - Palette

/// One accent in, a small analogous palette out. Hues move one way only, and only lighter:
/// shifting green toward yellow or darkening it is what turns it olive.
struct OrbColors {
    let accent, deep, light, cool, mist, ink: Color
    let dark: Bool

    init(_ color: Color, dark: Bool) {
        self.dark = dark
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .systemGreen
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        func c(_ dh: CGFloat, _ ds: CGFloat, _ db: CGFloat) -> Color {
            var hh = (h + dh).truncatingRemainder(dividingBy: 1); if hh < 0 { hh += 1 }
            return Color(nsColor: NSColor(hue: hh, saturation: min(1, max(0, s * ds)), brightness: min(1, max(0, b * db)), alpha: 1))
        }
        accent = Color(nsColor: ns)
        deep = c(0, 1, 0.8)
        light = c(0.035, 0.72, 1.55)
        cool = c(0.08, 0.8, 1.3)
        mist = c(0.03, 0.42, 1.85)
        ink = dark ? c(0, 0.85, 1.45) : c(0, 1, 0.95)
    }
}

private struct OrbFrame {
    let p: OrbColors
    let t: Double
    let phase: OrbPhase
    let hover: Double
}

private var R: CGFloat { Brand.Metrics.orb / 2 }

// MARK: - Shared flow and grain

/// 3×3 mesh whose interior and edge midpoints drift on slow, incommensurate sines (9–14 s), so
/// it never visibly loops. macOS 14 gets a slowly turning angular gradient instead.
private struct Flow: View {
    let p: OrbColors
    let t: Double
    var speed: Double = 1
    var colors: [Color]? = nil

    var body: some View {
        let s = t * speed
        let cols = colors ?? [p.accent, p.deep, p.cool, p.deep, p.deep, p.deep, p.cool, p.accent, p.light]
        if #available(macOS 15, *) {
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [Float(0.5 + 0.22 * sin(s * 0.53 + 1)), 0], [1, 0],
                [0, Float(0.5 + 0.2 * sin(s * 0.37 + 3))],
                [Float(0.5 + 0.10 * sin(s * 0.61)), Float(0.52 + 0.09 * cos(s * 0.47))],
                [1, Float(0.5 + 0.2 * cos(s * 0.57 + 4))],
                [0, 1], [Float(0.5 + 0.22 * cos(s * 0.41 + 2)), 1], [1, 1],
            ], colors: cols, smoothsColors: true)
        } else {
            ZStack {
                cols[4]
                AngularGradient(colors: [cols[1], cols[3], cols[7], cols[5], cols[1]], center: .center,
                                angle: .degrees(s * 6))
                    .opacity(0.8)
            }
        }
    }
}

/// 128 px tileable monochrome noise, made once. Overlaid at 6–8 % it removes banding.
private enum OrbGrain {
    static let image: NSImage = {
        let n = 128
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                   samplesPerPixel: 1, hasAlpha: false, isPlanar: false,
                                   colorSpaceName: .deviceWhite, bytesPerRow: n, bitsPerPixel: 8)!
        for i in 0..<(n * n) { rep.bitmapData![i] = UInt8(hash01(i, 7) * 255) }
        let img = NSImage(size: NSSize(width: n / 2, height: n / 2))
        img.addRepresentation(rep)
        return img
    }()
}

private struct Grain: View {
    var opacity: Double
    var body: some View {
        Image(nsImage: OrbGrain.image)
            .resizable(resizingMode: .tile)
            .blendMode(.overlay)
            .opacity(opacity)
            .allowsHitTesting(false)
    }
}

/// Deterministic 0...1 hash.
private func hash01(_ i: Int, _ salt: Int = 0) -> Double {
    var x = UInt64(truncatingIfNeeded: i &* 0x9E3779B1 &+ salt &* 0x85EBCA77)
    x ^= x >> 33; x &*= 0xFF51AFD7ED558CCD; x ^= x >> 33; x &*= 0xC4CEB9FE1A85EC53; x ^= x >> 33
    return Double(x % 1_000_000) / 1_000_000
}

// MARK: - A · Halo: feathered luminous sphere, light rising as progress

private struct HaloOrb: View {
    let i: OrbFrame

    var body: some View {
        let p = i.p
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [p.light.opacity(p.dark ? 0.26 : 0.2), p.light.opacity(0)],
                                     center: .center, startRadius: R * 0.75, endRadius: R * (1.55 + 0.08 * i.hover)))
                .frame(width: R * 3.4, height: R * 3.4)
            ZStack {
                Flow(p: p, t: i.t, speed: i.phase.isWorking ? 1.8 : 1)
                RadialGradient(colors: [.clear, p.light.opacity(p.dark ? 0.38 : 0.4)], center: .center,
                               startRadius: R * 0.55, endRadius: R)
                RadialGradient(colors: [p.mist.opacity(0.35), .clear], center: UnitPoint(x: 0.5, y: 1),
                               startRadius: 0, endRadius: R)
                if i.phase.isWorking {
                    let level = 1 - i.phase.progress
                    LinearGradient(stops: [
                        .init(color: p.mist.opacity(0), location: max(0, level - 0.3)),
                        .init(color: p.mist.opacity(0.32), location: min(1, level + 0.3)),
                        .init(color: p.mist.opacity(0.38), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
                Grain(opacity: 0.08)
            }
            .frame(width: 2 * R, height: 2 * R)
            .mask(Circle().fill(RadialGradient(stops: [
                .init(color: .black, location: 0), .init(color: .black, location: 0.94),
                .init(color: .black.opacity(0), location: 1),
            ], center: .center, startRadius: 0, endRadius: R)))
            .scaleEffect(1 + 0.025 * i.hover)
        }
        .frame(width: 2 * R, height: 2 * R)
    }
}

// MARK: - B · Matte aurora: flat disc, slow inner light, one thin progress stroke

private struct MatteOrb: View {
    let i: OrbFrame

    var body: some View {
        let p = i.p
        ZStack {
            if i.phase.isWorking {
                Circle().stroke(p.ink.opacity(p.dark ? 0.18 : 0.14), lineWidth: 2)
                    .frame(width: 2 * R + 24, height: 2 * R + 24)
                Circle().trim(from: 0, to: i.phase.progress)
                    .stroke(p.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 2 * R + 24, height: 2 * R + 24)
                    .animation(.easeOut(duration: 0.4), value: i.phase.progress)
            }
            ZStack {
                p.deep
                Flow(p: p, t: i.t, speed: i.phase.isWorking ? 1.4 : 0.8, colors: [
                    p.deep, p.accent, p.deep,
                    p.cool, p.deep, p.accent,
                    p.deep, p.light, p.deep,
                ])
                .blur(radius: 26)
                .opacity(0.75)
                Grain(opacity: 0.07)
            }
            .frame(width: 2 * R, height: 2 * R)
            .clipShape(Circle())
            .scaleEffect(1 + 0.02 * i.hover)
        }
        .frame(width: 2 * R, height: 2 * R)
    }
}

// MARK: - C · Lens: a living field magnified in a thin rim-lit lens, progress in the rim

private struct LensOrb: View {
    let i: OrbFrame

    var body: some View {
        let p = i.p
        let speed = i.phase.isWorking ? 1.6 : 0.9
        ZStack {
            Flow(p: p, t: i.t, speed: speed)
                .frame(width: R * 3.2, height: R * 3.2)
                .blur(radius: 34)
                .mask(Circle().fill(RadialGradient(colors: [.black, .black.opacity(0)], center: .center,
                                                   startRadius: R * 0.5, endRadius: R * 1.6)))
                .opacity(p.dark ? 0.75 : 0.55)
            ZStack {
                Flow(p: p, t: i.t, speed: speed)
                    .frame(width: R * 3.2, height: R * 3.2)
                    .blur(radius: 10)
                    .scaleEffect(1.35)
                Circle().strokeBorder(p.deep.opacity(0.45), lineWidth: 10).blur(radius: 8)
                Grain(opacity: 0.06)
            }
            .frame(width: 2 * R, height: 2 * R)
            .clipShape(Circle())
            .overlay(
                Circle().strokeBorder(AngularGradient(stops: [
                    .init(color: .white.opacity(0.7), location: 0),
                    .init(color: .white.opacity(0.1), location: 0.25),
                    .init(color: .white.opacity(0.35), location: 0.5),
                    .init(color: .white.opacity(0.08), location: 0.75),
                    .init(color: .white.opacity(0.7), location: 1),
                ], center: .center, angle: .degrees(-135)), lineWidth: 1)
            )
            .overlay {
                if i.phase.isWorking {
                    Circle().inset(by: 2.5).trim(from: 0, to: i.phase.progress)
                        .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.4), value: i.phase.progress)
                }
            }
            .shadow(color: .black.opacity(p.dark ? 0.35 : 0.14), radius: 14, y: 8)
            .scaleEffect(1 + 0.025 * i.hover)
        }
        .frame(width: 2 * R, height: 2 * R)
    }
}

// MARK: - D · Gather: ~420 accent dots, scattered while working, settling as progress rises

private struct GatherOrb: View {
    let i: OrbFrame
    static let count = 420

    var body: some View {
        let p = i.p
        let palette = [p.accent, p.light, p.cool, p.deep, p.accent]
        let working = i.phase.isWorking
        let done = i.phase == .done
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            for k in 0..<Self.count {
                let f = (Double(k) + 0.5) / Double(Self.count)
                var r = R * (0.4 + 0.6 * sqrt(f))
                let a0 = Double(k) * 2.399963 + i.t * 0.04
                r *= 1 + 0.018 * sin(i.t * 1.1 - f * 5)
                var pos = CGPoint(x: c.x + r * cos(a0), y: c.y + r * sin(a0))
                var settled = 1.0
                if working {
                    let s = hash01(k, 3) * 0.92
                    let local = min(1, max(0, (i.phase.progress - s) / 0.08))
                    settled = local * local * (3 - 2 * local)
                    let sa = hash01(k, 5) * 2 * .pi + i.t * (0.05 + 0.08 * hash01(k, 9))
                    let sr = R * (1.05 + 0.45 * hash01(k, 11))
                    let scatter = CGPoint(x: c.x + sr * cos(sa), y: c.y + sr * sin(sa))
                    pos = CGPoint(x: scatter.x + (pos.x - scatter.x) * settled, y: scatter.y + (pos.y - scatter.y) * settled)
                }
                let d = (2 + 2 * hash01(k, 13)) * (done ? 1.12 : 1) * (1 + 0.15 * i.hover)
                ctx.opacity = 0.4 + 0.6 * settled
                ctx.fill(Path(ellipseIn: CGRect(x: pos.x - d / 2, y: pos.y - d / 2, width: d, height: d)),
                         with: .color(palette[Int(hash01(k, 17) * 5) % 5]))
            }
        }
        .frame(width: R * 4.4, height: R * 4.4)
        .frame(width: 2 * R, height: 2 * R)
    }
}

// MARK: - Visibility

private struct OrbVisibleKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// False while the window is hidden or minimised, or the app is in the background.
    var orbVisible: Bool {
        get { self[OrbVisibleKey.self] }
        set { self[OrbVisibleKey.self] = newValue }
    }
}

/// Watches its window and the app, and reports whether the orb can be seen.
struct WindowVisibilityReader: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> Reader { Reader(changed: changed) }
    func updateNSView(_ view: Reader, context: Context) { view.changed = changed }

    final class Reader: NSView {
        var changed: (Bool) -> Void
        private var tokens: [NSObjectProtocol] = []

        init(changed: @escaping (Bool) -> Void) {
            self.changed = changed
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tokens.forEach(NotificationCenter.default.removeObserver)
            guard let window else { tokens = []; return }
            let names: [(Notification.Name, Any?)] = [
                (NSWindow.didChangeOcclusionStateNotification, window),
                (NSWindow.didMiniaturizeNotification, window), (NSWindow.didDeminiaturizeNotification, window),
                (NSApplication.didBecomeActiveNotification, nil), (NSApplication.didResignActiveNotification, nil),
            ]
            tokens = names.map { name, object in
                NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    self?.update()
                }
            }
            update()
        }

        private func update() {
            guard let window else { return }
            changed(window.occlusionState.contains(.visible) && !window.isMiniaturized && NSApp.isActive)
        }

        deinit { tokens.forEach(NotificationCenter.default.removeObserver) }
    }
}
