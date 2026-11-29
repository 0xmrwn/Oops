import SwiftUI

/// The stats totals, on General: one per feature. The whole card opens the charts.
struct StatsCard: View {
    let stats: Stats
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 0) {
                tile(stats.mistakesFixed, "Mistakes fixed", StatsFeature.fix.symbol)
                SettingsDivider().frame(height: 44)
                tile(stats.wordsDictated, "Words dictated", StatsFeature.dictate.symbol)
                SettingsDivider().frame(height: 44)
                tile(stats.actionsRun, "Actions run", StatsFeature.actions.symbol)
            }
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).secondaryText()
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .settingsSurface()
        .accessibilityHint("Shows charts")
    }

    private func tile(_ value: Int, _ title: String, _ symbol: String) -> some View {
        VStack(spacing: 4) {
            Text(value.formatted()).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
            Label(title, systemImage: symbol).font(.callout).secondaryText()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The charts behind the totals, for one range: activity, a card per feature, the models, the apps,
/// the hours of the week and the records.
struct StatsPage: View {
    let stats: Stats
    @State private var range: StatsRange
    @State private var selected: Date?
    @State private var confirmingReset = false
    @State private var resetError: String?

    init(stats: Stats, range: StatsRange = .month) {
        self.stats = stats
        _range = State(initialValue: range)
    }

    var body: some View {
        if stats.events.isEmpty, stats.dictations.isEmpty, stats.actions.isEmpty {
            Text("Nothing yet").secondaryText().frame(maxWidth: .infinity).settingsSurface()
        } else {
            let summary = StatsSummary(events: stats.events, dictations: stats.dictations, actions: stats.actions, range: range)
            VStack(alignment: .leading, spacing: 20) {
                GlassChoice(title: "Range", choices: StatsRange.allCases.map { ($0, $0.title) }, selection: $range)
                    // On the bare page the pill's glass blurs the label behind it; an empty glass makes the labels its content.
                    .glassEffect(.identity, in: .capsule)
                if summary.isEmpty {
                    Text("Nothing yet").secondaryText().frame(maxWidth: .infinity).settingsSurface()
                } else {
                    StatsActivity(summary: summary, selected: $selected)
                    FixStats(summary: summary)
                    DictateStats(summary: summary)
                    ActionsStats(summary: summary)
                    StatsModels(summary: summary)
                    StatsApps(summary: summary)
                    StatsWhen(summary: summary)
                    StatsRecords(summary: summary)
                }
                HStack {
                    if let resetError {
                        Label(resetError, systemImage: "exclamationmark.triangle").font(.callout).secondaryText()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button { confirmingReset = true } label: { Label("Reset Stats", systemImage: "trash") }
                        .buttonStyle(.settingsGlass)
                }
            }
            .onChange(of: range) { selected = nil }
            .confirmationDialog("Reset all stats?", isPresented: $confirmingReset) {
                Button("Reset Stats", role: .destructive) {
                    do { try stats.reset(); resetError = nil } catch { resetError = "Couldn’t delete the stats files. \(error.localizedDescription)" }
                }
            } message: {
                Text("Every count and chart starts again from zero. This can’t be undone.")
            }
        }
    }
}

// MARK: Shared pieces

extension StatsFeature {
    /// The charts stay monochrome on the glass: each feature is its own strength of the text colour.
    var ink: Color {
        switch self {
        case .fix: .primary.opacity(0.85)
        case .dictate: .primary.opacity(0.5)
        case .actions: .primary.opacity(0.3)
        }
    }
}

/// The features shown, each with its ink, for charts drawn by hand.
struct StatsLegend: View {
    let features: [StatsFeature]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(features) { feature in
                HStack(spacing: 5) {
                    Circle().fill(feature.ink).frame(width: 8, height: 8)
                    Text(feature.title)
                }
            }
        }
        .font(.caption).secondaryText()
        .accessibilityElement(children: .combine)
    }
}

/// A card's title, with a short summary or legend at its right.
struct StatsHeading<Trailing: View>: View {
    let title: String
    var symbol: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            if let symbol { Label(title, systemImage: symbol).font(.headline) } else { Text(title).font(.headline) }
            Spacer(minLength: 12)
            trailing.font(.callout).secondaryText().monospacedDigit().lineLimit(1)
        }
    }
}

/// A label and its value on one line, read as one.
struct StatsFactRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).secondaryText()
            Spacer(minLength: 8)
            Text(value).monospacedDigit().lineLimit(1).truncationMode(.middle)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// A capsule scaled to its share of the largest, as the ranking rows draw it.
struct StatsBar: View {
    let fraction: Double
    var ink: Color = .primary.opacity(0.7)

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(ink)
                .frame(width: max(6, proxy.size.width * min(1, fraction)), height: 8)
                .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 16)
    }
}

enum StatsFormat {
    static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
    static func decimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
    static func seconds(_ value: Double) -> String { decimal(value) + " s" }

    /// "1 h 02", "44 min", "4 min 12", "48 s".
    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total >= 3600 { return "\(total / 3600) h " + String(format: "%02d", total % 3600 / 60) }
        // Seconds only matter while minutes are few.
        if total >= 600 { return "\(total / 60) min" }
        if total >= 60 { return "\(total / 60) min" + (total % 60 > 0 ? " " + String(format: "%02d", total % 60) : "") }
        return "\(total) s"
    }

    static func language(_ code: String) -> String {
        code.isEmpty ? "Other" : Locale.current.localizedString(forLanguageCode: code) ?? code
    }
}
