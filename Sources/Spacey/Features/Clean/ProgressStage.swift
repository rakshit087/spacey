import SwiftUI
import SpaceyKit

/// Scanning or cleaning: a ring that fills, the bytes found or freed rolling in its middle,
/// and the current category cross-fading underneath.
struct ProgressStage: View {
    enum Kind {
        case scanning(ScanProgress?)
        case cleaning(CleanProgress?)
    }

    let orb: Namespace.ID
    let kind: Kind
    @Environment(AppModel.self) private var model
    @AppStorage(OrbStyle.storageKey) private var storedStyle: OrbStyle = .standard
    private var style: OrbStyle { .current(storedStyle) }

    var body: some View {
        VStack(spacing: Brand.Metrics.sectionSpacing) {
            Spacer(minLength: 0)
            VStack(spacing: Brand.Metrics.sectionSpacing) {
                StyledOrb(phase: isScanning ? .scanning(fraction) : .cleaning(fraction), pulse: category.hashValue) {
                    if style.figureOnOrb { figure }
                }
                .orbGeometry(orb)
                .padding(.vertical, Brand.Orb.padding)
                if !style.figureOnOrb { figure }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isScanning ? "Scanning" : "Cleaning")
            .accessibilityValue("\(Fmt.bytes(bytes)) \(isScanning ? "found" : "freed"), \(Int(fraction * 100)) percent")

            VStack(spacing: Brand.Metrics.tightSpacing) {
                Text(category.isEmpty ? (isScanning ? "Starting…" : "Preparing…") : category)
                    .font(.headline)
                    .id(category)
                    .transition(.opacity)
                    .animation(Brand.Motion.fade, value: category)
                Text(detail)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .animation(Brand.Motion.counter, value: detail)
            }

            if isScanning {
                Button("Cancel") { model.cancel() }
                    .secondaryAction()
                    .keyboardShortcut(.cancelAction)
                    .help("Stop scanning (Esc)")
            } else {
                // Keeps the layout still between scanning and cleaning.
                Button("Cancel") {}.secondaryAction().hidden().accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(Brand.Metrics.screenPadding)
    }

    private var figure: some View {
        VStack(spacing: Brand.Metrics.tightSpacing) {
            ByteFigure(bytes: bytes, numberFont: Brand.Typography.ring, unitFont: .callout.weight(.medium))
            Text(isScanning ? "found" : "freed")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var isScanning: Bool {
        if case .scanning = kind { return true } else { return false }
    }

    private var bytes: UInt64 {
        switch kind {
        case .scanning(let p): p?.bytesFound ?? 0
        case .cleaning(let p): p?.freedBytes ?? 0
        }
    }

    private var fraction: Double {
        switch kind {
        case .scanning(let p):
            guard let p, p.categoriesTotal > 0 else { return 0 }
            return Double(p.categoriesDone) / Double(p.categoriesTotal)
        case .cleaning(let p):
            guard let p, p.total > 0 else { return 0 }
            return Double(p.done) / Double(p.total)
        }
    }

    private var category: String {
        switch kind {
        case .scanning(let p): p?.category ?? ""
        case .cleaning(let p): p?.category ?? ""
        }
    }

    private var detail: String {
        switch kind {
        case .scanning(let p):
            guard let p, p.categoriesTotal > 0 else { return "Looking around…" }
            return "\(min(p.categoriesDone + 1, p.categoriesTotal)) of \(p.categoriesTotal) categories"
        case .cleaning(let p):
            guard let p else { return "Removing selected items…" }
            return "\(p.done.formatted()) of \(Fmt.items(p.total))"
        }
    }
}
