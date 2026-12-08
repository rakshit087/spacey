import AppKit
import SwiftUI

// Dev aid (orb preview): SPACEY_RENDER_ORBS=<dir> draws every orb style in idle, scanning and
// done, light and dark, to PNG contact sheets, then quits. Works without a visible screen.
// System Liquid Glass is not drawn offscreen, so Glass shows its macOS 14–15 look here.

enum OrbRender {
    /// Accent candidates shown on the accents sheet: name and hex.
    static let accents: [(String, Int)] = [
        ("Spacey", 0x4E7A3B), ("Ultramarine", 0x3D4FD6), ("Lagoon", 0x0B7A86), ("Iris", 0x6A4FD0),
    ]

    /// True while drawing dev renders.
    static let active = ProcessInfo.processInfo.environment["SPACEY_RENDER_ORBS"] != nil

    @MainActor
    static func runIfAsked() {
        guard let dir = ProcessInfo.processInfo.environment["SPACEY_RENDER_ORBS"] else { return }
        let saved = UserDefaults.standard.string(forKey: OrbStyle.storageKey)
        for style in OrbStyle.allCases {
            UserDefaults.standard.set(style.rawValue, forKey: OrbStyle.storageKey)
            write(sheet(rows: [(0x4E7A3B, false), (0x4C47C4, true)]), to: "\(dir)/orb-\(style.rawValue).png")
            write(sheet(rows: accents.flatMap { [($0.1, false), ($0.1, true)] }, idleOnly: true),
                  to: "\(dir)/accents-\(style.rawValue).png")
        }
        UserDefaults.standard.set(saved, forKey: OrbStyle.storageKey)
        exit(0)
    }

    @MainActor
    private static func write(_ view: some View, to path: String) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    private static func sheet(rows: [(Int, Bool)], idleOnly: Bool = false) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 0) {
                    cell(.idle, hex: row.0, dark: row.1)
                    if !idleOnly {
                        cell(.scanning(0.42), hex: row.0, dark: row.1)
                        cell(.done, hex: row.0, dark: row.1)
                    }
                }
            }
        }
    }

    private static func cell(_ phase: OrbPhase, hex: Int, dark: Bool) -> some View {
        OrbCell(phase: phase)
            .frame(width: 340, height: 400)
            .background(dark ? Color(white: 0.118) : .white)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.theme, Theme(accent: .custom, customHex: hex))
    }
}

private struct OrbCell: View {
    let phase: OrbPhase
    @AppStorage(OrbStyle.storageKey) private var storedStyle: OrbStyle = .standard
    private var style: OrbStyle { .current(storedStyle) }

    var body: some View {
        VStack(spacing: Brand.Metrics.sectionSpacing) {
            StyledOrb(phase: phase) {
                switch phase {
                case .idle: Text("Scan").font(Brand.Typography.orb)
                case .done where !style.figureOnOrb: Image(systemName: "checkmark").font(.system(.largeTitle, design: .rounded).weight(.bold))
                default: if style.figureOnOrb { figure }
                }
            }
            .padding(.vertical, Brand.Orb.padding)
            if phase != .idle && !style.figureOnOrb { figure.foregroundStyle(.primary) }
        }
    }

    private var figure: some View {
        VStack(spacing: 2) {
            if phase == .done && style.figureOnOrb {
                Image(systemName: "checkmark").font(.system(.title3, design: .rounded).weight(.bold))
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(phase == .done ? "23.32" : "17.42").font(Brand.Typography.ring)
                Text("GB").font(.callout.weight(.medium)).opacity(0.7)
            }
            Text(phase == .done ? "freed" : "found").font(.caption).opacity(0.7)
        }
    }
}
