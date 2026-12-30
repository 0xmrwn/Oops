@testable import Oops
import OopsCore
import XCTest

/// A walkthrough's voice through Dictate's engine: the same model is loaded once for both, and nothing is dictated.
@MainActor final class DictationNarrationTests: XCTestCase {
    func testItLoadsTheModelOnceAndWritesNothing() async throws {
        let run = try DictationSessionRun(self, mode: .holdOnly), engine = try XCTUnwrap(run.engine)
        let model = try XCTUnwrap(DictationSession.modelURL(run.model)), prompt = VocabularyDelivery.prompt("Oops")
        for _ in 1 ... 2 {
            let heard = try await run.session.narration([0.1], model: model, language: "fr", vocabulary: prompt)
            XCTAssertEqual(heard, SpeechTranscription(text: "Hello"))
        }
        // What fuzzy replacement would change afterwards never reaches the engine.
        _ = try await run.session.narration([0.1], model: model, language: nil, vocabulary: .fuzzyReplacement(["Oops"]))
        run.session.warmUp()
        let loads = await engine.loads, languages = await engine.languages, vocabularies = await engine.vocabularies
        XCTAssertEqual(loads, [model])
        XCTAssertEqual(languages, ["fr", "fr", nil])
        XCTAssertEqual(vocabularies, [prompt, prompt, nil])
        XCTAssertEqual(run.inserts.texts, [])
        XCTAssertEqual(run.drop.states, [])
    }

    func testAFailureIsThrownAndTheNextOneLoadsAgain() async throws {
        let run = try DictationSessionRun(self, mode: .holdOnly), engine = try XCTUnwrap(run.engine)
        let model = try XCTUnwrap(DictationSession.modelURL(run.model))
        await engine.fail(with: .transcriptionFailed("test"))
        do {
            _ = try await run.session.narration([0.1], model: model, language: nil, vocabulary: nil)
            XCTFail("it should have thrown")
        } catch { XCTAssertEqual(error as? SpeechEngineError, .transcriptionFailed("test")) }
        XCTAssertNil(run.session.loadedModel)
    }

    func testWithoutAnEngineThereAreNoWords() async throws {
        let run = try DictationSessionRun(self, mode: .holdOnly, engine: nil)
        let heard = try await run.session.narration([0.1], model: URL(filePath: "/dev/null"), language: nil, vocabulary: nil)
        XCTAssertNil(heard)
    }
}
