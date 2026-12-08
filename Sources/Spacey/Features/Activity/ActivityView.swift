import Charts
import SwiftUI
import SpaceyKit

/// Lifetime stats, a small chart of space freed per week, and the recent cleans.
struct ActivityView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = model.state
        Group {
            if state.history.isEmpty && state.totalCleans == 0 {
                ContentUnavailableView("No cleans yet", systemImage: "chart.bar",
                                       description: Text("Space you free with Spacey shows up here."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Brand.Metrics.sectionSpacing) {
                        cards(state)
                        // Old history can be trimmed while the totals live on: no empty chart or list then.
                        if !state.history.isEmpty {
                            HistoryChart(history: state.history)
                            RecentCleans(history: state.history)
                        }
                    }
                    .frame(maxWidth: Brand.Metrics.contentMaxWidth)
                    .padding(Brand.Metrics.screenPadding)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .task { await model.loadState() }
    }

    private func cards(_ state: SpaceyState) -> some View {
        let average = state.totalCleans > 0 ? state.lifetimeBytes / state.totalCleans : 0
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: Brand.Metrics.cardMinWidth), spacing: Brand.Metrics.stackSpacing),
                                         count: 3),
                         spacing: Brand.Metrics.stackSpacing) {
            StatCard(symbol: "externaldrive", title: "Total freed", value: Fmt.bytes(state.lifetimeBytes))
            StatCard(symbol: "sparkles", title: "Cleans", value: state.totalCleans.formatted())
            StatCard(symbol: "chart.bar.xaxis", title: "Average per clean", value: Fmt.bytes(average))
        }
    }
}

/// One card: icon and title, then a large value.
struct StatCard: View {
    let symbol: String
    let title: String
    let value: String
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Metrics.tightSpacing) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).foregroundStyle(theme.ink)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            Text(value)
                .font(Brand.Typography.stat)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Brand.Metrics.cardPadding)
        .background(Brand.tile, in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Space freed per week over the last twelve weeks.
private struct HistoryChart: View {
    let history: [HistoryEntry]
    @Environment(\.theme) private var theme
    private static let weeks = 12

    private struct Week: Identifiable {
        let start: Date
        let bytes: UInt64
        var id: Date { start }
    }

    private var weeks: [Week] {
        let calendar = Calendar.current
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else { return [] }
        let starts = (0..<Self.weeks).reversed().compactMap { calendar.date(byAdding: .weekOfYear, value: -$0, to: thisWeek) }
        var totals = [Date: UInt64]()
        for entry in history {
            guard let date = Fmt.historyDate(entry.date),
                  let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { continue }
            totals[start, default: 0] += entry.bytes
        }
        return starts.map { Week(start: $0, bytes: totals[$0] ?? 0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Metrics.stackSpacing) {
            Text("Freed per week").font(.headline)
            Chart(weeks) { week in
                BarMark(x: .value("Week", week.start, unit: .weekOfYear),
                        y: .value("Freed", Double(week.bytes)))
                    .foregroundStyle(theme.ink.gradient)
                    .cornerRadius(Brand.Metrics.chartBarRadius)
                    .accessibilityLabel(week.start.formatted(.dateTime.day().month(.abbreviated)))
                    .accessibilityValue(Fmt.bytes(week.bytes))
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let bytes = value.as(Double.self) { Text(bytes <= 0 ? "0" : Self.axisLabel(UInt64(bytes))) }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 3)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .frame(height: Brand.Metrics.chartHeight)
            .accessibilityLabel("Space freed per week, last \(Self.weeks) weeks")
            .padding(Brand.Metrics.cardPadding)
            .background(Brand.tile, in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius, style: .continuous))
        }
    }

    /// "5 GB", not "5.00 GB": axis ticks are round numbers.
    private static func axisLabel(_ bytes: UInt64) -> String {
        let parts = Fmt.byteParts(bytes, unitOf: bytes)
        return "\(parts.number) \(parts.unit)"
    }
}

/// The most recent cleans, newest first.
private struct RecentCleans: View {
    let history: [HistoryEntry]
    private static let limit = 8

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Metrics.stackSpacing) {
            Text("Recent cleans").font(.headline)
            VStack(spacing: 0) {
                let recent = Array(history.reversed().prefix(Self.limit))
                ForEach(Array(recent.enumerated()), id: \.offset) { index, entry in
                    if index > 0 { Divider() }
                    HStack(alignment: .firstTextBaseline, spacing: Brand.Metrics.stackSpacing) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(Fmt.day(entry.date))
                            Text(entry.categories.joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(Fmt.bytes(entry.bytes))
                            .font(Brand.Typography.size)
                    }
                    .padding(.vertical, Brand.Metrics.stackSpacing)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, Brand.Metrics.cardPadding)
            .background(Brand.tile, in: RoundedRectangle(cornerRadius: Brand.Metrics.cornerRadius, style: .continuous))
        }
    }
}

#Preview {
    ActivityView()
        .environment(AppModel.preview())
        .themed()
        .frame(width: 700, height: 620)
}
