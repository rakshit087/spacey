import AppKit
import QuartzCore
import SwiftUI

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
    var progress: Double {
        switch self {
        case .scanning(let p), .cleaning(let p): p
        default: 0
        }
    }
}

/// The orb: a calm, tactile disc of living grain. The accent's deep shade, a slow aurora under
/// the surface, a soft flowing value-noise field, and film grain that moves at 24 fps over a
/// fixed fine dither. Shading makes it read as a ball rather than a disc: light from the top left,
/// a darker lower-right side, a little light bounced back along the bottom edge, and a sheen.
///
/// Inside it has depth, like looking into glass: the blurred aurora is far back and the soft
/// lights nearer. With `tilt` (the pointer's place over the orb, -1...1 on each axis) the deeper a layer
/// is, the further it shifts away from the pointer; the surface stays put. The figure (`label`)
/// sits on its calm centre; progress is one thin stroke inside the rim.
///
/// Cost: every texture is drawn once. The motion is Core Animation (moves and turns of those
/// textures), which the system composites without waking the app, so the orb uses next to no
/// CPU. It stops while the window is hidden or the app is in the background, and is still under
/// Reduce Motion (no parallax either). Nothing is drawn outside the disc: no glow, no shadow.
struct OrbView<Label: View>: View {
    var phase: OrbPhase
    var hover: Double = 0
    /// Where the pointer is over the orb, -1...1 on each axis (zero: centred or away).
    var tilt: CGSize = .zero
    @ViewBuilder var label: Label

    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.reduceMotion) private var reduceMotion
    @Environment(\.orbVisible) private var visible

    var body: some View {
        let dark = colorScheme == .dark
        let d = Brand.Metrics.orb
        let palette = OrbColors(theme.color, dark: dark)
        let t = reduceMotion ? .zero : tilt
        NoiseLayers(palette: palette, paletteKey: "\(theme.key)-\(dark)",
                    progress: phase.isWorking ? phase.progress : nil, working: phase.isWorking, hovering: hover > 0.5,
                    running: visible && !reduceMotion, still: reduceMotion, tilt: t)
        .frame(width: d, height: d)
        // The sheen: a soft light at the top left, on the surface, so it moves only a little.
        .overlay {
            Circle().fill(RadialGradient(colors: [.white.opacity(dark ? 0.2 : 0.26), .white.opacity(0)],
                                         center: UnitPoint(x: 0.32 - 0.03 * t.width, y: 0.24 - 0.03 * t.height),
                                         startRadius: 0, endRadius: d * 0.42))
                .allowsHitTesting(false)
        }
        .clipShape(Circle())
        // onAccent: white, or dark on a light custom accent where white would not read.
        .overlay { label.foregroundStyle(theme.onAccent) }
        .frame(width: d, height: d)
        .animation(reduceMotion ? nil : Brand.Orb.tiltSpring, value: t)
    }
}

// MARK: - Palette

/// One accent in, a small analogous palette out. Hues move a little either side, and only lighter.
struct OrbColors {
    let accent, deep, light, cool, warm: Color
    let dark: Bool

    init(_ color: Color, dark: Bool) {
        self.dark = dark
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .systemGreen
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        accent = Color(nsColor: ns)
        deep = Self.hsb(h, s, b, 0, 1, 0.8)
        light = Self.hsb(h, s, b, 0.035, 0.72, 1.55)
        cool = Self.hsb(h, s, b, 0.08, 0.8, 1.3)
        // The one step back round the wheel: only the smallest wandering light uses it.
        warm = Self.hsb(h, s, b, -0.028, 0.9, 1.4)
    }

    private static func hsb(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat, _ dh: CGFloat, _ ks: CGFloat, _ kb: CGFloat) -> Color {
        var hh = (h + dh).truncatingRemainder(dividingBy: 1); if hh < 0 { hh += 1 }
        return Color(nsColor: NSColor(hue: hh, saturation: min(1, max(0, s * ks)), brightness: min(1, max(0, b * kb)), alpha: 1))
    }
}

// MARK: - The moving layers

/// The disc's moving parts, as Core Animation layers.
private struct NoiseLayers: NSViewRepresentable {
    let palette: OrbColors
    let paletteKey: String
    let progress: Double?
    let working: Bool
    let hovering: Bool
    let running: Bool
    let still: Bool
    let tilt: CGSize

