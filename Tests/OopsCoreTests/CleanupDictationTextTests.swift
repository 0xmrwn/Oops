import XCTest
@testable import OopsCore

/// A transcript's local way to the caret: vocabulary first, then the small cleanups.
final class CleanupDictationTextTests: XCTestCase {
    func testWithNothingOnTheTranscriptComesBackByteForByte() {
        for text in ["Um, hello comma new line there", "", "a\r\nb", "Ünïcödé \u{1F600}"] {
            for language in [nil, "en", "fr", "auto"] {
                let result = DictationText.prepare(text, vocabulary: nil, cleanups: .off, language: language)
                XCTAssertEqual(Array(result.utf8), Array(text.utf8))
            }
        }
    }

    func testEachSwitchOffLeavesItsOwnCleanupUndone() {
        let text = "Um, hello comma new line there"
        let fillersOff = SmallCleanups(fillers: false, formatting: true, symbols: true)
        XCTAssertEqual(DictationText.prepare(text, vocabulary: nil, cleanups: fillersOff, language: "en"), "Um, hello,\nthere")
        let formattingOff = SmallCleanups(fillers: true, formatting: false, symbols: true)
        XCTAssertEqual(DictationText.prepare(text, vocabulary: nil, cleanups: formattingOff, language: "en"), "Hello, new line there")
        let symbolsOff = SmallCleanups(fillers: true, formatting: true, symbols: false)
        XCTAssertEqual(DictationText.prepare(text, vocabulary: nil, cleanups: symbolsOff, language: "en"), "Hello comma\nthere")
    }

    func testFillersGoOnlyInEnglishAndFrench() {
        let fillers = SmallCleanups(fillers: true)
        XCTAssertEqual(DictationText.prepare("Euh, oui", vocabulary: nil, cleanups: fillers, language: "fr"), "Oui")
        XCTAssertEqual(DictationText.prepare("Um, yes", vocabulary: nil, cleanups: fillers, language: "en-GB"), "Yes")
        for language in ["de", "pt"] {
            XCTAssertEqual(DictationText.prepare("Um, ja", vocabulary: nil, cleanups: fillers, language: language), "Um, ja")
        }
    }

    func testAutomaticReadsEnglishOrFrenchFromTheTranscriptAndOtherwiseKeepsFillers() {
        let fillers = SmallCleanups(fillers: true)
        for language: String? in [nil, "auto"] {
            XCTAssertEqual(DictationText.prepare("Um, I think we should send the report to the whole team tomorrow", vocabulary: nil,
                                                 cleanups: fillers, language: language),
                           "I think we should send the report to the whole team tomorrow")
            XCTAssertEqual(DictationText.prepare("Euh, je pense qu'on devrait envoyer le rapport à toute l'équipe demain", vocabulary: nil,
                                                 cleanups: fillers, language: language),
                           "Je pense qu'on devrait envoyer le rapport à toute l'équipe demain")
            let german = "Um, ich denke wir sollten den Bericht morgen an das ganze Team schicken"
            XCTAssertEqual(DictationText.prepare(german, vocabulary: nil, cleanups: fillers, language: language), german)
        }
        XCTAssertNil(DictationText.fillerLanguage(of: ""))
    }

    func testTheEnginesDetectedLanguageDecidesOnAutomaticAndAChosenLanguageWins() {
        let fillers = SmallCleanups(fillers: true)
        XCTAssertEqual(DictationText.prepare("Euh, oui", vocabulary: nil, cleanups: fillers, language: nil, detected: "fr"), "Oui")
        XCTAssertEqual(DictationText.prepare("Um, ja", vocabulary: nil, cleanups: fillers, language: "auto", detected: "de"), "Um, ja")
        XCTAssertEqual(DictationText.prepare("Um, yes", vocabulary: nil, cleanups: fillers, language: "en", detected: "de"), "Yes")
    }

    func testFuzzyReplacementRunsBeforeTheCleanupsSoTheirLineBreaksStay() {
        let all = SmallCleanups(fillers: true, formatting: true, symbols: true)
        let result = DictationText.prepare("open tail scale new line ghosty comma done", vocabulary: .fuzzyReplacement(["Tailscale", "Ghostty"]),
                                           cleanups: all, language: "en")
        XCTAssertEqual(result, "open Tailscale\nGhostty, done")
    }

    func testAnEnginesOwnVocabularyIsNotAppliedAgainAfterIt() {
        let text = "open tail scale"
        let bias = VocabularyBias(terms: ["Tailscale"], soundsLike: [], boost: 2.5)
        for delivery: VocabularyDelivery in [.parakeetBias(bias), .prompt("Tailscale"), .openAIKeywords(["Tailscale"])] {
            XCTAssertEqual(DictationText.prepare(text, vocabulary: delivery, cleanups: .off, language: "en"), text)
        }
    }

    func testCountsWhatTheFillersAndFuzzyReplacementChanged() {
        var counts = DictationText.Counts()
        let text = DictationText.prepare("Um, open tail scale, uh, and Tailscale again", vocabulary: .fuzzyReplacement(["Tailscale"]),
                                         cleanups: SmallCleanups(fillers: true), language: "en", counts: &counts)
        XCTAssertEqual(text, "Open Tailscale, and Tailscale again")
        XCTAssertEqual(counts, DictationText.Counts(fillersRemoved: 2, vocabularyReplacements: 1), "a word already right is no replacement")
        var none = DictationText.Counts()
        _ = DictationText.prepare("Um, ja", vocabulary: nil, cleanups: SmallCleanups(fillers: true), language: "de", counts: &none)
        XCTAssertEqual(none, DictationText.Counts())
    }
}
