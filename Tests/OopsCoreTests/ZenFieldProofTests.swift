import Foundation
import XCTest
@testable import OopsCore

final class ZenFieldProofTests: XCTestCase {
    func testMatchesBrowserVectorAndCannotBeReplayed() async throws {
        let issued = ContinuousClock.now
        let gate = try XCTUnwrap(ZenFieldProof(challenge: Data(repeating: 17, count: 32), issuedAt: issued))
        let accepted = await accept(gate, now: issued)
        let replayed = await accept(gate, now: issued)
        XCTAssertTrue(accepted)
        XCTAssertFalse(replayed)
    }

    func testRefusesChangedTextSelectionPageAndExpiredGrant() async throws {
        let issued = ContinuousClock.now
        let attempts = [
            ("https://example.test/draft", "different", NSRange(location: 2, length: 2), issued),
            ("https://example.test/draft", "é good 🐈", NSRange(location: 2, length: 0), issued),
            ("https://example.test/other", "é good 🐈", NSRange(location: 2, length: 2), issued),
            ("https://example.test/draft", "é good 🐈", NSRange(location: 2, length: 2), issued + .seconds(2)),
        ]
        for (page, value, selection, now) in attempts {
            let gate = try XCTUnwrap(ZenFieldProof(challenge: Data(repeating: 17, count: 32), issuedAt: issued))
            let accepted = await accept(gate, page: page, value: value, selection: selection, now: now)
            let retried = await accept(gate, now: issued)
            XCTAssertFalse(accepted)
            XCTAssertFalse(retried)
        }
    }

    private func accept(_ gate: ZenFieldProof, page: String = "https://example.test/draft", value: String = "é good 🐈",
                        selection: NSRange = NSRange(location: 2, length: 2), now: ContinuousClock.Instant) async -> Bool {
        let digest = Data([0x9b, 0x8a, 0xe0, 0x85, 0x86, 0xe3, 0xad, 0x4b, 0x2e, 0x8f, 0xcc, 0x92, 0x70, 0x61, 0xb3, 0x30,
                           0x4d, 0xee, 0x57, 0xc2, 0xab, 0x4f, 0x53, 0x71, 0xc5, 0x39, 0x2b, 0xd3, 0x2c, 0xb2, 0xaf, 0x3f])
        return await gate.consume(proof: digest, page: page, value: value, selection: selection, now: now)
    }
}
