import Foundation
import NaturalLanguage

public extension TextTransaction {
    /// The field must still begin with the *entire* checked draft. Swift String prefix comparison
    /// would also accept different Unicode encodings, whose UTF-16 offsets need not agree.
    func incremental(after checked: String, protectedThrough previousCut: Int) -> TextTransaction? {
        let length = checked.utf16.count
        guard (0...length).contains(previousCut), selection.length == 0, length > 0, before.utf16.count > length, before.utf16.starts(with: checked.utf16),
              let join = before.characterBoundary(at: length),
              let start = checked.characterBoundary(at: previousCut) else { return nil }
        let tail = before[join...]
        let active = String(checked[start...])
        let cut: Int
        if tail.first?.isNewline == true || checked.last?.isNewline == true {
            cut = length
        } else {
            // A probe sentence distinguishes a completed ending from an unfinished line or an
            // abbreviation. A continuation within a word (e.g. "1." followed by "25") stays open.
            let probe = Self.sentenceProbe(active) + (tail.first?.isWhitespace == true || checked.last?.isWhitespace == true ? " Next." : "next.")
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = probe
            let last = tokenizer.tokenRange(at: probe.index(before: probe.endIndex))
            cut = previousCut + min(active.utf16.count, last.lowerBound.utf16Offset(in: probe))
        }
        guard cut > 0, cut <= length, let boundary = before.characterBoundary(at: cut) else { return nil }
        return scoped(toTailFrom: boundary)
    }

    /// Sentence tokenization normally treats a lowercase word after a period as a continuation.
    /// Prompts often omit that capital. Capitalize just potential starts in the tokenizer's copy, after
    /// any mention or Markdown mark ("@alice", "**new**"),
    /// keeping its offsets valid for the untouched original. The tokenizer still handles titles.
    private static func sentenceProbe(_ text: String) -> String {
        let copy = NSMutableString(string: text)
        for match in text.matches(of: /[.!?…]["'”’»)]*\s+[@#*_`~\[(]*(\p{Ll})/) {
            let letter = match.1
            let capital = letter.uppercased()
            if capital.utf16.count == letter.utf16.count {
                copy.replaceCharacters(in: NSRange(letter.startIndex..<letter.endIndex, in: text), with: capital)
            }
        }
        return copy as String
    }

    /// Use the same tail boundary in both directions. Diffing whole drafts could match a repeated
    /// word in the prefix, or widen a paste across the cut to anchor an insertion.
    func incrementalEdits(from before: String, to after: String) throws -> [TextChange] {
        let start = range.location
        let prefix = self.prefix.utf16
        guard before.utf16.starts(with: prefix), after.utf16.starts(with: prefix),
              let left = before.characterBoundary(at: start),
              let right = after.characterBoundary(at: start) else {
            throw CorrectionError.message("The previously checked text changed. Nothing replaced.")
        }
        return TextEdits.between(String(before[left...]), String(after[right...])).map {
            TextChange(location: start + $0.location, original: $0.original, replacement: $0.replacement)
        }
    }
}

private extension String {
    /// A valid UTF-16 position may still fall inside a newly extended grapheme cluster.
    func characterBoundary(at offset: Int) -> Index? {
        Range(NSRange(location: offset, length: 0), in: self)?.lowerBound.samePosition(in: self)
    }
}
