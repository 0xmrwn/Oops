import Foundation
@testable import OopsCore
import Testing

/// What a cleanup removes, when, and in what order. The cases of Hex's own tests (`crates/capture/src/retention.rs` at
/// c9dc162) are here under what they are called there, with this store's times.
struct ShowCleanUpTests {
    private typealias Fixture = ShowStoreFixture

    @Test func `old media and older bundles are planned for the trash`() throws {
        try Fixture.run { fixture in
            for (id, hours) in [("ancient", 0), ("old", 7 * 24 - 25), ("fresh", 7 * 24 - 1)] { try fixture.add(id, hours: hours) }
            fixture.now.value += 7 * Fixture.day
            let before = try fixture.bytesOnDisk(), cleanup = try fixture.store.cleanUp()
            #expect(cleanup.removed == ["ancient"] && cleanup.expired == ["old"] && cleanup.failures == 0)
            #expect(try fixture.ids() == ["fresh", "old"])
            #expect(!fixture.exists("old/recording.mp4") && !fixture.exists("old/audio.wav.partial") && fixture.exists("old/frames/mark-1.jpg"))
            #expect(try fixture.isTruthful("old") && fixture.isTruthful("fresh") && fixture.exists("fresh/recording.mp4"))
            // Two videos with their raw audio, and the images of one of them. The rewritten files differ by a few bytes.
            let freed = try before - fixture.bytesOnDisk()
            #expect(cleanup.reclaimedBytes > 2 * (Fixture.videoBytes + Fixture.audioBytes) && abs(cleanup.reclaimedBytes - freed) < 200)
            #expect(try fixture.store.cleanUp() == ShowCleanup(), "nothing is left to do")

            var forever = fixture.store.retention
            forever.mediaMs = .max; forever.packageMs = .max; forever.maxBytes = .max
            fixture.store.retention = forever
            fixture.now.value += 10_000 * Fixture.day
            #expect(try fixture.store.cleanUp() == ShowCleanup())
        }
    }

    @Test func `each limit falls due at its millisecond`() throws {
        try Fixture.run { fixture in
            try fixture.add("one")
            fixture.now.value = Fixture.start - 1_000 * Fixture.day
            #expect(try fixture.store.cleanUp() == ShowCleanup(), "the clock was set back")
            fixture.now.value = Fixture.start + Fixture.day - 1
            #expect(try fixture.store.cleanUp() == ShowCleanup())
            fixture.now.value += 1
            #expect(try fixture.store.cleanUp().expired == ["one"])
            // The narration, the frames and where the video started are still there to read.
            let session = try #require(try fixture.store.sessions().first?.session)
            #expect(session.transcript?.text == ShowFixtures.narration && session.frames.count == 3)
            #expect(session.artifacts.last == ShowArtifact(kind: .recording, status: .expired, startsAtMs: 120))
            fixture.now.value = Fixture.start + 7 * Fixture.day - 1
            #expect(try fixture.store.cleanUp() == ShowCleanup())
            fixture.now.value += 1
            #expect(try fixture.store.cleanUp().removed == ["one"])
            #expect(try fixture.bytesOnDisk() == 0)
        }
    }

    @Test func `pinned syncing and busy bundles are left alone`() throws {
        try Fixture.run { fixture in
            for id in ["pinned", "busy"] { try fixture.add(id) }
            try fixture.store.keep("pinned")
            let claim = try fixture.store.claim("busy")
            let draft = try fixture.store.begin(id: "recording")
            try Data(count: 500).write(to: draft.folder.appending(path: "recording.mp4"))
            fixture.now.value += 4_000 * Fixture.day
            let cleanup = try fixture.relaunched().cleanUp()
            #expect(cleanup.removed.isEmpty && cleanup.expired.isEmpty && cleanup.reclaimedBytes == 0 && cleanup.failures == 0)
            #expect(try fixture.isTruthful("pinned") && fixture.isTruthful("busy") && fixture.exists(".staging/recording/recording.mp4"))
            claim.release()
            #expect(try fixture.store.cleanUp().removed == ["busy"])
            withExtendedLifetime(draft) {}
        }
    }

