import Foundation
import Observation

/// Lifetime usage, kept on this Mac only: one line per correction, dictation or action run with counts
/// and timing, never text. Settings → General shows the totals and charts; the header shows the tally.
/// `-SettingsPreviewStats YES` (launch-only) shows generated weeks instead and writes nothing.
@MainActor @Observable final class Stats {
    static let shared = Stats(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("oops/Stats/corrections.jsonl"), preview: DebugFlags.sampleStats)

    struct Event: Codable, Identifiable {
        /// `reapplied`: a reverted fix put back (Fix text pressed again), so that revert no longer counts.
        enum Outcome: String, Codable { case fixed, clear, reverted, reapplied, failed }
        var id: Date { date }
        let date: Date
        let outcome: Outcome
        /// Words in the draft that was checked.
        var words = 0
        /// Changed spans (WordDiff hunks): each is one mistake fixed.
        var fixes = 0
        /// Provider round trip.
        var seconds: Double?
        var model: String?
        /// The app the draft was in, by name.
        var app: String?
        /// For a revert or a reapply: when the fix it undoes was made, so it counts against that fix's range.
        var of: Date?
    }

    let file: URL
    let preview: Bool
    @ObservationIgnored private var loadedEvents: [Event]?
    @ObservationIgnored private var deferredFile: Data?
    @ObservationIgnored private var deferredEvents: [Event] = []
    @ObservationIgnored var loadedDictations: [Dictation]?
    @ObservationIgnored var loadedActions: [ActionRun]?

    init(file: URL, preview: Bool = false) {
        self.file = file; self.preview = preview
    }

    /// Dictations and action runs sit beside the corrections, one file each.
    var dictationsFile: URL { file.deletingLastPathComponent().appendingPathComponent("dictations.jsonl") }
    var actionsFile: URL { file.deletingLastPathComponent().appendingPathComponent("actions.jsonl") }

    var events: [Event] {
        access(keyPath: \.events)
        if let loadedEvents { return loadedEvents }
        var events = preview ? Self.sample() : deferredFile.map { Self.decode($0) as [Event] } ?? Self.load(file)
        events.append(contentsOf: deferredEvents)
        loadedEvents = events
        deferredFile = nil
        deferredEvents = []
        return events
    }

    var dictations: [Dictation] {
        access(keyPath: \.dictations)
        if let loadedDictations { return loadedDictations }
        let dictations = preview ? Self.sampleDictations() : Self.load(dictationsFile, as: Dictation.self)
        loadedDictations = dictations
        return dictations
    }

    var actions: [ActionRun] {
        access(keyPath: \.actions)
        if let loadedActions { return loadedActions }
        let actions = preview ? Self.sampleActions() : Self.load(actionsFile, as: ActionRun.self)
        loadedActions = actions
        return actions
    }

    var corrections: Int { events.count { $0.outcome == .fixed || $0.outcome == .clear } }
    var mistakesFixed: Int { events.reduce(0) { $0 + ($1.outcome == .fixed ? $1.fixes : 0) } }
    var wordsChecked: Int { events.reduce(0) { $0 + ($1.outcome == .fixed || $1.outcome == .clear ? $1.words : 0) } }
    var reverted: Int { max(0, events.count { $0.outcome == .reverted } - events.count { $0.outcome == .reapplied }) }
    var wordsDictated: Int { dictations.reduce(0) { $0 + ($1.outcome.counts ? $1.words : 0) } }
    var actionsRun: Int { actions.count { $0.outcome.counts } }
    /// The header's and the status line's tally: one count per feature used.
    var tally: String? { StatsSummary.tally(mistakes: mistakesFixed, words: wordsDictated, actions: actionsRun) }

    func record(_ event: Event) {
        guard recording else { return }
        if loadedEvents == nil {
            // Keep the pre-write history without decoding it on the correction path. Session rows
            // are kept separately so a failed write still counts and a successful one counts once.
            if deferredFile == nil { deferredFile = (try? Data(contentsOf: file)) ?? Data() }
            deferredEvents.append(event)
        } else {
            withMutation(keyPath: \.events) { loadedEvents?.append(event) }
        }
        Self.append([event], to: file)
    }

    /// Previews and end-to-end runs with the stub provider never count.
    var recording: Bool { !preview && DebugFlags.stubProvider == nil }

    /// Adds `rows` at the end of `file`, one line each, without reading what is there.
    static func append(_ rows: [some Encodable], to file: URL) {
        let lines = lines(rows)
        guard !lines.isEmpty else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd(); try? handle.write(contentsOf: lines)
        } else {
            try? lines.write(to: file)
        }
    }

    /// `rows` as JSONL, ISO dates.
    static func lines(_ rows: [some Encodable]) -> Data {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        var lines = Data()
        for row in rows {
            guard let line = try? encoder.encode(row) else { continue }
            lines.append(line); lines.append(0x0A)
        }
        return lines
    }

    /// Forgets every count, file by file: each file's rows leave memory once the file is gone, so a delete that
    /// fails partway leaves memory matching the disk, and says so.
    func reset() throws {
        try forget(file) {
            withMutation(keyPath: \.events) {
                loadedEvents = []
                deferredFile = nil
                deferredEvents = []
            }
        }
        try forget(dictationsFile) { withMutation(keyPath: \.dictations) { loadedDictations = [] } }
        try forget(actionsFile) { withMutation(keyPath: \.actions) { loadedActions = [] } }
    }

    private func forget(_ file: URL, _ clear: () -> Void) throws {
        if !preview, FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        clear()
    }

    static func load(_ file: URL) -> [Event] { load(file, as: Event.self) }

    static func load<Row: Decodable>(_ file: URL, as _: Row.Type) -> [Row] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return decode(data)
    }

    private static func decode<Row: Decodable>(_ data: Data) -> [Row] {
        guard String(data: data, encoding: .utf8) != nil else { return [] }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        // Character splitting keeps CRLF together. Preserve imported logs' existing handling.
        if data.contains(13) {
            return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap {
                try? decoder.decode(Row.self, from: Data($0.utf8))
            }
        }
        // Recorded JSONL uses LF; byte splitting avoids walking every extended grapheme cluster.
        return data.split(separator: 10).compactMap { try? decoder.decode(Row.self, from: $0) }
    }
}
