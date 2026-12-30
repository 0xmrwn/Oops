import Foundation
@testable import OopsCore
import Testing

/// `timeline.json`: what is written, what is read back, and what is refused.
struct ShowSessionTests {
    @Test func `walkthroughs come back as they were`() throws {
        for take in [ShowFixtures.runs(), ShowFixtures.runs(transcript: ShowTranscript(untimed: ShowFixtures.narration)), ShowFixtures.scene(),
                     ShowFixtures.unmarked()] {
            let session = take.session(), data = try session.encoded()
            let back = try ShowSession(json: data)
            #expect(back == session)
            #expect(try back.encoded() == data, "written the same every time")
        }
    }

    @Test func `the narration keeps its retraction, accents and punctuation`() throws {
        let runs = try ShowSession(json: ShowFixtures.runs().session().encoded())
        #expect(runs.transcript?.text == ShowFixtures.narration)
        #expect(runs.transcript?.text.contains("Actually, leave them where they are.") == true)

        // French spacing, a decomposed accent, repeated words and an emoji made of several code points.
        let text = "Non\u{00A0}! Le bouton, le bouton «\u{202F}Exporter\u{202F}», de\u{0301}place-le ici\u{202F}: 👩‍💻 d’accord ?"
        let ranges = ShowFixtures.ranges(of: ["Non\u{00A0}!", "Le", "bouton,", "le", "bouton", "de\u{0301}place-le", "👩‍💻", "d’accord ?"], in: text,
                                         starts: Array(stride(from: 0, to: 4_000, by: 500)))
        var take = ShowFixtures.runs(transcript: ShowTranscript(text: text, timing: .words, ranges: ranges, durationMs: 24_000))
        take.marks = []
        let back = try #require(try ShowSession(json: take.session().encoded()).transcript)
        #expect(back.timing == .words && back.ranges == ranges)
        #expect(back.text.unicodeScalars.elementsEqual(text.unicodeScalars), "code point for code point, not only equal when composed")
    }

    @Test func `the file reads without oops`() throws {
        let session = ShowSession(
            id: "a7f3", startedAtMs: 1_798_000_000_000, durationMs: 2_000, display: ShowRunsPage.display, speech: .transcribed,
            transcript: ShowTranscript(text: "Move this", timing: .words, ranges: [ShowTextRange(offset: 5, text: "this", startMs: 400, endMs: 650)], durationMs: 2_000),
            marks: [ShowMark(number: 1, atMs: 500, position: ShowPoint(x: 0.75, y: 0.125))],
            pointer: [ShowPointerSample(atMs: 500, position: nil)],
            frames: [ShowFrame(mark: 1, requestedMs: 500, capturedMs: 480, file: .fixture("frames/mark-1.jpg"))],
            artifacts: [ShowArtifact(kind: .recording, status: .expired, startsAtMs: 120)],
            gaps: [ShowGap(source: .microphone, startMs: 1_500, endMs: 2_000)]
        )
        let expected = """
        {"version": 1, "id": "a7f3", "startedAtMs": 1798000000000, "durationMs": 2000,
         "display": {"bounds": {"x": 0, "y": 0, "width": 1440, "height": 900}, "pixelWidth": 2880, "pixelHeight": 1800},
         "speech": "transcribed",
         "transcript": {"text": "Move this", "timing": "words", "ranges": [{"offset": 5, "text": "this", "startMs": 400, "endMs": 650}]},
         "marks": [{"number": 1, "atMs": 500, "position": {"x": 0.75, "y": 0.125}}],
         "pointer": [{"atMs": 500}],
         "frames": [{"mark": 1, "requestedMs": 500, "capturedMs": 480, "file": "frames/mark-1.jpg"}],
         "artifacts": [{"kind": "recording", "status": "expired", "startsAtMs": 120}],
         "gaps": [{"source": "microphone", "startMs": 1500, "endMs": 2000}]}
        """
        let written = try JSONSerialization.jsonObject(with: session.encoded()) as? NSDictionary
        #expect(try written == JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary)
    }

