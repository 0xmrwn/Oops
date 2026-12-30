import Foundation

/// A file inside a walkthrough's folder, as a path from that folder: "frames/mark-1.jpg". It can only name something
/// below it: every part is plain letters, digits, ".", "_" and "-", and starts with a letter or a digit, which leaves
/// out absolute paths, "..", hidden files, URLs and anything a Markdown link would need to escape. It says nothing
/// about symbolic links, which whoever opens the file has to check.
public struct ShowPath: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init?(rawValue: String) {
        guard rawValue.split(separator: "/", omittingEmptySubsequences: false).allSatisfy(Self.isSafeName) else { return nil }
        self.rawValue = rawValue
    }

    public func url(in folder: URL) -> URL { folder.appending(path: rawValue, directoryHint: .notDirectory) }

    /// Whether `name` can be one part of a path, or a walkthrough's folder.
    static func isSafeName(_ name: some StringProtocol) -> Bool {
        guard let first = name.utf8.first, isLetterOrDigit(first) else { return false }
        return name.utf8.allSatisfy { isLetterOrDigit($0) || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: "-") }
    }

    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): true
        default: false
        }
    }
}
