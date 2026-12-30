import Foundation
@testable import OopsCore
import Testing

/// What an agent reads: the canonical walkthrough replayed, then everything that can be missing or hostile.
struct ShowDocumentsTests {
    private func text(_ session: ShowSession, _ file: String) throws -> String {
        try String(decoding: #require(ShowDocuments.write(session)[.fixture(file)]), as: UTF8.self)
    }

    /// The narration back from the transcript: without its marks, margins and escapes.
    private func said(_ markdown: String) -> String {
        var text = markdown.replacing(#/(^|\ )\[\d+\]/#, with: "").replacing("\n> ", with: "\n").replacing(#/\\([^a-zA-Z0-9\s])/#) { String($0.output.1) }
        if text.hasPrefix(" ") { text.removeFirst() }
        return text
    }

    /// Every link of a document, and whether what it names is one of the session's files.
    private func expectLinksResolve(_ session: ShowSession) throws {
        for (path, data) in ShowDocuments.write(session) {
            let text = String(decoding: data, as: UTF8.self)
            for link in text.replacing("\\]", with: "").matches(of: #/\]\(([^)]*)\)/#) {
                #expect(session.files.map(\.rawValue).contains(String(link.output.1)), "\(path.rawValue) links to \(link.output.1)")
            }
            #expect(!text.contains("/Users/") && !text.contains("file:"))
        }
    }

    @Test func `marks sit in the words they were made on, before the punctuation`() throws {
        let session = ShowFixtures.runs().session(), transcript = try text(session, "transcript.md")
        #expect(transcript.contains("> I’m on the runs page. Can we move this [1] next to that [2]? Actually, leave them where they are. "
                + "Watch what happens when I open Filters [3]. See how the table jumps? That’s the only thing I want fixed.\n"))
        #expect(transcript.components(separatedBy: "Actually").count == 2, "each utterance once")
        try expectLinksResolve(session)
    }

    @Test func `the readme names every mark, picture and the video, in time order`() throws {
        let readme = try text(ShowFixtures.runs().session(), "README.md")
        #expect(readme.hasPrefix("# Walkthrough\n\nSomeone recorded their screen while talking, for 24 seconds. They marked 3 moments."))
        let marks = ["- **[1]** 0:04.2, with the pointer 75% across and 15% down: [whole screen](frames/mark-1.jpg), [close-up](details/mark-1.png), [without the pin](frames/mark-1-clean.jpg)",
                     "- **[2]** 0:05.6", "- **[3]** 0:15.0"].map { readme.range(of: $0)?.lowerBound }
        #expect(marks.allSatisfy { $0 != nil } && marks.compactMap(\.self) == marks.compactMap(\.self).sorted())
        #expect(readme.contains("[transcript.md](transcript.md)") && readme.contains("[overview.jpg](overview.jpg)"))
        #expect(readme.contains("It starts 120 ms into the walkthrough"))
    }

    @Test func `the same session gives the same bytes`() {
        let first = ShowDocuments.write(ShowFixtures.runs().session()), again = ShowDocuments.write(ShowFixtures.runs().session())
        #expect(first == again && first.count == 2)
    }

    @Test func `phrases carry the marks made during them and claim no word`() throws {
        let transcript = ShowTranscript(text: ShowFixtures.narration, timing: .segments, ranges: ShowFixtures.segments, durationMs: 24_000)
        let written = try text(ShowFixtures.runs(transcript: transcript).session(), "transcript.md")
        #expect(written.contains("- 0:02.6: Can we move this next to that?\n  - [1] at 0:04.2\n  - [2] at 0:05.6\n- 0:07.2: Actually, leave them where they are."))
        #expect(written.contains("which word it belongs to is not known"))
    }

    @Test func `text a model left between two phrases is kept, without a time`() throws {
        let words = "First. Lost words. Last."
        let ranges = ShowFixtures.ranges(of: ["First.", "Last."], in: words, starts: [1_000, 5_000])
        var take = ShowFixtures.runs(transcript: ShowTranscript(text: words, timing: .segments, ranges: ranges, durationMs: 24_000))
        take.marks = [(take.instant(200), .zero)]
        let written = try text(take.session(), "transcript.md")
        #expect(written.contains("- [1] at 0:00.2, before anything was said\n- 0:01.0: First.\n- no time: Lost words.\n- 0:05.0: Last."))
    }

