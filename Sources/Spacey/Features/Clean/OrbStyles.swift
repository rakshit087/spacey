import AppKit
import SwiftUI

// Orb directions under test: Glass, Liquid metal and Noise. Temporary: Settings › Appearance ›
// Orb style picks one so it can be chosen in the running app.

/// The orb direction. `SPACEY_ORB=glass|metal|noise` sets it on launch.
enum OrbStyle: String, CaseIterable, Identifiable {
    case glass, metal, noise
    var id: String { rawValue }
    static let storageKey = "orbStyle"
    static let standard = OrbStyle.noise

    var title: String {
        switch self {
        case .glass: "Glass"
        case .metal: "Liquid metal"
        case .noise: "Noise"
        }
    }

    /// Noise keeps the figure on its calm centre; Glass and Liquid metal put it under the orb.
    var figureOnOrb: Bool { self == .noise }

    /// Frame cap. Noise runs at film rate (24 fps) so its grain reads as film, not fizz.
    var frameInterval: Double { self == .noise ? 1.0 / 24 : 1.0 / 30 }
}

/// What the orb shows.
enum OrbPhase: Equatable {
    case idle
    case scanning(Double)
    case cleaning(Double)
    case done

    var isWorking: Bool {
        switch self {
        case .scanning, .cleaning: true
        default: false
        }
    }
    var isCleaning: Bool { if case .cleaning = self { true } else { false } }
    var progress: Double {
        switch self {
        case .scanning(let p), .cleaning(let p): p
        default: 0
        }
    }
}

/// One orb in the chosen style. One clock, at most 30 fps, frozen under Reduce Motion, stopped
/// while the window is hidden or the app is in the background. `pulse` changes when a category
/// finishes (Liquid metal ripples). `label` is drawn on the orb.
struct StyledOrb<Label: View>: View {
    var phase: OrbPhase
    var hover: Double = 0
    var pulse: Int = 0
    @ViewBuilder var label: Label

    @AppStorage(OrbStyle.storageKey) private var style: OrbStyle = .standard
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.reduceMotion) private var reduceMotion
    @Environment(\.orbVisible) private var visible
    @State private var pulseDate = Date.distantPast

    var body: some View {
        let palette = OrbColors(theme.color, dark: colorScheme == .dark)
        TimelineView(.animation(minimumInterval: style.frameInterval, paused: reduceMotion || !visible)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            let t = reduceMotion ? Brand.Orb.stillTime : now
            let input = OrbFrame(p: palette, t: t, phase: phase, hover: reduceMotion ? 0 : hover,
                                 sincePulse: reduceMotion ? .infinity : now - pulseDate.timeIntervalSinceReferenceDate)
            ZStack {
                switch style {
                case .glass: GlassOrb(i: input)
                case .metal: MetalOrb(i: input)
                case .noise: NoiseOrb(i: input)
                }
            }
            // One Metal-rendered layer instead of many CPU-composited ones, on a canvas big
            // enough for shadows and the progress stroke (it clips to its bounds).
            .frame(width: Brand.Metrics.orb * Brand.Orb.canvasScale, height: Brand.Metrics.orb * Brand.Orb.canvasScale)
            .drawingGroup()
            .id(style)
            .transition(.opacity)
        }
        .frame(width: Brand.Metrics.orb, height: Brand.Metrics.orb)
        // ImageRenderer cannot draw system glass, so dev renders show the macOS 14–15 look.
        .overlay { if style == .glass && !OrbRender.active { SystemGlass().scaleEffect(1 + 0.02 * hover) } }
        .overlay { label.foregroundStyle(.white).shadow(color: .black.opacity(style == .noise ? 0 : 0.25), radius: 4) }
        .frame(width: Brand.Metrics.orb, height: Brand.Metrics.orb)
        .animation(Brand.Motion.theme, value: style)
        .animation(reduceMotion ? nil : Brand.Orb.hoverSpring, value: hover)
        .onChange(of: pulse) { pulseDate = Date() }
    }
}

