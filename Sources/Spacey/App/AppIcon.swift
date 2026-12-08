import AppKit
import CoreGraphics

/// Spacey's icon: the orb as a grained disc in the accent colour on a dark tile (the "Deep"
/// draft in Resources/Icon/drafts). Drawn in code so the Dock icon follows the chosen accent
/// while the app runs; the bundled .icns is the same drawing in the default accent.
///
/// Geometry is the macOS 26 icon grid: 1024 canvas, 824 pt continuous-corner body inset 100 pt.
enum AppIcon {
    /// Puts the icon in `accent` on the Dock (only while Spacey runs; Finder keeps the bundle icon).
    @MainActor
    static func apply(accent: NSColor) {
        let image = NSImage(cgImage: render(accent: accent, px: 512), size: NSSize(width: 512, height: 512))
        NSApp.applicationIconImage = image
    }

    /// The icon at `px` pixels square. Grain is left out below 128 px, where it reads as dirt.
    static func render(accent: NSColor, px: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let base = accent.usingColorSpace(.sRGB) ?? .systemTeal
        let k = CGFloat(px) / 1024
        let unit = 1 / k
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: k, y: k)
        let body = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = iconShape(in: body)

        // Tile: near-black with a hint of the accent, so every accent sits on a matching tile.
        let tileTop = mix(base, NSColor(srgbRed: 0.17, green: 0.18, blue: 0.19, alpha: 1), 0.82)
        let tileBottom = mix(base, NSColor(srgbRed: 0.07, green: 0.08, blue: 0.08, alpha: 1), 0.88)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 18 * k,
                      color: CGColor(colorSpace: space, components: [0, 0, 0, 0.28])!)
        ctx.addPath(shape); ctx.setFillColor(tileBottom.cgColor); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(shape); ctx.clip()
        linear(ctx, space, top: tileTop.cgColor, bottom: tileBottom.cgColor, in: body)
        // Top-lit inner edge, the way the system tiles are rimmed.
        ctx.addPath(shape); ctx.setLineWidth(max(5, unit) * 2); ctx.replacePathWithStrokedPath(); ctx.clip()
        linear(ctx, space, top: NSColor(white: 1, alpha: 0.30).cgColor, bottom: NSColor(white: 1, alpha: 0.10).cgColor,
               in: body)
        ctx.restoreGState()

        // Disc: the accent, a little lighter at the top. Optically centred, a hair above middle.
        let r: CGFloat = 260
        let c = CGPoint(x: 512, y: 518)
        let disc = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        ctx.saveGState()
        ctx.addEllipse(in: disc); ctx.clip()
        linear(ctx, space, top: lighten(base, 0.18).cgColor, bottom: base.cgColor, in: disc)
        ctx.restoreGState()

        // Rim: a thin light edge along the top half of the disc.
        let rimW = max(4, unit * 0.75)
        ctx.saveGState()
        ctx.addEllipse(in: disc.insetBy(dx: rimW / 2, dy: rimW / 2))
        ctx.setLineWidth(rimW); ctx.replacePathWithStrokedPath(); ctx.clip()
        linear(ctx, space, top: NSColor(white: 1, alpha: 0.28).cgColor, bottom: NSColor(white: 1, alpha: 0).cgColor,
               in: disc)
        ctx.restoreGState()

        if px >= 128 { addGrain(ctx, center: CGPoint(x: c.x * k, y: c.y * k), radius: r * k, amount: 0.06) }
        return ctx.makeImage()!
    }

    /// Writes an .iconset (for `iconutil`) in the default accent. Dev aid: SPACEY_WRITE_ICONSET=<dir>.
    static func writeIconset(to dir: URL, accent: NSColor) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
                let rep = NSBitmapImageRep(cgImage: render(accent: accent, px: points * scale))
                try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
            }
        }
    }

    // MARK: - Drawing helpers

    /// Superellipse (n = 5) approximating Apple's continuous-corner icon body.
    private static func iconShape(in r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let n: CGFloat = 5, steps = 720
        for i in 0..<steps {
            let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let x = r.midX + r.width / 2 * (cos(t) < 0 ? -1 : 1) * pow(abs(cos(t)), 2 / n)
            let y = r.midY + r.height / 2 * (sin(t) < 0 ? -1 : 1) * pow(abs(sin(t)), 2 / n)
            i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
        }
        p.closeSubpath()
        return p
    }

    private static func linear(_ ctx: CGContext, _ space: CGColorSpace, top: CGColor, bottom: CGColor, in r: CGRect) {
        let g = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
    }

    /// `a` blended toward `b` by `t` (0 = a, 1 = b).
    private static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        a.blended(withFraction: t, of: b) ?? b
    }

    private static func lighten(_ c: NSColor, _ t: CGFloat) -> NSColor {
        c.blended(withFraction: t, of: .white) ?? c
    }

    /// Fixed-seed monochrome grain inside a circle of an RGBA8 premultiplied bitmap.
    private static func addGrain(_ ctx: CGContext, center: CGPoint, radius: CGFloat, amount: CGFloat) {
        guard let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let w = ctx.width, h = ctx.height, row = ctx.bytesPerRow
        var s: UInt64 = 0x5EED_0006
        func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
        let amp = amount * 255
        for y in 0..<h {
            let cy = CGFloat(h - 1 - y) + 0.5  // bitmap rows run top-down
            for x in 0..<w {
                let dx = CGFloat(x) + 0.5 - center.x, dy = cy - center.y
                let d = (dx * dx + dy * dy).squareRoot()
                guard d < radius + 1 else { continue }
                let cover = min(1, max(0, radius + 0.5 - d))
                let u = (CGFloat(next() % 10_000) + CGFloat(next() % 10_000)) / 10_000 - 1
                let delta = u * amp * cover
                let i = y * row + x * 4
                let a = CGFloat(data[i + 3]) / 255
                for ch in 0..<3 {
                    data[i + ch] = UInt8(min(255 * a, max(0, CGFloat(data[i + ch]) + delta * a)).rounded())
                }
            }
        }
    }
}
