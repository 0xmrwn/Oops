import Foundation
@testable import Oops
import OopsCore
import Testing

/// Recording dictations and action runs beside the corrections, and seeding dictations from history once.
@MainActor struct StatsRecordingTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("oops-stats-recording-\(UUID())", isDirectory: true)
    private var stats: Stats { Stats(file: root.appendingPathComponent("corrections.jsonl")) }

    private func entry(_ id: Int, _ text: String, durationMs: Int?) -> DictationHistoryEntry {
        DictationHistoryEntry(id: id, timestampMs: 1_764_000_000_000 + id * 60_000, text: text, application: "Notes", model: "Parakeet v3",
                              language: "fr", durationMs: durationMs)
    }

    @Test func `rows recorded before and after the first read appear once`() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let stats = stats
        stats.record(Stats.Dictation(date: .now, outcome: .written, words: 4, durationMs: 1_500))
        stats.record(Stats.ActionRun(date: .now, outcome: .applied, name: "Polish", place: .up))
        #expect(stats.dictations.count == 1 && stats.actions.count == 1)
        stats.record(Stats.Dictation(date: .now, outcome: .copied, words: 2))
        let applied = try #require(stats.actions.first)
        stats.record(applied.restored())
        #expect(stats.dictations.map(\.outcome) == [.written, .copied])
        #expect(stats.wordsDictated == 6)
        #expect(stats.actionsRun == 1, "a restore is not a run")
        #expect(self.stats.actions.map(\.outcome) == [.applied, .restored], "both rows are in the file")
    }

    @Test func `history seeds dictations once, without its text, and a reset does not bring them back`() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let stats = stats
        stats.backfillDictations([entry(2, "deux mots", durationMs: nil), entry(1, "bonjour à tous", durationMs: 2_000)])
        #expect(stats.dictations.map(\.words) == [3, 2], "oldest first")
        #expect(stats.dictations.allSatisfy { $0.outcome == .written && $0.app == "Notes" && $0.model == "Parakeet v3" && $0.language == "fr" })
        #expect(stats.dictations.map(\.durationMs) == [2_000, 0])
        let file = try String(contentsOf: root.appendingPathComponent("dictations.jsonl"), encoding: .utf8)
        #expect(!file.contains("bonjour") && !file.contains("mots"))

        try stats.reset()
        stats.backfillDictations([entry(1, "bonjour à tous", durationMs: 2_000)])
        self.stats.backfillDictations([entry(1, "bonjour à tous", durationMs: 2_000)])
        #expect(stats.dictations.isEmpty)
        #expect(self.stats.dictations.isEmpty)
    }

    @Test func `an empty history marks the seeding done`() {
        defer { try? FileManager.default.removeItem(at: root) }
        let stats = stats
        stats.backfillDictations([])
        #expect(FileManager.default.fileExists(atPath: stats.backfillMarker.path))
        #expect(!FileManager.default.fileExists(atPath: stats.dictationsFile.path))
        stats.backfillDictations([entry(1, "bonjour", durationMs: 1_000)])
        #expect(stats.dictations.isEmpty)
    }

    @Test func `a reset that fails partway leaves memory matching the disk`() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let stats = stats
        stats.record(Stats.Event(date: .now, outcome: .clear, words: 3))
        stats.record(Stats.Dictation(date: .now, outcome: .written, words: 4))
        // A folder holding a locked file where the action runs go: deleting it fails.
        let locked = stats.actionsFile.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: stats.actionsFile, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: locked.path, contents: Data())
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: locked.path) }
        #expect(stats.events.count == 1 && stats.dictations.count == 1)
        #expect(throws: (any Error).self) { try stats.reset() }
        #expect(stats.events.isEmpty && stats.dictations.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: stats.file.path))
        #expect(!FileManager.default.fileExists(atPath: stats.dictationsFile.path))
    }

    @Test func `a Mac that already counts dictations seeds nothing`() {
        defer { try? FileManager.default.removeItem(at: root) }
        let stats = stats
        stats.record(Stats.Dictation(date: .now, outcome: .written, words: 1))
        stats.backfillDictations([entry(1, "bonjour à tous", durationMs: 2_000)])
        #expect(self.stats.dictations.map(\.words) == [1])
    }

    @Test func `a revert counts against the model that made the fix, and old reverts without one against none`() {
        let summary = StatsSummary(events: [
            Stats.Event(date: .now, outcome: .fixed, words: 10, fixes: 1, model: "Haiku"),
            Stats.Event(date: .now, outcome: .fixed, words: 10, fixes: 1, model: "Sonnet"),
            Stats.Event(date: .now, outcome: .reverted, model: "Haiku"),
            Stats.Event(date: .now, outcome: .reverted),
        ], dictations: [], actions: [], range: .all)
        #expect(summary.models.first { $0.name == "Haiku" }?.undone == 1)
        #expect(summary.models.first { $0.name == "Sonnet" }?.undone == 0)
        #expect(summary.undoneShare == 1, "the page-wide share counts every revert")
    }
}
