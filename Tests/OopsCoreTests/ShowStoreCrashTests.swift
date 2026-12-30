import Foundation
@testable import OopsCore
import Testing

/// What a crash, an error or someone else at work leaves behind, and how it ends.
struct ShowStoreCrashTests {
    private typealias Fixture = ShowStoreFixture

    @Test func `a draft that only lacked its last step is published`() throws {
        try Fixture.run { fixture in
            // Written up to the rename, then the crash.
            var draft: ShowDraft? = try fixture.store.begin(id: "ready")
            let session = Fixture.session("ready"), folder = try #require(draft).folder
            try Fixture.fill(folder, for: session)
            try session.encoded().write(to: folder.appending(path: "timeline.json"))
            #expect(try fixture.relaunched().cleanUp().recovered.isEmpty, "its writer is still there")
            draft = nil
            #expect(try fixture.relaunched().cleanUp().recovered == ["ready"])
            #expect(try fixture.ids() == ["ready"] && fixture.isTruthful("ready") && !fixture.exists(".staging/ready"))
            #expect(try fixture.relaunched().cleanUp() == ShowCleanup())
        }
    }

    @Test func `a partial recording waits to be resumed for as long as a video would`() throws {
        try Fixture.run { fixture in
            try Data(count: 5_000).write(to: fixture.store.begin(id: "cut").folder.appending(path: "recording.mp4"))
            try fixture.setModified(".staging/cut", hours: 0)
            fixture.now.value += Fixture.day - 1
            // The latest one stays even over the limit: it may be about to be resumed.
            fixture.store.retention.maxBytes = 0
            #expect(try fixture.relaunched().cleanUp() == ShowCleanup(overLimitBytes: 5_000))
            #expect(try fixture.store.interrupted() == ["cut"])
            fixture.now.value += 1
            let cleanup = try fixture.relaunched().cleanUp()
            #expect(cleanup.removed == ["cut"] && cleanup.reclaimedBytes == 5_000)
            #expect(try fixture.store.interrupted().isEmpty && fixture.bytesOnDisk() == 0)
        }
    }

    /// Each point a cleanup can stop at while a video expires, then the next one.
    @Test(arguments: ["timeline", "documents", "erased", "half erased"]) func `an expiry that stopped halfway is finished`(_ point: String) throws {
        try Fixture.run { fixture in
            let folder = try fixture.add("one")
            var session = Fixture.session("one")
            if point != "erased" {
                session.expireRecording()
                try session.encoded().write(to: folder.appending(path: "timeline.json"))
            }
            if point == "documents" || point == "half erased" {
                for (path, content) in Fixture.documents(session) { try content.write(to: path.url(in: folder)) }
            }
            if point == "erased" || point == "half erased" { try FileManager.default.removeItem(at: folder.appending(path: "recording.mp4")) }
            // Not due yet: it was making room.
            #expect(try fixture.relaunched().cleanUp().expired == ["one"])
            #expect(try fixture.isTruthful("one") && !fixture.exists("one/recording.mp4") && !fixture.exists("one/audio.wav.partial"))
            #expect(try fixture.relaunched().cleanUp() == ShowCleanup())
        }
    }

    @Test func `failed trashing puts the media back and marks nothing`() throws {
        try Fixture.run { fixture in
            for id in ["one", "two"] { try fixture.add(id) }
            fixture.now.value += Fixture.day
            fixture.onDocuments.value = { throw CocoaError(.fileWriteUnknown) }
            let cleanup = try fixture.store.cleanUp()
            #expect(cleanup.failures == 1 && cleanup.expired == ["two"], "the others don't wait")
            #expect(fixture.exists("one/recording.mp4") && fixture.exists("one/audio.wav.partial"))
            #expect(try fixture.store.cleanUp().expired == ["one"])
            #expect(try fixture.isTruthful("one") && fixture.isTruthful("two"))
        }
    }

    @Test func `what a deletion left behind goes with the next cleanup`() throws {
        try Fixture.run { fixture in
            try fixture.add("one")
            try FileManager.default.createDirectory(at: fixture.root.appending(path: ".trash/x/frames"), withIntermediateDirectories: true)
            try Data(count: 700).write(to: fixture.root.appending(path: ".trash/x/frames/a.jpg"))
            try FileManager.default.createSymbolicLink(at: fixture.root.appending(path: ".trash/link"), withDestinationURL: fixture.outside)
            #expect(try fixture.store.cleanUp() == ShowCleanup(reclaimedBytes: 700))
            #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.appending(path: ".trash").path).isEmpty)
        }
    }

