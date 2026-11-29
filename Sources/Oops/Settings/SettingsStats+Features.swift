import Charts
import OopsCore
import SwiftUI

/// A feature's card: its name, a headline on the left and its facts on the right, or a quiet line
/// when it was not used in the range.
private struct FeatureCard<Trailing: View, Left: View, Right: View>: View {
    let feature: StatsFeature
    let used: Bool
    let empty: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatsHeading(title: feature.title, symbol: feature.symbol) { if used { trailing } }
            if used {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) { left }.frame(width: 190, alignment: .leading)
                    VStack(alignment: .leading, spacing: 9) { right }.frame(maxWidth: .infinity)
                }
            } else {
                Text(empty).font(.callout).secondaryText()
            }
        }
        .settingsSurface()
    }
}

@MainActor private func headline(_ value: String, _ caption: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
        Text(value).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
        Text(caption).font(.callout).secondaryText()
    }
    .accessibilityElement(children: .combine)
}

struct FixStats: View {
    let summary: StatsSummary

    var body: some View {
        let drafts = summary.counted.count
        FeatureCard(feature: .fix, used: drafts > 0, empty: "No fixes yet") {
            Text(drafts == 1 ? "1 draft" : "\(drafts.formatted()) drafts")
        } left: {
            headline(summary.fixRate.map(StatsFormat.decimal) ?? "–", "mistakes per 100 words")
            let weeks = summary.weeklyRates
            if weeks.count > 1 {
                Chart(weeks, id: \.week) { week in
                    LineMark(x: .value("Week", week.week, unit: .weekOfYear), y: .value("Rate", week.rate))
                        .interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 1.5))
                    PointMark(x: .value("Week", week.week, unit: .weekOfYear), y: .value("Rate", week.rate)).symbolSize(12)
                }
                .foregroundStyle(StatsFeature.fix.ink)
                .chartXAxis(.hidden).chartYAxis(.hidden)
                // Rates move within a point or two: from zero, the line would lie flat.
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 64)
                .accessibilityLabel("Mistakes per 100 words by week")
                .accessibilityValue(weeks.map { StatsFormat.decimal($0.rate) }.joined(separator: ", "))
            }
        } right: {
            StatsFactRow(label: "Already clear", value: summary.clearShare.map(StatsFormat.percent) ?? "–")
            StatsFactRow(label: "Fixes undone", value: summary.undoneShare.map(StatsFormat.percent) ?? "–")
            if let messiest = summary.messiestApp {
                StatsFactRow(label: "Messiest app", value: "\(messiest.name) · \(StatsFormat.decimal(messiest.rate))")
            }
        }
    }
}

struct DictateStats: View {
    let summary: StatsSummary

    var body: some View {
        let words = summary.spokenWords
        FeatureCard(feature: .dictate, used: !summary.spoken.isEmpty, empty: "No dictations yet") {
            Text(words == 1 ? "1 word" : "\(words.formatted()) words")
        } left: {
            headline(summary.wordsPerMinute.map { Int($0.rounded()).formatted() } ?? "–", "words a minute")
            let spoken = summary.spokenSeconds, typed = summary.typedSeconds, top = max(spoken, typed, 1)
            // Dictations seeded from old history have no microphone time to compare.
            if spoken > 0 {
                VStack(spacing: 4) {
                    compare("Spoken", spoken, top, StatsFeature.dictate.ink)
                    compare("Typed", typed, top, .primary.opacity(0.16))
                }
                .help("At \(Int(StatsSummary.typingWordsPerMinute)) words a minute")
            }
        } right: {
            StatsFactRow(label: "Languages", value: summary.languages.prefix(2)
                .map { "\(StatsFormat.language($0.code)) \(StatsFormat.percent($0.share))" }.joined(separator: " · "))
            // Rows older dictations can't fill go rather than read zero.
            if summary.fillersRemoved > 0 { StatsFactRow(label: "Fillers removed", value: summary.fillersRemoved.formatted()) }
            if let wait = summary.medianWait { StatsFactRow(label: "Wait after speaking", value: StatsFormat.seconds(wait)) }
        }
    }

