// Renders the icon drafts and the Dock comparison sheet.
//   swift Resources/Icon/drafts/render.swift
// Output lands next to this file. Drawing is plain CoreGraphics on the macOS 26 icon grid:
// 1024 canvas, 824 pt rounded-square body inset 100 pt, continuous (superellipse) corners.
// No halo, glow or bloom: depth comes only from flat gradients, the grain and a tight tile shadow.

import AppKit
import CoreGraphics

let outDir = URL(fileURLWithPath: CommandLine.arguments.first.map { ($0 as NSString).deletingLastPathComponent } ?? ".")
    .standardizedFileURL
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255,
                                            CGFloat(hex & 0xFF) / 255, a])!
}

// MARK: - Spec

struct Variant {
    let key: String
    let name: String
    let bgTop: Int, bgBottom: Int
    let discTop: Int, discBottom: Int
    /// Disc diameter on the 1024 canvas.
    let diameter: CGFloat
    /// Grain strength (0...1 of a 255 step range).
    let grain: CGFloat
    /// Thin lighter edge along the upper half of the disc, and darker along the lower half.
    let rimLight: CGFloat, rimDark: CGFloat
    /// Tile edge, so the tile keeps its outline on a Dock of the same tone: colour, alpha at top, alpha at bottom.
    let edge: (Int, CGFloat, CGFloat)
}

let variants: [Variant] = [
    Variant(key: "a-mist", name: "Mist",
            bgTop: 0xF5F7F6, bgBottom: 0xDCE3E2,
            discTop: 0x15909B, discBottom: 0x07636D, diameter: 520, grain: 0.055,
            rimLight: 0.22, rimDark: 0.10, edge: (0x000000, 0.10, 0.20)),
    Variant(key: "b-deep", name: "Deep",
            bgTop: 0x2C3B3A, bgBottom: 0x142020,
            discTop: 0x17A0AC, discBottom: 0x0B7A86, diameter: 520, grain: 0.06,
            rimLight: 0.28, rimDark: 0.0, edge: (0xFFFFFF, 0.30, 0.10)),
    Variant(key: "c-lagoon", name: "Lagoon",
            bgTop: 0x0F8B97, bgBottom: 0x0A6F7A,
            discTop: 0xF4F6F2, discBottom: 0xD5E0DD, diameter: 500, grain: 0.05,
            rimLight: 0.0, rimDark: 0.10, edge: (0xFFFFFF, 0.28, 0.06)),
]

// MARK: - Geometry

/// macOS 26 icon body: superellipse (n = 5) approximating Apple's continuous-corner square.
func iconShape(in r: CGRect) -> CGPath {
    let p = CGMutablePath()
    let n: CGFloat = 5, steps = 720
    let cx = r.midX, cy = r.midY, a = r.width / 2, b = r.height / 2
    for i in 0..<steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = cy + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}

func linear(_ ctx: CGContext, top: CGColor, bottom: CGColor, in r: CGRect) {
    let g = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
    // CG origin is bottom-left: "top" is maxY.
    ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
}

// MARK: - Grain

/// Deterministic xorshift so the drafts are reproducible.
struct RNG { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s } }

/// Adds monochrome film grain to every pixel inside `mask` (a circle) of an RGBA8 premultiplied bitmap.
func addGrain(_ ctx: CGContext, center: CGPoint, radius: CGFloat, amount: CGFloat, seed: UInt64) {
    guard amount > 0, let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return }
    let w = ctx.width, h = ctx.height, row = ctx.bytesPerRow
    var rng = RNG(s: seed)
    let amp = amount * 255
    for y in 0..<h {
        // Bitmap rows run top-down; CG y runs bottom-up.
        let cy = CGFloat(h - 1 - y) + 0.5
        for x in 0..<w {
            let dx = CGFloat(x) + 0.5 - center.x, dy = cy - center.y
            let d = (dx * dx + dy * dy).squareRoot()
            guard d < radius + 1 else { continue }
            let cover = min(1, max(0, radius + 0.5 - d))   // feather the very edge
            // Sum of two uniforms: soft triangular distribution, centred on 0.
            let u = (CGFloat(rng.next() % 10_000) + CGFloat(rng.next() % 10_000)) / 10_000 - 1
            let delta = u * amp * cover
            let i = y * row + x * 4
            let a = CGFloat(data[i + 3]) / 255
            for c in 0..<3 {
                let v = CGFloat(data[i + c]) + delta * a
                data[i + c] = UInt8(min(255 * a, max(0, v)).rounded())
            }
        }
    }
}

// MARK: - Render

