import Foundation

/// One line of the dictation debug log: a dictation with the audio the speech model heard, or a later cleanup of the
/// text it wrote. Lines are versioned, `kind`-tagged JSON, as Fix's debug log writes them, so the same tooling reads both.
public enum DictationDebugEntry: Codable, Sendable, Equatable {
    case dictation(DictationDebugRecord)
    case cleanup(DictationDebugCleanup)

    public static let version = 1

    private enum CodingKeys: String, CodingKey { case v, kind }
    private enum Kind: String, Codable { case dictation, cleanup }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .dictation: self = .dictation(try DictationDebugRecord(from: decoder))
        case .cleanup: self = .cleanup(try DictationDebugCleanup(from: decoder))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.version, forKey: .v)
        switch self {
        case .dictation(let record): try container.encode(Kind.dictation, forKey: .kind); try record.encode(to: encoder)
        case .cleanup(let cleanup): try container.encode(Kind.cleanup, forKey: .kind); try cleanup.encode(to: encoder)
        }
    }

    var date: Date {
        switch self { case .dictation(let record): record.date; case .cleanup(let cleanup): cleanup.date }
    }
}

/// Everything a transcriber's fine-tune needs from one dictation: what was said (the audio), what the model heard
/// (`raw`) and what Oops wrote (`written`), with the steps between them.
public struct DictationDebugRecord: Codable, Sendable, Equatable {
    /// `written`: the field read the words back; `unconfirmed`: sent, unread; `copied`: no text field, kept for Copy;
    /// `empty`: the model heard no words; `failed`: transcription failed; `cancelled`: the insert was cancelled.
    public enum Outcome: String, Codable, Sendable { case written, unconfirmed, copied, empty, failed, cancelled }

    /// The audio as the speech model received it.
    public struct Audio: Codable, Sendable, Equatable {
        /// Relative to the log's folder.
        public var file: String
        public var sampleRate: Int
        public var channels: Int
        /// `pcm_f32le`: the model's own samples, unconverted.
        public var format: String
        public var frames: Int
    }

    /// Milliseconds per step; nil when the step didn't run.
    public struct Timings: Codable, Sendable, Equatable {
        public var transcription: Int?
        /// The vocabulary, the small cleanups and, at AI, the cleanup model.
        public var cleanup: Int?
        public var insert: Int?
        /// From the release to the end of the dictation.
        public var total: Int?
        public init(transcription: Int? = nil, cleanup: Int? = nil, insert: Int? = nil, total: Int? = nil) {
            self.transcription = transcription; self.cleanup = cleanup; self.insert = insert; self.total = total
        }
    }

    public var id: UUID
    public var date: Date
    /// The app in front when the dictation ended; filled in by the app.
    public var app: DebugAttempt.App?
    /// The speech model's name, as history shows it.
    public var model: String?
    /// `local`, or `openai` for the hosted engine.
    public var engine: String
    /// The language hint the model ran with; nil for automatic.
    public var language: String?
    /// The Clean up level the dictation ran at (`off`, `basic`, `ai`...).
    public var cleanup: String?
    /// Set by the store once the audio is on disk.
    public var audio: Audio?
    /// How long the microphone listened, the measurement history keeps.
    public var durationMs: Int
    /// The speech model's transcript, untouched.
    public var raw: String?
    /// The transcript after the vocabulary and the small cleanups, before any cleanup model.
    public var prepared: String?
    /// The text Oops wrote (or kept for Copy).
    public var written: String?
    /// The cleanup model failed, so `written` is `prepared`.
    public var cleanupFailed: Bool?
    public var outcome: Outcome
    public var error: String?
    public var timings: Timings

    public init(id: UUID = UUID(), date: Date = Date(), engine: String = "local", durationMs: Int = 0, outcome: Outcome = .failed,
                timings: Timings = .init()) {
        self.id = id; self.date = date; self.engine = engine; self.durationMs = durationMs; self.outcome = outcome; self.timings = timings
    }
}

/// "Clean up with AI" replaced a dictation's written text later: the better answer key, when there is one.
public struct DictationDebugCleanup: Codable, Sendable, Equatable {
    public var dictation: UUID
    public var date: Date
    public var text: String
    public init(dictation: UUID, date: Date = Date(), text: String) { self.dictation = dictation; self.date = date; self.text = text }
}

/// The samples as a WAV file of 32-bit float PCM, mono, lossless at the model's rate.
public enum DictationWAV {
    public static func encode(_ samples: [Float], sampleRate: Int) -> Data {
        let bytes = samples.count * 4
        var data = Data(capacity: 58 + bytes)
        func put(_ string: String) { data.append(contentsOf: Array(string.utf8)) }
        func put32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        put("RIFF"); put32(50 + bytes); put("WAVE")
        // WAVE_FORMAT_IEEE_FLOAT, with the fact chunk a non-PCM format carries.
        put("fmt "); put32(18); put16(3); put16(1); put32(sampleRate); put32(sampleRate * 4); put16(4); put16(32); put16(0)
        put("fact"); put32(4); put32(samples.count)
        put("data"); put32(bytes)
        // Every Mac Oops runs on is little-endian, as WAV is: the samples go in as they are.
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
