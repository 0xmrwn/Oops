import Foundation
import OopsCore

/// What each feature's card says.
extension StatsSummary {
    /// The fewest drafts an app needs before it can be the messiest, so one bad draft can't win.
    static let messiestMinimum = 10
    /// Words a week needs before it can be the cleanest.
    static let cleanestMinimum = 300
    /// The typing speed spoken time is set against.
    static let typingWordsPerMinute = 40.0

    // MARK: Fix

    var fixRate: Double? { Self.rate(counted) }

    /// Mistakes per 100 words, week by week.
    var weeklyRates: [(week: Date, rate: Double, words: Int)] {
        Dictionary(grouping: counted) { calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date }
            .compactMap { week, events in Self.rate(events).map { (week, $0, events.reduce(0) { $0 + $1.words }) } }
            .sorted { $0.week < $1.week }
    }

    var clearShare: Double? { Self.share(counted.count { $0.outcome == .clear }, of: counted.count) }

    /// Reverts not put back, over the fixes made.
    var undoneShare: Double? {
        let undone = max(0, corrections.count { $0.outcome == .reverted } - corrections.count { $0.outcome == .reapplied })
        return Self.share(undone, of: corrections.count { $0.outcome == .fixed })
    }

    var messiestApp: (name: String, rate: Double)? {
        Dictionary(grouping: counted.filter { $0.app != nil }, by: { $0.app! })
            .filter { $0.value.count >= Self.messiestMinimum }
            .compactMap { app, events in Self.rate(events).map { (app, $0) } }
            .max { ($0.1, $1.0) < ($1.1, $0.0) }
    }

    // MARK: Dictate

    var spokenWords: Int { spoken.reduce(0) { $0 + $1.words } }
    /// Dictations with their microphone time: entries seeded from old history may have none, and would make speech
    /// look instant.
    private var timed: [Stats.Dictation] { spoken.filter { $0.durationMs > 0 } }
    private var timedWords: Int { timed.reduce(0) { $0 + $1.words } }
    var spokenSeconds: Double { Double(timed.reduce(0) { $0 + $1.durationMs }) / 1000 }
    /// How long the same words would have taken to type.
    var typedSeconds: Double { Double(timedWords) / Self.typingWordsPerMinute * 60 }

    var wordsPerMinute: Double? { spokenSeconds > 0 ? Double(timedWords) / (spokenSeconds / 60) : nil }

    /// Each language's share of the dictations, largest first.
    var languages: [(code: String, share: Double)] {
        Dictionary(grouping: spoken) { $0.language ?? "" }
            .map { ($0.key, Double($0.value.count) / Double(spoken.count)) }
            .sorted { ($0.1, $1.0) > ($1.1, $0.0) }
    }

    var fillersRemoved: Int { spoken.reduce(0) { $0 + $1.fillersRemoved } }
    var medianWait: Double? { Self.median(spoken.compactMap(\.seconds)) }

    // MARK: Actions

    /// Runs at each place on the wheel.
    var placeRuns: [ActionPlace: Int] {
        Dictionary(grouping: ran.filter { $0.place != nil }, by: { $0.place! }).mapValues(\.count)
    }

    /// Applied runs not put back since; restores are later rows of their own.
    var keptShare: Double? { Self.kept(actions) }

    static func kept(_ runs: [Stats.ActionRun]) -> Double? {
        let applied = runs.count { $0.outcome == .applied }, restored = runs.count { $0.outcome == .restored }
        return share(max(0, applied - restored), of: applied)
    }

    /// The single most telling thing about an action.
    enum Fact: Equatable {
        /// The value picked most, for an action that asks, with its share.
        case choice(String, Double)
        /// How much longer (or shorter, below zero) its text came back.
        case words(Double)
        /// The share applied and not put back.
        case kept(Double)
    }

    struct ActionRow: Identifiable {
        /// The action's id, or the one bucket of typed instructions: two actions may share a name.
        let id: String
        let name: String
        let place: ActionPlace?
        let runs: Int
        let fact: Fact?
    }

    /// Typed instructions keep no name, nor anything typed: they show together under this one.
    static let typedName = "Typed"

    /// A word change smaller than this is not worth telling.
    static let notableWordChange = 0.15

    var actionRows: [ActionRow] {
        Dictionary(grouping: actions.filter { $0.outcome == .applied || $0.outcome == .restored }) { $0.actionID?.uuidString ?? "typed" }
            .compactMap { key, runs in
                let applied = runs.filter(\.outcome.counts)
                guard let latest = applied.max(by: { $0.date < $1.date }) else { return nil }
                return ActionRow(id: key, name: latest.actionID == nil ? Self.typedName : latest.name, place: latest.place,
                                 runs: applied.count, fact: Self.fact(runs))
            }
        .sorted { ($0.runs, $1.name) > ($1.runs, $0.name) }
        .prefix(4).map(\.self)
    }

    /// `runs`: one action's applied runs and the restores netted against them.
    static func fact(_ runs: [Stats.ActionRun]) -> Fact? {
        let choices = runs.filter(\.outcome.counts).compactMap(\.choice)
        if let top = Dictionary(grouping: choices, by: \.self).max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }) {
            return .choice(top.key, Double(top.value.count) / Double(choices.count))
        }
        let applied = runs.filter { $0.outcome == .applied && $0.wordsIn > 0 }
        let wordsIn = applied.reduce(0) { $0 + $1.wordsIn }, wordsOut = applied.reduce(0) { $0 + $1.wordsOut }
        if wordsIn > 0 {
            let change = Double(wordsOut) / Double(wordsIn) - 1
            if abs(change) >= notableWordChange { return .words(change) }
        }
        return kept(runs).map(Fact.kept)
    }
}
