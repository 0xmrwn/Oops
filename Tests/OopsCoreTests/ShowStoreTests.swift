import Foundation
@testable import OopsCore
import Testing

/// Recording into the store, and what a person can do with a finished walkthrough.
struct ShowStoreTests {
    private func permissions(_ url: URL) throws -> Int {
        try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    @Test func `a walkthrough appears whole, once, and private`() throws {
        try ShowStoreFixture.run { fixture in
            #expect(try fixture.store.sessions().isEmpty)
            #expect(!FileManager.default.fileExists(atPath: fixture.root.path), "looking creates nothing")

            let draft = try fixture.store.begin(id: "one"), session = ShowStoreFixture.session("one")
            #expect(throws: ShowStoreError.missingFiles(session.files)) { try draft.publish(session) }
            try ShowStoreFixture.fill(draft.folder, for: session)
            // As a movie writer leaves its file.
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: draft.folder.appending(path: "recording.mp4").path)
            #expect(throws: ShowStoreError.wrongSession) { try draft.publish(ShowStoreFixture.session("two")) }
            #expect(try fixture.ids().isEmpty)

            let folder = try draft.publish(session)
            let stored = try #require(try fixture.store.sessions().first)
            #expect(stored.session == session && !stored.isKept && stored.folder.path == folder.path)
            #expect(try stored.bytes == fixture.bytesOnDisk())
            #expect(!fixture.exists(".staging/one"))
            for path in try FileManager.default.subpathsOfDirectory(atPath: fixture.root.path) {
                let url = fixture.root.appending(path: path)
                let isFolder = try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory
                #expect(try permissions(url) == (isFolder ? 0o700 : 0o600), "\(path)")
            }
            #expect(try permissions(fixture.root) == 0o700)
            #expect(throws: ShowStoreError.alreadyExists) { try fixture.store.begin(id: "one") }

            // It is finished: the draft can't change it or take it away anymore.
            #expect(throws: ShowStoreError.notFound) { try draft.publish(ShowStoreFixture.session("one", hours: 5)) }
            #expect(throws: ShowStoreError.notFound) { try draft.discard() }
            #expect(try fixture.store.sessions().map(\.session) == [session])
        }
    }

