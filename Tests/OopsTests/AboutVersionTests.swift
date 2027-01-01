@testable import Oops
import Testing

@MainActor struct AboutVersionTests {
    @Test func `only an internal build shows its number`() {
        #expect(AboutPage.label(version: "0.4.1", build: "10") == "0.4.1")
        #expect(AboutPage.label(version: "0.4.1", build: "9.22") == "0.4.1 (9.22)")
        #expect(AboutPage.label(version: nil, build: nil) == "—")
    }
}