    @Test func `another version is refused before anything else is read`() {
        #expect(throws: ShowFormatError.unsupportedVersion(2)) { try ShowSession(json: Data(#"{"version": 2, "marks": "a new shape"}"#.utf8)) }
        #expect(throws: ShowFormatError.unsupportedVersion(2), "however it is decoded") {
            try JSONDecoder().decode(ShowSession.self, from: edited { $0["version"] = 2; $0["added"] = "later" })
        }
        #expect(throws: ShowFormatError.unsupportedVersion(0)) { try ShowSession(json: Data(#"{"version": 0}"#.utf8)) }
        #expect(throws: ShowFormatError.unreadable(at: "version")) { try ShowSession(json: Data("{}".utf8)) }
        #expect(throws: ShowFormatError.unreadable(at: "")) { try ShowSession(json: Data("not json".utf8)) }
    }

    @Test(arguments: ["", "/etc/passwd", "../other/README.md", "frames/../../x.jpg", "frames//x.jpg", "frames/", "./x.jpg", "~/x.jpg", ".hidden", "frames/.x",
                      "file:///x.jpg", "https://example.com/x.jpg", "C:\\x.jpg", "a b.jpg", "x.jpg)", "a%2e%2e.jpg", "é.jpg", "x\u{0}.jpg", "x\n.jpg"])
    func `a path that could leave the folder is refused`(path: String) throws {
        #expect(ShowPath(rawValue: path) == nil)
        let json = try edited { $0["frames"] = [["mark": 1, "requestedMs": 0, "capturedMs": 0, "file": path]] }
        #expect(throws: ShowFormatError.unreadable(at: "frames.0.file")) { try ShowSession(json: json) }
    }

    @Test func `a safe path stays in the folder`() throws {
        let path = try #require(ShowPath(rawValue: "details/mark-12_b.2.png"))
        #expect(path.url(in: URL(filePath: "/tmp/Mes démos/a7f3")).path(percentEncoded: false) == "/tmp/Mes démos/a7f3/details/mark-12_b.2.png")
    }

    @Test func `transcript ranges that don't fit cost the timing, never the text`() {
        let text = "Move this, this"
        func timing(_ ranges: [ShowTextRange], _ timing: ShowTranscript.Timing = .words) -> ShowTranscript.Timing {
            let transcript = ShowTranscript(text: text, timing: timing, ranges: ranges, durationMs: 1_000)
            #expect(transcript.text == text)
            #expect((transcript.timing == .untimed) == transcript.ranges.isEmpty)
            return transcript.timing
        }
        func range(_ offset: Int, _ text: String, _ start: Int = 0, _ end: Int = 100) -> ShowTextRange {
            ShowTextRange(offset: offset, text: text, startMs: start, endMs: end)
        }
        #expect(timing([range(0, "Move"), range(5, "this"), range(11, "this")]) == .words)
        #expect(timing([]) == .untimed)
        #expect(timing([range(0, "Move")], .untimed) == .untimed)
        for bad in [[range(1, "Move")], [range(0, "")], [range(-1, "Move")], [range(.max, "Move")], [range(11, "this one")],
                    [range(11, "this"), range(5, "this")], [range(5, "this"), range(5, "this")],
                    [range(0, "Move", 200, 300), range(5, "this", 100, 300)], [range(0, "Move", 200, 100)], [range(0, "Move", -1, 100)],
                    [range(0, "Move", 0, 1_001)]] {
            #expect(timing(bad) == .untimed, "\(bad)")
        }
    }

    @Test func `a file that contradicts itself is refused, not repaired`() throws {
        let cases: [(ShowInconsistency, (inout [String: Any]) -> Void)] = [
            (.id, { $0["id"] = "../a7f3" }),
            (.duration, { $0["durationMs"] = -1 }),
            (.display, { $0["display"] = ["bounds": ["x": 0, "y": 0, "width": 0, "height": 900], "pixelWidth": 1, "pixelHeight": 1] }),
            (.display, { $0["display"] = ["bounds": ["x": 0, "y": 0, "width": 1, "height": 1], "pixelWidth": Int.max, "pixelHeight": 1] }),
            (.transcript, { $0["speech"] = "silent" }),
            (.transcript, { $0["transcript"] = nil }),
            (.transcript, { $0["transcript"] = ["text": "a", "timing": "words", "ranges": [["offset": 1, "text": "a", "startMs": 0, "endMs": 1]]] }),
            (.marks, { $0["marks"] = [["number": 1, "atMs": 0], ["number": 1, "atMs": 1]] }),
            (.marks, { $0["marks"] = [["number": 1, "atMs": 5], ["number": 2, "atMs": 1]] }),
            (.marks, { $0["marks"] = [["number": 1, "atMs": 24_001]] }),
            (.marks, { $0["marks"] = [["number": 1, "atMs": 0, "position": ["x": 1.2, "y": 0]]] }),
            (.pointer, { $0["pointer"] = [["atMs": -1]] }),
            (.frames, { $0["marks"] = [] }),
            (.frames, { $0["frames"] = [["mark": 1, "requestedMs": 0, "capturedMs": 24_001, "file": "a.jpg"]] }),
            (.artifacts, { $0["artifacts"] = [["kind": "recording", "status": "available"]] }),
            (.artifacts, { $0["artifacts"] = [["kind": "recording", "status": "expired", "file": "recording.mp4"]] }),
            (.gaps, { $0["gaps"] = [["source": "screen", "startMs": 5, "endMs": 5]] })
        ]
        for (index, (part, edit)) in cases.enumerated() {
            let json = try edited(edit)
            #expect(throws: ShowFormatError.inconsistent(part), "case \(index)") { try ShowSession(json: json) }
        }
    }

    @Test func `nothing inconsistent is written`() {
        var session = ShowFixtures.runs().session()
        session.marks.append(ShowMark(number: 3, atMs: 16_000, position: nil))
        #expect(throws: ShowFormatError.inconsistent(.marks)) { try session.encoded() }
    }

    @Test func `missing files are named and the rest still reads`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "show \(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = ShowFixtures.runs().session()
        #expect(session.files.count == 13)
        for file in session.files where !["recording.mp4", "details/mark-2.png"].contains(file.rawValue) {
            try FileManager.default.createDirectory(at: file.url(in: folder).deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file.url(in: folder))
        }
        // Something in a file's place that isn't the file.
        try FileManager.default.createDirectory(at: ShowPath.fixture("recording.mp4").url(in: folder), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: ShowPath.fixture("details/mark-2.png").url(in: folder),
                                                   withDestinationURL: ShowPath.fixture("README.md").url(in: folder))
        let back = try ShowSession(json: session.encoded())
        #expect(back.missingFiles(in: folder).map(\.rawValue) == ["recording.mp4", "details/mark-2.png"])
        #expect(back.transcript?.text == ShowFixtures.narration)

        // Once its time is up, the recording is no longer promised.
        var expired = back
        expired.artifacts = back.artifacts.map { $0.kind == .recording ? ShowArtifact(kind: .recording, status: .expired, startsAtMs: $0.startsAtMs) : $0 }
        #expect(try ShowSession(json: expired.encoded()).missingFiles(in: folder).map(\.rawValue) == ["details/mark-2.png"])
    }

    /// The canonical walkthrough's file with something changed in it.
    private func edited(_ edit: (inout [String: Any]) -> Void) throws -> Data {
        var json = try #require(try JSONSerialization.jsonObject(with: ShowFixtures.runs().session().encoded()) as? [String: Any])
        edit(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }
}
