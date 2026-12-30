import Foundation

extension ShowDocuments {
    /// The narration whole and once, with the marks as near to the words as the model's times allow and no nearer.
    static func transcript(_ session: ShowSession) -> String {
        var parts = ["# Transcript"]
        let marks = session.marks
        if let transcript = session.transcript {
            parts.append("What was said, as a speech model heard it, in the order it was said.\(marks.isEmpty ? "" : " " + placed(transcript.timing))\(readmeNote(session))")
            switch transcript.timing {
            case .words: parts.append("> " + ShowMarkdown.text(transcript.text, marks: offsets(marks, in: transcript), margin: "> "))
            case .segments: parts.append(phrases(transcript, marks))
            case .untimed:
                parts.append("> " + ShowMarkdown.text(transcript.text, margin: "> "))
                if !marks.isEmpty { parts.append("## Marks\n\n" + marks.map(line).joined(separator: "\n")) }
            }
        } else {
            parts.append((session.speech == .silent ? "Nothing was said." : "What was said could not be transcribed.") + readmeNote(session))
            if !marks.isEmpty { parts.append("## Marks\n\n" + marks.map(line).joined(separator: "\n")) }
        }
        let gaps = session.gaps.filter { $0.source == .microphone }
        if !gaps.isEmpty {
            parts.append("## Missing\n\n" + gaps.map { "- \(span($0)): the microphone was not recorded, so anything said is missing" }.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    private static func placed(_ timing: ShowTranscript.Timing) -> String {
        switch timing {
        case .words: "[1] is mark 1, after the word being said when it was made. The model's times are approximate, so it can belong to the word before or after."
        case .segments: "The model timed whole phrases: a mark is under the phrase being said when it was made, and which word it belongs to is not known."
        case .untimed: "The model gave no times, so the marks are listed after the text and where they fall in it is not known."
        }
    }

    private static func readmeNote(_ session: ShowSession) -> String {
        session.file(.readme).map { session.marks.isEmpty ? "" : " The marks' pictures are in \(link($0))." } ?? ""
    }

    private static func line(_ mark: ShowMark) -> String { "- [\(mark.number)] at \(ShowTime.text(mark.atMs))" }

    private static func offsets(_ marks: [ShowMark], in transcript: ShowTranscript) -> [(offset: Int, number: Int)] {
        marks.map { mark in
            if case .during(let word) = transcript.place(atMs: mark.atMs) { return (ShowMarkdown.end(of: word), mark.number) }
            return (0, mark.number)
        }
    }

    /// A line for each phrase, and for any text the model left without a time between two of them.
    private static func phrases(_ transcript: ShowTranscript, _ marks: [ShowMark]) -> String {
        let scalars = Array(transcript.text.unicodeScalars)
        var lines: [String] = [], end = 0
        func add(_ range: Range<Int>, at time: String) {
            var text = String.UnicodeScalarView()
            text.append(contentsOf: scalars[range])
            let said = ShowMarkdown.text(String(text), margin: "  ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !said.isEmpty { lines.append("- \(time): \(said)") }
        }
        func add(marksDuring phrase: ShowTextRange?) {
            let place = phrase.map(ShowSpeechPlace.during) ?? .beforeSpeech
            lines += marks.filter { transcript.place(atMs: $0.atMs) == place }.map { phrase == nil ? line($0) + ", before anything was said" : "  " + line($0) }
        }
        add(marksDuring: nil)
        for range in transcript.ranges {
            add(end..<range.offset, at: "no time")
            end = range.offset + range.text.unicodeScalars.count
            add(range.offset..<end, at: ShowTime.text(range.startMs))
            add(marksDuring: range)
        }
        add(end..<scalars.count, at: "no time")
        return lines.joined(separator: "\n")
    }
}
