import Foundation

/// Fixes written into the RTF an editor copied, so the paste carries the editor's own formatting byte for byte:
/// fonts the Mac doesn't have (Office's Aptos), highlights and styles that a round trip through AppKit's rich
/// text drops. Only the characters each fix changes are removed or inserted; every control word and group
/// stays where it was, so inserted text takes the formatting of the character it replaces.
public enum RTFEdit {
    /// `rtf` with `changes` (in the copied text's UTF-16 offsets, in order, not overlapping) applied. Nil when the
    /// RTF's visible text isn't exactly `text`, or it holds something a paste would break or flatten: a field
    /// (links), a picture, an object, a footnote or a comment.
    public static func applying(_ changes: [TextChange], to rtf: Data, text: String) -> Data? {
        // RTF is 7-bit: a copy with other bytes depends on a code page this edit wouldn't keep.
        guard rtf.allSatisfy({ $0 < 0x80 }) else { return nil }
        var reader = Reader(String(decoding: rtf, as: UTF8.self))
        guard let read = reader.read(), sameText(lineFeeds(read.text), lineFeeds(text)) else { return nil }
        var bytes = Array(rtf)
        for change in changes.reversed() {
            let edit = narrowed(change)
            guard NSMaxRange(edit.range) <= read.characters.count else { return nil }
            let removed = read.characters[edit.range.location..<NSMaxRange(edit.range)]
            // Inserted text goes where the first replaced character was, straight after the one before it, or before the first.
            let anchor = removed.first ?? (edit.location > 0 ? read.characters[edit.location - 1] : read.characters.first)
            guard let anchor else { return nil }
            let at = removed.first == nil && edit.location > 0 ? anchor.bytes.upperBound : anchor.bytes.lowerBound
            for character in removed.reversed() {
                bytes.removeSubrange(character.bytes)
                // Where the inserted text goes is delimited once it's in.
                if character.bytes.lowerBound != at { delimit(&bytes, at: character.bytes.lowerBound) }
            }
            let inserted = escaped(edit.replacement, uc: anchor.uc)
            bytes.insert(contentsOf: inserted, at: at)
            let shift = delimit(&bytes, at: at) ? 1 : 0
            if !inserted.isEmpty { delimit(&bytes, at: at + shift + inserted.count) }
        }
        return Data(bytes)
    }

