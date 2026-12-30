import Foundation
@testable import OopsCore
import Testing

/// What a list says is left of a walkthrough, which has to be what the cleanups do.
struct ShowExpiryTests {
    private typealias Fixture = ShowStoreFixture

    private func date(hours: Int) -> Date { Date(timeIntervalSince1970: Double(Fixture.start + hours * Fixture.hour) / 1_000) }

    @Test func `the video is promised until it goes, then the rest until that goes`() throws {
        try Fixture.run { fixture in
            try fixture.add("a")
            func left() throws -> ShowExpiry? { try fixture.store.sessions().first?.expiry(fixture.store.retention, now: fixture.now.value) }
            #expect(try left() == .video(until: date(hours: 24)))
            fixture.now.value += 24 * Fixture.hour
            #expect(try left() == .package(until: date(hours: 7 * 24)), "past its time, before a cleanup comes")
            try fixture.store.cleanUp()
            #expect(try left() == .package(until: date(hours: 7 * 24)))
            try fixture.store.keep("a")
            #expect(try left() == .kept && fixture.store.sessions()[0].hasVideo == false)
            try fixture.store.unkeep("a")
            fixture.now.value += 6 * 24 * Fixture.hour
            #expect(try left() == .due)
            try fixture.store.cleanUp()
            #expect(try left() == nil)
        }
    }

    @Test func `a video someone took out is not promised`() throws {
        try Fixture.run { fixture in
            let folder = try fixture.add("a")
            try FileManager.default.removeItem(at: folder.appending(path: "recording.mp4"))
            let stored = try #require(try fixture.store.sessions().first)
            #expect(!stored.hasVideo && stored.expiry(fixture.store.retention, now: fixture.now.value) == .package(until: date(hours: 7 * 24)))
        }
    }

    @Test func `one dated in the future is promised only what a cleanup leaves it`() throws {
        try Fixture.run { fixture in
            try fixture.add("a", hours: 24 * 400)
            func left() throws -> ShowExpiry? { try fixture.store.sessions().first?.expiry(fixture.store.retention, now: fixture.now.value) }
            // The folder was really made today, long after this clock's now, so its age counts from the first cleanup.
            try fixture.store.cleanUp()
            #expect(try left() == .video(until: date(hours: 24)))
            fixture.now.value += 25 * Fixture.hour
            try fixture.store.cleanUp()
            #expect(try left() == .package(until: date(hours: 7 * 24)) && fixture.store.sessions()[0].hasVideo == false)
        }
    }

    @Test func `a video never outlives its walkthrough`() {
        var retention = ShowRetention()
        #expect((retention.mediaDays, retention.packageDays, retention.gigabytes) == (1, 7, 2))
        #expect(ShowRetention(mediaDays: nil, packageDays: nil, gigabytes: nil) == ShowRetention())
        #expect(ShowRetention(mediaDays: 0, packageDays: 12, gigabytes: -4) == ShowRetention(), "nothing a menu offers")
        retention.packageDays = 1
        retention.mediaDays = 3
        #expect((retention.mediaDays, retention.packageDays) == (3, 7))
        retention.packageDays = 1
        #expect((retention.mediaDays, retention.packageDays) == (1, 1))
        #expect(ShowRetention(mediaDays: 7, packageDays: 1, gigabytes: 5).mediaDays == 1)
    }
}
