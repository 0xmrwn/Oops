import Foundation
@testable import OopsCore

/// A synthetic walkthrough to replay: what the Mac would have reported (host uptime, global points) and what the speech
/// model would have returned, turned into a session the way a recorder has to. Nothing in it was recorded.
struct ShowTake {
    var origin = CaptureInstant(nanoseconds: 912_345_678_901_234)
    var display: ShowDisplay
    var durationMs: Int
    var speech = ShowSpeech.transcribed
    var transcript: ShowTranscript?
    /// The mark key's presses, and where the pointer was, in global points.
    var marks: [(at: CaptureInstant, pointer: CGPoint)] = []
    var pointer: [(at: CaptureInstant, location: CGPoint)] = []
    var gaps: [ShowGap] = []

    /// `ms` after the start, a little into that millisecond as a real event would be.
    func instant(_ ms: Int) -> CaptureInstant { origin + .milliseconds(ms) + .microseconds(370) }

    /// The session with the files a finished package would list. Each mark has a frame of its own, captured up to one
    /// frame (at 20 a second) before the key press.
    func session() -> ShowSession {
        let clock = ShowClock(origin: origin)
        let made = marks.enumerated().map { index, press in
            ShowMark(number: index + 1, atMs: clock.milliseconds(at: press.at) ?? 0, position: display.point(atGlobal: press.pointer))
        }
        let frames = made.map { mark in
            ShowFrame(mark: mark.number, requestedMs: mark.atMs, capturedMs: mark.atMs / 50 * 50, file: .fixture("frames/mark-\(mark.number).jpg"),
                      cleanFile: .fixture("frames/mark-\(mark.number)-clean.jpg"),
                      detail: ShowDetail(file: .fixture("details/mark-\(mark.number).png"), area: ShowRect(x: 0.25, y: 0, width: 0.5, height: 0.5)))
        }
        return ShowSession(
            id: "fixture", startedAtMs: 1_798_000_000_000, durationMs: durationMs, display: display, speech: speech, transcript: transcript,
            marks: made,
            pointer: pointer.map { ShowPointerSample(atMs: clock.milliseconds(at: $0.at) ?? 0, position: display.point(atGlobal: $0.location)) },
            frames: frames.isEmpty ? [ShowFrame(mark: nil, requestedMs: durationMs / 2, capturedMs: durationMs / 2, file: .fixture("frames/middle.jpg"))] : frames,
            artifacts: [
                ShowArtifact(kind: .readme, file: .fixture("README.md")), ShowArtifact(kind: .transcript, file: .fixture("transcript.md")),
                ShowArtifact(kind: .overview, file: .fixture("overview.jpg")),
                ShowArtifact(kind: .recording, file: .fixture("recording.mp4"), startsAtMs: 120)
            ],
            gaps: gaps
        )
    }
}

/// The runs page the canonical walkthrough shows, in points on its 1440 × 900 display. The table sits still until
/// Filters is opened at 15 s, starts to move 150 ms later and rests 64 points lower at 400 ms: a jump that two stills
/// taken before and after it don't explain.
enum ShowRunsPage {
    static let display = ShowDisplay(bounds: ShowRect(x: 0, y: 0, width: 1_440, height: 900), pixelWidth: 2_880, pixelHeight: 1_800)
    static let compare = CGRect(x: 1_040, y: 120, width: 88, height: 32)
    static let export = CGRect(x: 1_140, y: 120, width: 80, height: 32)
    static let filters = CGRect(x: 1_240, y: 120, width: 88, height: 32)

    /// All that ever changes on the page: how far down the table starts.
    static func tableTop(atMs milliseconds: Int) -> Double {
        let progress = min(max(Double(milliseconds - 15_150) / 250, 0), 1)
        return 200 + 64 * progress
    }
}

enum ShowFixtures {
    static let narration = "I’m on the runs page. Can we move this next to that? Actually, leave them where they are. "
        + "Watch what happens when I open Filters. See how the table jumps? That’s the only thing I want fixed."

    /// When each word of `narration` starts.
    private static let starts = [400, 650, 800, 950, 1_250, 2_600, 2_800, 3_000, 4_100, 4_600, 4_850, 5_450, 7_200, 7_900, 8_200, 8_400, 8_650,
                                 8_850, 11_600, 11_900, 12_150, 12_650, 12_900, 13_100, 14_800, 17_300, 17_550, 17_750, 17_900, 18_250, 20_100,
                                 20_400, 20_550, 20_800, 21_050, 21_200, 21_450]

