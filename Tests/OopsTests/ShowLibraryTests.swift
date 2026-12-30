import AppKit
@testable import Oops
@testable import OopsCore
import Testing

/// What Settings does with the recorded walkthroughs, on a store of its own.
@MainActor struct ShowLibraryTests {
    /// Deletes the store when the test is over.
    private final class Bench {
        let base = FileManager.default.temporaryDirectory.appending(path: "ShowLibrary-\(UUID().uuidString)", directoryHint: .isDirectory)
        let suite = "oops-show-library-" + UUID().uuidString
        let defaults: UserDefaults
        let clipboard = NSPasteboard.withUniqueName()
        let store: ShowStore
        let library: ShowLibrary
        var exports: URL { base.appending(path: "Exports", directoryHint: .isDirectory) }

        @MainActor init(isTest: Bool = false) throws {
            defaults = try #require(UserDefaults(suiteName: suite))
            store = ShowStore(root: base.appending(path: "Show", directoryHint: .isDirectory), patience: .milliseconds(50), documents: ShowDocuments.write)
            library = ShowLibrary(defaults: defaults, domain: suite)
            library.open(store, access: ShowSystemAccess(preflight: { true }, probe: { true }), clipboard: clipboard, isTest: isTest)
            try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        }

        deinit {
            try? FileManager.default.removeItem(at: base)
            defaults.removePersistentDomain(forName: suite)
            clipboard.releaseGlobally()
        }

        /// One that says something and has a video, recorded `hours` ago.
        func add(_ id: String, hours: Int = 0, words: String? = nil) throws {
            let video = try #require(ShowPath(rawValue: "recording.mp4")), readme = try #require(ShowPath(rawValue: "README.md"))
            let transcript = try #require(ShowPath(rawValue: "transcript.md"))
            var artifacts = [ShowArtifact(kind: .readme, file: readme), ShowArtifact(kind: .recording, file: video, startsAtMs: 0)]
            if words != nil { artifacts.append(ShowArtifact(kind: .transcript, file: transcript)) }
            let session = ShowSession(id: id, startedAtMs: ShowStore.now() - hours * 3_600_000, durationMs: 15_000,
                                      display: ShowDisplay(bounds: ShowRect(x: 0, y: 0, width: 100, height: 100), pixelWidth: 200, pixelHeight: 200),
                                      speech: words == nil ? .silent : .transcribed, transcript: words.map { ShowTranscript(untimed: $0) }, artifacts: artifacts)
            let draft = try store.begin(id: id)
            try Data(repeating: 7, count: 5_000).write(to: draft.folder.appending(path: "recording.mp4"))
            for (path, content) in ShowDocuments.write(session) { try content.write(to: path.url(in: draft.folder)) }
            try draft.publish(session)
        }
    }

    @Test func `the list follows what is kept, deleted and taken out by hand`() async throws {
        let bench = try Bench(), library = bench.library
        await library.refresh()
        #expect(library.walkthroughs?.isEmpty == true)
        try bench.add("old", hours: 2); try bench.add("new")
        await library.refresh()
        #expect(library.walkthroughs?.map(\.id) == ["new", "old"])
        let all = library.totalBytes
        #expect(library.usedBytes == all && all > 10_000)

        await library.setKept("old", true)
        #expect(library.walkthroughs?.map(\.isKept) == [false, true])
        #expect(library.usedBytes < all && library.totalBytes >= all, "the limit is about the others")
        await library.delete("old")
        #expect(library.walkthroughs?.map(\.id) == ["new"] && library.error == nil)

        try FileManager.default.removeItem(at: bench.store.url(of: "new"))
        #expect(await library.folder("new") == nil)
        #expect(library.walkthroughs?.isEmpty == true && library.error == "That walkthrough is no longer there.")
    }

    @Test func `a copy is written again from what is left, and only on success`() async throws {
        let bench = try Bench()
        try bench.add("a")
        #expect(await bench.library.copy("a"))
        #expect(bench.clipboard.string(forType: .string)?.contains("video is in the same folder") == true)
        try FileManager.default.removeItem(at: bench.store.url(of: "a").appending(path: "recording.mp4"))
        let count = bench.clipboard.changeCount
        #expect(await bench.library.copy("a") == false)
        #expect(bench.library.error?.hasPrefix("There is nothing left to copy") == true)
        #expect(bench.clipboard.changeCount == count)
        try bench.add("b", words: "look at this")
        try FileManager.default.removeItem(at: bench.store.url(of: "b").appending(path: "recording.mp4"))
        #expect(await bench.library.copy("b") && bench.library.error == nil)
        #expect(bench.clipboard.string(forType: .string)?.contains("The video was deleted since.") == true)
        let copied = bench.clipboard.changeCount
        #expect(await bench.library.copy("gone") == false)
        #expect(bench.clipboard.changeCount == copied && bench.library.error == "That walkthrough is no longer there.")
    }

    @Test func `an export goes beside what is there and outlives the original`() async throws {
        let bench = try Bench(), library = bench.library
        try bench.add("a")
        let first = try #require(await library.export("a", named: "Walkthrough", to: bench.exports))
        try Data("mine".utf8).write(to: first.appending(path: "notes.txt"))
        let second = try #require(await library.export("a", named: "Walkthrough", to: bench.exports))
        #expect([first, second].map(\.lastPathComponent) == ["Walkthrough", "Walkthrough 2"])
        #expect(try String(contentsOf: first.appending(path: "notes.txt"), encoding: .utf8) == "mine")
        await library.delete("a")
        #expect(try Data(contentsOf: second.appending(path: "recording.mp4")).count == 5_000)
        #expect(try String(contentsOf: second.appending(path: "README.md"), encoding: .utf8).contains(bench.base.path) == false, "nothing in it leads back")

        try bench.add("b")
        #expect(await library.export("b", named: "Walkthrough", to: bench.store.url(of: "b")) == nil)
        #expect(library.error?.contains("outside") == true)
        try FileManager.default.removeItem(at: bench.store.url(of: "b").appending(path: "recording.mp4"))
        #expect(await library.export("b", named: "Walkthrough", to: bench.exports) != nil)
        #expect(library.error == "Exported without a file that is no longer there.")
    }

