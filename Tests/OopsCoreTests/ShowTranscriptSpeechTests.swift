@testable import OopsCore
import XCTest

/// A speech engine's result on the walkthrough's clock: synthetic text and times, as each kind of model returns them.
final class ShowTranscriptSpeechTests: XCTestCase {
    func testWordsKeepTheirPunctuationAccentsAndPlace() {
        let text = "Déplace ça, là… puis l’été : ça va ?"
        let said = [("Déplace", 0, 300), ("ça,", 300, 500), ("là…", 500, 900), ("puis", 1_200, 1_400), ("l’été", 1_400, 1_700), (":", 1_700, 1_700),
                    ("ça", 1_700, 1_900), ("va", 1_900, 2_000), ("?", 2_000, 2_000)]
        let transcript = narration(text, words: said, startsAt: 250)
        XCTAssertEqual(transcript.timing, .words)
        XCTAssertEqual(transcript.text, text)
        XCTAssertEqual(transcript.ranges.map(\.text), said.map(\.0))
        XCTAssertEqual(transcript.ranges.map(\.startMs), said.map { $0.1 + 250 })
        XCTAssertEqual(transcript.ranges.map(\.endMs), said.map { $0.2 + 250 })
        // "ça" said twice, each at its own place.
        XCTAssertEqual([transcript.ranges[1].offset, transcript.ranges[6].offset], [8, 29])
    }

    func testRepeatedWordsAreNotConfused() {
        let transcript = narration("No, no, move that that way.", words: [("No,", 0, 100), ("no,", 200, 300), ("move", 400, 500), ("that", 500, 600),
                                                                         ("that", 700, 800), ("way.", 800, 900)])
        XCTAssertEqual(transcript.timing, .words)
        XCTAssertEqual(transcript.ranges.map(\.offset), [0, 4, 8, 13, 18, 23])
    }

    func testOffsetsCountCodePointsHoweverAccentsAreWritten() {
        // The first "é" is one code point and the second is two, and the emoji is one that takes two UTF-16 units.
        let text = "\u{E9}t\u{E9} e\u{301}te\u{301} 😀 fin"
        let transcript = narration(text, words: [("\u{E9}t\u{E9}", 0, 100), ("e\u{301}te\u{301}", 100, 200), ("😀", 200, 300), ("fin", 300, 400)])
        XCTAssertEqual(transcript.timing, .words)
        XCTAssertEqual(transcript.ranges.map(\.offset), [0, 4, 10, 12])
    }

    func testSegmentsAreUsedWhenWordsArentTimed() {
        let text = "Move this. Then that. And an unfinished"
        let transcript = narration(text, segments: [("Move this.", 0, 1_000), ("Then that.", 1_000, 2_500)])
        XCTAssertEqual(transcript.timing, .segments)
        // The text the model left out of its segments is still there, untimed.
        XCTAssertEqual(transcript.text, text)
        XCTAssertEqual(transcript.ranges.map(\.offset), [0, 11])
    }

    func testWordsThatArentTheTextGiveWayToSegments() {
        let text = "Move this there."
        let segments = [("Move this there.", 0, 1_000)]
        for words in [[("Move", 0, 100), ("these", 100, 200), ("there.", 200, 300)], [("Move", 0, 100), ("there.", 200, 300)],
                      [("Move", 0, 100), ("this", 100, 200)],
                      [("Move", 0, 100), ("this", 100, 200), ("there.", 200, 300), ("there.", 300, 400)]] {
            let transcript = narration(text, words: words, segments: segments)
            XCTAssertEqual(transcript.timing, .segments, "\(words)")
            XCTAssertEqual(transcript.text, text)
        }
    }

    func testASegmentAfterUntimedTextIsAWholePieceOfIt() {
        let transcript = narration("Bend. The end.", segments: [("end.", 500, 900)])
        XCTAssertEqual(transcript.ranges.map(\.offset), [10])
        XCTAssertEqual(narration("Bend.", segments: [("end.", 500, 900)]), ShowTranscript(untimed: "Bend."))
        // Segments that follow each other need no space between them.
        XCTAssertEqual(narration("これを動かす。次はあれ。", segments: [("これを動かす。", 0, 900), ("次はあれ。", 900, 1_500)]).ranges.map(\.offset), [0, 7])
    }

    func testATimePastTheAudioIsItsEnd() {
        let transcript = narration("Move this", words: [("Move", 2_800, 2_990), ("this", 2_990, 3_400)], startsAt: 100)
        XCTAssertEqual(transcript.ranges.map(\.startMs), [2_900, 3_090])
        XCTAssertEqual(transcript.ranges.map(\.endMs), [3_090, 3_100])
    }

