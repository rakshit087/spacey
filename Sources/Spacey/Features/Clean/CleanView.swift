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

    var body: some View {
        CountingBytes(bytes: bytes, unitOf: unitOf) { parts in
            HStack(alignment: .firstTextBaseline, spacing: Brand.Metrics.tightSpacing) {
                Text(parts.number).font(numberFont)
                Text(parts.unit).font(unitFont).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Fmt.bytes(bytes))
    }
}

/// A byte count that counts to each new value. While it counts, the unit stays the one the
/// larger of the old and new values uses ("52.61 GB" … "0.30 GB"), so the figure never hops
/// between units and digit counts ("6.16 GB", "918.0 MB", "84.1 MB"); at rest it is shown in
/// its own unit.
struct CountingBytes<Content: View>: View {
    let bytes: UInt64
    var unitOf: UInt64? = nil
    @ViewBuilder let content: (_ parts: (number: String, unit: String)) -> Content
    @Environment(\.reduceMotion) private var reduceMotion
    @State private var shown: UInt64
    @State private var span: UInt64

    init(bytes: UInt64, unitOf: UInt64? = nil,
         @ViewBuilder content: @escaping (_ parts: (number: String, unit: String)) -> Content) {
        self.bytes = bytes
        self.unitOf = unitOf
        self.content = content
        _shown = State(initialValue: bytes)
        _span = State(initialValue: bytes)
    }

    var body: some View {
        Counter(value: Double(shown), target: shown, reference: unitOf ?? span, pinned: unitOf != nil,
                content: content)
            .onChange(of: bytes) { old, new in
                // Set without animation: the unit must be fixed before the first counted frame.
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { span = max(old, new) }
                if reduceMotion {
                    withTransaction(still) { shown = new }
                } else {
                    withAnimation(Brand.Motion.counter) { shown = new }
                }
            }
    }

    /// The count at one moment; SwiftUI interpolates `value` frame by frame.
    private struct Counter: View, Animatable {
        var value: Double
        let target: UInt64
        let reference: UInt64
        let pinned: Bool
        let content: (_ parts: (number: String, unit: String)) -> Content

        var animatableData: Double {
            get { value }
            set { value = newValue }
        }

        var body: some View {
            let bytes = UInt64(max(0, value.rounded()))
            let parts: (number: String, unit: String)
            if pinned {
                // Counting up to a known total: a plain "0" to start, then "23.60".
                parts = Fmt.byteParts(bytes, unitOf: reference, zeroPads: bytes > 0)
            } else if bytes == target, bytes > 0 {
                parts = Fmt.byteParts(bytes)
            } else {
                parts = Fmt.byteParts(bytes, unitOf: reference, zeroPads: bytes > 0)
            }
            // The text's frame never animates: a new label drawn at once in a frame still sliding
            // to its new size would sit off-centre, past its button's edge, for a moment.
            return content(parts)
                .contentTransition(.identity)
                .transaction { $0.animation = nil }
        }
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
