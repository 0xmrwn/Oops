import SwiftUI

/// Each model: a bar for its median wait, then how often it ran and how often that was undone.
struct StatsModels: View {
    let summary: StatsSummary

    var body: some View {
        let rows = summary.models
        let top = rows.compactMap(\.wait).max() ?? 1
        VStack(alignment: .leading, spacing: 12) {
            StatsHeading(title: "Models") { StatsLegend(features: StatsFeature.allCases.filter { f in rows.contains { $0.feature == f } }) }
            ForEach(rows) { row in
                HStack(spacing: 12) {
                    Text(row.name).lineLimit(1).truncationMode(.middle).frame(width: 150, alignment: .leading)
                    // A model with no timed use (older rows) shows its uses alone.
                    StatsBar(fraction: (row.wait ?? 0) / top, ink: row.feature.ink).opacity(row.wait == nil ? 0 : 1)
                    Text(row.wait.map(StatsFormat.seconds) ?? "").font(.callout).monospacedDigit().frame(width: 44, alignment: .trailing)
                    Text(row.uses.formatted() + (row.undone.map { " · \(StatsFormat.percent($0))" } ?? ""))
                        .font(.callout).secondaryText().monospacedDigit().frame(width: 76, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .settingsSurface()
    }
}

/// The five apps used most, each bar split by feature.
struct StatsApps: View {
    let summary: StatsSummary

    var body: some View {
        let rows = summary.apps
        let top = Double(rows.first?.total ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            StatsHeading(title: "Apps") { StatsLegend(features: summary.features) }
            ForEach(rows) { row in
                HStack(spacing: 12) {
                    Text(row.name).lineLimit(1).truncationMode(.middle).frame(width: 150, alignment: .leading)
                    GeometryReader { proxy in
                        // Slices meet with a hairline gap so the inks stay apart.
                        HStack(spacing: 1.5) {
                            ForEach(StatsFeature.allCases.filter { (row.counts[$0] ?? 0) > 0 }) { feature in
                                Rectangle().fill(feature.ink)
                                    .frame(width: max(2, proxy.size.width * Double(row.counts[feature] ?? 0) / top))
                            }
                        }
                        .frame(height: 8).clipShape(Capsule())
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(height: 16)
                    Text(row.total.formatted()).font(.callout).secondaryText().monospacedDigit().frame(width: 52, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(StatsFeature.allCases.compactMap { f in row.counts[f].map { "\(f.title) \($0)" } }.joined(separator: ", "))
            }
        }
        .settingsSurface()
    }
}

/// Weekday by hour, darker where Oops is used more.
struct StatsWhen: View {
    let summary: StatsSummary

    var body: some View {
        let grid = summary.hours, names = summary.weekdays
        let top = Double(grid.flatMap(\.self).max() ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            StatsHeading(title: "When") { if let peak = summary.peak { Text("Peak \(peak)") } }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(0..<7, id: \.self) { day in
                    HStack(spacing: 3) {
                        Text(names[day]).font(.caption).secondaryText().frame(width: 32, alignment: .leading)
                        ForEach(0..<24, id: \.self) { hour in
                            let count = Double(grid[day][hour])
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(Color.primary.opacity(count == 0 ? 0.05 : 0.15 + 0.75 * count / top))
                                .frame(maxWidth: .infinity).frame(height: 13)
                        }
                    }
                }
                HStack(spacing: 3) {
                    Color.clear.frame(width: 32, height: 1)
                    ForEach(0..<24, id: \.self) { hour in
                        Text(hour.isMultiple(of: 6) ? "\(hour)" : "").font(.caption2).secondaryText().monospacedDigit()
                            .fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Uses by weekday and hour")
            .accessibilityValue(summary.peak.map { "Busiest \($0)" } ?? "")
        }
        .settingsSurface()
    }
}

/// Three bests in the range.
struct StatsRecords: View {
    let summary: StatsSummary

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            let longest = summary.longestDictation
            tile("Longest dictation", longest.map { StatsFormat.duration(Double($0.durationMs) / 1000) },
                 longest.map { "\($0.words.formatted()) words" })
            let most = summary.mostFixes
            tile("Most fixes in one draft", most.map { $0.fixes.formatted() }, most?.app)
            let cleanest = summary.cleanestWeek
            tile("Cleanest week", cleanest.map { StatsFormat.decimal($0.rate) },
                 cleanest.map { "Week of " + $0.week.formatted(.dateTime.day().month()) })
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ title: String, _ value: String?, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout).secondaryText().lineLimit(1).minimumScaleFactor(0.85)
            Text(value ?? "–").font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit().padding(.top, 4)
            Text(detail ?? " ").font(.callout).secondaryText().lineLimit(1)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .settingsSurface()
        .accessibilityElement(children: .combine)
    }
}