    @Test func `a claim ends with the process that had it, however it ends`() throws {
        try Fixture.run { fixture in
            let folder = try fixture.add("one")
            fixture.now.value += 7 * Fixture.day
            // Another process that holds the folder the way Oops does, until it is killed.
            let holder = Process(), output = Pipe()
            holder.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            holder.arguments = ["-e", "use Fcntl ':flock'; $| = 1; sysopen(my $folder, $ARGV[0], 0) or die; flock($folder, LOCK_SH) or die; print 'held'; sleep 60", folder.path]
            holder.standardOutput = output
            try holder.run()
            defer { holder.terminate() }
            #expect(try output.fileHandleForReading.read(upToCount: 4) == Data("held".utf8))
            #expect(throws: ShowStoreError.inUse) { try fixture.store.delete("one") }
            #expect(try fixture.store.cleanUp().removed.isEmpty)
            kill(holder.processIdentifier, SIGKILL)
            holder.waitUntilExit()
            #expect(try fixture.store.cleanUp().removed == ["one"])
        }
    }

    @Test func `keeping a walkthrough counts even once a cleanup has chosen it`() throws {
        try Fixture.run { fixture in
            for (hours, id) in ["a", "b", "c", "d"].enumerated() { try fixture.add(id, hours: hours) }
            fixture.now.value += 4 * Fixture.hour
            // b has no video left, so making room starts with a's and c's, and takes a and b whole after that.
            for path in ["recording.mp4", "audio.wav.partial"] { try FileManager.default.removeItem(at: fixture.root.appending(path: "b/\(path)")) }
            try fixture.store.cleanUp()
            fixture.store.retention.maxBytes = 0
            let other = fixture.relaunched()
            fixture.onDocuments.value = {
                try other.keep("b")
                try other.keep("c")
            }
            let cleanup = try fixture.store.cleanUp()
            #expect(cleanup.expired == ["a"] && cleanup.removed == ["a"] && cleanup.failures == 0)
            #expect(try fixture.ids() == ["d", "c", "b"] && fixture.isTruthful("b") && fixture.exists("c/recording.mp4"))
            #expect(try cleanup.keptBytes + cleanup.overLimitBytes == fixture.bytesOnDisk())
        }
    }

    @Test func `a cleanup never takes another walkthrough by the same name`() throws {
        try Fixture.run { fixture in
            for (hours, id) in ["a", "b", "c"].enumerated() { try fixture.add(id, hours: hours) }
            // Every video is due. While a's goes, b is deleted and recorded again.
            fixture.now.value = Fixture.start + Fixture.day + 2 * Fixture.hour
            let other = fixture.relaunched()
            fixture.onDocuments.value = {
                try other.delete("b")
                let draft = try other.begin(id: "b"), session = Fixture.session("b", hours: 26)
                try Fixture.fill(draft.folder, for: session)
                try draft.publish(session)
            }
            #expect(try fixture.store.cleanUp().expired == ["a", "c"])
            #expect(try fixture.isTruthful("b") && fixture.exists("b/recording.mp4"), "the new b was just recorded")
        }
    }

    @Test func `a walkthrough that went while someone waited for it isn't handed out`() async throws {
        let fixture = try Fixture(patience: .seconds(60))
        try fixture.add("one")
        let folder = try #require(try fixture.store.open()), held = try ShowStore.hold("one", in: folder, .exclusive, patience: .zero)
        let waiting = Task.detached { try fixture.store.claim("one") }
        try await Task.sleep(for: .milliseconds(100))
        try folder.move("one", to: folder, as: "gone")
        held.unlock()
        await #expect(throws: ShowStoreError.notFound) { try await waiting.value }
    }

