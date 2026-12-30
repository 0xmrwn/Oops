import Foundation
@testable import OopsCore
import Testing

/// What is pasted to an agent: true to the walkthrough, short, and free of what was said in it.
struct ShowHandoffTests {
    private let folder = URL(filePath: "/tmp/Été ✨/Application Support/oops/Show/a7f3", directoryHint: .isDirectory)
    private var readme: String { folder.path + "/README.md" }
    private func text(_ session: ShowSession) throws -> String { try #require(ShowHandoff.text(session, in: folder)) }

    @Test func `the canonical walkthrough`() throws {
        #expect(try text(ShowFixtures.runs().session()) == "I recorded a 24-second walkthrough with 3 marked moments. "
            + "Read my full narration and the linked images in `\(readme)`. The narrated video is in the same folder if you need it.")
    }

    @Test func `lengths and numbers of marks read as English`() throws {
        for (durationMs, marks, opening) in [(18_200, 1, "I recorded an 18-second walkthrough with 1 marked moment. "), (200, 0, "I recorded a 1-second walkthrough. "),
                                             (59_700, 0, "I recorded a walkthrough of 1 minute. "), (125_000, 2, "I recorded a walkthrough of 2 minutes 5 seconds with 2 marked moments. ")] {
            let take = ShowFixtures.runs().session()
            let session = ShowSession(id: take.id, startedAtMs: take.startedAtMs, durationMs: durationMs, display: take.display, speech: take.speech,
                                      transcript: take.transcript, marks: Array(take.marks.prefix(marks)), frames: take.frames, artifacts: take.artifacts)
            #expect(try text(session).hasPrefix(opening + "Read my full narration"))
        }
    }

    @Test func `what is missing is said and not promised`() throws {
        var session = ShowFixtures.runs().session()
        session.speech = .unavailable; session.transcript = nil
        session.frames.removeLast()
        #expect(try text(session) == "I recorded a 24-second walkthrough with 3 marked moments. It is incomplete: there is no transcript "
            + "of what I said and some pictures are missing. Look at the linked images in `\(readme)`. The narrated video is in the same folder if you need it.")

        session = ShowFixtures.runs().session()
        session.gaps = [ShowGap(source: .microphone, startMs: 1_000, endMs: 3_000)]
        let interrupted = try text(session)
        #expect(interrupted.contains("It is incomplete: part of my voice was not recorded. Read my narration and"))

        session.gaps = []; session.speech = .silent; session.transcript = nil
        #expect(try text(session).contains("I said nothing in it. Look at the linked images in"))
        #expect(try !text(session).contains("narrat") && !text(session).contains("incomplete"))
    }

    @Test func `an expired video isn't offered`() throws {
        var session = ShowFixtures.runs().session()
        session.artifacts = session.artifacts.map { $0.kind == .recording ? ShowArtifact(kind: .recording, status: .expired, file: nil) : $0 }
        #expect(try text(session).hasSuffix("README.md`. The video was deleted since."))
        session.speech = .unavailable; session.transcript = nil; session.frames = []
        #expect(ShowHandoff.text(session, in: folder) == nil, "nothing is left to read")
    }

    @Test func `a backtick in the path stays in the path`() throws {
        let odd = URL(filePath: "/tmp/a`b", directoryHint: .isDirectory)
        #expect(try #require(ShowHandoff.text(ShowFixtures.runs().session(), in: odd)).contains("in `` /tmp/a`b/README.md ``."))
    }

    @Test func `a missing overview is told, as in the capsule`() throws {
        var session = ShowFixtures.runs().session()
        session.artifacts = session.artifacts.map { $0.kind == .overview ? ShowArtifact(kind: .overview, status: .failed, file: nil) : $0 }
        #expect(session.shortfall == .pictures)
        #expect(try text(session).contains("It is incomplete: some pictures are missing. Read my full narration"))
    }

    @Test func `copying again tells what the store still has`() throws {
        try ShowStoreFixture.run { fixture in
            let folder = try fixture.add("one")
            #expect(try fixture.store.handoff("one") == ShowHandoff.text(ShowStoreFixture.session("one"), in: folder))
            fixture.now.value += 30 * ShowStoreFixture.hour
            #expect(try fixture.store.cleanUp().expired == ["one"])
            #expect(try fixture.store.handoff("one")?.hasSuffix("README.md`. The video was deleted since.") == true)
            try fixture.store.delete("one")
            #expect(try fixture.store.handoff("one") == nil)
            #expect(try fixture.store.handoff("../outside") == nil)
        }
    }

    @Test func `files taken out of the folder aren't promised`() throws {
        try ShowStoreFixture.run { fixture in
            let folder = try fixture.add("one")
            for file in ["recording.mp4", "transcript.md"] { try FileManager.default.removeItem(at: folder.appending(path: file)) }
            let text = try #require(try fixture.store.handoff("one"))
            #expect(text.contains("there is no transcript of what I said") && text.contains("Look at the linked images") && text.hasSuffix("The video was deleted since."))
            try FileManager.default.removeItem(at: folder.appending(path: "frames"))
            #expect(try fixture.store.handoff("one") == nil, "nothing is left to read")
        }
    }

    @Test func `one in use can't be told for now, which isn't being gone`() throws {
        try ShowStoreFixture.run { fixture in
            let held = try ShowDirectory(fixture.add("one"))
            #expect(try held.lock(.exclusive, patience: .zero))
            #expect(throws: ShowStoreError.inUse) { try fixture.store.handoff("one") }
            held.unlock()
            #expect(try fixture.store.handoff("one") != nil)
        }
    }
}