/// macOS 26: the system's clear Liquid Glass over the drawn sphere, so its edge lenses the
/// living field. It sits outside the orb's Metal layer, which glass cannot render into.
private struct SystemGlass: View {
    var body: some View {
        if #available(macOS 26, *) {
            Circle().fill(.clear)
                .glassEffect(.clear, in: Circle())
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Palette

/// One accent in, a small analogous palette out. Hues move one way only, and only lighter.
struct OrbColors {
    let accent, deep, light, cool, mist, ink, shadow: Color
    let hue, saturation, brightness: CGFloat
    let dark: Bool

    init(_ color: Color, dark: Bool) {
        self.dark = dark
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .systemGreen
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        hue = h; saturation = s; brightness = b
        accent = Color(nsColor: ns)
        deep = Self.hsb(h, s, b, 0, 1, 0.8)
        light = Self.hsb(h, s, b, 0.035, 0.72, 1.55)
        cool = Self.hsb(h, s, b, 0.08, 0.8, 1.3)
        mist = Self.hsb(h, s, b, 0.03, 0.42, 1.85)
        ink = dark ? Self.hsb(h, s, b, 0, 0.85, 1.45) : Self.hsb(h, s, b, 0, 1, 0.95)
        shadow = Self.hsb(h, s, b, 0, 1.1, 0.3)
    }

    /// A shade of the accent: hue shift, saturation and brightness factors.
    func shade(_ dh: CGFloat = 0, s ks: CGFloat = 1, b kb: CGFloat = 1) -> Color {
        Self.hsb(hue, saturation, brightness, dh, ks, kb)
    }

    private static func hsb(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat, _ dh: CGFloat, _ ks: CGFloat, _ kb: CGFloat) -> Color {
        var hh = (h + dh).truncatingRemainder(dividingBy: 1); if hh < 0 { hh += 1 }
        return Color(nsColor: NSColor(hue: hh, saturation: min(1, max(0, s * ks)), brightness: min(1, max(0, b * kb)), alpha: 1))
    }
}

private struct OrbFrame {
    let p: OrbColors
    let t: Double
    let phase: OrbPhase
    let hover: Double
    /// Seconds since the last category finished.
    let sincePulse: Double
}

private var R: CGFloat { Brand.Metrics.orb / 2 }

// MARK: - Shared flow and textures

/// 3×3 mesh whose interior and edge midpoints drift on slow, incommensurate sines (9–14 s).
/// macOS 14 gets a slowly turning angular gradient instead.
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
                AngularGradient(colors: [cols[1], cols[3], cols[7], cols[5], cols[1]], center: .center, angle: .degrees(s * 6))
                    .opacity(0.8)
            }
        }
    }
}

/// Tileable textures, made once.
private enum OrbTexture {
    static let tile = 128
    /// Fine monochrome grain (white noise).
    static let grain = make { i, _, _ in hash01(i, 7) }
    /// A second grain with another seed: a fixed dither under the moving grain.
    static let dither = make { i, _, _ in hash01(i, 3) }
    /// Smooth tileable value noise (two octaves), for the slow flowing field.
    static let value = make { _, x, y in
        0.65 * valueNoise(x, y, cells: 4, salt: 11) + 0.35 * valueNoise(x, y, cells: 8, salt: 23)
    }

    private static func make(_ f: (Int, Int, Int) -> Double) -> NSImage {
        let n = tile
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                   samplesPerPixel: 1, hasAlpha: false, isPlanar: false,
                                   colorSpaceName: .deviceWhite, bytesPerRow: n, bitsPerPixel: 8)!
        for y in 0..<n { for x in 0..<n { rep.bitmapData![y * n + x] = UInt8(max(0, min(255, f(y * n + x, x, y) * 255))) } }
        let img = NSImage(size: NSSize(width: n, height: n))
        img.addRepresentation(rep)
        return img
    }

    /// Value noise on a `cells`×`cells` lattice that wraps, smoothstep-interpolated.
    private static func valueNoise(_ x: Int, _ y: Int, cells: Int, salt: Int) -> Double {
        let fx = Double(x) / Double(tile) * Double(cells), fy = Double(y) / Double(tile) * Double(cells)
        let x0 = Int(fx), y0 = Int(fy)
        let tx = fx - Double(x0), ty = fy - Double(y0)
        func v(_ i: Int, _ j: Int) -> Double { hash01((i % cells) + (j % cells) * 97, salt) }
        let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
        let a = v(x0, y0) + (v(x0 + 1, y0) - v(x0, y0)) * sx
        let b = v(x0, y0 + 1) + (v(x0 + 1, y0 + 1) - v(x0, y0 + 1)) * sx
        return a + (b - a) * sy
    }
}

/// A texture tiled over a square of `size`, slid by `offset` (wrapped to one tile).
private struct Tiled: View {
    let image: NSImage
    var scale: CGFloat = 1
    var offset: CGSize = .zero
    let size: CGFloat

