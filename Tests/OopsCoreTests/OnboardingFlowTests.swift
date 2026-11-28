import OopsCore
import XCTest

/// Which steps first run shows for each choice of features.
final class OnboardingFlowTests: XCTestCase {
    func testFixBringsTheProviderStep() {
        XCTAssertEqual(OnboardingStep.setup(for: [.fix]), [.features, .provider, .shortcut, .accessibility, .tryIt, .home])
        XCTAssertEqual(OnboardingStep.setup(for: [.fix, .dictate]), [.features, .provider, .shortcut, .accessibility, .tryIt, .home])
    }

    func testDictateAloneNeedsNoProvider() {
        XCTAssertEqual(OnboardingStep.setup(for: [.dictate]), [.features, .shortcut, .accessibility, .tryIt, .home])
    }

    func testActionsBringTheProviderStepTheirStartersRunOn() {
        XCTAssertEqual(OnboardingStep.setup(for: [.actions]), [.features, .provider, .shortcut, .accessibility, .tryIt, .home])
        XCTAssertEqual(OnboardingStep.setup(for: [.dictate, .actions]), [.features, .provider, .shortcut, .accessibility, .tryIt, .home])
        XCTAssertEqual(OnboardingStep.setup(for: [.fix, .dictate, .actions]), [.features, .provider, .shortcut, .accessibility, .tryIt, .home])
    }

    func testDictatesTryNeedsItsShortcutSaved() {
        XCTAssertEqual(OnboardingStep.tries(for: [.fix, .dictate], dictateShortcut: true, actionsShortcut: false), [.fix, .dictate])
        XCTAssertEqual(OnboardingStep.tries(for: [.fix, .dictate], dictateShortcut: false, actionsShortcut: false), [.fix])
        XCTAssertEqual(OnboardingStep.tries(for: [.dictate], dictateShortcut: true, actionsShortcut: false), [.dictate])
        XCTAssertEqual(OnboardingStep.tries(for: [.dictate], dictateShortcut: false, actionsShortcut: false), [])
        XCTAssertEqual(OnboardingStep.tries(for: [.fix], dictateShortcut: true, actionsShortcut: true), [.fix])
    }

    func testTheWheelsTryComesLastAndNeedsItsShortcutSaved() {
        XCTAssertEqual(OnboardingStep.tries(for: [.fix, .dictate, .actions], dictateShortcut: true, actionsShortcut: true), [.fix, .dictate, .actions])
        XCTAssertEqual(OnboardingStep.tries(for: [.fix, .actions], dictateShortcut: false, actionsShortcut: true), [.fix, .actions])
        XCTAssertEqual(OnboardingStep.tries(for: [.actions], dictateShortcut: false, actionsShortcut: true), [.actions])
        // Skipped at the Shortcut step, Actions stays off and its beat is passed over.
        XCTAssertEqual(OnboardingStep.tries(for: [.fix, .dictate, .actions], dictateShortcut: true, actionsShortcut: false), [.fix, .dictate])
        XCTAssertEqual(OnboardingStep.tries(for: [.actions], dictateShortcut: true, actionsShortcut: false), [])
        XCTAssertEqual(OnboardingStep.tryIt.next(in: OnboardingStep.setup(for: [.actions]), tries: []), .home)
    }

    func testTryItWithNothingToTryIsPassedOver() {
        let alone = OnboardingStep.setup(for: [.dictate])
        XCTAssertEqual(OnboardingStep.accessibility.next(in: alone, tries: [.dictate]), .tryIt)
        XCTAssertEqual(OnboardingStep.accessibility.next(in: alone, tries: []), .home)
        XCTAssertEqual(OnboardingStep.tryIt.next(in: alone, tries: []), .home)
        // The run a new-feature card opens ends after its Shortcut step.
        XCTAssertNil(OnboardingStep.shortcut.next(in: [.shortcut, .tryIt], tries: []))
        XCTAssertEqual(OnboardingStep.shortcut.next(in: [.shortcut, .tryIt], tries: [.dictate]), .tryIt)
        XCTAssertNil(OnboardingStep.home.next(in: alone, tries: [.dictate]))
    }

    func testAnUnfinishedRunResumesAtASavedStep() {
        XCTAssertEqual(OnboardingStep(rawValue: "features"), .features)
        XCTAssertEqual(OnboardingStep(rawValue: "tryIt"), .tryIt)
    }
}
