import XCTest
@testable import OopsCore

final class SettingsTabTests: XCTestCase {
    func testTabsInOrder() {
        XCTAssertEqual(SettingsTab.allCases, [.general, .fix, .dictate, .actions, .show])
    }
    func testLaunchNamesOpenTheTabHoldingThatPage() {
        for name in ["try", "customize", "fix"] { XCTAssertEqual(SettingsTab.launch(name), .fix, name) }
        for name in ["about", "stats", "changelog", "debug", "apps", "Apps", "general", "nonsense"] {
            XCTAssertEqual(SettingsTab.launch(name), .general, name)
        }
        for name in ["dictate", "dictation", "history"] { XCTAssertEqual(SettingsTab.launch(name), .dictate, name) }
        XCTAssertEqual(SettingsTab.launch("actions"), .actions)
        for name in ["show", "walkthroughs"] { XCTAssertEqual(SettingsTab.launch(name), .show, name) }
        XCTAssertEqual(SettingsTab.launch(nil), .general)
    }
    func testProvidersOpensGeneralWhichHoldsIt() {
        for name in ["provider", "providers", "Providers"] { XCTAssertEqual(SettingsTab.launch(name), .general, name) }
    }
    func testTabsSlideFromTheirSideOfTheOrder() {
        XCTAssertEqual(SettingsTab.side(of: .general, shown: .fix), -1)
        XCTAssertEqual(SettingsTab.side(of: .fix, shown: .fix), 0)
        XCTAssertEqual(SettingsTab.side(of: .actions, shown: .fix), 1)
    }
}