    static let words = ranges(of: narration.split(separator: " ").map(String.init), in: narration, starts: starts)
    static let segments = ranges(of: ["I’m on the runs page.", "Can we move this next to that?", "Actually, leave them where they are.",
                                      "Watch what happens when I open Filters.", "See how the table jumps?", "That’s the only thing I want fixed."],
                                 in: narration, starts: [400, 2_600, 7_200, 11_600, 17_300, 20_100], lasting: 2_000)

    /// Two controls pointed at on an unchanged screen, a retraction, then a jump: marks on Compare at 4.2 s, Export at
    /// 5.6 s and Filters at 15 s.
    static func runs(transcript: ShowTranscript? = nil) -> ShowTake {
        var take = ShowTake(display: ShowRunsPage.display, durationMs: 24_000)
        take.transcript = transcript ?? ShowTranscript(text: narration, timing: .words, ranges: words, durationMs: 24_000)
        let targets = [(4_200, ShowRunsPage.compare), (5_600, ShowRunsPage.export), (15_000, ShowRunsPage.filters)]
        take.marks = targets.map { (take.instant($0.0), CGPoint(x: $0.1.midX, y: $0.1.midY)) }
        take.pointer = [(take.instant(0), CGPoint(x: 700, y: 500))] + targets.map { (take.instant($0.0 - 100), CGPoint(x: $0.1.midX, y: $0.1.midY)) }
        return take
    }

    /// A cable 3 pixels wide in a dense scene on a 4K display above and to the left of the main one, then a reference
    /// window after orbiting. The model timed segments only.
    static let cable = CGPoint(x: -1_279.25, y: -420.25)
    static func scene() -> ShowTake {
        let text = "This cable goes through the housing. It should run like it does here."
        var take = ShowTake(display: ShowDisplay(bounds: ShowRect(x: -1_920, y: -1_080, width: 1_920, height: 1_080), pixelWidth: 3_840, pixelHeight: 2_160),
                            durationMs: 18_000)
        let segments = ranges(of: ["This cable goes through the housing.", "It should run like it does here."], in: text, starts: [1_000, 11_000], lasting: 3_000)
        take.transcript = ShowTranscript(text: text, timing: .segments, ranges: segments, durationMs: take.durationMs)
        take.marks = [(take.instant(1_600), cable), (take.instant(13_400), CGPoint(x: -300, y: -900))]
        // Orbiting, with the pointer leaving the display on the way.
        take.pointer = [(4_000, -1_279.25), (5_000, -900), (6_000, -400), (7_000, 50), (8_000, -300)].map { (take.instant($0.0), CGPoint(x: $0.1, y: -420.25)) }
        return take
    }

    /// Nobody marked anything, no transcript came, and the screen and the microphone each dropped out for a while.
    static func unmarked() -> ShowTake {
        var take = ShowTake(display: ShowRunsPage.display, durationMs: 9_000, speech: .unavailable)
        take.gaps = [ShowGap(source: .screen, startMs: 3_000, endMs: 4_500), ShowGap(source: .microphone, startMs: 3_000, endMs: 9_000)]
        return take
    }

    /// `pieces` found in `text` one after the other, each starting at its time and lasting `lasting` at most.
    static func ranges(of pieces: [String], in text: String, starts: [Int], lasting: Int = 250) -> [ShowTextRange] {
        var from = text.startIndex
        return zip(pieces, zip(starts, starts.dropFirst() + [Int.max])).map { piece, time in
            guard let found = text.range(of: piece, range: from..<text.endIndex) else { preconditionFailure("\(piece) isn't in the text") }
            from = found.upperBound
            return ShowTextRange(offset: text.unicodeScalars.distance(from: text.startIndex, to: found.lowerBound), text: piece,
                                 startMs: time.0, endMs: min(time.0 + lasting, time.1))
        }
    }
}

extension ShowPath {
    static func fixture(_ path: String) -> ShowPath {
        guard let path = ShowPath(rawValue: path) else { preconditionFailure("unsafe path: \(path)") }
        return path
    }
}
