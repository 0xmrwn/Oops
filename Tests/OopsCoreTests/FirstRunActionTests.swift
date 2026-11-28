import OopsCore
import XCTest

/// Which action first run's wheel beat asks for when the starters have changed.
final class FirstRunActionTests: XCTestCase {
    private var starters: ActionLibrary { .starters }
    private var shorten: Action { starters.actions.first { $0.name == "Shorten" }! }

    func testTheStartersOfferShortenOnDown() {
        XCTAssertEqual(starters.firstRunAction?.name, "Shorten")
        XCTAssertEqual(starters.firstRunAction?.place, .down)
    }

    func testShortenMovedOrRenamedIsStillFound() {
        var library = starters
        library.move(shorten.id, to: .left)
        XCTAssertEqual(library.firstRunAction?.place, .left)
        var renamed = shorten
        renamed.name = "Trim"
        library.update(renamed)
        XCTAssertEqual(library.firstRunAction?.name, "Trim")
    }

    func testWithoutShortenTheActionOnDownElseTheFirstOnAnArrow() {
        var library = starters
        library.remove(shorten.id)
        XCTAssertEqual(library.firstRunAction?.name, "Sharpen prompt", "nothing on ↓: the first on an arrow")
        let tone = library.actions.first { $0.name == "Tone" }!
        library.move(tone.id, to: .down)
        XCTAssertEqual(library.firstRunAction?.name, "Tone")
    }

    func testAnAgentOrADiagonalIsNeverAsked() {
        var agent = shorten
        agent.runsWith.kind = .agent
        let diagonal = Action(symbol: "star", name: "Polish", instruction: "Polish it.", place: .downRight)
        XCTAssertNil(ActionLibrary(actions: [agent, diagonal]).firstRunAction)
        XCTAssertNil(ActionLibrary().firstRunAction)
    }
}