    func makeNSView(context: Context) -> NoiseLayerView { NoiseLayerView() }

    func updateNSView(_ view: NoiseLayerView, context: Context) {
        view.update(palette: palette, key: paletteKey, progress: progress, working: working, hovering: hovering,
                    running: running, still: still)
        view.parallax(tilt)
    }
}

private final class NoiseLayerView: NSView {
    private static let d = Brand.Metrics.orb
    /// Textures are made for a 2× screen; a 1× screen scales them down.
    private static let scale: CGFloat = 2

    private let base = CALayer()
    /// The aurora. Its clock runs a little faster under the pointer, twice as fast while scanning or cleaning.
    private let flow = CALayer()
    private let flowA = CALayer(), flowB = CALayer()
    /// Three soft lights and one small bright spark that wander, swell, shrink and fade, each on
    /// its own clock, while the group turns.
    private let wander = CALayer()
    private let lights = [CAGradientLayer(), CAGradientLayer(), CAGradientLayer(), CAGradientLayer()]
    /// Value noise, glow, centre, grain: their clock only ever runs or stops.
    private let drift = CALayer()
    private let valueA = CALayer(), valueB = CALayer()
    /// A soft light just above the centre that slowly brightens and fades.
    private let glow = CAGradientLayer()
    private let centre = CAGradientLayer()
    private let dither = CALayer(), grain = CALayer()
    /// Matte object: faint inner shadow at the rim, a little light from above. Drawn once.
    private let rim = CALayer()
    /// Thin progress stroke just inside the rim: a faint track and the filled part.
    private let track = CAShapeLayer(), fill = CAShapeLayer()