    /// A control word written right before a letter, digit, hyphen or space would take it in once the character that
    /// ended it is gone (`\b\'e9lan` losing its é reads `\blan`): a space ends it there, and RTF drops that space.
    @discardableResult
    static func delimit(_ bytes: inout [UInt8], at index: Int) -> Bool {
        guard index > 0, index < bytes.count else { return false }
        let next = bytes[index]
        guard (0x30...0x39).contains(next) || isLetter(next) || next == 0x2D || next == 0x20 else { return false }
        var start = index - 1
        while start >= 0, (0x30...0x39).contains(bytes[start]) { start -= 1 }
        if start >= 0, bytes[start] == 0x2D, start < index - 1 { start -= 1 }
        let letters = start
        while start >= 0, isLetter(bytes[start]) { start -= 1 }
        guard start < letters, start >= 0, bytes[start] == 0x5C else { return false }
        // The backslash must start a control word, not close an escaped one (`\\b` is a backslash and a b).
        var backslashes = 0
        while start - backslashes >= 0, bytes[start - backslashes] == 0x5C { backslashes += 1 }
        guard backslashes % 2 == 1 else { return false }
        bytes.insert(0x20, at: index)
        return true
    }

    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte) || (0x41...0x5A).contains(byte) }

    /// Carriage returns as line feeds, one for one, so offsets hold: editors write paragraph marks either way.
    public static func lineFeeds(_ text: String) -> String {
        String(utf16CodeUnits: text.utf16.map { $0 == 0x0D ? 0x0A : $0 }, count: text.utf16.count)
    }

    /// The change without what both sides share at either end, so untouched letters keep their own formatting.
    static func narrowed(_ change: TextChange) -> TextChange {
        let a = Array(change.original.utf16), b = Array(change.replacement.utf16)
        var prefix = 0
        while prefix < min(a.count, b.count), a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < min(a.count, b.count) - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        // Never split a surrogate pair.
        func trail(_ units: [UInt16], _ at: Int) -> Bool { at < units.count && UTF16.isTrailSurrogate(units[at]) }
        while prefix > 0, trail(a, prefix) || trail(b, prefix) { prefix -= 1 }
        while suffix > 0, trail(a, a.count - suffix) || trail(b, b.count - suffix) { suffix -= 1 }
        let original = Array(a[prefix..<(a.count - suffix)]), replacement = Array(b[prefix..<(b.count - suffix)])
        return TextChange(location: change.location + prefix, original: String(utf16CodeUnits: original, count: original.count),
                          replacement: String(utf16CodeUnits: replacement, count: replacement.count))
    }

    /// Text as RTF: ASCII as is (with `\`, `{` and `}` escaped), the rest as `\uN` with as many `?` as the group's `\ucN` skips.
    static func escaped(_ text: String, uc: Int) -> [UInt8] {
        var out: [UInt8] = []
        for unit in text.utf16 {
            switch unit {
            case 0x5C, 0x7B, 0x7D: out += [0x5C, UInt8(unit)]
            case 0x20..<0x7F: out.append(UInt8(unit))
            case 0x09: out += Array("\\tab ".utf8)
            default: out += Array("\\u\(Int16(bitPattern: unit))".utf8) + Array(repeating: 0x3F, count: uc) + (uc == 0 ? [0x20] : [])
            }
        }
        return out
    }

    /// One visible character: its UTF-16 units, where it sits in the RTF, and the `\ucN` in force there.
    struct Character { let units: [UInt16]; let bytes: Range<Int>; let uc: Int }

    /// Walks the RTF's groups, skipping destinations that aren't body text, and records each visible character.
    struct Reader {
        private let bytes: [UInt8]
        private var index = 0
        private var characters: [Character] = []
        /// Per group: whether its text is hidden (a table or other destination) and its `\ucN`.
        private var groups: [(hidden: Bool, uc: Int)] = []
        private static let skipped: Set = ["fonttbl", "colortbl", "stylesheet", "info", "listtable", "listoverridetable",
                                           "listtext", "pntext", "header", "footer", "headerl", "headerr", "footerl", "footerr"]
        /// Destinations a paste would break or flatten: the edit is refused.
        private static let refused: Set = ["field", "fldinst", "fldrslt", "pict", "object", "footnote", "annotation", "atnid",
                                           "shp", "shpinst", "nonshppict", "bkmkstart", "bkmkend"]
        private static let symbols: [String: String] = [
            "par": "\n", "line": "\u{2028}", "tab": "\t", "emdash": "\u{2014}", "endash": "\u{2013}", "lquote": "\u{2018}",
            "rquote": "\u{2019}", "ldblquote": "\u{201C}", "rdblquote": "\u{201D}", "bullet": "\u{2022}", "emspace": "\u{2003}",
            "enspace": "\u{2002}",
        ]

        init(_ source: String) { bytes = Array(source.utf8) }

        mutating func read() -> (text: String, characters: [Character])? {
            var pendingStar = false
            while index < bytes.count {
                let byte = bytes[index]
                switch byte {
                case 0x7B:
                    groups.append(groups.last ?? (false, 1)); index += 1
                case 0x7D:
                    guard !groups.isEmpty else { return nil }
                    groups.removeLast(); index += 1
                    if groups.isEmpty { return finish() }
                case 0x5C:
                    let start = index
                    guard let control = controlWord(), !groups.isEmpty else { return nil }
                    if control.name == "*" { pendingStar = true; continue }
                    defer { pendingStar = false }
                    if Self.refused.contains(control.name) { return nil }
                    if pendingStar || Self.skipped.contains(control.name) { groups[groups.count - 1].hidden = true; continue }
                    if control.name == "uc", let value = control.value { groups[groups.count - 1].uc = max(0, value); continue }
                    guard !(groups.last?.hidden ?? true) else { continue }
                    if control.name == "u", let value = control.value {
                        let unit = UInt16(truncatingIfNeeded: value < 0 ? value + 65536 : value)
                        skipFallback(groups.last?.uc ?? 1)
                        appendUnit(unit, from: start)
                    } else if control.name == "'", let value = control.value {
                        let decoded = String(data: Data([UInt8(value)]), encoding: .windowsCP1252) ?? "?"
                        characters.append(Character(units: Array(decoded.utf16), bytes: start..<index, uc: groups.last?.uc ?? 1))
                    } else if let symbol = Self.symbols[control.name] {
                        characters.append(Character(units: Array(symbol.utf16), bytes: start..<index, uc: groups.last?.uc ?? 1))
                    } else if control.name.count == 1, let first = control.name.first {
                        // Control symbols: escaped braces and backslash, a non-breaking space and hyphen; an optional hyphen shows nothing.
                        let text: String? = switch first {
                        case "\\", "{", "}": String(first)
                        case "~": "\u{00A0}"
                        case "_": "\u{2011}"
                        default: nil
                        }
                        if let text { characters.append(Character(units: Array(text.utf16), bytes: start..<index, uc: groups.last?.uc ?? 1)) }
                    }
                case 0x0D, 0x0A:
                    index += 1
                default:
                    if !(groups.last?.hidden ?? true) {
                        // A UTF-8 sequence in the source counts as one character (RTF itself is 7-bit).
                        var end = index + 1
                        while end < bytes.count, bytes[end] & 0xC0 == 0x80 { end += 1 }
                        let text = String(decoding: bytes[index..<end], as: UTF8.self)
                        characters.append(Character(units: Array(text.utf16), bytes: index..<end, uc: groups.last?.uc ?? 1))
                        index = end
                    } else {
                        index += 1
                    }
                }
            }
            return nil
        }

        private func finish() -> (text: String, characters: [Character]) {
            // One entry per UTF-16 unit, so offsets match NSString's; a pair written as one source character
            // leaves its second unit empty in the source.
            var units: [Character] = []
            for character in characters {
                for (offset, unit) in character.units.enumerated() {
                    let bytes = offset == 0 ? character.bytes : character.bytes.upperBound..<character.bytes.upperBound
                    units.append(Character(units: [unit], bytes: bytes, uc: character.uc))
                }
            }
            let all = units.flatMap(\.units)
            return (String(utf16CodeUnits: all, count: all.count), units)
        }

        /// `\uN` is followed by `uc` fallback characters for readers that don't know Unicode: skipped.
        private mutating func skipFallback(_ count: Int) {
            var left = count
            while left > 0, index < bytes.count, bytes[index] != 0x7B, bytes[index] != 0x7D {
                if bytes[index] == 0x5C, index + 1 < bytes.count, bytes[index + 1] == 0x27 { index += 4 } else { index += 1 }
                left -= 1
            }
        }

        /// A UTF-16 unit from `\uN`: a pair written as two `\u` reads back whole once joined.
        private mutating func appendUnit(_ unit: UInt16, from start: Int) {
            characters.append(Character(units: [unit], bytes: start..<index, uc: groups.last?.uc ?? 1))
        }

        /// The control word or symbol at `index` (a backslash), with its numeric parameter, consuming its delimiter space.
        private mutating func controlWord() -> (name: String, value: Int?)? {
            index += 1
            guard index < bytes.count else { return nil }
            let first = bytes[index]
            if first == 0x27 {
                guard index + 2 < bytes.count, let value = Int(String(decoding: bytes[(index + 1)...(index + 2)], as: UTF8.self), radix: 16)
                else { return nil }
                index += 3
                return ("'", value)
            }
            guard (0x61...0x7A).contains(first) || (0x41...0x5A).contains(first) else {
                index += 1
                // A line break after a backslash is a paragraph mark.
                return first == 0x0A || first == 0x0D ? ("par", nil) : (String(UnicodeScalar(first)), nil)
            }
            let nameStart = index
            while index < bytes.count, (0x61...0x7A).contains(bytes[index]) || (0x41...0x5A).contains(bytes[index]) { index += 1 }
            let name = String(decoding: bytes[nameStart..<index], as: UTF8.self)
            let valueStart = index
            if index < bytes.count, bytes[index] == 0x2D { index += 1 }
            while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
            let value = index > valueStart ? Int(String(decoding: bytes[valueStart..<index], as: UTF8.self)) : nil
            if index < bytes.count, bytes[index] == 0x20 { index += 1 }
            return (name, value)
        }
    }
}