    func testTheTextIsWholeWhenNoTimeFits() {
        let text = "Move this there."
        for heard in [SpeechTranscription(text: text), SpeechTranscription(text: text, words: spans([("Mauve", 0, 100)]), segments: spans([("Something else.", 0, 100)]))] {
            XCTAssertEqual(narration(heard), ShowTranscript(untimed: text))
        }
        // The last segment missing its words says nothing about the first, but nothing is guessed.
        XCTAssertEqual(narration(text, segments: [("Move this", 0, 100), ("Move this", 100, 200)]), ShowTranscript(untimed: text))
    }

    func testNothingSaidIsAnEmptyUntimedText() {
        XCTAssertEqual(narration(""), ShowTranscript(untimed: ""))
        // Times without any audio to place them on.
        let heard = SpeechTranscription(text: "Hi", words: spans([("Hi", 0, 100)]))
        XCTAssertEqual(ShowTranscript(heard, audio: ShowNarrationAudio(), clock: ShowClock(origin: .show(0)), durationMs: 1_000), ShowTranscript(untimed: "Hi"))
    }

    func testWordsOutsideTheWalkthroughLoseOnlyTheirTime() {
        // The microphone was on 500 ms before the start and 500 ms after the end.
        let text = "Before across start end after"
        let transcript = narration(text, words: [("Before", 0, 400), ("across", 400, 700), ("start", 800, 1_000), ("end", 2_300, 2_700), ("after", 2_800, 3_000)],
                                   startsAt: -500, durationMs: 2_000)
        XCTAssertEqual(transcript.text, text)
        XCTAssertEqual(transcript.timing, .words)
        XCTAssertEqual(transcript.ranges.map(\.text), ["across", "start", "end"])
        XCTAssertEqual(transcript.ranges.map(\.startMs), [0, 300, 1_800])
        XCTAssertEqual(transcript.ranges.map(\.endMs), [200, 500, 2_000])
    }

    func testWordsOnBothSidesOfLostAudioKeepTheirTimes() throws {
        var audio = ShowNarrationAudio()
        audio.append(voice(1_000), capturedThrough: .show(1_000))
        audio.append(voice(1_000), capturedThrough: .show(62_000))
        // The model's times, late as measured: the word after the loss starts with the audio that follows it.
        let heard = SpeechTranscription(text: "Before after.", words: spans([("Before", 520, 995), ("after.", 11_520, 11_795)]))
        let lag = try XCTUnwrap(SpeechWordLag.of(SpeechModelCatalog.model(id: "parakeet_unified_en")))
        let transcript = ShowTranscript(heard.corrected(for: lag), audio: audio, clock: ShowClock(origin: .show(0)), durationMs: 70_000)
        XCTAssertEqual(transcript.ranges.map(\.startMs), [0, 61_000])
        XCTAssertEqual(transcript.ranges.map(\.endMs), [800, 61_600])
    }

    func testAudioPutBackEarlierKeepsTheOrder() {
        var audio = ShowNarrationAudio()
        audio.append(voice(1_000), capturedThrough: .show(1_000))
        // The next block starts 60 ms before the last one ended.
        audio.append(voice(1_000), capturedThrough: .show(1_940))
        let heard = SpeechTranscription(text: "one two", words: spans([("one", 990, 1_000), ("two", 1_000, 1_200)]))
        let transcript = ShowTranscript(heard, audio: audio, clock: ShowClock(origin: .show(0)), durationMs: 3_000)
        XCTAssertEqual(transcript.timing, .words)
        XCTAssertEqual(transcript.ranges.map(\.startMs), [990, 990])
        XCTAssertEqual(transcript.ranges.map(\.endMs), [990, 1_140])
    }

    /// `text` heard in one take of audio that starts `startsAt` ms into the walkthrough.
    private func narration(_ text: String, words: [(String, Int, Int)] = [], segments: [(String, Int, Int)] = [], startsAt: Int = 0,
                           durationMs: Int = 10_000) -> ShowTranscript {
        narration(SpeechTranscription(text: text, words: spans(words), segments: spans(segments)), startsAt: startsAt, durationMs: durationMs)
    }

    private func narration(_ heard: SpeechTranscription, startsAt: Int = 0, durationMs: Int = 10_000) -> ShowTranscript {
        var audio = ShowNarrationAudio()
        audio.append(voice(3_000), capturedThrough: .show(startsAt + 3_000))
        return ShowTranscript(heard, audio: audio, clock: ShowClock(origin: .show(0)), durationMs: durationMs)
    }

    private func voice(_ milliseconds: Int) -> [Float] { [Float](repeating: 0.5, count: milliseconds * 16) }
}
