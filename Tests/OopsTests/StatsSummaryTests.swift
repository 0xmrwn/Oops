import Foundation
@testable import Oops
import OopsCore
import Testing

@MainActor struct StatsSummaryTests {
    private let now = Date(timeIntervalSince1970: 1_764_000_000)
    private var calendar: Calendar { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt; return calendar }

    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    private func summary(_ events: [Stats.Event] = [], _ dictations: [Stats.Dictation] = [], _ actions: [Stats.ActionRun] = [],
                         range: StatsRange = .all) -> StatsSummary {
        StatsSummary(events: events, dictations: dictations, actions: actions, range: range, now: now, calendar: calendar)
    }

    @Test func `the tally names only the features used`() {
        #expect(StatsSummary.tally(mistakes: 0, words: 0, actions: 0) == nil)
        #expect(StatsSummary.tally(mistakes: 1204, words: 0, actions: 0) == "\(1204.formatted()) mistakes fixed")
        #expect(StatsSummary.tally(mistakes: 1204, words: 8420, actions: 96)
            == "\(1204.formatted()) mistakes fixed · \(8420.formatted()) words dictated · 96 actions run")
        #expect(StatsSummary.tally(mistakes: 0, words: 0, actions: 1) == "1 action run")
    }

    @Test func `a range keeps only its own days`() {
        let events = [Stats.Event(date: ago(2), outcome: .clear, words: 10), Stats.Event(date: ago(12), outcome: .clear, words: 10),
                      Stats.Event(date: ago(200), outcome: .clear, words: 10)]
        #expect(summary(events, range: .week).counted.count == 1)
        #expect(summary(events, range: .month).counted.count == 2)
        #expect(summary(events, range: .year).counted.count == 3)
        #expect(summary(events, range: .all).features == [.fix])
        #expect(summary(events, range: .week).bucket == .day)
        #expect(summary(events, range: .year).bucket == .weekOfYear)
        #expect(summary(events, range: .all).bucket == .weekOfYear)
    }

    @Test func `fix rates count mistakes over fixed and clear words`() {
        var events = [Stats.Event(date: ago(1), outcome: .fixed, words: 100, fixes: 4), Stats.Event(date: ago(1), outcome: .clear, words: 100),
                      Stats.Event(date: ago(1), outcome: .fixed, words: 50, fixes: 1), Stats.Event(date: ago(1), outcome: .failed, words: 900),
                      Stats.Event(date: ago(1), outcome: .reverted), Stats.Event(date: ago(1), outcome: .reverted)]
        let result = summary(events)
        #expect(result.fixRate == 2)
        #expect(result.clearShare == 1.0 / 3)
        #expect(result.undoneShare == 1)
        events.append(Stats.Event(date: ago(1), outcome: .reapplied))
        #expect(summary(events).undoneShare == 0.5)
    }

    @Test func `one messy draft cannot make the messiest app`() {
        var events = (0..<StatsSummary.messiestMinimum).map { _ in Stats.Event(date: ago(1), outcome: .fixed, words: 100, fixes: 2, app: "Mail") }
        events.append(Stats.Event(date: ago(1), outcome: .fixed, words: 10, fixes: 5, app: "Notes"))
        #expect(summary(events).messiestApp?.name == "Mail")
        #expect(summary(events).messiestApp?.rate == 2)
    }

    @Test func `dictation speed, time saved and the median wait`() {
        let dictations = [
            Stats.Dictation(date: ago(1), outcome: .written, words: 120, durationMs: 60_000, seconds: 0.4, language: "en", fillersRemoved: 2),
            Stats.Dictation(date: ago(1), outcome: .copied, words: 60, durationMs: 30_000, seconds: 1.0, language: "fr", fillersRemoved: 1),
            Stats.Dictation(date: ago(1), outcome: .written, words: 20, durationMs: 30_000, seconds: 0.6, language: "en"),
            Stats.Dictation(date: ago(1), outcome: .cancelled, words: 0, durationMs: 90_000, seconds: 9),
        ]
        let result = summary([], dictations)
        #expect(result.wordsPerMinute == 100)
        #expect(result.spokenSeconds == 120)
        #expect(result.typedSeconds == 300)
        #expect(result.medianWait == 0.6)
        #expect(result.fillersRemoved == 3)
        #expect(result.languages.map(\.code) == ["en", "fr"])
        #expect(StatsSummary.median([4, 1, 3, 2]) == 2.5)
        #expect(StatsSummary.median([]) == nil)
    }

    @Test func `each action tells its choice, its word change or what was kept`() {
        let polish = UUID(), shorten = UUID(), translate = UUID()
        let runs = [
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: polish, name: "Polish", wordsIn: 100, wordsOut: 98, place: .up),
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: polish, name: "Polish", wordsIn: 100, wordsOut: 102, place: .up),
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: polish, name: "Polish", wordsIn: 100, wordsOut: 100, place: .up),
            Stats.ActionRun(date: ago(1), outcome: .restored, actionID: polish, name: "Polish", place: .up),
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: shorten, name: "Shorten", wordsIn: 100, wordsOut: 60, place: .down),
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: translate, name: "Translate", choice: "French", place: .right),
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: translate, name: "Translate", choice: "French", place: .right),
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: translate, name: "Translate", choice: "German", place: .right),
            Stats.ActionRun(date: ago(1), outcome: .failed, actionID: shorten, name: "Shorten", place: .down),
        ]
        let result = summary([], [], runs)
        #expect(result.actionRows.map(\.name) == ["Polish", "Translate", "Shorten"])
        #expect(result.actionRows.map(\.runs) == [3, 3, 1], "a restore is not a run of its own")
        let facts: [StatsSummary.Fact?] = [.kept(2.0 / 3), .choice("French", 2.0 / 3), .words(-0.4)]
        #expect(result.actionRows.map(\.fact) == facts)
        #expect(result.placeRuns == [.up: 3, .right: 3, .down: 1])
        #expect(result.keptShare == 6.0 / 7)
        #expect(result.ran.count == 7)
    }

    @Test func `models, apps and hours gather every feature`() {
        let events = [Stats.Event(date: ago(1), outcome: .fixed, words: 10, fixes: 1, seconds: 1, model: "Haiku", app: "Mail"),
                      Stats.Event(date: ago(1), outcome: .reverted, model: "Haiku", app: "Mail")]
        let dictations = [Stats.Dictation(date: ago(1), outcome: .written, words: 5, seconds: 0.5, model: "Parakeet", app: "Notes")]
        let applied = Stats.ActionRun(date: ago(1), outcome: .applied, name: "Polish", model: "Haiku", seconds: 3, app: "Mail")
        let runs = [applied, applied.restored(at: ago(0.5))]
        let result = summary(events, dictations, runs)
        let haiku = result.models.first { $0.name == "Haiku" }
        #expect(haiku?.uses == 2 && haiku?.wait == 2 && haiku?.undone == 1)
        #expect(result.models.first { $0.name == "Parakeet" }?.undone == nil)
        #expect(result.apps.map(\.name) == ["Mail", "Notes"])
        #expect(result.apps[0].counts == [.fix: 1, .actions: 1])
        #expect(result.hours.flatMap(\.self).reduce(0, +) == 3)
        #expect(result.activeDays == 1)
    }

    @Test func `records pick the longest, the most and the cleanest`() {
        let events = (0..<4).map { Stats.Event(date: ago(1), outcome: .fixed, words: 100, fixes: $0 + 1, app: "App \($0)") }
            + [Stats.Event(date: ago(8), outcome: .clear, words: 400)]
        let dictations = [Stats.Dictation(date: ago(1), outcome: .written, words: 50, durationMs: 20_000),
                          Stats.Dictation(date: ago(2), outcome: .written, words: 90, durationMs: 40_000),
                          Stats.Dictation(date: ago(2), outcome: .cancelled, durationMs: 90_000)]
        let result = summary(events, dictations)
        #expect(result.longestDictation?.words == 90)
        #expect(result.mostFixes?.app == "App 3")
        #expect(result.cleanestWeek?.rate == 0)
    }

    @Test func `dictations and action runs load beside the corrections and reset with them`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oops-stats-summary-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let dictation = Stats.Dictation(date: ago(1), outcome: .written, words: 12, durationMs: 4000, language: "fr")
        let run = Stats.ActionRun(date: ago(1), outcome: .applied, name: "Shorten", place: .down)
        try (encoder.encode(dictation) + Data([10]) + Data("broken\n".utf8)).write(to: root.appendingPathComponent("dictations.jsonl"))
        try encoder.encode(run).write(to: root.appendingPathComponent("actions.jsonl"))
        let stats = Stats(file: root.appendingPathComponent("corrections.jsonl"))
        #expect(stats.wordsDictated == 12)
        #expect(stats.actions.first?.place == .down)
        #expect(stats.tally == "12 words dictated · 1 action run")
        try stats.reset()
        #expect(stats.dictations.isEmpty && stats.actions.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @Test func `the sample is the same on every call and starts each feature in turn`() {
        let first = Stats.sampleDictations(now: now), second = Stats.sampleDictations(now: now)
        #expect(first.map(\.words) == second.map(\.words))
        let runs = Stats.sampleActions(now: now), again = Stats.sampleActions(now: now)
        #expect(runs.map(\.name) == again.map(\.name))
        let earliest = { (dates: [Date]) in dates.min() ?? now }
        #expect(earliest(Stats.sample(now: now).map(\.date)) < earliest(first.map(\.date)))
        #expect(earliest(first.map(\.date)) < earliest(Stats.sampleActions(now: now).map(\.date)))
        #expect(Set(Stats.sampleActions(now: now).compactMap(\.place)).isSubset(of: [.up, .right, .down, .left]))
    }

    @Test func `an undo counts against the range of the use it undoes`() {
        let before = ago(40), inside = ago(3)
        let events = [Stats.Event(date: before, outcome: .fixed, words: 10, fixes: 1, model: "Haiku"),
                      Stats.Event(date: ago(2), outcome: .reverted, model: "Haiku", of: before),
                      Stats.Event(date: inside, outcome: .fixed, words: 10, fixes: 1, model: "Haiku")]
        let month = summary(events, range: .month)
        #expect(month.undoneShare == 0)
        #expect(month.models.first?.undone == 0)
        #expect(summary(events, range: .all).undoneShare == 0.5)
        let applied = Stats.ActionRun(date: before, outcome: .applied, actionID: UUID(), name: "Polish", model: "Haiku")
        let kept = Stats.ActionRun(date: inside, outcome: .applied, actionID: applied.actionID, name: "Polish", model: "Haiku")
        let runs = summary([], [], [applied, applied.restored(at: ago(2)), kept], range: .month)
        #expect(runs.keptShare == 1)
        let old = Stats.Event(date: ago(2), outcome: .reverted)
        #expect(summary([events[2], old], range: .month).undoneShare == 1, "a revert from before the link counts at its own date")
    }

    @Test func `rows are keyed by action, typed ones together, and the longest dictation was timed`() {
        let one = UUID(), two = UUID()
        let result = summary([], [Stats.Dictation(date: ago(1), outcome: .written, words: 400)], [
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: one, name: "Polish"),
            Stats.ActionRun(date: ago(1), outcome: .applied, actionID: two, name: "Polish"),
            Stats.ActionRun(date: ago(1), outcome: .applied, name: ""),
            Stats.ActionRun(date: ago(1), outcome: .applied, name: ""),
        ])
        #expect(Set(result.actionRows.map(\.id)) == [one.uuidString, two.uuidString, "typed"])
        #expect(result.actionRows.first?.name == "Typed" && result.actionRows.first?.runs == 2)
        #expect(result.longestDictation == nil)
    }
}
