import Foundation

public enum ShowFormatError: Error, Equatable {
    /// Written by another version of the format.
    case unsupportedVersion(Int)
    /// Not a walkthrough, or one with a value of the wrong kind (an unsafe path among them), and where.
    case unreadable(at: String)
    /// Readable, but it contradicts itself.
    case inconsistent(ShowInconsistency)
}

public enum ShowInconsistency: Equatable, Sendable { case id, duration, display, transcript, marks, pointer, frames, artifacts, gaps }

// Reading and writing `timeline.json`. Any change to the fields is a new version, and a version that isn't known is
// refused whole: rewriting a file (when its recording expires, say) can then never drop what an older Oops didn't
// understand. Both directions check the session, so no file is written that couldn't be read back.
public extension ShowSession {
    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    init(json data: Data) throws {
        struct Envelope: Decodable { let version: Int }
        do {
            let version = try JSONDecoder().decode(Envelope.self, from: data).version
            guard version == Self.currentVersion else { throw ShowFormatError.unsupportedVersion(version) }
            self = try JSONDecoder().decode(ShowSession.self, from: data)
        } catch let error as DecodingError {
            // Only where, never what: the narration must not reach a log through an error.
            throw ShowFormatError.unreadable(at: error.path)
        }
        try validate()
    }

    internal func validate() throws(ShowFormatError) {
        func check(_ holds: Bool, _ part: ShowInconsistency) throws(ShowFormatError) { if !holds { throw .inconsistent(part) } }
        guard durationMs >= 0 else { throw .inconsistent(.duration) }
        let times = 0...durationMs
        try check(ShowPath.isSafeName(id), .id)
        try check(display.bounds.isUsable && display.pixelWidth > 0 && display.pixelHeight > 0, .display)
        try check((transcript != nil) == (speech == .transcribed) && transcript?.isConsistent(durationMs: durationMs) != false, .transcript)
        try check(marks.allSatisfy { $0.number > 0 && times.contains($0.atMs) && $0.position?.isOnDisplay != false }
            && zip(marks, marks.dropFirst()).allSatisfy { $0.number < $1.number && $0.atMs <= $1.atMs }, .marks)
        try check(pointer.allSatisfy { times.contains($0.atMs) && $0.position?.isOnDisplay != false }
            && zip(pointer, pointer.dropFirst()).allSatisfy { $0.atMs <= $1.atMs }, .pointer)
        let numbers = Set(marks.map(\.number))
        try check(frames.allSatisfy { frame in
            times.contains(frame.requestedMs) && times.contains(frame.capturedMs) && frame.detail?.area.isOnDisplay != false
                && frame.mark.map(numbers.contains) != false
        }, .frames)
        try check(Set(artifacts.map(\.kind)).count == artifacts.count && artifacts.allSatisfy { artifact in
            (artifact.file != nil) == (artifact.status == .available) && artifact.startsAtMs.map(times.contains) != false
        }, .artifacts)
        try check(gaps.allSatisfy { times.contains($0.startMs) && times.contains($0.endMs) && $0.startMs < $0.endMs }, .gaps)
    }

    /// Every file the walkthrough says it has.
    var files: [ShowPath] {
        artifacts.compactMap(\.file) + frames.flatMap { [$0.file, $0.cleanFile, $0.detail?.file].compactMap(\.self) }
    }

    /// Those of `files` that `folder` doesn't hold: the rest of the walkthrough still reads without them.
    func missingFiles(in folder: URL) -> [ShowPath] {
        files.filter { !FileManager.default.fileExists(atPath: $0.url(in: folder).path(percentEncoded: false)) }
    }
}

private extension DecodingError {
    /// The keys down to the value that couldn't be read: "frames.0.file".
    var path: String {
        let context = switch self {
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .keyNotFound(_, let context), .dataCorrupted(let context): context
        @unknown default: Context(codingPath: [], debugDescription: "")
        }
        var keys = context.codingPath
        if case .keyNotFound(let key, _) = self { keys.append(key) }
        return keys.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
    }
}