    @Test func `a shorter time applies at once and is there after a relaunch`() async throws {
        let bench = try Bench(), library = bench.library
        try bench.add("week", hours: 30); try bench.add("kept", hours: 30); try bench.add("today")
        await library.setKept("kept", true)
        var retention = library.retention
        retention.packageDays = 1; retention.gigabytes = 5
        library.setRetention(retention)
        for _ in 0..<500 where library.walkthroughs?.count != 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(library.walkthroughs?.map(\.id) == ["today", "kept"])
        library.setModel("some-model")
        let next = ShowLibrary(defaults: bench.defaults, domain: bench.suite)
        #expect(next.retention == retention && next.model == "some-model")
    }

    @Test func `a list that couldn't be read comes back by itself`() async throws {
        let bench = try Bench(), library = bench.library, root = bench.base.appending(path: "Show")
        try Data("in the way".utf8).write(to: root)
        await library.refresh()
        #expect(library.isUnreadable && library.walkthroughs == nil)
        try FileManager.default.removeItem(at: root)
        try bench.add("a")
        library.changed()
        for _ in 0..<500 where library.walkthroughs == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(library.walkthroughs?.map(\.id) == ["a"] && !library.isUnreadable)
    }

    @Test func `a run with its own models or choices saves none for Show`() throws {
        let bench = try Bench()
        for key in ["modelSelection", "ShowKeepDays"] {
            let library = ShowLibrary(defaults: try #require(LaunchDefaults(suite: bench.suite, arguments: [key: "1"])))
            library.setModel("some-model")
            #expect(library.model == "some-model" && ShowLibrary(defaults: bench.defaults).model == nil)
        }
    }

    @Test func `limits that come with a launch leave the person's own walkthroughs alone`() throws {
        let bench = try Bench()
        try bench.add("old", hours: 5 * 24)
        for arguments in [["ShowKeepDays": "1"], ["modelSelection": "x"]] {
            let library = ShowLibrary(defaults: try #require(LaunchDefaults(suite: bench.suite, arguments: arguments)), domain: bench.suite)
            #expect(library.retention == ShowRetention())
            library.open(bench.store, access: ShowSystemAccess(preflight: { true }, probe: { true }), clipboard: bench.clipboard)
            var retention = library.retention
            retention.packageDays = 1
            library.setRetention(retention)
            #expect(bench.store.retention == ShowRetention())
            _ = try bench.store.cleanUp()
            #expect(try bench.store.sessions().map(\.id) == ["old"])
        }
    }

    @Test func `a test launch's choices end with it`() throws {
        let bench = try Bench(isTest: true)
        var retention = bench.library.retention
        retention.mediaDays = 7
        bench.library.setRetention(retention)
        bench.library.setModel("some-model")
        #expect(bench.library.retention.mediaDays == 7 && bench.library.model == "some-model")
        let next = ShowLibrary(defaults: bench.defaults, domain: bench.suite)
        #expect(next.retention == ShowRetention() && next.model == nil)
    }

    @Test func `a row says how long, how many, how big and what is left until when`() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 15)))
        func words(hoursAgo: Double, kept: Bool = false, video: Bool = true, speech: ShowSpeech = .silent) -> ShowWalkthroughWords {
            let session = ShowSession(id: "a", startedAtMs: Int((now.timeIntervalSince1970 - hoursAgo * 3_600) * 1_000), durationMs: 88_000,
                                      display: ShowDisplay(bounds: ShowRect(x: 0, y: 0, width: 1, height: 1), pixelWidth: 1, pixelHeight: 1), speech: speech,
                                      marks: [ShowMark(number: 1, atMs: 5, position: nil)],
                                      artifacts: [ShowArtifact(kind: .recording, status: video ? .available : .expired, file: video ? ShowPath(rawValue: "recording.mp4") : nil)])
            return ShowWalkthroughWords(ShowStoredSession(session: session, folder: URL(filePath: "/a"), isKept: kept, bytes: 52_000_000,
                                                          recordedMs: session.startedAtMs), ShowRetention(),
                                        now: now, calendar: calendar, locale: Locale(identifier: "en_GB"))
        }
        #expect(words(hoursAgo: 1).title.hasSuffix("14:00"))
        #expect(words(hoursAgo: 1).details == "1 min, 28 secs · 1 mark · 52 MB · Video until tomorrow")
        #expect(words(hoursAgo: 23).details.hasSuffix("Video until 16:00"))
        #expect(words(hoursAgo: 48, video: false).details.hasSuffix("Pictures until Monday"))
        #expect(words(hoursAgo: 1, kept: true).details.hasSuffix(" · Kept"))
        #expect(words(hoursAgo: 48, kept: true, video: false).details.hasSuffix("Kept without video"))
        #expect(words(hoursAgo: 200).details.hasSuffix("Being deleted"))
        #expect(words(hoursAgo: 1, speech: .unavailable).shortfall == "No transcript")
        #expect(ShowWalkthroughWords.exportName(Int(now.timeIntervalSince1970 * 1_000), timeZone: calendar.timeZone) == "Walkthrough 2026-12-30 15.00")
    }
}
