import AVFoundation
import OopsCore
import OSLog

/// Turns a finished recording into the folder an agent reads, and publishes it whole or not at all.
struct ShowPackage {
    /// What became of the voice.
    enum Narration: Sendable {
        case heard(SpeechTranscription)
        /// No model, or it failed.
        case unavailable
    }

    private static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")

    let recording: ShowRecorder.Recording
    let narration: Narration
    let display: ShowDisplay
    let startedAtMs: Int

    /// Writes the documents and the overview beside what was recorded into `draft`, then publishes it.
    @concurrent func publish(_ draft: ShowDraft) async throws -> ShowSession {
        var session = session(draft.id)
        let folder = draft.folder
        session.frames = session.frames.compactMap { $0.existing(in: folder) }
        // With no picture of its own, it still shows what was on the display.
        if session.frames.isEmpty { session.frames = await moments(in: folder) }
        let overview = ShowOverview.draw(session, in: folder).flatMap { try? ShowPictureFile.save($0, "overview.jpg", in: folder, quality: 0.8) }
        if overview == nil { Self.log.error("could not make the overview") }
        session.artifacts = [
            Self.artifact(.readme, ShowPath(rawValue: "README.md")),
            Self.artifact(.transcript, session.speech == .unavailable ? nil : ShowPath(rawValue: "transcript.md")),
            Self.artifact(.overview, overview),
            ShowArtifact(kind: .recording, file: ShowPath(rawValue: recording.file.lastPathComponent), startsAtMs: 0)
        ]
        for (path, content) in ShowDocuments.write(session) { try content.write(to: path.url(in: folder)) }
        try draft.publish(session)
        return session
    }

    private static func artifact(_ kind: ShowArtifact.Kind, _ file: ShowPath?) -> ShowArtifact {
        ShowArtifact(kind: kind, status: file == nil ? .failed : .available, file: file)
    }

    private func session(_ id: String) -> ShowSession {
        var speech = ShowSpeech.unavailable, transcript: ShowTranscript?
        if case .heard(let heard) = narration {
            if !heard.text.allSatisfy(\.isWhitespace) {
                speech = .transcribed
                transcript = ShowTranscript(heard, audio: recording.narration, clock: recording.clock, durationMs: recording.durationMs)
            } else if recording.gaps.isEmpty {
                // With voice missing, nobody knows that nothing was said.
                speech = .silent
            }
        }
        return ShowSession(id: id, startedAtMs: startedAtMs, durationMs: recording.durationMs, display: display, speech: speech, transcript: transcript,
                           marks: recording.marks, pointer: recording.pointer, frames: recording.frames, gaps: recording.gaps)
    }

    /// Pictures out of the movie at regular intervals.
    private func moments(in folder: URL) async -> [ShowFrame] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: recording.file))
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        var frames: [ShowFrame] = []
        for atMs in ShowSession.moments(durationMs: recording.durationMs) {
            guard let (image, time) = try? await generator.image(at: CMTime(value: CMTimeValue(atMs), timescale: 1_000)),
                  let file = try? ShowPictureFile.save(image, "frames/moment-\(frames.count + 1).jpg", in: folder) else { continue }
            let capturedMs = min(max(Int(time.seconds * 1_000), 0), recording.durationMs)
            frames.append(ShowFrame(mark: nil, requestedMs: atMs, capturedMs: capturedMs, file: file))
        }
        return frames
    }
}

private extension ShowFrame {
    /// The same frame without the files that `folder` doesn't have; nil without its picture.
    func existing(in folder: URL) -> ShowFrame? {
        func has(_ path: ShowPath) -> Bool { FileManager.default.fileExists(atPath: path.url(in: folder).path) }
        guard has(file) else { return nil }
        return ShowFrame(mark: mark, requestedMs: requestedMs, capturedMs: capturedMs, file: file,
                         cleanFile: cleanFile.flatMap { has($0) ? $0 : nil }, detail: detail.flatMap { has($0.file) ? $0 : nil })
    }
}