    private var key = ""
    private var rates: (flow: Float, drift: Float)?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.d, height: Self.d))
        let root = CALayer()
        layer = root
        wantsLayer = true
        root.masksToBounds = true
        root.cornerRadius = Self.d / 2
        for l in [base, flow, drift, rim, track, fill] { root.addSublayer(l) }
        for l in [flowA, flowB, wander] { flow.addSublayer(l) }
        for l in lights { wander.addSublayer(l) }
        for l in [valueA, valueB, glow, centre, dither, grain] { drift.addSublayer(l) }
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        // The layers are laid out for the orb's size; centre them in whatever SwiftUI gives.
        let s = bounds.width / Self.d
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in [base, flow, drift, rim, track, fill] {
            l.setAffineTransform(CGAffineTransform(scaleX: s, y: s))
            l.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        CATransaction.commit()
    }

    /// The parts that never change: geometry, textures and their motion.
    private func build() {
        let d = Self.d
        let box = CGRect(x: 0, y: 0, width: d, height: d)
        for l in [base, flow, drift, rim, track, fill] { l.bounds = box; l.position = CGPoint(x: d / 2, y: d / 2) }
        rim.contentsScale = Self.scale

        // Progress ring: starts at the top, runs clockwise.
        let ring = CGMutablePath()
        ring.addArc(center: CGPoint(x: d / 2, y: d / 2), radius: d / 2 - 3,
                    startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        for (l, width, alpha) in [(track, 2.0, 0.18), (fill, 2.5, 0.95)] {
            l.path = ring
            l.fillColor = nil
            l.strokeColor = NSColor.white.withAlphaComponent(alpha).cgColor
            l.lineWidth = width
            l.lineCap = .round
            l.isHidden = true
        }
        fill.strokeEnd = 0
        for l in [flowA, flowB] {
            l.bounds = CGRect(x: 0, y: 0, width: d * 1.4, height: d * 1.4)
            l.position = CGPoint(x: d / 2, y: d / 2)
            l.contentsScale = Self.scale
        }
        flowA.opacity = 0.7
        // The aurora: two blurred flows turning opposite ways, one breathing in and out.
        flowA.add(Self.spin(by: 2 * .pi, every: 60), forKey: "spin")
        flowB.add(Self.spin(by: -2 * .pi, every: 44), forKey: "spin")
        let breathe = CABasicAnimation(keyPath: "opacity")
        breathe.fromValue = 0; breathe.toValue = 0.7
        breathe.duration = 9; breathe.autoreverses = true; breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        flowB.add(breathe, forKey: "breathe")

        // Wandering lights: radial gradients (no blur filter, so they composite for free). Each
        // drifts, swells and fades along its own path and back; the clocks (5, 6, 7, 9 s) never line up.
        wander.bounds = box
        wander.position = CGPoint(x: d / 2, y: d / 2)
        wander.add(Self.spin(by: 2 * .pi, every: 24), forKey: "spin")
        // Each move: x and y offset in points, scale, opacity.
        let paths: [(centre: CGPoint, size: CGFloat, moves: [(CGFloat, CGFloat, CGFloat, Double)], seconds: Double)] = [
            (CGPoint(x: 0.42, y: 0.39), 0.74, [(0, 0, 1, 1), (56, 34, 1.35, 0.55), (18, 84, 0.75, 0.9)], 7),
            (CGPoint(x: 0.79, y: 0.66), 0.64, [(0, 0, 1.1, 0.6), (-68, -28, 0.7, 1), (-30, 44, 1.4, 0.7)], 9),
            (CGPoint(x: 0.45, y: 0.80), 0.54, [(0, 0, 0.9, 0.9), (36, -60, 1.3, 0.5), (-50, -14, 1, 1)], 6),
            (CGPoint(x: 0.30, y: 0.30), 0.30, [(0, 0, 0.8, 0.2), (70, 40, 1.2, 1), (40, 95, 0.6, 0.3)], 5),
        ]
        for (l, p) in zip(lights, paths) {
            let c = CGPoint(x: p.centre.x * d, y: p.centre.y * d)
            l.type = .radial
            l.startPoint = CGPoint(x: 0.5, y: 0.5)
            l.endPoint = CGPoint(x: 1, y: 1)
            l.locations = [0, 0.45, 1]
            l.bounds = CGRect(x: 0, y: 0, width: p.size * d, height: p.size * d)
            l.position = c
            let move = CAKeyframeAnimation(keyPath: "position")
            move.values = p.moves.map { NSValue(point: CGPoint(x: c.x + $0.0, y: c.y + $0.1)) }
            let swell = CAKeyframeAnimation(keyPath: "transform.scale")
            swell.values = p.moves.map { $0.2 }
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = p.moves.map { $0.3 }
            let path = CAAnimationGroup()
            path.animations = [move, swell, fade]
            for a in [move, swell, fade] {
                a.duration = p.seconds
                a.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut)]
            }
            path.duration = p.seconds
            path.autoreverses = true
            path.repeatCount = .infinity
            l.add(path, forKey: "wander")
        }

        // Flowing noise: two octaves drifting in different directions, looping on a tile.
        Self.tile(valueA, OrbTexture.valueA, tile: OrbTexture.valueATile, cols: 3, rows: 2)
        Self.tile(valueB, OrbTexture.valueB, tile: OrbTexture.valueBTile, cols: 3, rows: 3)
        valueB.opacity = 0.3
        Self.slide(valueA, by: CGSize(width: 2 * OrbTexture.valueATile, height: OrbTexture.valueATile), speed: 8)
        Self.slide(valueB, by: CGSize(width: -OrbTexture.valueBTile, height: OrbTexture.valueBTile), speed: 9.5)

        // Breathing glow: brightens and fades every 7 s, under the calm centre so the figure stays even.
        glow.type = .radial
        glow.frame = box
        glow.startPoint = CGPoint(x: 0.5, y: 0.42)
        glow.endPoint = CGPoint(x: 0.5 + 0.55, y: 0.42 + 0.55)
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 0.55; pulse.toValue = 1
        pulse.duration = 3.5; pulse.autoreverses = true; pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        glow.add(pulse, forKey: "pulse")

        // Calm centre: keeps the figure on an even tone.
        centre.type = .radial
        centre.frame = box
        centre.startPoint = CGPoint(x: 0.5, y: 0.5)
        centre.endPoint = CGPoint(x: 0.5 + 0.31, y: 0.5 + 0.31)

        // Film grain over a fixed dither. The grain jumps to a new place 24 times a second.
        Self.tile(dither, OrbTexture.dither, tile: OrbTexture.grainTile, cols: 3, rows: 3)
        dither.opacity = 0.06
        Self.tile(grain, OrbTexture.grain, tile: OrbTexture.grainTile, cols: 4, rows: 4)
        let frames = 96
        let jump = CAKeyframeAnimation(keyPath: "position")
        jump.values = (0..<frames).map { f in
            NSValue(point: grain.position.applying(.init(translationX: -CGFloat(hash01(f, 1)) * OrbTexture.grainTile,
                                                         y: -CGFloat(hash01(f, 2)) * OrbTexture.grainTile)))
        }
        jump.calculationMode = .discrete
        jump.duration = Double(frames) / 24
        jump.repeatCount = .infinity
        grain.add(jump, forKey: "grain")

        for l in [flow, drift] { l.speed = 0 }
    }

    func update(palette p: OrbColors, key: String, progress: Double?, working: Bool, hovering: Bool,
                running: Bool, still: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        track.isHidden = progress == nil
        fill.isHidden = progress == nil
        if let progress, CGFloat(progress) != fill.strokeEnd {
            let ease = CABasicAnimation(keyPath: "strokeEnd")
            ease.fromValue = fill.presentation()?.strokeEnd ?? fill.strokeEnd
            ease.duration = still ? 0 : 0.4
            ease.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fill.strokeEnd = CGFloat(progress)
            fill.add(ease, forKey: "progress")
        }
        if key != self.key {
            self.key = key
            base.backgroundColor = NSColor(p.deep).cgColor
            flowA.contents = Self.flowImage(p, t: 0)
            flowB.contents = Self.flowImage(p, t: 40)
            let spark = NSColor(p.light).blended(withFraction: 0.5, of: .white) ?? NSColor(p.light)
            for (l, (c, alpha)) in zip(lights, [(NSColor(p.light), 0.8), (NSColor(p.cool), 0.7), (NSColor(p.warm), 0.8),
                                               (spark, 0.9)]) {
                l.colors = [c.withAlphaComponent(alpha).cgColor, c.withAlphaComponent(alpha * 0.55).cgColor,
                            c.withAlphaComponent(0).cgColor]
            }
            let g = NSColor(p.light)
            glow.colors = [g.withAlphaComponent(p.dark ? 0.3 : 0.35).cgColor, g.withAlphaComponent(0).cgColor]
            valueA.opacity = p.dark ? 0.55 : 0.45
            centre.colors = [NSColor(p.deep.opacity(0.4)).cgColor, NSColor(p.deep.opacity(0)).cgColor]
            grain.opacity = p.dark ? 0.11 : 0.09
            rim.contents = Self.rimImage(dark: p.dark)
        }
        if still {
            for l in [flow, drift] { l.speed = 0; l.timeOffset = Brand.Orb.stillTime; l.beginTime = 0 }
            rates = nil
        } else {
            let next: (flow: Float, drift: Float) = running ? (working ? 2 : hovering ? 1.6 : 1, 1) : (0, 0)
            if rates == nil || rates! != next {
                let now = CACurrentMediaTime()
                if rates == nil, let c = Self.clock {
                    // A new orb (the stage changed and the orb moved): pick up exactly where the last
                    // one is, so the cross-fade between the two shows the same lights in the same places.
                    Self.setRate(flow, next.flow, at: now, local: c.flow + (now - c.at) * Double(c.rates.flow))
                    Self.setRate(drift, next.drift, at: now, local: c.drift + (now - c.at) * Double(c.rates.drift))
                } else {
                    Self.setRate(flow, next.flow, at: now, local: flow.convertTime(now, from: nil))
                    Self.setRate(drift, next.drift, at: now, local: drift.convertTime(now, from: nil))
                }
                Self.clock = OrbClock(flow: flow.timeOffset, drift: drift.timeOffset, rates: next, at: now)
                rates = next
            }
        }
        CATransaction.commit()
    }

    /// Looking into glass: the deeper a layer, the further it shifts away from the pointer. The
    /// surface layers (noise, grain, rim) stay put. Points at the orb's full size.
    func parallax(_ t: CGSize) {
        let d = Self.d
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.35)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        for (l, depth) in [(flowA, 14.0), (flowB, 11.0), (wander, 7.0)] {
            l.position = CGPoint(x: d / 2 - depth * t.width, y: d / 2 - depth * t.height)
        }
        CATransaction.commit()
    }

    /// Where the most recent orb's clocks were, shared by every orb so a new one never starts over.
    private struct OrbClock {
        let flow: CFTimeInterval, drift: CFTimeInterval
        let rates: (flow: Float, drift: Float)
        let at: CFTimeInterval
    }
    private static var clock: OrbClock?

    /// Sets a layer's clock to show `local` at `now` and run at `rate` from there. Passing the
    /// layer's own current time changes the rate without a jump in what it shows.
    private static func setRate(_ l: CALayer, _ rate: Float, at now: CFTimeInterval, local: CFTimeInterval) {
        l.speed = rate
        l.timeOffset = local
        l.beginTime = now
    }

    private static func spin(by angle: Double, every seconds: Double) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0; a.toValue = angle
        a.duration = seconds; a.repeatCount = .infinity
        return a
    }

    /// Fills `l` with `cols`×`rows` copies of a tile, its top-left corner at the disc's.
    private static func tile(_ l: CALayer, _ image: CGImage, tile: CGFloat, cols: Int, rows: Int) {
        l.contents = OrbTexture.repeated(image, cols: cols, rows: rows)
        l.contentsScale = scale
        l.anchorPoint = .zero
        l.bounds = CGRect(x: 0, y: 0, width: tile * CGFloat(cols), height: tile * CGFloat(rows))
        l.position = .zero
    }

    /// Slides a tiled layer by whole tiles, at `speed` points a second, forever without a seam.
    private static func slide(_ l: CALayer, by offset: CGSize, speed: Double) {
        let start = CGPoint(x: min(0, -offset.width), y: min(0, -offset.height))
        l.position = start
        let a = CABasicAnimation(keyPath: "position")
        a.fromValue = NSValue(point: start)
        a.toValue = NSValue(point: CGPoint(x: start.x + offset.width, y: start.y + offset.height))
        a.duration = hypot(offset.width, offset.height) / speed
        a.repeatCount = .infinity
        l.add(a, forKey: "slide")
    }

    /// What makes the disc a ball: a shadow side at the lower right, light bounced back along the
    /// bottom edge, the rim's inner shadow and its top light. The sheen is in `OrbView`, so it can move.
    @MainActor
    private static func rimImage(dark: Bool) -> CGImage? {
        let renderer = ImageRenderer(content: ZStack {
            // Shadow side: clear where the light falls, darker towards the lower right.
            Circle().fill(RadialGradient(colors: [.black.opacity(0), .black.opacity(0), .black.opacity(dark ? 0.42 : 0.3)],
                                         center: UnitPoint(x: 0.34, y: 0.28), startRadius: 0, endRadius: d * 0.82))
            // Bounce light: a thin bright crescent just inside the bottom edge.
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0), .white.opacity(dark ? 0.14 : 0.2)],
                                                 startPoint: .center, endPoint: .bottom),
                                  lineWidth: d * 0.05)
                .blur(radius: d * 0.025)
            Circle().strokeBorder(.black.opacity(dark ? 0.35 : 0.22), lineWidth: d * 0.05).blur(radius: d * 0.04)
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .center),
                                  lineWidth: 1)
        }
        .frame(width: d, height: d)
        .clipShape(Circle()))
        renderer.scale = scale
        return renderer.cgImage
    }

    /// The aurora at one moment: the accent's analogous mesh, blurred, drawn once.
    @MainActor
    private static func flowImage(_ p: OrbColors, t: Double) -> CGImage? {
        let size = d * 1.4
        let renderer = ImageRenderer(content: Flow(p: p, t: t, colors: [
            p.deep, p.accent, p.deep,
            p.cool, p.deep, p.accent,
            p.deep, p.light, p.deep,
        ])
        .frame(width: size, height: size)
        .blur(radius: 26)
        .frame(width: size, height: size))
        renderer.scale = scale
        return renderer.cgImage
    }
}

