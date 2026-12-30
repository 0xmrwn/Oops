import Foundation

// Keeps what was said from passing for what Oops wrote, as `header_value` does in Hex's
// `crates/capture/src/sketch/summary_text.rs` (github.com/anomalyco/hex at c9dc162; MIT, Copyright (c) 2026 Christopher
// Langton). It differs in keeping the whole text and its lines: here the narration is the point.

/// Narration as Markdown that reads as the same characters: nothing said can become a mark, a link, a heading or HTML.
enum ShowMarkdown {
    /// `text` with `[1]` after the character each of `marks` counts up to, in code points. New lines start with `margin`.
    static func text(_ text: String, marks: [(offset: Int, number: Int)] = [], margin: String = "") -> String {
        let scalars = Array(text.unicodeScalars)
        var written = "", isLineStart = true, isNumbered = false, afterMark = false, next = 0
        func place(upTo offset: Int) {
            while next < marks.count, marks[next].offset <= offset {
                written += (written.isEmpty || written.last?.isWhitespace == true ? "" : " ") + "[\(marks[next].number)]"
                next += 1; afterMark = true
            }
        }
        for (index, scalar) in scalars.enumerated() {
            place(upTo: index)
            if isNewline(scalar) {
                // One break per line, and none that would end a quote or open a code block.
                if !isLineStart { written += "\n" + margin; isLineStart = true }
                afterMark = false; isNumbered = false
                continue
            }
            if isHidden(scalar) { continue }
            let isSpace = scalar.properties.isWhitespace || scalar.properties.generalCategory == .control
            if isSpace, isLineStart, !afterMark { continue }
            // Before speech, or within a word the model split, the text follows the mark.
            if afterMark, !isSpace, isLineStart || isWordCharacter(scalar) { written += " " }
            if isSpecial(index, in: scalars, isLineStart: isLineStart, isNumbered: isNumbered) || (afterMark && (scalar == "(" || scalar == ":")) { written += "\\" }
            written.unicodeScalars.append(scalar.properties.generalCategory == .control ? " " : scalar)
            afterMark = false
            // "1." only starts a list where nothing but digits came before.
            isNumbered = isDigit(scalar) && (isLineStart || isNumbered)
            isLineStart = false
        }
        place(upTo: scalars.count)
        return written
    }

    /// Where a mark made on `range` goes: after what was said and before the punctuation that closes it, so that it
    /// reads "that [2]?".
    static func end(of range: ShowTextRange) -> Int {
        let said = Array(range.text.unicodeScalars)
        let kept = said.lastIndex { !$0.properties.isWhitespace && !closing.contains($0) }.map { $0 + 1 } ?? said.count
        return range.offset + kept
    }

    private static let closing = Set(".,;:!?…)”»\"".unicodeScalars)

    private static func isSpecial(_ index: Int, in scalars: [Unicode.Scalar], isLineStart: Bool, isNumbered: Bool) -> Bool {
        let scalar = scalars[index]
        switch scalar {
        case "\\", "`", "*", "[", "]", "<", "~": return true
        case "_":
            // Inside a word it is only itself, as in snake_case.
            return !(index > 0 && isWordCharacter(scalars[index - 1]) && index + 1 < scalars.count && isWordCharacter(scalars[index + 1]))
        case "&": return index + 1 < scalars.count && (isWordCharacter(scalars[index + 1]) || scalars[index + 1] == "#")
        case "#", "+", "-", ">", "=", "|": return isLineStart
        case ".", ")": return isNumbered
        default: return false
        }
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool { ("0"..."9").contains(scalar) }
    private static func isWordCharacter(_ scalar: Unicode.Scalar) -> Bool { scalar.properties.isAlphabetic || scalar.properties.numericType != nil }
    private static func isNewline(_ scalar: Unicode.Scalar) -> Bool { CharacterSet.newlines.contains(scalar) }
    /// Marks that change the order text is shown in.
    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool { scalar.properties.isBidiControl }
}

/// Moments and lengths as the documents write them.
public enum ShowTime {
    /// "0:04.2", as a video player counts, never later than the moment itself.
    public static func text(_ milliseconds: Int) -> String {
        let seconds = milliseconds / 1_000, tenth = milliseconds % 1_000 / 100
        let hours = seconds / 3_600, minutes = seconds / 60 % 60
        let start = hours > 0 ? "\(hours):" + String(format: "%02d", minutes) : "\(minutes)"
        return start + String(format: ":%02d.%d", seconds % 60, tenth)
    }

    /// "24 seconds", "2 minutes 5 seconds".
    public static func length(_ milliseconds: Int) -> String {
        func count(_ number: Int, _ unit: String) -> String { "\(number) \(unit)\(number == 1 ? "" : "s")" }
        let seconds = (milliseconds + 500) / 1_000
        if seconds < 60 { return count(seconds, "second") }
        return count(seconds / 60, "minute") + (seconds.isMultiple(of: 60) ? "" : " " + count(seconds % 60, "second"))
    }
}