    @Test func `an interrupted recording can be resumed or discarded`() throws {
        try ShowStoreFixture.run { fixture in
            var draft: ShowDraft? = try fixture.store.begin(id: "cut")
            try Data(count: 10).write(to: #require(draft).folder.appending(path: "recording.mp4.partial"))
            #expect(try fixture.relaunched().interrupted().isEmpty, "still being recorded")
            #expect(throws: ShowStoreError.inUse) { try fixture.relaunched().resume("cut") }
            draft = nil

            let next = fixture.relaunched()
            #expect(try next.interrupted() == ["cut"])
            let resumed = try next.resume("cut")
            let session = ShowStoreFixture.session("cut")
            try ShowStoreFixture.fill(resumed.folder, for: session)
            try resumed.publish(session)
            #expect(try next.interrupted().isEmpty)
            #expect(try next.sessions().map(\.id) == ["cut"])

            try next.begin(id: "cancelled").discard()
            #expect(try next.interrupted().isEmpty)
            #expect(throws: ShowStoreError.notFound) { try next.resume("cancelled") }
        }
    }

    @Test func `walkthroughs are listed newest first and stay kept after a relaunch`() throws {
        try ShowStoreFixture.run { fixture in
            for (id, hours) in [("b", 2), ("c", 1), ("a", 3)] { try fixture.add(id, hours: hours) }
            #expect(try fixture.ids() == ["a", "b", "c"])

            try fixture.store.keep("c")
            try fixture.store.keep("c")
            fixture.now.value += 30 * ShowStoreFixture.day
            let next = fixture.relaunched(), cleanup = try next.cleanUp()
            #expect(cleanup.removed == ["b", "a"])
            #expect(try next.sessions().map(\.id) == ["c"] && next.sessions()[0].isKept)
            #expect(try fixture.isTruthful("c") && fixture.exists("c/recording.mp4"))
            #expect(try cleanup.keptBytes == fixture.bytesOnDisk())

            try next.unkeep("c")
            try next.unkeep("c")
            #expect(try next.sessions().map(\.isKept) == [false])
            #expect(try next.cleanUp().removed == ["c"])
            #expect(throws: ShowStoreError.notFound) { try next.keep("c") }
        }
    }

    @Test func `deleting waits for no one and takes a kept walkthrough too`() throws {
        try ShowStoreFixture.run { fixture in
            try fixture.add("one")
            try fixture.add("two")
            try fixture.store.keep("one")
            let claim = try fixture.store.claim("one"), another = try fixture.relaunched().claim("one")
            #expect(throws: ShowStoreError.inUse) { try fixture.store.delete("one") }
            claim.release()
            claim.release()
            #expect(throws: ShowStoreError.inUse) { try fixture.store.delete("one") }
            #expect(try fixture.isTruthful("one"))
            another.release()

            let before = try fixture.bytesOnDisk()
            let reclaimed = try fixture.store.delete("one")
            #expect(try reclaimed == before - fixture.bytesOnDisk() && reclaimed > ShowStoreFixture.videoBytes)
            #expect(try fixture.ids() == ["two"])
            #expect(throws: ShowStoreError.notFound) { try fixture.store.delete("one") }
            #expect(throws: ShowStoreError.notFound) { try fixture.store.claim("one") }
        }
    }

    @Test func `an export is a complete copy without the store's own files`() throws {
        try ShowStoreFixture.run { fixture in
            let folder = try fixture.add("one"), destination = fixture.base.appending(path: "Copy of one")
            try fixture.store.keep("one")
            #expect(try fixture.store.export("one", to: destination).isEmpty)

            let session = try ShowSession(json: Data(contentsOf: destination.appending(path: "timeline.json")))
            #expect(session == ShowStoreFixture.session("one"))
            for file in session.files { #expect(try Data(contentsOf: file.url(in: destination)) == Data(contentsOf: file.url(in: folder))) }
            #expect(!FileManager.default.fileExists(atPath: destination.appending(path: ".keep").path))
            #expect(!FileManager.default.fileExists(atPath: destination.appending(path: "audio.wav.partial").path))

            #expect(throws: ShowStoreError.alreadyExists) { try fixture.store.export("one", to: destination) }
            #expect(throws: ShowStoreError.insideStore) { try fixture.store.export("one", to: fixture.root.appending(path: "copy")) }
            #expect(throws: ShowStoreError.insideStore) { try fixture.store.export("one", to: folder.appending(path: "copy")) }
            try FileManager.default.removeItem(at: folder.appending(path: "overview.jpg"))
            #expect(try fixture.store.export("one", to: fixture.base.appending(path: "again")) == [.fixture("overview.jpg")])
            #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.base.path).sorted() == ["Copy of one", "Show", "again", "outside"], "nothing half copied")
        }
    }

    @Test func `an ID can't name anything but a walkthrough`() throws {
        try ShowStoreFixture.run { fixture in
            try fixture.add("one")
            try FileManager.default.createDirectory(at: fixture.root.appending(path: "photos"), withIntermediateDirectories: false)
            for id in ["..", ".", "", "../outside", "one/../../outside", ".staging", "one/frames", "photos", "/"] {
                #expect(throws: ShowStoreError.notFound, "\(id)") { try fixture.store.delete(id) }
                #expect(throws: ShowStoreError.notFound, "\(id)") { try fixture.store.claim(id) }
                #expect(throws: ShowStoreError.notFound, "\(id)") { try fixture.store.keep(id) }
                #expect(throws: ShowStoreError.notFound, "\(id)") { try fixture.store.resume(id) }
            }
            #expect(throws: ShowStoreError.unsafeFile) { try fixture.store.begin(id: "../outside/two") }
        }
    }

    @Test func `a recording has to be one a cleanup can recognize`() throws {
        try ShowStoreFixture.run { fixture in
            let draft = try fixture.store.begin(id: "one")
            for name in ["capture.webm", "overview.jpg"] {
                var session = ShowStoreFixture.session("one")
                session.artifacts = session.artifacts.map { $0.kind == .recording ? ShowArtifact(kind: .recording, file: .fixture(name)) : $0 }
                try ShowStoreFixture.fill(draft.folder, for: session)
                #expect(throws: ShowStoreError.unknownRecording) { try draft.publish(session) }
            }
        }
    }

    @Test func `a file with another name elsewhere is never changed`() throws {
        try ShowStoreFixture.run { fixture in
            let fm = FileManager.default, outside = fixture.outside.appending(path: "recording.mp4")
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: outside.path)
            let draft = try fixture.store.begin(id: "one"), session = ShowStoreFixture.session("one"), movie = draft.folder.appending(path: "recording.mp4")
            try ShowStoreFixture.fill(draft.folder, for: session)
            try fm.removeItem(at: movie)
            try fm.linkItem(at: outside, to: movie)
            #expect(throws: ShowStoreError.unsafeFile) { try draft.publish(session) }
            #expect(try permissions(outside) == 0o644)
            try draft.discard()

            // Linked after it was published, and in the way of what an expiry writes, on a full disk. `run` checks the content.
            let folder = try fixture.add("two")
            try fm.removeItem(at: folder.appending(path: "recording.mp4"))
            for name in ["recording.mp4", ".writing"] { try fm.linkItem(at: outside, to: folder.appending(path: name)) }
            fixture.now.value += ShowStoreFixture.day
            fixture.onDocuments.value = { throw POSIXError(.ENOSPC) }
            #expect(try fixture.store.cleanUp().expired == ["two"])
            #expect(try fixture.isTruthful("two") && !fixture.exists("two/recording.mp4") && permissions(outside) == 0o644)
        }
    }

    @Test func `links lead nowhere`() throws {
        try ShowStoreFixture.run { fixture in
            let fm = FileManager.default
            let folder = try fixture.add("one")
            // A walkthrough that is a link, to a real one.
            try fm.createSymbolicLink(at: fixture.root.appending(path: "link"), withDestinationURL: folder)
            #expect(throws: ShowStoreError.notFound) { try fixture.store.delete("link") }
            #expect(try fixture.ids() == ["one"])

            // A link where a file should be: refused in a draft, and never copied out of a finished walkthrough.
            let draft = try fixture.store.begin(id: "two"), session = ShowStoreFixture.session("two")
            try ShowStoreFixture.fill(draft.folder, for: session)
            try fm.createSymbolicLink(at: draft.folder.appending(path: "extra"), withDestinationURL: fixture.outside)
            #expect(throws: ShowStoreError.unsafeFile) { try draft.publish(session) }
            try draft.discard()
            for path in ["recording.mp4", "details"] { try fm.removeItem(at: folder.appending(path: path)) }
            try fm.createSymbolicLink(at: folder.appending(path: "recording.mp4"), withDestinationURL: fixture.outside.appending(path: "recording.mp4"))
            try fm.createSymbolicLink(at: folder.appending(path: "details"), withDestinationURL: fixture.outside)
            let missing = try fixture.store.export("one", to: fixture.base.appending(path: "copy"))
            #expect(missing.map(\.rawValue) == ["recording.mp4", "details/mark-1.png", "details/mark-2.png", "details/mark-3.png"])

            // Deleting takes the links and not what they lead to, which `run` checks.
            try fixture.store.delete("one")
            #expect(!fixture.exists("one"))
        }
        // The store itself, swapped for a link to somewhere else.
        try ShowStoreFixture.run { fixture in
            try FileManager.default.createSymbolicLink(at: fixture.root, withDestinationURL: fixture.outside)
            #expect(throws: (any Error).self) { try fixture.store.begin(id: "one") }
            #expect(throws: (any Error).self) { try fixture.store.cleanUp() }
        }
    }
}
