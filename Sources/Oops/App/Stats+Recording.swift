import Foundation
import OopsCore

/// Dictate's and Actions' rows as they happen, and the one-time seeding of dictations from history.
extension Stats {
    /// Appends a finished dictation. Like a correction, it never decodes the file on the way: rows already read get
    /// it in memory too, otherwise the next read finds it in the file.
    func record(_ dictation: Dictation) {
        guard recording else { return }
        if loadedDictations != nil { withMutation(keyPath: \.dictations) { loadedDictations?.append(dictation) } }
        Self.append([dictation], to: dictationsFile)
    }

    func record(_ run: ActionRun) {
        guard recording else { return }
        if loadedActions != nil { withMutation(keyPath: \.actions) { loadedActions?.append(run) } }
        Self.append([run], to: actionsFile)
    }

    /// Marks the seeding done, beside the files Reset Stats deletes, so a reset never brings the history back.
    var backfillMarker: URL { file.deletingLastPathComponent().appendingPathComponent(".dictations-backfilled") }

    /// Once ever: before Oops counted dictations, the ones still in history are the only record of them, so they seed
    /// the file as written dictations, oldest first, with their words counted and their text left behind. The marker
    /// goes down only once the rows are safely written; a failed write tries again at the next launch.
    func backfillDictations(_ entries: [DictationHistoryEntry]) {
        guard recording, !FileManager.default.fileExists(atPath: backfillMarker.path) else { return }
        // A Mac that already counts dictations has nothing to seed.
        if !FileManager.default.fileExists(atPath: dictationsFile.path) {
            let rows = entries.sorted { $0.timestampMs < $1.timestampMs }.map { entry in
                Dictation(date: Date(timeIntervalSince1970: Double(entry.timestampMs) / 1000), outcome: .written,
                          words: Words.count(in: entry.text), durationMs: entry.durationMs ?? 0, model: entry.model,
                          language: entry.language, app: entry.application)
            }
            if !rows.isEmpty {
                do {
                    try FileManager.default.createDirectory(at: dictationsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Self.lines(rows).write(to: dictationsFile, options: .atomic)
                } catch { return }
                if loadedDictations != nil { withMutation(keyPath: \.dictations) { loadedDictations = rows + (loadedDictations ?? []) } }
            }
        }
        try? FileManager.default.createDirectory(at: backfillMarker.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: backfillMarker.path, contents: nil)
    }
}