    private func compare(_ label: String, _ seconds: Double, _ top: Double, _ ink: Color) -> some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 48, alignment: .leading)
            StatsBar(fraction: seconds / top, ink: ink)
            Text(StatsFormat.duration(seconds)).monospacedDigit().lineLimit(1).fixedSize().frame(width: 60, alignment: .trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

struct ActionsStats: View {
    let summary: StatsSummary

    var body: some View {
        let runs = summary.ran.count
        FeatureCard(feature: .actions, used: runs > 0, empty: "No actions run yet") {
            Text((runs == 1 ? "1 run" : "\(runs.formatted()) runs") + (summary.keptShare.map { " · \(StatsFormat.percent($0)) kept" } ?? ""))
        } left: {
            StatsWheel(runs: summary.placeRuns, names: Dictionary(summary.actionRows.compactMap { row in row.place.map { ($0, row.name) } },
                                                                   uniquingKeysWith: { first, _ in first }))
                .frame(maxWidth: .infinity)
        } right: {
            ForEach(summary.actionRows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: row.place.map(Self.arrow) ?? "circle").font(.caption).secondaryText().frame(width: 14)
                        .accessibilityHidden(true)
                    Text(row.name).lineLimit(1)
                    Spacer(minLength: 8)
                    if let fact = row.fact { Text(Self.text(fact)).secondaryText().lineLimit(1) }
                    Text(row.runs.formatted()).monospacedDigit().frame(minWidth: 28, alignment: .trailing)
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }

    static func arrow(_ place: ActionPlace) -> String {
        switch place {
        case .up: "arrow.up"
        case .upRight: "arrow.up.right"
        case .right: "arrow.right"
        case .downRight: "arrow.down.right"
        case .down: "arrow.down"
        case .downLeft: "arrow.down.left"
        case .left: "arrow.left"
        case .upLeft: "arrow.up.left"
        }
    }

    static func text(_ fact: StatsSummary.Fact) -> String {
        switch fact {
        case .choice(let value, let share): "\(value) \(StatsFormat.percent(share))"
        case .words(let change): (change > 0 ? "+" : "−") + StatsFormat.percent(abs(change)) + " words"
        case .kept(let share): "\(StatsFormat.percent(share)) kept"
        }
    }
}

/// The wheel's eight places where they sit, each sized by its runs; an unused place is a faint ring.
struct StatsWheel: View {
    let runs: [ActionPlace: Int]
    let names: [ActionPlace: String]
    private let size: CGFloat = 116

    var body: some View {
        let top = Double(runs.values.max() ?? 1)
        ZStack {
            Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 1).frame(width: 18, height: 18)
            ForEach(ActionPlace.allCases, id: \.self) { place in
                let count = runs[place] ?? 0
                let angle = Self.angle(place) * .pi / 180, radius = size * 0.36
                Group {
                    if count > 0 {
                        let diameter = 10 + 22 * (Double(count) / top).squareRoot()
                        Circle().fill(Color.primary.opacity(0.7)).frame(width: diameter, height: diameter)
                    } else {
                        Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 1).frame(width: 12, height: 12)
                    }
                }
                .offset(x: radius * cos(angle), y: radius * sin(angle))
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Wheel")
        .accessibilityValue(ActionPlace.allCases.compactMap { place in
            runs[place].map { "\(names[place] ?? "Action") \(Self.direction(place)), \($0) runs" }
        }.joined(separator: "; "))
    }

    /// Clockwise from the right, as the screen draws angles.
    private static func angle(_ place: ActionPlace) -> Double {
        switch place {
        case .right: 0
        case .downRight: 45
        case .down: 90
        case .downLeft: 135
        case .left: 180
        case .upLeft: 225
        case .up: 270
        case .upRight: 315
        }
    }

    private static func direction(_ place: ActionPlace) -> String {
        switch place {
        case .up: "up"
        case .upRight: "up right"
        case .right: "right"
        case .downRight: "down right"
        case .down: "down"
        case .downLeft: "down left"
        case .left: "left"
        case .upLeft: "up left"
        }
    }
}
