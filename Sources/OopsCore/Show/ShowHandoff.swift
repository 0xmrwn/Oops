import Foundation

/// The few sentences a person pastes to an agent: how long, how many marks, what is missing and where to start reading.
/// All of it is counted from the session. It repeats nothing that was said and names no app.
public enum ShowHandoff {
    /// Nil when there is nothing in `folder` worth reading.
    public static func text(_ session: ShowSession, in folder: URL) -> String? {
        let hasVideo = session.file(.recording) != nil
        guard let readme = session.file(.readme), session.speech == .transcribed || !session.frames.isEmpty || hasVideo else { return nil }
        return [opening(session), missing(session), reading(session, code(readme.url(in: folder).path)), video(session)]
            .compactMap(\.self).joined(separator: " ")
    }

    private static func opening(_ session: ShowSession) -> String {
        let seconds = max((session.durationMs + 500) / 1_000, 1)
        let length = seconds < 60 ? "\([8, 11, 18].contains(seconds) ? "an" : "a") \(seconds)-second walkthrough"
            : "a walkthrough of \(ShowTime.length(session.durationMs))"
        let marks = switch session.marks.count {
        case 0: "."
        case 1: " with 1 marked moment."
        case let count: " with \(count) marked moments."
        }
        return "I recorded " + length + marks
    }

    private static func missing(_ session: ShowSession) -> String? {
        let pictured = Set(session.frames.compactMap(\.mark))
        let parts = [
            session.speech == .unavailable ? "there is no transcript of what I said" : nil,
            session.gaps.contains { $0.source == .microphone } ? "part of my voice was not recorded" : nil,
            session.gaps.contains { $0.source == .screen } ? "part of the screen was not recorded" : nil,
            session.marks.allSatisfy { pictured.contains($0.number) } ? nil : "some pictures are missing"
        ].compactMap(\.self)
        guard let last = parts.last else { return nil }
        return "It is incomplete: " + (parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last) + "."
    }

    private static func reading(_ session: ShowSession, _ readme: String) -> String {
        let hasPictures = !session.frames.isEmpty
        return switch session.speech {
        case .transcribed:
            "Read my \(session.gaps.contains { $0.source == .microphone } ? "" : "full ")narration\(hasPictures ? " and the linked images" : "") in \(readme)."
        case .silent: "I said nothing in it. \(hasPictures ? "Look at the linked images" : "Start") in \(readme)."
        case .unavailable: "\(hasPictures ? "Look at the linked images" : "Start") in \(readme)."
        }
    }

    private static func video(_ session: ShowSession) -> String? {
        guard let recording = session.artifacts.first(where: { $0.kind == .recording }) else { return nil }
        return switch recording.status {
        case .available: "The \(session.speech == .silent ? "" : "narrated ")video is in the same folder if you need it."
        case .expired: "The video has expired."
        default: "The video could not be saved."
        }
    }

    /// `path` as code, whatever it holds.
    private static func code(_ path: String) -> String {
        let longest = path.split { $0 != "`" }.map(\.count).max() ?? 0
        let fence = String(repeating: "`", count: longest + 1)
        return longest == 0 ? fence + path + fence : "\(fence) \(path) \(fence)"
    }
}

public extension ShowStore {
    /// The handoff of a finished walkthrough as it is now, its video expired or not; nil when it is no longer there. It
    /// reads the disk and may wait for a cleanup: not for the main thread.
    func handoff(_ id: String) -> String? {
        guard let claim = try? claim(id) else { return nil }
        return withExtendedLifetime(claim) {
            guard let session = try? claim.session, let readme = session.file(.readme),
                  FileManager.default.fileExists(atPath: readme.url(in: claim.folder).path) else { return nil }
            return ShowHandoff.text(session, in: claim.folder)
        }
    }
}
