import Foundation
import OopsCore

extension DictationSession {
    /// What was said in a walkthrough, through the one engine the app has. It keeps `loadedModel` true for the next
    /// dictation, and nothing else of a dictation happens: no cleanup, history, stats or debug record. Show holds the
    /// capsule meanwhile, so none can start.
    func narration(_ samples: [Float], model: URL, language: String?, vocabulary: VocabularyDelivery?) async throws -> SpeechTranscription? {
        guard let engine else { return nil }
        if loadedModel != model {
            loadedModel = model
            loading = Task.detached(priority: .userInitiated) { try await engine.load(model: model) }
        }
        do {
            // A load or warm-up that failed gets one more try, now that a recording needs it.
            do { try await loading?.value } catch { try await engine.load(model: model) }
            return try await engine.transcribeTimed(samples, language: language, vocabulary: CleanupPlan(vocabulary: vocabulary).engineVocabulary)
        } catch {
            loadedModel = nil; loading = nil
            throw error
        }
    }
}
