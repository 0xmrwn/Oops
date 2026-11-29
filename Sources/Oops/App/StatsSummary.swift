import Foundation

/// The three features the stats follow, in the order they show everywhere.
enum StatsFeature: String, CaseIterable, Identifiable {
    case fix, dictate, actions
    var id: Self { self }

    var title: String {
        switch self {
        case .fix: "Fix"
        case .dictate: "Dictate"
        case .actions: "Actions"
        }
    }

    var symbol: String {
        switch self {
        case .fix: ShortcutSettings.Action.correct.symbol
        case .dictate: ShortcutSettings.Action.dictate.symbol
        case .actions: ShortcutSettings.Action.actions.symbol
        }
    }
}

/// How far back the stats page looks.
enum StatsRange: String, CaseIterable, Identifiable {
    case week, month, year, all
    var id: Self { self }

    var title: String {
        switch self {
        case .week: "7 days"
        case .month: "30 days"
        case .year: "Year"
        case .all: "All time"
        }
    }

    /// The first day counted; nil counts everything.
    func start(now: Date, calendar: Calendar) -> Date? {
        let days = switch self {
        case .week: 6
        case .month: 29
        case .year: 364
        case .all: -1
        }
        return days < 0 ? nil : calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))
    }
}

/// Everything the stats page shows, worked out from the rows in one range, apart from any view so
/// it can be tested.
struct StatsSummary {
    /// One time a feature was used: a correction that came back, words that landed, an action that ran.
    struct Use { let date: Date; let feature: StatsFeature; let app: String? }

    let corrections: [Stats.Event]
    let dictations: [Stats.Dictation]
    let actions: [Stats.ActionRun]
    let range: StatsRange
    let now: Date
    let calendar: Calendar
    let start: Date?
    /// Days while they stay wide enough to read; weeks for a year, and for all time by how long it is. Worked out
    /// once: every bar's date is bucketed by it.
    let bucket: Calendar.Component

    /// An undo (a revert, a reapply, a restore) belongs to the range of the use it undoes, whatever its own date, so
    /// shares compare a range's uses with what became of them. Rows from before that link fall back to their date.
    init(events: [Stats.Event], dictations: [Stats.Dictation], actions: [Stats.ActionRun],
         range: StatsRange, now: Date = .now, calendar: Calendar = .current) {
        let start = range.start(now: now, calendar: calendar)
        let inRange = { (date: Date) in start.map { date >= $0 } ?? true }
        corrections = events.filter { inRange($0.of ?? $0.date) }
        self.dictations = dictations.filter { inRange($0.date) }
        self.actions = actions.filter { inRange($0.of ?? $0.date) }
        self.range = range; self.now = now; self.calendar = calendar; self.start = start
        let first = [corrections.filter { $0.outcome == .fixed || $0.outcome == .clear }.map(\.date).min(),
                     self.dictations.filter(\.outcome.counts).map(\.date).min(),
                     self.actions.filter(\.outcome.counts).map(\.date).min()].compactMap(\.self).min()
        bucket = Self.bucket(range, first: first ?? now, now: now, calendar: calendar)
    }

    private static func bucket(_ range: StatsRange, first: Date, now: Date, calendar: Calendar) -> Calendar.Component {
        switch range {
        case .week, .month: return .day
        case .year: return .weekOfYear
        case .all:
            let days = calendar.dateComponents([.day], from: first, to: now).day ?? 0
            return days <= 92 ? .day : days <= 730 ? .weekOfYear : .month
        }
    }

    /// One count per feature used, joined; nil before any. Only Fix used reads as it always has.
    static func tally(mistakes: Int, words: Int, actions: Int) -> String? {
        let parts = [mistakes > 0 ? "\(mistakes.formatted()) mistakes fixed" : nil,
                     words > 0 ? "\(words.formatted()) words dictated" : nil,
                     actions > 0 ? "\(actions.formatted()) \(actions == 1 ? "action" : "actions") run" : nil].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var counted: [Stats.Event] { corrections.filter { $0.outcome == .fixed || $0.outcome == .clear } }
    var spoken: [Stats.Dictation] { dictations.filter(\.outcome.counts) }
    var ran: [Stats.ActionRun] { actions.filter(\.outcome.counts) }

    var uses: [Use] {
        counted.map { Use(date: $0.date, feature: .fix, app: $0.app) }
            + spoken.map { Use(date: $0.date, feature: .dictate, app: $0.app) }
            + ran.map { Use(date: $0.date, feature: .actions, app: $0.app) }
    }

    func uses(_ feature: StatsFeature) -> Int {
        switch feature {
        case .fix: counted.count
        case .dictate: spoken.count
        case .actions: ran.count
        }
    }

    /// The features with a use in range, which alone take a place in the legends.
    var features: [StatsFeature] { StatsFeature.allCases.filter { uses($0) > 0 } }
    var isEmpty: Bool { features.isEmpty }

    // MARK: Activity

    struct Bar: Identifiable { let date: Date; let feature: StatsFeature; let count: Int; var id: String { "\(date)\(feature)" } }

    func bucketStart(_ date: Date) -> Date { calendar.dateInterval(of: bucket, for: date)?.start ?? date }

    var activity: [Bar] {
        Dictionary(grouping: uses) { bucketStart($0.date) }.flatMap { date, uses in
            Dictionary(grouping: uses, by: \.feature).map { Bar(date: date, feature: $0.key, count: $0.value.count) }
        }
        .sorted { ($0.date, $0.feature.order) < ($1.date, $1.feature.order) }
    }

    /// The chart's span: the whole range, or from the first use for all time.
    var domain: ClosedRange<Date> {
        let first = start ?? bucketStart(uses.map(\.date).min() ?? now)
        let end = calendar.dateInterval(of: bucket, for: now)?.end ?? now
        return first...max(end, first)
    }

    var activeDays: Int { Set(uses.map { calendar.startOfDay(for: $0.date) }).count }

    var busiestDay: Date? {
        Dictionary(grouping: uses) { calendar.startOfDay(for: $0.date) }.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key
    }

    // MARK: Helpers

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    static func share(_ part: Int, of whole: Int) -> Double? { whole > 0 ? Double(part) / Double(whole) : nil }

    /// Mistakes per 100 words over fixed and already-clear drafts; nil without words.
    static func rate(_ counted: [Stats.Event]) -> Double? {
        let words = counted.reduce(0) { $0 + $1.words }
        let mistakes = counted.reduce(0) { $0 + ($1.outcome == .fixed ? $1.fixes : 0) }
        return words > 0 ? Double(mistakes) / Double(words) * 100 : nil
    }
}

extension StatsFeature {
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