func makeContext(_ px: Int) -> CGContext {
    CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

/// Draws the icon straight at `px`. Line widths have a floor of one device pixel (`unit`), so
/// edges survive at 32 px; grain is left out below 128 px, where it would only read as dirt.
func render(_ v: Variant, px: Int = 1024) -> CGImage {
    let size: CGFloat = 1024
    let k = CGFloat(px) / size
    let unit = 1 / k                     // one device pixel in canvas units
    let ctx = makeContext(px)
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: k, y: k)
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = iconShape(in: body)

    // Tile shadow: tight and offset down, the same kind the system tiles carry. Not a glow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 18 * k, color: rgb(0x000000, 0.28))
    ctx.addPath(shape); ctx.setFillColor(rgb(v.bgBottom)); ctx.fillPath()
    ctx.restoreGState()

    // Backdrop.
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    linear(ctx, top: rgb(v.bgTop), bottom: rgb(v.bgBottom), in: body)
    // Inner edge, top-lit, the way the system tiles are rimmed.
    let edgeW = max(5, unit)
    ctx.addPath(shape); ctx.setLineWidth(edgeW * 2); ctx.replacePathWithStrokedPath(); ctx.clip()
    linear(ctx, top: rgb(v.edge.0, v.edge.1), bottom: rgb(v.edge.0, v.edge.2), in: body)
    ctx.restoreGState()

    // Disc, optically centred (a hair above the true centre, as Apple's glyphs sit).
    let r = v.diameter / 2
    let c = CGPoint(x: size / 2, y: size / 2 + 6)
    let disc = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
    ctx.saveGState()
    ctx.addEllipse(in: disc); ctx.clip()
    linear(ctx, top: rgb(v.discTop), bottom: rgb(v.discBottom), in: disc)
    ctx.restoreGState()

    // Rim: a 4 pt inner edge, light on top, dark at the bottom. Stays inside the disc.
    let rimW: CGFloat = max(4, unit * 0.75)
    let inner = disc.insetBy(dx: rimW / 2, dy: rimW / 2)
    for (alpha, color, top) in [(v.rimLight, 0xFFFFFF, true), (v.rimDark, 0x000000, false)] where alpha > 0 {
        ctx.saveGState()
        ctx.addEllipse(in: inner); ctx.setLineWidth(rimW); ctx.replacePathWithStrokedPath(); ctx.clip()
        let g = CGGradient(colorsSpace: space, colors: [rgb(color, top ? alpha : 0), rgb(color, top ? 0 : alpha)] as CFArray,
                           locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: c.x, y: disc.maxY), end: CGPoint(x: c.x, y: disc.minY), options: [])
        ctx.restoreGState()
    }

    if px >= 128 {
        addGrain(ctx, center: CGPoint(x: c.x * k, y: c.y * k), radius: r * k, amount: v.grain,
                 seed: 0x5EED_0000 + UInt64(v.key.count))
    }
    return ctx.makeImage()!
}

func downscale(_ img: CGImage, to px: Int) -> CGImage {
    // Halve repeatedly with high-quality filtering, then a final step: avoids aliasing at 32 px.
    var cur = img
    while cur.width / 2 >= px * 2 || (cur.width / 2 >= px && cur.width != px) {
        let next = max(px, cur.width / 2)
        let ctx = makeContext(next); ctx.interpolationQuality = .high
        ctx.draw(cur, in: CGRect(x: 0, y: 0, width: next, height: next))
        cur = ctx.makeImage()!
        if next == px { break }
    }
    if cur.width != px {
        let ctx = makeContext(px); ctx.interpolationQuality = .high
        ctx.draw(cur, in: CGRect(x: 0, y: 0, width: px, height: px)); cur = ctx.makeImage()!
    }
    return cur
}

func writePNG(_ img: CGImage, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    try! rep.representation(using: .png, properties: [:])!.write(to: outDir.appendingPathComponent(name))
}

var full: [String: CGImage] = [:]
for v in variants {
    let img = render(v)
    full[v.key] = img
    writePNG(img, "\(v.key)-1024.png")
    writePNG(render(v, px: 32), "\(v.key)-32.png")
}

// MARK: - Comparison sheet

/// A system app's real icon, as Finder and the Dock show it.
func systemIcon(_ path: String) -> NSImage { NSWorkspace.shared.icon(forFile: path) }

let system: [(String, NSImage)] = [
    ("Finder", systemIcon("/System/Library/CoreServices/Finder.app")),
    ("System Settings", systemIcon("/System/Applications/System Settings.app")),
    ("Notes", systemIcon("/System/Applications/Notes.app")),
    ("Calculator", systemIcon("/System/Applications/Calculator.app")),
]

enum Item { case sys(String, NSImage), ours(String, Variant) }
var row: [Item] = [.sys(system[0].0, system[0].1), .sys(system[1].0, system[1].1)]
for v in variants { row.append(.ours(v.name, v)) }
row += [.sys(system[2].0, system[2].1), .sys(system[3].0, system[3].1)]

let W = 1400, H = 980
let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
let gctx = NSGraphicsContext(bitmapImageRep: sheet)!
NSGraphicsContext.current = gctx
let cg = gctx.cgContext
cg.interpolationQuality = .high