// MARK: - Textures

/// 3×3 mesh with its points nudged by slow sines; `t` picks the moment.
/// macOS 14 gets an angular gradient instead.
private struct Flow: View {
    let p: OrbColors
    let t: Double
    let colors: [Color]

    var body: some View {
        let s = t * 0.7
        if #available(macOS 15, *) {
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [Float(0.5 + 0.22 * sin(s * 0.53 + 1)), 0], [1, 0],
                [0, Float(0.5 + 0.2 * sin(s * 0.37 + 3))],
                [Float(0.5 + 0.10 * sin(s * 0.61)), Float(0.52 + 0.09 * cos(s * 0.47))],
                [1, Float(0.5 + 0.2 * cos(s * 0.57 + 4))],
                [0, 1], [Float(0.5 + 0.22 * cos(s * 0.41 + 2)), 1], [1, 1],
            ], colors: colors, smoothsColors: true)
        } else {
            ZStack {
                colors[4]
                AngularGradient(colors: [colors[1], colors[3], colors[7], colors[5], colors[1]], center: .center, angle: .degrees(s * 6))
                    .opacity(0.8)
            }
        }
    }
}

/// Tileable textures, made once. Sizes are in points; pixels are twice that.
///
/// Each is a soft-light or overlay layer baked into plain alpha: where the noise is above
/// mid-grey it is white, below it is black, and its strength is the alpha. Plain alpha
/// composites for free; Core Animation's blend filters would need an offscreen pass per frame.
private enum OrbTexture {
    static let grainTile: CGFloat = 64
    static let valueATile: CGFloat = 205
    static let valueBTile: CGFloat = 115
    /// Strength of a full-opacity blend layer: soft light moves a mid-tone about 0.4 of the way
    /// to white or black, overlay about 0.6.
    private static let softLight = 0.4, overlay = 0.6
    /// Fine monochrome grain (white noise).
    static let grain = make(128, gain: overlay) { i, _, _ in hash01(i, 7) }
    /// A second grain with another seed: a fixed dither under the moving grain.
    static let dither = make(128, gain: overlay) { i, _, _ in hash01(i, 3) }
    /// Smooth tileable value noise (two octaves), for the slow flowing field, at two sizes.
    static let valueA = value(Int(valueATile * 2))
    static let valueB = value(Int(valueBTile * 2))

