import Charts
import SwiftUI

/// Uses per day (per week or month over long ranges), stacked by feature. Pointing at a bar shows its counts.
struct StatsActivity: View {
    let summary: StatsSummary
    @Binding var selected: Date?

    var body: some View {
        let bars = summary.activity
        let bucket = summary.bucket
        let chosen = selected.map(summary.bucketStart)
        let chosenBars = bars.filter { $0.date == chosen }
        let features = summary.features
        VStack(alignment: .leading, spacing: 12) {
            StatsHeading(title: "Activity") {
                if let chosen, !chosenBars.isEmpty {
                    Text(([label(chosen, bucket)] + chosenBars.map { counted($0.count, $0.feature) }).joined(separator: " · "))
                } else {
                    Text("\(days(summary.activeDays))" + (summary.busiestDay.map { " · busiest \($0.formatted(.dateTime.day().month()))" } ?? ""))
                }
            }
            Chart(bars) { bar in
                BarMark(x: .value("Date", bar.date, unit: bucket), y: .value("Uses", bar.count))
                    .foregroundStyle(by: .value("Feature", bar.feature.title))
                    .cornerRadius(2)
                    .opacity(chosen == nil || chosen == bar.date ? 1 : 0.35)
            }
            .chartForegroundStyleScale(domain: features.map(\.title), range: features.map(\.ink))
            .chartLegend(position: .bottom, alignment: .leading, spacing: 10)
            .chartXSelection(value: $selected)
            .chartXScale(domain: summary.domain, range: .plotDimension(startPadding: 2, endPadding: 22))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: summary.range == .week ? 7 : 5)) { _ in
                    AxisValueLabel(format: axisFormat(bucket), centered: false)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3])).foregroundStyle(.primary.opacity(0.2))
                    AxisValueLabel()
                }
            }
            .frame(height: 170)
            .animation(.easeOut(duration: 0.15), value: selected)
        }
        .settingsSurface()
    }

    private func days(_ count: Int) -> String { count == 1 ? "1 active day" : "\(count) active days" }

    private func counted(_ count: Int, _ feature: StatsFeature) -> String {
        switch feature {
        case .fix: count == 1 ? "1 fix" : "\(count) fixes"
        case .dictate: count == 1 ? "1 dictation" : "\(count) dictations"
        case .actions: count == 1 ? "1 action" : "\(count) actions"
        }
    }

    private func label(_ date: Date, _ bucket: Calendar.Component) -> String {
        switch bucket {
        case .weekOfYear: "Week of " + date.formatted(.dateTime.day().month())
        case .month: date.formatted(.dateTime.month(.wide).year())
        default: date.formatted(.dateTime.day().month())
        }
    }

    private func axisFormat(_ bucket: Calendar.Component) -> Date.FormatStyle {
        switch (summary.range, bucket) {
        case (.week, _): .dateTime.weekday(.abbreviated)
        case (_, .month): .dateTime.month(.abbreviated).year(.twoDigits)
        case (.year, _), (_, .weekOfYear): .dateTime.month(.abbreviated)
        default: .dateTime.day().month()
        }
    }
}