func text(_ s: String, _ p: CGPoint, size: CGFloat = 13, color: NSColor = .secondaryLabelColor, center: Bool = false,
          weight: NSFont.Weight = .regular) {
    let attr: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
    let a = NSAttributedString(string: s, attributes: attr)
    let w = a.size().width
    a.draw(at: CGPoint(x: center ? p.x - w / 2 : p.x, y: p.y))
}

func drawItem(_ item: Item, in r: CGRect, nearest: Bool = false) {
    cg.saveGState()
    cg.interpolationQuality = nearest ? .none : .high
    switch item {
    case .sys(_, let img):
        if nearest {
            // Ask AppKit for the 32 pt rep exactly as the Dock would, then blow it up pixel for pixel.
            var rect = CGRect(x: 0, y: 0, width: 32, height: 32)
            if let c = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) { cg.draw(c, in: r) }
        } else {
            img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
        }
    case .ours(_, let v):
        // Large sizes come from the 1024 master (as the .icns would); 32 px is drawn for its size.
        let px = nearest ? 32 : Int(r.width)
        cg.draw(px < 128 ? render(v, px: px) : downscale(full[v.key]!, to: px), in: r)
    }
    cg.restoreGState()
}

func label(_ item: Item) -> String { switch item { case .sys(let n, _), .ours(let n, _): n } }

// Two wallpapers: light and dark, each with a Dock-like shelf.
let bands: [(String, Int, Int, NSColor, NSColor)] = [
    ("Light", 0xDCE4EE, 0xEEF2F6, NSColor(white: 1, alpha: 0.55), NSColor(white: 0.25, alpha: 1)),
    ("Dark", 0x1B1F2A, 0x2A2F3B, NSColor(white: 0.18, alpha: 0.6), NSColor(white: 0.8, alpha: 1)),
]
let bandH = CGFloat(H) / 2
for (bi, band) in bands.enumerated() {
    let y0 = CGFloat(H) - bandH * CGFloat(bi + 1)
    let rect = CGRect(x: 0, y: y0, width: CGFloat(W), height: bandH)
    linear(cg, top: rgb(band.2), bottom: rgb(band.1), in: rect)
    text("\(band.0) wallpaper", CGPoint(x: 24, y: y0 + bandH - 32), size: 13, color: band.4, weight: .semibold)

    // 128 px Dock.
    let s: CGFloat = 128, gap: CGFloat = 18
    let n = CGFloat(row.count)
    let dockW = n * s + (n - 1) * gap + 36
    let dock = CGRect(x: (CGFloat(W) - dockW) / 2, y: y0 + 200, width: dockW, height: s + 28)
    let dockPath = CGPath(roundedRect: dock, cornerWidth: 30, cornerHeight: 30, transform: nil)
    cg.addPath(dockPath); cg.setFillColor(band.3.cgColor); cg.fillPath()
    cg.addPath(dockPath); cg.setStrokeColor(NSColor(white: bi == 0 ? 1 : 0.4, alpha: 0.5).cgColor); cg.setLineWidth(1); cg.strokePath()
    for (i, item) in row.enumerated() {
        let x = dock.minX + 18 + CGFloat(i) * (s + gap)
        drawItem(item, in: CGRect(x: x, y: dock.minY + 14, width: s, height: s))
        text(label(item), CGPoint(x: x + s / 2, y: dock.minY - 22), size: 12, color: band.4, center: true)
    }

    // 32 px Dock (true pixels).
    let s2: CGFloat = 32, gap2: CGFloat = 10
    let dock2W = n * s2 + (n - 1) * gap2 + 20
    let dock2 = CGRect(x: 60, y: y0 + 70, width: dock2W, height: s2 + 12)
    let d2 = CGPath(roundedRect: dock2, cornerWidth: 10, cornerHeight: 10, transform: nil)
    cg.addPath(d2); cg.setFillColor(band.3.cgColor); cg.fillPath()
    for (i, item) in row.enumerated() {
        drawItem(item, in: CGRect(x: dock2.minX + 10 + CGFloat(i) * (s2 + gap2), y: dock2.minY + 6, width: s2, height: s2))
    }
    text("32 px, actual size", CGPoint(x: 60, y: y0 + 46), size: 11, color: band.4)

    // Same 32 px renders, magnified 3x without smoothing, to judge the pixels.
    let s3: CGFloat = 96
    for (i, item) in row.enumerated() {
        let x = dock2.maxX + 60 + CGFloat(i) * (s3 + 8)
        drawItem(item, in: CGRect(x: x, y: y0 + 30, width: s3, height: s3), nearest: true)
    }
    text("32 px magnified 3x (nearest neighbour)", CGPoint(x: dock2.maxX + 60, y: y0 + 10), size: 11, color: band.4)
}
NSGraphicsContext.restoreGraphicsState()
try! sheet.representation(using: .png, properties: [:])!.write(to: outDir.appendingPathComponent("comparison-sheet.png"))
print("wrote drafts to \(outDir.path)")
