import SwiftUI
import SpaceyKit

/// The Clean screen: idle → scanning → review → cleaning → done. The Scan orb, the progress
/// ring, the Clean button and the done badge share one matched geometry, so the control the
/// person pressed turns into the progress it started.
struct CleanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reduceMotion) private var reduceMotion
    @Namespace private var orb

    var body: some View {
        ZStack {
            switch model.phase {
            case .idle:
                IdleView(orb: orb).transition(stageTransition)
            case .scanning(let progress):
                ProgressStage(orb: orb, kind: .scanning(progress)).transition(stageTransition)
            case .review:
                ReviewView(orb: orb).transition(.opacity)
            case .cleaning(let progress):
                ProgressStage(orb: orb, kind: .cleaning(progress)).transition(stageTransition)
            case .done(let result):
                DoneView(orb: orb, result: result).transition(stageTransition)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Brand.Motion.spring(reduceMotion), value: phaseKey)
    }

    private var stageTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98))
    }

    /// Changes only when the phase itself changes, not on every progress tick.
    private var phaseKey: Int {
        switch model.phase {
        case .idle: 0
        case .scanning: 1
        case .review: 2
        case .cleaning: 3
        case .done: 4
        }
    }
}

/// Id of the shared orb geometry.
enum OrbID { static let id = "orb" }

/// Shares the orb's frame across phases so one control morphs into the next. Under Reduce
/// Motion there is no morph: the phases only cross-fade.
private struct OrbGeometry: ViewModifier {
    let orb: Namespace.ID
    @Environment(\.reduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        if reduceMotion { content } else { content.matchedGeometryEffect(id: OrbID.id, in: orb) }
    }
}

extension View {
    func orbGeometry(_ orb: Namespace.ID) -> some View { modifier(OrbGeometry(orb: orb)) }
}

/// Big figure with a smaller unit: "4.2 GB". Counts to a new value through the numbers in
/// between, one figure at a time: never two values on screen at once (no cross-fade).
struct ByteFigure: View {
    let bytes: UInt64
    var numberFont = Brand.Typography.hero
    var unitFont = Brand.Typography.heroUnit
    /// Pins the unit to this value's (for a figure counting up to it).
    var unitOf: UInt64? = nil
    @Environment(\.reduceMotion) private var reduceMotion

    var body: some View {
        CountingFigure(value: Double(bytes), numberFont: numberFont, unitFont: unitFont, unitOf: unitOf)
            .animation(reduceMotion ? nil : Brand.Motion.counter, value: bytes)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Fmt.bytes(bytes))
    }
}

/// The figure at one moment of the count; SwiftUI interpolates `value` frame by frame.
private struct CountingFigure: View, Animatable {
    var value: Double
    let numberFont: Font
    let unitFont: Font
    let unitOf: UInt64?

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let bytes = UInt64(max(0, value.rounded()))
        // Counting up: a plain "0" to start, then the same precision as every other size ("23.60").
        let parts = unitOf.map { Fmt.byteParts(bytes, unitOf: $0, zeroPads: bytes > 0) } ?? Fmt.byteParts(bytes)
        HStack(alignment: .firstTextBaseline, spacing: Brand.Metrics.tightSpacing) {
            Text(parts.number).font(numberFont)
            Text(parts.unit).font(unitFont).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .contentTransition(.identity)
    }
}

/// Text built from a byte count that counts to a new value like `ByteFigure` ("Clean 4.20 GB").
struct CountingText: View, Animatable {
    var value: Double
    let text: (UInt64) -> String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(text(UInt64(max(0, value.rounded())))).contentTransition(.identity)
    }
}

/// A failed scan or clean, said quietly under the content (no alert).
struct QuietMessage: View {
    let text: String
    var symbol = "exclamationmark.triangle"

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(Brand.warning)
            .multilineTextAlignment(.center)
            .frame(maxWidth: Brand.Metrics.warningMaxWidth)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Clean") {
    CleanView()
        .environment(AppModel.preview())
        .themed()
        .frame(width: 700, height: 600)
}