    @Test func `retention never claims a legacy partial or future package`() throws {
        try Fixture.run { fixture in
            let fm = FileManager.default
            try fixture.add("own")
            // A folder and a file that aren't walkthroughs, and a link to one that is elsewhere.
            try fm.createDirectory(at: fixture.root.appending(path: "photos"), withIntermediateDirectories: false)
            try Data("mine".utf8).write(to: fixture.root.appending(path: "photos/movie.mp4"))
            try Data("mine".utf8).write(to: fixture.root.appending(path: "notes.txt"))
            try fm.createSymbolicLink(at: fixture.root.appending(path: "link"), withDestinationURL: fixture.outside)
            // One from a later version, and one that is damaged. Neither says when it was recorded, so its folder's date does.
            for (id, content) in [("future", #"{"version": 9}"#), ("damaged", "{"), ("empty", "")] {
                try Data(content.utf8).write(to: fixture.add(id).appending(path: "timeline.json"))
                try fixture.setModified(id, hours: 0)
            }
            let linked = try fixture.add("linked").appending(path: "timeline.json")
            try fm.removeItem(at: linked)
            try fm.createSymbolicLink(at: linked, withDestinationURL: fixture.outside.appending(path: "recording.mp4"))
            try fixture.setModified("linked", hours: 0)
            #expect(try fixture.ids() == ["own"])
            fixture.now.value += 2 * Fixture.day
            #expect(try fixture.store.cleanUp().expired == ["own"])
            #expect(fixture.exists("future/recording.mp4") && fixture.exists("damaged/recording.mp4"), "whole or not at all")
            fixture.now.value += 5 * Fixture.day
            let cleanup = try fixture.store.cleanUp()
            #expect(cleanup.removed.sorted() == ["damaged", "empty", "future", "linked", "own"] && cleanup.failures == 0)
            #expect(fixture.exists("photos/movie.mp4") && fixture.exists("notes.txt") && fixture.exists("link"))
        }
    }

    @Test func `the limit takes videos first and then the oldest walkthroughs`() throws {
        try Fixture.run { fixture in
            for (hours, id) in ["a", "b", "c", "d"].enumerated() { try fixture.add(id, hours: hours) }
            fixture.now.value += 4 * Fixture.hour
            try fixture.store.keep("a")
            let whole = try #require(try fixture.store.sessions().last?.bytes), media = Fixture.videoBytes + Fixture.audioBytes
            // Kept walkthroughs don't count: b, c and d are over by one byte, so b's video goes.
            fixture.store.retention.maxBytes = 3 * whole - 1
            var cleanup = try fixture.store.cleanUp()
            #expect(cleanup.expired == ["b"] && cleanup.removed.isEmpty && cleanup.overLimitBytes == 0)
            #expect(cleanup.reclaimedBytes == media)
            // Not even c without its video leaves enough room.
            fixture.store.retention.maxBytes = whole
            cleanup = try fixture.store.cleanUp()
            #expect(cleanup.expired == ["c"] && cleanup.removed == ["b", "c"] && cleanup.overLimitBytes == 0)
            // The latest stays, whatever the limit, and so does the kept one.
            fixture.store.retention.maxBytes = 0
            cleanup = try fixture.store.cleanUp()
            #expect(cleanup.removed.isEmpty && cleanup.expired.isEmpty && cleanup.overLimitBytes == whole)
            #expect(try fixture.ids() == ["d", "a"] && fixture.isTruthful("a") && fixture.isTruthful("d") && fixture.exists("d/recording.mp4"))
        }
    }

    @Test func `a walkthrough in use isn't replaced by a newer one`() throws {
        try Fixture.run { fixture in
            for (hours, id) in ["a", "b", "c"].enumerated() { try fixture.add(id, hours: hours) }
            fixture.now.value += 4 * Fixture.hour
            let whole = try fixture.bytesOnDisk() / 3, claim = try fixture.store.claim("a")
            fixture.store.retention.maxBytes = 2 * whole
            var cleanup = try fixture.store.cleanUp()
            #expect(cleanup.expired.isEmpty && cleanup.removed.isEmpty && cleanup.overLimitBytes >= whole - 2)
            #expect(fixture.exists("b/recording.mp4"))
            // Nor once its video is due, which is found out earlier.
            fixture.now.value = Fixture.start + Fixture.day
            cleanup = try fixture.store.cleanUp()
            #expect(cleanup == ShowCleanup(overLimitBytes: cleanup.overLimitBytes) && fixture.exists("b/recording.mp4"))
            claim.release()
            cleanup = try fixture.store.cleanUp()
            // Its video isn't quite enough, and the next video goes before any whole walkthrough.
            #expect(cleanup.expired == ["a", "b"] && cleanup.removed.isEmpty)
            #expect(cleanup.overLimitBytes == 0)
        }
    }

    @Test func `room is made for a recording, and what can't be is said`() throws {
        try Fixture.run { fixture in
            #expect(try fixture.store.cleanUp(needing: 10).shortfallBytes == 0, "nobody knows how much is free")
            fixture.freeSpace.value = 4
            #expect(try fixture.store.cleanUp(needing: 10).shortfallBytes == 6, "before anything was recorded")

            for (hours, id) in ["a", "b", "c", "d"].enumerated() { try fixture.add(id, hours: hours) }
            fixture.now.value += 4 * Fixture.hour
            try fixture.store.keep("a")
            let claim = try fixture.store.claim("b")
            fixture.freeSpace.value = 1_000
            #expect(try fixture.store.cleanUp(needing: 1_000).reclaimedBytes == 0)
            var cleanup = try fixture.store.cleanUp(needing: 1_001)
            #expect(cleanup.expired == ["c"] && cleanup.removed.isEmpty && cleanup.shortfallBytes == 0)
            // Everything left is kept, in use or the latest, and stays.
            cleanup = try fixture.store.cleanUp(needing: 10_000_000)
            #expect(cleanup.removed == ["c"] && cleanup.shortfallBytes == 10_000_000 - 1_000 - cleanup.reclaimedBytes)
            #expect(try fixture.ids() == ["d", "b", "a"])
            for id in ["a", "b", "d"] { #expect(try fixture.isTruthful(id) && fixture.exists("\(id)/recording.mp4")) }
            withExtendedLifetime(claim) {}
        }
    }

    @Test func `a full disk doesn't keep a video from going`() throws {
        try Fixture.run { fixture in
            try fixture.add("one")
            fixture.now.value += Fixture.day
            fixture.onDocuments.value = { throw POSIXError(.ENOSPC) }
            #expect(try fixture.store.cleanUp().expired == ["one"])
            #expect(try fixture.isTruthful("one") && !fixture.exists("one/recording.mp4"))

            // Still full with the video gone: it is empty, and the next cleanup says so. A deletion needs no room either.
            try fixture.add("two", hours: 24)
            fixture.now.value += Fixture.day
            fixture.onDocuments.value = {
                fixture.onDocuments.value = { throw POSIXError(.ENOSPC) }
                throw POSIXError(.ENOSPC)
            }
            let cleanup = try fixture.store.cleanUp()
            #expect(cleanup.failures == 1 && cleanup.reclaimedBytes == Fixture.videoBytes + Fixture.audioBytes)
            #expect(try fixture.store.cleanUp().expired == ["two"])
            #expect(try fixture.isTruthful("two") && !fixture.exists("two/recording.mp4") && fixture.exists(".trash"))
        }
    }

    @Test func `a walkthrough from the future expires from the day it is seen`() throws {
        try Fixture.run { fixture in
            try fixture.add("misdated", hours: 24 * 3_650)
            try fixture.setModified("misdated", hours: 24 * 3_650)
            fixture.now.value += Fixture.hour
            #expect(try fixture.store.cleanUp() == ShowCleanup())
            try fixture.add("latest", hours: 2)
            fixture.now.value += 2 * Fixture.hour
            fixture.store.retention.maxBytes = .min
            #expect(try fixture.store.cleanUp().removed == ["misdated"], "the real latest one stays")

            fixture.store.retention.maxBytes = .max
            try fixture.add("again", hours: 24 * 3_650)
            try fixture.setModified("again", hours: 24 * 3_650)
            try fixture.store.cleanUp()
            fixture.now.value += Fixture.day - 1
            #expect(try !fixture.store.cleanUp().expired.contains("again"))
            fixture.now.value += 1
            #expect(try fixture.store.cleanUp().expired == ["again"])
            fixture.now.value += 6 * Fixture.day - 1
            #expect(try !fixture.store.cleanUp().removed.contains("again"))
            fixture.now.value += 1
            #expect(try fixture.store.cleanUp().removed == ["again"], "losing its video didn't make it younger")

            // A draft and a damaged walkthrough have only their folder's date.
            try Data(count: 10).write(to: fixture.store.begin(id: "cut").folder.appending(path: "recording.mp4"))
            try Data().write(to: fixture.add("damaged").appending(path: "timeline.json"))
            for path in [".staging/cut", "damaged"] { try fixture.setModified(path, hours: 24 * 3_650) }
            #expect(try fixture.store.cleanUp().removed.isEmpty)
            fixture.now.value += Fixture.day
            #expect(try fixture.store.cleanUp().removed == ["cut"])
            fixture.now.value += 6 * Fixture.day
            #expect(try fixture.store.cleanUp().removed.contains("damaged"))
        }
    }

    @Test func `the limit counts the documents as they are once rewritten`() throws {
        try Fixture.run { fixture in
            // Documents much longer than what an expiry writes in their place.
            for (hours, id) in ["a", "b", "c"].enumerated() {
                try Data(repeating: 32, count: 100_000).write(to: fixture.add(id, hours: hours).appending(path: "transcript.md"))
            }
            fixture.now.value += 4 * Fixture.hour
            // a's video alone isn't enough, and with what its transcript loses it is.
            fixture.store.retention.maxBytes = try fixture.bytesOnDisk() - Fixture.videoBytes - Fixture.audioBytes - 50_000
            let cleanup = try fixture.store.cleanUp()
            #expect(cleanup.expired == ["a"] && cleanup.removed.isEmpty && cleanup.overLimitBytes == 0)
            fixture.store.retention.maxBytes = 0
            #expect(try fixture.store.cleanUp().overLimitBytes == fixture.bytesOnDisk())
        }
    }
}
