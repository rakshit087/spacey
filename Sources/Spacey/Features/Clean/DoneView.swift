import SwiftUI
import SpaceyKit

/// After a clean: the freed amount lands with a spring, a check bounces, then back to idle.
struct DoneView: View {
    let orb: Namespace.ID
    let result: CleanResult
    @Environment(AppModel.self) private var model
    @AppStorage(OrbStyle.storageKey) private var storedStyle: OrbStyle = .standard
    private var style: OrbStyle { .current(storedStyle) }
    @Environment(\.reduceMotion) private var reduceMotion
    @State private var landed = false

    var body: some View {
        let report = result.report
        VStack(spacing: Brand.Metrics.sectionSpacing) {
            Spacer(minLength: 0)
            VStack(spacing: Brand.Metrics.sectionSpacing) {
                StyledOrb(phase: .done) {
                    if style.figureOnOrb {
                        VStack(spacing: Brand.Metrics.tightSpacing) {
                            check(.title3)
                            freed(report)
                        }
                    } else {
                        check(.largeTitle)
                    }
                }
                .orbGeometry(orb)
                .padding(.vertical, Brand.Orb.padding)
                if !style.figureOnOrb { freed(report) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Done. \(Fmt.bytes(report.freedBytes)) freed.")

            VStack(spacing: Brand.Metrics.tightSpacing) {
                // Not "All clean": unticked items were left on purpose.
                Text("Cleaned up")
                    .font(.title2.weight(.semibold))
                Text(summary(report))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let warning = result.persistenceWarning {
                QuietMessage(text: warning)
            }
            Button("Done") { model.finish() }
                .primaryAction()
                .keyboardShortcut(.defaultAction)
            Spacer(minLength: 0)
        }
        .padding(Brand.Metrics.screenPadding)
        // Esc leaves too, like Cancel everywhere else in the flow.
        .background {
            Button("Back") { model.finish() }.keyboardShortcut(.cancelAction).hidden()
        }
        .task {
            if !reduceMotion { try? await Task.sleep(for: Brand.Motion.landDelay) }
            withAnimation(Brand.Motion.land(reduceMotion)) { landed = true }
        }
    }

    private func check(_ style: Font.TextStyle) -> some View {
        Image(systemName: "checkmark")
            .font(.system(style, design: .rounded).weight(.bold))
            .symbolEffect(.bounce, value: reduceMotion ? false : landed)
    }

    private func freed(_ report: CleanReport) -> some View {
        VStack(spacing: Brand.Metrics.tightSpacing) {
            ByteFigure(bytes: landed ? report.freedBytes : 0, numberFont: Brand.Typography.ring,
                       unitFont: .callout.weight(.medium), unitOf: report.freedBytes)
            Text("freed")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .scaleEffect(landed || reduceMotion ? 1 : Brand.Motion.landFrom)
    }

    private func summary(_ report: CleanReport) -> String {
        let categories = report.categories.count
        let what = "\(Fmt.items(report.itemsRemoved)) from \(categories == 1 ? "1 category" : "\(categories) categories")"
        return "\(what) · \(Fmt.bytes(result.lifetimeBytes)) freed in total"
    }
}