    var body: some View {
        let tile = CGFloat(OrbTexture.tile) * scale
        let ox = offset.width.truncatingRemainder(dividingBy: tile), oy = offset.height.truncatingRemainder(dividingBy: tile)
        Image(nsImage: image)
            .resizable(resizingMode: .tile)
            .frame(width: (size + 2 * tile) / scale, height: (size + 2 * tile) / scale)
            .scaleEffect(scale)
            .offset(x: ox, y: oy)
            .frame(width: size, height: size)
            .clipped()
            .allowsHitTesting(false)
    }
}

/// Deterministic 0...1 hash.
private func hash01(_ i: Int, _ salt: Int = 0) -> Double {
    var x = UInt64(truncatingIfNeeded: i &* 0x9E3779B1 &+ salt &* 0x85EBCA77)
    x ^= x >> 33; x &*= 0xFF51AFD7ED558CCD; x ^= x >> 33; x &*= 0xC4CEB9FE1A85EC53; x ^= x >> 33
    return Double(x % 1_000_000) / 1_000_000
}

/// Thin progress stroke just outside the orb.
private struct ProgressStroke: View {
    let p: OrbColors
    let progress: Double
    var body: some View {
        ZStack {
            Circle().stroke(p.ink.opacity(p.dark ? 0.18 : 0.14), lineWidth: 2)
            Circle().trim(from: 0, to: progress)
                .stroke(p.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.4), value: progress)
        }
        .frame(width: 2 * R + 24, height: 2 * R + 24)
    }
}

// MARK: - 1 · Glass: a clear sphere over a living field

/// A polished glass marble on the window. Behind it a slow accent field; inside, that field
/// magnified and turned over, as a real sphere shows it. On macOS 26 the system Liquid Glass
/// gives the edge its lensing; before that a refraction band and rim stand in. Light: one
/// window reflection upper left, a caustic lower right, a contact shadow with focused light
/// in it. Progress runs as a bright arc in the rim.
private struct GlassOrb: View {
    let i: OrbFrame

    var body: some View {
        let p = i.p
        let speed = i.phase.isWorking ? 1.6 : 0.7
        ZStack {
            // Contact shadow, with light focused through the sphere into its middle.
            Ellipse().fill(.black.opacity(p.dark ? 0.45 : 0.16))
                .frame(width: R * 1.4, height: R * 0.2).blur(radius: 9).offset(y: R * 1.08)
            Ellipse().fill(p.mist.opacity(p.dark ? 0.55 : 0.75))
                .frame(width: R * 0.55, height: R * 0.09).blur(radius: 5).offset(y: R * 1.06)

            // The living field the glass refracts.
            Flow(p: p, t: i.t, speed: speed)
                .frame(width: R * 2.7, height: R * 2.7)
                .blur(radius: 30)
                .mask(Circle().fill(RadialGradient(colors: [.black, .black.opacity(0)], center: .center,
                                                   startRadius: R * 0.55, endRadius: R * 1.35)))
                .opacity(p.dark ? 0.7 : 0.5)

            sphere(p, speed: speed)
                .scaleEffect(1 + 0.02 * i.hover)
        }
        .frame(width: 2 * R, height: 2 * R)
    }

