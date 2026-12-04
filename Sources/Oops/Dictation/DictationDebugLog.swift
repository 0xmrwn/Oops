import AppKit
import OopsCore

/// Settings → General → Debug tools → Dictation log: every dictation's audio, as the speech model heard it, with its
/// transcripts, to fine-tune a transcriber. Off unless turned on, apart from Fix's debug log; kept on this Mac only,
/// beside that log (`DebugLogDirectory` moves both for end-to-end runs).
@MainActor enum DictationDebugLog {
    nonisolated static let key = "DictationDebugLog"
    static let store = DebugFlags.debugLogDirectory.map { DictationDebugStore(directory: $0) } ?? DictationDebugStore()
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: key) }
    /// The last dictation recorded as written, which a later "Clean up with AI" replaces.
    private static var lastWritten: UUID?

    /// Keeps `record` and its audio, naming the app in front, as history does.
    static func record(_ record: DictationDebugRecord, audio: [Float]) {
        guard isEnabled else { return }
        var record = record
        if let app = NSWorkspace.shared.frontmostApplication {
            let version = app.bundleURL.flatMap { Bundle(url: $0)?.infoDictionary?["CFBundleShortVersionString"] as? String }
            record.app = .init(bundleID: app.bundleIdentifier, name: app.localizedName ?? app.bundleIdentifier.map(AppScope.name) ?? "",
                               version: version)
        }
        lastWritten = record.outcome == .written ? record.id : nil
        store.append(record, audio: audio, sampleRate: DictationCapture.sampleRate)
    }

    /// "Clean up with AI" replaced the last dictation's text: a line pointing back at its record.
    static func recordCleanup(_ text: String) {
        guard isEnabled, let lastWritten else { return }
        store.append(DictationDebugCleanup(dictation: lastWritten, text: text))
    }
}
