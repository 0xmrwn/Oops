import CTranscribe
import Foundation
import OopsCore

/// The times of the session's last run. A run asks for the finest its model has (the library's default), so reading
/// them costs no second run and changes nothing about the text.
extension TranscribeModel {
    func runTimed(_ samples: [Float], language: String?, vocabulary: VocabularyDelivery?) throws(SpeechEngineError) -> SpeechTranscription {
        let text = try run(samples, language: language, vocabulary: vocabulary)
        // An empty recording never reached the session, which still holds the run before it.
        guard !samples.isEmpty else { return SpeechTranscription(text: text) }
        let level = TimingLevel(transcribe_returned_timestamp_kind(session))
        return SpeechTranscription(text: text, words: level == .words ? words() : [], segments: level == .none ? [] : segments())
    }

    /// The rows' text belongs to the session until its next run: each is copied here.
    private func words() -> [SpeechSpan] {
        (0 ..< transcribe_n_words(session)).compactMap { index in
            var row = transcribe_word()
            transcribe_word_init(&row)
            guard transcribe_get_word(session, index, &row) == TRANSCRIBE_OK, let text = row.text else { return nil }
            return SpeechSpan(text: String(cString: text), startMs: Int(row.t0_ms), endMs: Int(row.t1_ms))
        }
    }

    private func segments() -> [SpeechSpan] {
        (0 ..< transcribe_n_segments(session)).compactMap { index in
            var row = transcribe_segment()
            transcribe_segment_init(&row)
            guard transcribe_get_segment(session, index, &row) == TRANSCRIBE_OK, let text = row.text else { return nil }
            return SpeechSpan(text: String(cString: text), startMs: Int(row.t0_ms), endMs: Int(row.t1_ms))
        }
    }
}

/// Which rows of a run carry real times. A model without any still returns a segment, timed 0 or the length of the
/// clip, so the kind the run reports decides, never the rows.
enum TimingLevel: Equatable {
    case none, segments, words

    init(_ kind: transcribe_timestamp_kind) {
        switch kind {
        case TRANSCRIBE_TIMESTAMPS_WORD, TRANSCRIBE_TIMESTAMPS_TOKEN: self = .words
        case TRANSCRIBE_TIMESTAMPS_SEGMENT: self = .segments
        default: self = .none
        }
    }
}
