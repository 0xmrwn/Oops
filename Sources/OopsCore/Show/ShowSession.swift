import Foundation

// A walkthrough as `timeline.json` holds it. The shape follows Hex's annotation package (github.com/anomalyco/hex,
// `docs/hex-annotation.md` and `crates/router/src/model.rs` at c9dc162; MIT, Copyright (c) 2026 Christopher Langton):
// one capture clock in milliseconds, places as fractions of the display, the movie's offset on that clock. It differs
// where a reader has to tell what happened from what Oops chose: a mark is a key press and nothing else, the frame
// picked for it is a separate entry with the time it was really captured at, and speech timing says how fine it is.

/// One recorded walkthrough: what was said, what was marked, where the pointer was, and the files that show it. Times
/// are milliseconds since the start (`ShowClock`) and files are paths from the walkthrough's folder.
public struct ShowSession: Codable, Equatable, Identifiable, Sendable {
    public private(set) var version = ShowFormatVersion()
    /// Also the name of its folder.
    public let id: String
    /// Milliseconds since 1970, to show when it was recorded. Nothing is timed from it.
    public let startedAtMs: Int
    public let durationMs: Int
    public let display: ShowDisplay
    public var speech: ShowSpeech
    /// Only when speech was transcribed.
    public var transcript: ShowTranscript?
    /// In the order they were made.
    public var marks: [ShowMark]
    public var pointer: [ShowPointerSample]
    public var frames: [ShowFrame]
    public var artifacts: [ShowArtifact]
    public var gaps: [ShowGap]

    public init(id: String = UUID().uuidString.lowercased(), startedAtMs: Int, durationMs: Int, display: ShowDisplay, speech: ShowSpeech,
                transcript: ShowTranscript? = nil, marks: [ShowMark] = [], pointer: [ShowPointerSample] = [], frames: [ShowFrame] = [],
                artifacts: [ShowArtifact] = [], gaps: [ShowGap] = []) {
        self.id = id; self.startedAtMs = startedAtMs; self.durationMs = durationMs; self.display = display
        self.speech = speech; self.transcript = transcript; self.marks = marks; self.pointer = pointer
        self.frames = frames; self.artifacts = artifacts; self.gaps = gaps
    }
}

/// The version of the format this Oops reads and writes. It refuses to decode as any other, whichever way a session is read.
public struct ShowFormatVersion: Codable, Equatable, Sendable {
    public static let current = 1

    public init() {}

    public init(from decoder: any Decoder) throws {
        let version = try decoder.singleValueContainer().decode(Int.self)
        guard version == Self.current else { throw ShowFormatError.unsupportedVersion(version) }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.current)
    }
}

/// What became of the narration.
public enum ShowSpeech: String, Codable, Sendable {
    case transcribed
    /// The microphone worked and nothing was said.
    case silent
    /// There may have been speech, but no transcript: no microphone, no model, or it failed.
    case unavailable
}

/// The mark key pressed once. Its number is its identity: the one on the pin, in the transcript and in file names, never
/// given to another mark, even one on the same spot of an unchanged screen.
public struct ShowMark: Codable, Equatable, Identifiable, Sendable {
    /// From 1.
    public let number: Int
    public let atMs: Int
    /// nil when the pointer was on another display.
    public let position: ShowPoint?

    public var id: Int { number }

    public init(number: Int, atMs: Int, position: ShowPoint?) { self.number = number; self.atMs = atMs; self.position = position }
}

/// Where the pointer was seen, which says nothing about what was meant.
public struct ShowPointerSample: Codable, Equatable, Sendable {
    public let atMs: Int
    /// nil when it was on another display.
    public let position: ShowPoint?

    public init(atMs: Int, position: ShowPoint?) { self.atMs = atMs; self.position = position }
}

/// A picture of the display that Oops chose, for a mark or to stand for a stretch without any.
public struct ShowFrame: Codable, Equatable, Sendable {
    /// The mark it shows; nil when Oops picked the moment itself.
    public let mark: Int?
    /// The moment asked for, then the moment the pixels were captured, which is rarely the same.
    public let requestedMs: Int
    public let capturedMs: Int
    /// The whole display, with the mark's pin drawn on it.
    public let file: ShowPath
    /// The same pixels with nothing drawn on them.
    public let cleanFile: ShowPath?
    public let detail: ShowDetail?

    public init(mark: Int?, requestedMs: Int, capturedMs: Int, file: ShowPath, cleanFile: ShowPath? = nil, detail: ShowDetail? = nil) {
        self.mark = mark; self.requestedMs = requestedMs; self.capturedMs = capturedMs
        self.file = file; self.cleanFile = cleanFile; self.detail = detail
    }
}

/// A part of a frame at the display's own resolution.
public struct ShowDetail: Codable, Equatable, Sendable {
    public let file: ShowPath
    /// The part it shows, as fractions of the display.
    public let area: ShowRect

    public init(file: ShowPath, area: ShowRect) { self.file = file; self.area = area }
}

/// One of the package's files beside the frames, and whether it can still be opened.
public struct ShowArtifact: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case readme, transcript, overview, recording }
    public enum Status: String, Codable, Sendable {
        case available
        /// Removed after its time was up.
        case expired
        /// Couldn't be recorded or written.
        case failed
    }

    public let kind: Kind
    public let status: Status
    /// Only when available.
    public let file: ShowPath?
    /// For the recording: when its first picture was taken. A moment is that much earlier in the movie.
    public let startsAtMs: Int?

    public init(kind: Kind, status: Status = .available, file: ShowPath? = nil, startsAtMs: Int? = nil) {
        self.kind = kind; self.status = status; self.file = file; self.startsAtMs = startsAtMs
    }
}

/// A stretch where something that should have been recorded wasn't.
public struct ShowGap: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable { case screen, microphone, pointer }

    public let source: Source
    public let startMs: Int
    public let endMs: Int

    public init(source: Source, startMs: Int, endMs: Int) { self.source = source; self.startMs = startMs; self.endMs = endMs }
}
