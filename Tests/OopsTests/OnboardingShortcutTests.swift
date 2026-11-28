import Carbon
@testable import Oops
import XCTest

/// The shortcuts first run suggests for the features that have no default.
@MainActor final class OnboardingShortcutTests: XCTestCase {
    private let keys: [String: UInt32] = ["x": 7, "a": 0]
    private func code(_ letter: String) -> UInt32? { keys[letter] }

    func testDictateAndActionsAreSuggestedTheirNeighboursOfFixText() {
        let control = UInt32(controlKey | cmdKey)
        XCTAssertEqual(ShortcutStep.suggestion(.dictate, keyCode: code, taken: { _ in false }), Shortcut(keyCode: 7, modifiers: control))
        XCTAssertEqual(ShortcutStep.suggestion(.actions, keyCode: code, taken: { _ in false }), Shortcut(keyCode: 0, modifiers: control))
    }

    func testFixHasItsDefaultAndCleanUpNoSuggestion() {
        XCTAssertNil(ShortcutStep.suggestion(.correct, keyCode: code, taken: { _ in false }))
        XCTAssertNil(ShortcutStep.suggestion(.dictateAndCleanUp, keyCode: code, taken: { _ in false }))
    }

    func testAChordAnotherActionHasOrALayoutWithoutTheLetterSuggestsNothing() {
        XCTAssertNil(ShortcutStep.suggestion(.actions, keyCode: code, taken: { _ in true }))
        XCTAssertNil(ShortcutStep.suggestion(.actions, keyCode: { _ in nil }, taken: { _ in false }))
    }
}
