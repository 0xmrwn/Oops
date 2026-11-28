import OopsCore
import XCTest

/// Who gets the new-feature card, and how many times.
final class FeatureAnnouncementTests: XCTestCase {
    func testSomeoneWhoUpdatedHearsAboutDictateOnce() {
        XCTAssertEqual(FeatureAnnouncement.pending(offered: [.fix, .dictate], on: [.fix], announced: []), .dictate)
        XCTAssertNil(FeatureAnnouncement.pending(offered: [.fix, .dictate], on: [.fix], announced: [.dictate]), "Later was pressed, or first run offered it")
    }

    func testAFeatureAlreadyOnIsNotNews() {
        XCTAssertNil(FeatureAnnouncement.pending(offered: [.fix, .dictate], on: [.fix, .dictate], announced: []))
    }

    func testFixIsNeverAnnouncedAndABuildWithoutDictateSaysNothing() {
        XCTAssertNil(FeatureAnnouncement.pending(offered: [.fix, .dictate], on: [], announced: [.dictate]))
        XCTAssertNil(FeatureAnnouncement.pending(offered: [.fix], on: [], announced: []))
    }

    func testSomeoneWhoUpdatedHearsAboutActionsOnceAfterDictate() {
        let offered: [OnboardingFeature] = [.fix, .dictate, .actions]
        XCTAssertEqual(FeatureAnnouncement.pending(offered: offered, on: [.fix, .dictate], announced: [.dictate]), .actions)
        XCTAssertEqual(FeatureAnnouncement.pending(offered: offered, on: [.fix], announced: []), .dictate, "Dictate's card first")
        XCTAssertEqual(FeatureAnnouncement.pending(offered: offered, on: [.fix], announced: [.dictate]), .actions, "then Actions', on a later launch")
        XCTAssertNil(FeatureAnnouncement.pending(offered: offered, on: [.fix], announced: [.dictate, .actions]), "Later was pressed, or first run offered it")
    }

    func testAnActionsShortcutAlreadySetIsNotNews() {
        XCTAssertNil(FeatureAnnouncement.pending(offered: [.fix, .dictate, .actions], on: [.fix, .dictate, .actions], announced: [.dictate]))
        XCTAssertNil(FeatureAnnouncement.pending(offered: [.fix, .dictate, .actions], on: [.actions], announced: [.dictate]))
    }

    func testABuildThatDoesNotOfferActionsSaysNothingOfThem() {
        XCTAssertNil(FeatureAnnouncement.pending(offered: [.fix, .dictate], on: [.fix], announced: [.dictate]))
    }
}