    private static func value(_ n: Int) -> CGImage {
        make(n, gain: softLight) { _, x, y in
            0.65 * valueNoise(x, y, n: n, cells: 4, salt: 11) + 0.35 * valueNoise(x, y, n: n, cells: 8, salt: 23)
        }
    }

    /// An n×n tile from a 0...1 noise: white or black (premultiplied grey + alpha).
    private static func make(_ n: Int, gain: Double, _ f: (Int, Int, Int) -> Double) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: n * n * 2)
        for y in 0..<n {
            for x in 0..<n {
                let g = 2 * max(0, min(1, f(y * n + x, x, y))) - 1
                let a = UInt8(min(255, abs(g) * gain * 255))
                bytes[(y * n + x) * 2] = g > 0 ? a : 0
                bytes[(y * n + x) * 2 + 1] = a
            }
        }
        let ctx = CGContext(data: &bytes, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 2,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }

    /// `cols`×`rows` copies of a tile in one image.
    static func repeated(_ tile: CGImage, cols: Int, rows: Int) -> CGImage {
        let w = tile.width, h = tile.height
        let ctx = CGContext(data: nil, width: w * cols, height: h * rows, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for r in 0..<rows { for c in 0..<cols { ctx.draw(tile, in: CGRect(x: c * w, y: r * h, width: w, height: h)) } }
        return ctx.makeImage()!
    }

    /// Value noise on a `cells`×`cells` lattice that wraps, smoothstep-interpolated.
    private static func valueNoise(_ x: Int, _ y: Int, n: Int, cells: Int, salt: Int) -> Double {
        let fx = Double(x) / Double(n) * Double(cells), fy = Double(y) / Double(n) * Double(cells)
        let x0 = Int(fx), y0 = Int(fy)
        let tx = fx - Double(x0), ty = fy - Double(y0)
        func v(_ i: Int, _ j: Int) -> Double { hash01((i % cells) + (j % cells) * 97, salt) }
        let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
        let a = v(x0, y0) + (v(x0 + 1, y0) - v(x0, y0)) * sx
        let b = v(x0, y0 + 1) + (v(x0 + 1, y0 + 1) - v(x0, y0 + 1)) * sx
        return a + (b - a) * sy
    }
}

/// Deterministic 0...1 hash.
private func hash01(_ i: Int, _ salt: Int = 0) -> Double {
    var x = UInt64(truncatingIfNeeded: i &* 0x9E3779B1 &+ salt &* 0x85EBCA77)
    x ^= x >> 33; x &*= 0xFF51AFD7ED558CCD; x ^= x >> 33; x &*= 0xC4CEB9FE1A85EC53; x ^= x >> 33
    return Double(x % 1_000_000) / 1_000_000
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
/// Reports whether the hosting window is the key window, and every change after.
struct WindowKeyReader: NSViewRepresentable {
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
            guard let window else { tokens = []; changed(false); return }
            tokens = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    guard let self, let window = self.window else { return }
                    self.changed(window.isKeyWindow)
                }
            }
            changed(window.isKeyWindow)
        }
    }
}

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
