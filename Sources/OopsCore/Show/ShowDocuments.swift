import Foundation

// What an agent reads first. The order (the words, the sheet, then single pictures), the numbers shared by all of them and
// the warning about misheard names follow Hex's `skills/hex-annotate/SKILL.md` (github.com/anomalyco/hex at c9dc162; MIT,
// Copyright (c) 2026 Christopher Langton). It differs in being in the package: no tool or skill is needed to read it.

/// Writes the package's Markdown from the session alone: the same session gives the same bytes, they name no place
/// outside the folder, and they link to nothing the session doesn't have.
public enum ShowDocuments {
    /// The documents that `session` says are available.
    public static func write(_ session: ShowSession) -> [ShowPath: Data] {
        var documents: [ShowPath: Data] = [:]
        if let file = session.file(.readme) { documents[file] = Data(readme(session).utf8) }
        if let file = session.file(.transcript) { documents[file] = Data(transcript(session).utf8) }
        return documents
    }

    static func readme(_ session: ShowSession) -> String {
        [opening(session), order(session), moments(session), video(session), certainty(session)].compactMap(\.self).joined(separator: "\n\n") + "\n"
    }

    private static func opening(_ session: ShowSession) -> String {
        let marks = switch session.marks.count {
        case 0: "They marked no moment."
        case 1: "They marked 1 moment."
        default: "They marked \(session.marks.count) moments."
        }
        let speech = switch session.speech {
        case .transcribed: "What they want is in their words; the marks and pictures show where they pointed."
        case .silent: "They said nothing, so only the marks and pictures tell what they were showing."
        case .unavailable: "There is no transcript of what they said."
        }
        return "# Walkthrough\n\nSomeone recorded their screen while talking, for \(ShowTime.length(session.durationMs)). \(marks) \(speech)"
    }

    private static func order(_ session: ShowSession) -> String? {
        var steps: [String] = []
        if let file = session.file(.transcript) {
            steps.append(session.speech == .transcribed && session.transcript?.timing != .untimed && !session.marks.isEmpty
                ? "\(link(file)) is everything they said, once and in order, with the number of each mark where it was made."
                : "\(link(file)) is everything they said.")
        }
        if let file = session.file(.overview) {
            let shown = session.frames.count > ShowSheet.limit ? "the first \(ShowSheet.limit) moments below" : "the moments below"
            steps.append("\(link(file)) shows \(shown) side by side, under the same numbers and times.")
        }
        if !session.frames.isEmpty { steps.append("The pictures below show each moment in full. Open the ones a sentence refers to before acting on it.") }
        guard !steps.isEmpty else { return nil }
        return "## Read in this order\n\n" + steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }

    private static func moments(_ session: ShowSession) -> String? {
        let frames = Dictionary(session.frames.compactMap { frame in frame.mark.map { ($0, frame) } }) { first, _ in first }
        let lines: [String] = session.events.compactMap { event in
            switch event {
            case .speech: nil
            case .gap(let gap): "- \(span(gap)): \(lost(gap.source))"
            case .frame(let frame): "- \(ShowTime.text(frame.requestedMs)): \(pictures(frame))"
            case .mark(let mark): "- **[\(mark.number)]** \(ShowTime.text(mark.atMs)), \(place(mark)): \(frames[mark.number].map(pictures) ?? "no picture could be kept")"
            }
        }
        return lines.isEmpty ? nil : "## Moments\n\n" + lines.joined(separator: "\n")
    }

    private static func video(_ session: ShowSession) -> String? {
        guard let recording = session.artifacts.first(where: { $0.kind == .recording }) else { return nil }
        guard let file = recording.file else {
            return "## Video\n\n" + (recording.status == .expired ? "The video was deleted after its time was up. Everything else is still here."
                : "The video could not be saved.")
        }
        let times = switch recording.startsAtMs ?? 0 {
        case 0: "Its times are the ones used here."
        case let start: "It starts \(start) ms into the walkthrough, so a moment is that much earlier in it."
        }
        return "## Video\n\n\(link(file)) is the whole walkthrough with the voice. \(times) Only it shows how something moved between two pictures."
    }

    private static func certainty(_ session: ShowSession) -> String {
        var lines: [String] = []
        if !session.marks.isEmpty {
            lines.append("A mark is a key they pressed: its time and the pointer's place were recorded. What it stands for was not, and is for their words to tell.")
        }
        if session.frames.contains(where: { $0.mark == nil }) {
            lines.append((session.marks.isEmpty ? "They marked nothing, so Oops picked these moments at regular intervals."
                    : "No picture of a mark could be kept, so Oops took others at regular intervals.") + " They say nothing about what matters.")
        }
        if session.speech == .transcribed {
            lines.append("They may correct themselves as they go: read to the end before acting on any of it.")
            lines.append("The words come from a speech model, which can mishear names and code. Where they disagree with the screen, trust the screen.")
        }
        if session.artifacts.contains(where: { $0.kind == .overview && $0.status == .failed }) { lines.append("The overview could not be made.") }
        lines.append("`timeline.json` has all of this as data, with the pointer's path\(session.transcript.map { $0.timing == .untimed ? "" : " and the time of each \($0.timing == .words ? "word" : "phrase")" } ?? "").")
        return "## What is known and what isn't\n\n" + lines.map { "- " + $0 }.joined(separator: "\n")
    }

    // MARK: Parts

    static func link(_ file: ShowPath, _ name: String? = nil) -> String { "[\(name ?? file.rawValue)](\(file.rawValue))" }

    static func span(_ gap: ShowGap) -> String { "\(ShowTime.text(gap.startMs)) to \(ShowTime.text(gap.endMs))" }

    private static func lost(_ source: ShowGap.Source) -> String {
        switch source {
        case .screen: "the screen was not recorded"
        case .microphone: "the microphone was not recorded, so anything said is missing"
        case .pointer: "the pointer was not recorded"
        }
    }

    private static func place(_ mark: ShowMark) -> String {
        guard let position = mark.position else { return "with the pointer on another display" }
        func percent(_ fraction: Double) -> Int { Int((fraction * 100).rounded()) }
        return "with the pointer \(percent(position.x))% across and \(percent(position.y))% down"
    }

    private static func pictures(_ frame: ShowFrame) -> String {
        let links = [link(frame.file, "whole screen"), frame.detail.map { link($0.file, "close-up") }, frame.cleanFile.map { link($0, "without the pin") }]
        let late = frame.capturedMs - frame.requestedMs
        // One from before it is what was still on the screen.
        return links.compactMap(\.self).joined(separator: ", ") + (late > 100 ? ", taken \(late) ms later" : "")
    }
}

extension ShowSession {
    /// The file of a part that can be opened.
    func file(_ kind: ShowArtifact.Kind) -> ShowPath? { artifacts.first { $0.kind == kind && $0.status == .available }?.file }
}