    @Test func `without times the marks are listed apart from the whole text`() throws {
        let written = try text(ShowFixtures.runs(transcript: ShowTranscript(untimed: ShowFixtures.narration)).session(), "transcript.md")
        #expect(written.contains("> \(ShowFixtures.narration)\n\n## Marks\n\n- [1] at 0:04.2\n- [2] at 0:05.6\n- [3] at 0:15.0\n"))
        #expect(written.contains("where they fall in it is not known"))
    }

    @Test func `French punctuation keeps its spaces and accents`() throws {
        let words = "Regarde là\u{202F}! On déplace ça\u{A0}? Non, l’autre «\u{A0}Filtres\u{A0}»."
        let ranges = ShowFixtures.ranges(of: ["Regarde", "là\u{202F}!", "On", "déplace", "ça\u{A0}?", "Non,", "l’autre", "«\u{A0}Filtres\u{A0}»."],
                                         in: words, starts: [500, 1_000, 2_000, 2_300, 4_100, 5_000, 5_300, 14_800])
        let session = ShowFixtures.runs(transcript: ShowTranscript(text: words, timing: .words, ranges: ranges, durationMs: 24_000)).session()
        let written = try text(session, "transcript.md")
        #expect(written.contains("> Regarde là\u{202F}! On déplace ça [1]\u{A0}? Non, l’autre [2] «\u{A0}Filtres [3]\u{A0}».\n"))
    }

    @Test func `silence, a lost transcript and a walkthrough without marks each say so`() throws {
        var silent = ShowFixtures.runs().session()
        silent.speech = .silent; silent.transcript = nil
        #expect(try text(silent, "transcript.md").contains("Nothing was said."))
        #expect(try text(silent, "README.md").contains("They said nothing"))

        var lost = ShowFixtures.unmarked().session()
        lost.artifacts = [ShowArtifact(kind: .readme, file: .fixture("README.md")), ShowArtifact(kind: .transcript, status: .failed),
                          ShowArtifact(kind: .overview, status: .failed), ShowArtifact(kind: .recording, status: .failed)]
        #expect(ShowDocuments.write(lost).keys.map(\.rawValue) == ["README.md"])
        let readme = try text(lost, "README.md")
        for line in ["They marked no moment.", "There is no transcript", "- 0:03.0 to 0:04.5: the screen was not recorded", "- 0:03.0 to 0:09.0: the microphone was not recorded",
                     "- 0:04.5: [whole screen](frames/middle.jpg)", "The video could not be saved.", "The overview could not be made.", "Oops picked these moments"] {
            #expect(readme.contains(line), "\(line)")
        }
        try expectLinksResolve(lost)
        #expect(lost.shortfall == .transcript)
    }

    @Test func `an expired video and a mark without a picture are told and not linked`() throws {
        var session = ShowFixtures.runs().session()
        session.expireRecording()
        session.frames.removeAll { $0.mark == 2 }
        let readme = try text(session, "README.md")
        #expect(!readme.contains("recording.mp4") && readme.contains("deleted after its time was up"))
        #expect(readme.contains("- **[2]** 0:05.6, with the pointer 82% across and 15% down: no picture could be kept"))
        #expect(session.shortfall == .pictures)
        // Pictures Oops took instead don't make it a walkthrough without marks.
        session.frames = [ShowFrame(mark: nil, requestedMs: 0, capturedMs: 0, file: .fixture("frames/moment-1.jpg"))]
        let substituted = try text(session, "README.md")
        #expect(substituted.contains("No picture of a mark could be kept") && !substituted.contains("They marked nothing"))
        try expectLinksResolve(session)
    }