    /// Recording, keeping, exporting, reading and cleaning up at once, by two copies of Oops, with a limit that wants
    /// everything gone. Nothing that was kept or held is lost, and nothing that is left says something false.
    @Test func `work at the same time never costs a kept or held walkthrough`() async throws {
        let fixture = try Fixture(ShowRetention(mediaMs: .max, packageMs: .max, maxBytes: 0), patience: .seconds(60)), other = fixture.relaunched()
        fixture.now.value += 10 * Fixture.hour
        let exports = fixture.base.appending(path: "exports")
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: false)
        let kept = Fixture.Box<Set<String>>([])
        let cleaner = Task.detached { () async throws in
            while !Task.isCancelled {
                #expect(try other.cleanUp().failures == 0)
                await Task.yield()
            }
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for worker in 0..<4 {
                group.addTask {
                    for turn in 0..<10 {
                        let id = "w\(worker)-\(turn)"
                        try fixture.add(id, hours: turn)
                        do {
                            if turn.isMultiple(of: 2) {
                                try fixture.store.keep(id)
                                // From here on nothing but a deletion may take it. It may have lost its video before.
                                kept.update { $0.insert(id) }
                            }
                            let claim = try fixture.store.claim(id), had = fixture.exists("\(id)/recording.mp4")
                            #expect(try fixture.isTruthful(id))
                            #expect(try fixture.store.export(id, to: exports.appending(path: id)).isEmpty)
                            #expect(fixture.exists("\(id)/recording.mp4") == had && fixture.exists("\(id)/overview.jpg"))
                            claim.release()
                        } catch ShowStoreError.notFound {
                            #expect(!kept.value.contains(id), "\(id) was kept")
                        }
                    }
                }
            }
            try await group.waitForAll()
        }
        cleaner.cancel()
        try await cleaner.value
        try other.cleanUp()
        let left = try fixture.store.sessions()
        #expect(Set(left.filter(\.isKept).map(\.id)) == kept.value && left.count <= kept.value.count + 1)
        for id in left.map(\.id) { #expect(try fixture.isTruthful(id), "\(id)") }
        for copy in try FileManager.default.contentsOfDirectory(at: exports, includingPropertiesForKeys: nil) {
            #expect(try ShowSession(json: Data(contentsOf: copy.appending(path: "timeline.json"))).missingFiles(in: copy).isEmpty)
        }
    }

    @Test func `deleting and looking during a cleanup miss nothing`() async throws {
        let fixture = try Fixture(patience: .seconds(60)), other = fixture.relaunched()
        let cut = try fixture.store.begin(id: "cut").folder
        try Data(count: 10).write(to: cut.appending(path: "recording.mp4"))
        try fixture.setModified(".staging/cut", hours: 0)
        let whole = try fixture.store.delete(fixture.add("w").lastPathComponent)
        let cleaner = Task.detached { () async throws in
            while !Task.isCancelled {
                #expect(try other.cleanUp().failures == 0)
                await Task.yield()
            }
        }
        for _ in 0..<40 {
            #expect(try fixture.store.interrupted() == ["cut"])
            try fixture.add("w")
            #expect(try fixture.ids() == ["w"])
            #expect(try fixture.store.delete("w") == whole)
        }
        cleaner.cancel()
        try await cleaner.value
    }

    @Test func `a cleanup never takes a draft that is just beginning`() async throws {
        // Every draft that nobody holds is due at once.
        let fixture = try Fixture(ShowRetention(mediaMs: 0), patience: .seconds(60)), other = fixture.relaunched()
        let cleaner = Task.detached { () async throws in
            while !Task.isCancelled {
                #expect(try other.cleanUp().removed.isEmpty)
                await Task.yield()
            }
        }
        for _ in 0..<300 { try fixture.store.begin(id: "new").discard() }
        cleaner.cancel()
        try await cleaner.value
    }

    @Test func `the sweep cleans up at launch and while it lives`() async throws {
        let fixture = try Fixture()
        for (id, hours) in [("one", 0), ("two", 1)] { try fixture.add(id, hours: hours) }
        fixture.now.value += Fixture.day
        let (cleanups, continuation) = AsyncStream.makeStream(of: ShowCleanup.self)
        var sweep: ShowSweep? = ShowSweep(store: fixture.relaunched(), interval: 0.02) { continuation.yield($0) }
        var results = cleanups.makeAsyncIterator()
        #expect(await results.next()?.expired == ["one"])
        fixture.now.value += Fixture.hour
        while let next = await results.next() { if next.expired == ["two"] { break } }
        #expect(try fixture.isTruthful("two") && !fixture.exists("two/recording.mp4"))
        withExtendedLifetime(sweep) {}
        sweep = nil
    }
}