    private func sphere(_ p: OrbColors, speed: Double) -> some View {
        ZStack {
            // Inside: the field, magnified and turned over, a little lighter than the field
            // outside because a clear sphere gathers light.
            Flow(p: p, t: i.t, speed: speed, colors: [
                p.light, p.accent, p.cool,
                p.accent, p.deep, p.accent,
                p.cool, p.accent, p.light,
            ])
            .frame(width: R * 2.7, height: R * 2.7)
            .blur(radius: 10)
            .scaleEffect(1.25)
            .rotationEffect(.degrees(180))
            .frame(width: 2 * R, height: 2 * R)
            // Refraction band: near the edge the sphere bends the view away, so it reads denser.
            Circle().strokeBorder(p.shadow.opacity(p.dark ? 0.55 : 0.4), lineWidth: R * 0.22).blur(radius: R * 0.12)
            // Light leaving the far side: a soft crescent inside the lower rim.
            Circle().inset(by: R * 0.06).trim(from: 0.12, to: 0.38)
                .stroke(p.mist.opacity(0.7), style: StrokeStyle(lineWidth: R * 0.16, lineCap: .round))
                .blur(radius: R * 0.09)
            // Specular: a thin bright crescent along the upper-left rim, and one small
            // window reflection near it. Sharp but small, no gloss blob.
            Circle().inset(by: R * 0.07).trim(from: 0.56, to: 0.74)
                .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: R * 0.05, lineCap: .round))
                .blur(radius: 1.6)
            Ellipse().fill(.white.opacity(0.8))
                .frame(width: R * 0.2, height: R * 0.1)
                .rotationEffect(.degrees(-40))
                .offset(x: -R * 0.48, y: -R * 0.5)
                .blur(radius: 0.8)
            // Thin rim: bright at top left and lower right, where the edge faces the light.
            Circle().strokeBorder(AngularGradient(stops: [
                .init(color: .white.opacity(0.8), location: 0),
                .init(color: .white.opacity(0.05), location: 0.22),
                .init(color: .white.opacity(0.4), location: 0.5),
                .init(color: .white.opacity(0.05), location: 0.78),
                .init(color: .white.opacity(0.8), location: 1),
            ], center: .center, angle: .degrees(-135)), lineWidth: 0.75)
            if i.phase.isWorking {
                Circle().inset(by: 2.5).trim(from: 0, to: i.phase.progress)
                    .stroke(.white.opacity(0.95), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: p.mist, radius: 3)
                    .animation(.easeOut(duration: 0.4), value: i.phase.progress)
            }
        }
        .frame(width: 2 * R, height: 2 * R)
        .clipShape(Circle())
    }
}

// MARK: - 2 · Liquid metal: a slow chrome blob tinted by the accent

/// Outline of the liquid: a circle whose radius wobbles with three slow waves, plus a fast
/// decaying ripple after each finished category.
private struct BlobShape: Shape {
    var t: Double
    var amplitude: Double
    var ripple: Double

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r0 = min(rect.width, rect.height) / 2
        var path = Path()
        let n = 120
        for k in 0...n {
            let a = Double(k) / Double(n) * 2 * .pi
            let wave = 0.5 * sin(3 * a + t * 0.7) + 0.3 * sin(5 * a - t * 0.9 + 1) + 0.2 * sin(2 * a + t * 0.5 + 2)
            let r = r0 * (1 - amplitude - ripple + amplitude * wave + ripple * sin(9 * a - t * 7))
            let pt = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}

/// Chrome reads as a reflected world: bright sky above a dark horizon, lit ground below. The
/// reflection's bands ripple slowly; a crisp highlight and a thin rim sell the metal. Hover
/// lets it wobble, a finished category sends a ripple round it, cleaning pulls it in.
private struct MetalOrb: View {
    let i: OrbFrame