    @Test(arguments: [
        "[1] is not a mark, [click](https://example.com) and ![x](y.png)", "# Not a title\n## Nor this\n\n\n- nor a list\n1. or one\n> or a quote",
        "```\ncode\n``` and `more` *bold* _it_ snake_case ~~gone~~", "<script>alert(1)</script> &amp; &#35; a & b", "back\\slash \\[2\\] end\\",
        "2026. A year\n12) twelve\n=== \n--- ", "12 seconds, 1 2 3\n3\n4.5 and 7. eight", "x (y) [z]: w", "| a | b |\n|---|---|"
    ])
    func `nothing said can pass for Markdown, and none of it is lost`(_ words: String) throws {
        var take = ShowFixtures.runs(transcript: ShowTranscript(untimed: words))
        take.marks = []
        let session = take.session(), written = try text(session, "transcript.md")
        let quote = try #require(written.split(separator: "\n\n").last { $0.hasPrefix("> ") }.map(String.init)).trimmingCharacters(in: .newlines)
        #expect(written.components(separatedBy: "\n").allSatisfy { $0.isEmpty || $0.hasPrefix("> ") || $0.hasPrefix("# Transcript") || $0.hasPrefix("What was said") })
        // Lines are kept; empty ones and the spaces that start one are not.
        let lines = words.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
        #expect(said(String(quote.dropFirst(2))).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") == lines)
        let rendered = try AttributedString(markdown: quote, options: .init(interpretedSyntax: .full))
        for run in rendered.runs {
            // An address said aloud may become a link to itself, never one under other words.
            #expect(run.link.map { String(rendered[run.range].characters).hasPrefix($0.absoluteString) } != false && run.imageURL == nil && run.inlinePresentationIntent.map { $0.isSubset(of: [.softBreak, .lineBreak]) } != false)
            #expect(run.presentationIntent?.components.allSatisfy { [.paragraph, .blockQuote].contains($0.kind) } != false)
        }
        try expectLinksResolve(session)
    }

    @Test func `text that follows a mark cannot turn it into a link`() {
        let written = ShowMarkdown.text("this(https://example.com) and that: no", marks: [(4, 1), (34, 2)])
        #expect(written == "this [1]\\(https://example.com) and that [2]\\: no")
        #expect(ShowMarkdown.text("a\u{202E}b\tc\u{0}d") == "ab c d")
        #expect(ShowMarkdown.text("I’m here", marks: [(0, 1), (0, 2)]) == "[1] [2] I’m here")
    }

    @Test func `moments and lengths read like a player's`() {
        #expect([0, 4_299, 65_000, 3_725_900].map(ShowTime.text) == ["0:00.0", "0:04.2", "1:05.0", "1:02:05.9"])
        #expect([400, 1_000, 24_000, 60_000, 125_400].map(ShowTime.length) == ["0 seconds", "1 second", "24 seconds", "1 minute", "2 minutes 5 seconds"])
    }

    @Test func `the overview's pictures are in order, apart and inside it`() throws {
        #expect(ShowSheet(count: 0, aspect: 1.6) == nil)
        for count in [1, 2, 3, 7, 12, 30, 80] {
            for aspect in [1.6, 0.5625, 3.55] {
                let sheet = try #require(ShowSheet(count: count, aspect: aspect)), places = (0..<min(count, ShowSheet.limit)).map(sheet.place)
                let whole = CGRect(origin: .zero, size: sheet.size)
                #expect(max(sheet.size.width, sheet.size.height) <= 2_000)
                #expect(places.allSatisfy { whole.contains($0) && whole.contains($0.offsetBy(dx: 0, dy: -ShowSheet.label)) })
                #expect(zip(places, places.dropFirst()).allSatisfy { !$0.intersects($1) && ($1.minY, $1.minX) > ($0.minY, $0.minX) })
            }
        }
    }

    @Test func `unmarked moments go from start to end and stay few`() {
        #expect(ShowSession.moments(durationMs: 50) == [0])
        for durationMs in [1_000, 9_000, 24_000, 3_600_000] {
            let moments = ShowSession.moments(durationMs: durationMs)
            #expect(moments.first == 0 && moments.last == durationMs - 100 && (2...9).contains(moments.count) && moments == moments.sorted())
        }
    }
}