    var body: some View {
        let p = i.p
        let ripple = i.sincePulse.isFinite ? 0.035 * exp(-max(0, i.sincePulse) * 2.6) : 0
        let amplitude = 0.016 + 0.02 * i.hover + (i.phase.isWorking ? 0.012 : 0)
        let shape = BlobShape(t: i.t, amplitude: amplitude, ripple: ripple)
        let scale = i.phase.isCleaning ? 0.9 : 1.0
        ZStack {
            // Grounding shadow.
            Ellipse().fill(.black.opacity(p.dark ? 0.5 : 0.18))
                .frame(width: R * 1.3, height: R * 0.18).blur(radius: 8).offset(y: R * 1.07 * scale)
            ZStack {
                reflection(p)
                // Silhouette darkening: metal edges mirror the darker surroundings.
                shape.stroke(p.shadow.opacity(0.55), lineWidth: R * 0.14).blur(radius: R * 0.07)
                // Rim light from above.
                shape.stroke(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0)], startPoint: .top, endPoint: .center),
                             lineWidth: 1.2)
                // Crisp reflection of a window, bent by the curve: a short bright arc.
                Circle().inset(by: R * 0.12).trim(from: 0.6, to: 0.7)
                    .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: R * 0.07, lineCap: .round))
                    .blur(radius: 1)
            }
            .frame(width: 2 * R, height: 2 * R)
            .clipShape(shape)
            .scaleEffect(scale * (1 + 0.015 * i.hover))
            .animation(.spring(response: 0.5, dampingFraction: 0.8), value: scale)
            if i.phase.isWorking { ProgressStroke(p: p, progress: i.phase.progress) }
        }
        .frame(width: 2 * R, height: 2 * R)
    }

    /// The environment reflected in the metal: rows from sky to ground, bands that ripple.
    @ViewBuilder
    private func reflection(_ p: OrbColors) -> some View {
        let t = i.t * (i.phase.isWorking ? 1.5 : 1)
        // Mercury: mostly neutral, the accent only tints it.
        let sky = p.shade(0.02, s: 0.12, b: 2.4)
        let skyLow = p.shade(0.03, s: 0.3, b: 1.5)
        let horizon = p.shade(0, s: 0.5, b: 0.22)
        let ground = p.shade(0, s: 0.45, b: 0.75)
        let groundLow = p.shade(0.03, s: 0.35, b: 1.35)
        if #available(macOS 15, *) {
            let y = { (base: Double, k: Double, o: Double) -> Float in Float(base + 0.035 * sin(t * k + o)) }
            MeshGradient(width: 3, height: 5, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, y(0.3, 0.6, 0)], [Float(0.5 + 0.06 * sin(t * 0.4)), y(0.27, 0.7, 1)], [1, y(0.32, 0.5, 2)],
                [0, y(0.5, 0.8, 3)], [Float(0.5 + 0.08 * sin(t * 0.33 + 1)), y(0.46, 0.6, 4)], [1, y(0.52, 0.9, 5)],
                [0, y(0.64, 0.5, 6)], [0.5, y(0.6, 0.7, 7)], [1, y(0.66, 0.6, 8)],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: [
                sky, sky, skyLow,
                skyLow, skyLow, skyLow,
                horizon, horizon, horizon,
                ground, ground, ground,
                groundLow, groundLow, ground,
            ], smoothsColors: true)
        } else {
            LinearGradient(stops: [
                .init(color: sky, location: 0), .init(color: skyLow, location: 0.3),
                .init(color: horizon, location: 0.5), .init(color: ground, location: 0.62),
                .init(color: groundLow, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
    }
}

// MARK: - 3 · Noise: a calm, tactile disc of living grain

/// A matte disc: the accent's deep shade, a slow aurora under the surface, a soft flowing
/// value-noise field, and film grain that moves at 24 fps over a fixed fine dither. A faint
/// inner shadow and top light make it feel like a matte object. The figure sits on its calm
/// centre; progress is one thin stroke outside.
private struct NoiseOrb: View {
    let i: OrbFrame

    var body: some View {
        let p = i.p
        let d = 2 * R
        let frame = Int(i.t * 24)
        ZStack {
            if i.phase.isWorking { ProgressStroke(p: p, progress: i.phase.progress) }
            ZStack {
                p.deep
                Flow(p: p, t: i.t, speed: i.phase.isWorking ? 1.4 : 0.7, colors: [
                    p.deep, p.accent, p.deep,
                    p.cool, p.deep, p.accent,
                    p.deep, p.light, p.deep,
                ])
                .frame(width: d * 1.4, height: d * 1.4)
                .blur(radius: 26)
                .frame(width: d, height: d)
                .opacity(0.7)
                // Slow flowing noise: two octaves drifting in different directions.
                Tiled(image: OrbTexture.value, scale: 1.6, offset: CGSize(width: i.t * 3, height: i.t * 1.4), size: d)
                    .blendMode(.softLight).opacity(p.dark ? 0.55 : 0.45)
                Tiled(image: OrbTexture.value, scale: 0.9, offset: CGSize(width: -i.t * 2.2, height: i.t * 2.8), size: d)
                    .blendMode(.softLight).opacity(0.3)
                // Calm centre: keeps the figure on an even tone.
                RadialGradient(colors: [p.deep.opacity(0.55), p.deep.opacity(0)], center: .center,
                               startRadius: 0, endRadius: R * 0.62)
                // Film grain over a fixed dither.
                Tiled(image: OrbTexture.dither, scale: 0.5, size: d)
                    .blendMode(.overlay).opacity(0.06)
                Tiled(image: OrbTexture.grain, scale: 0.5,
                      offset: CGSize(width: hash01(frame, 1) * 64, height: hash01(frame, 2) * 64), size: d)
                    .blendMode(.overlay).opacity(p.dark ? 0.11 : 0.09)
                // Matte object: faint inner shadow at the rim, a little light from above.
                Circle().strokeBorder(.black.opacity(p.dark ? 0.35 : 0.22), lineWidth: R * 0.1).blur(radius: R * 0.08)
                Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .center),
                                      lineWidth: 1)
            }
            .frame(width: d, height: d)
            .clipShape(Circle())
            .scaleEffect(1 + 0.02 * i.hover)
        }
        .frame(width: d, height: d)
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
