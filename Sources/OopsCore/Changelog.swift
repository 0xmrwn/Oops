import Foundation

/// One `### ` group of a release, or the untitled group of a flat (older) file.
public struct ChangelogGroup: Sendable, Equatable {
    public var title: String?
    public var entries: [String]

    public init(title: String?, entries: [String]) {
        self.title = title
        self.entries = entries
    }
}

/// A release's body: the one-line summary, then its groups in file order.
public struct ChangelogNotes: Sendable, Equatable {
    public var summary: String?
    public var groups: [ChangelogGroup]
    public var entryCount: Int { groups.reduce(0) { $0 + $1.entries.count } }

    public init(summary: String?, groups: [ChangelogGroup]) {
        self.summary = summary
        self.groups = groups
    }
}

public struct ChangelogRelease: Sendable, Equatable {
    /// The `## ` line without its marker: "0.4.0 (unreleased)".
    public let heading: String
    public var notes: ChangelogNotes
}

/// Reads CHANGELOG.md's shape: `## ` releases, a summary line, `### ` groups, `- ` entries. Entries
/// before any group go in an untitled one, so flat files from before groups still read.
public enum Changelog {
    /// Every release in the file, newest first as written; lines before the first `## ` are the intro.
    public static func releases(_ text: String) -> [ChangelogRelease] {
        var releases: [ChangelogRelease] = []
        var body: [Substring] = []
        var heading: String?
        func close() {
            if let heading { releases.append(ChangelogRelease(heading: heading, notes: notes(body))) }
            body = []
        }
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                close()
                heading = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
            } else if heading != nil {
                body.append(Substring(line))
            }
        }
        close()
        return releases
    }

    /// One release's body, with no `## ` heading: an update feed's notes.
    public static func notes(_ text: String) -> ChangelogNotes {
        notes(text.split(whereSeparator: \.isNewline))
    }

    private static func notes(_ lines: [Substring]) -> ChangelogNotes {
        var notes = ChangelogNotes(summary: nil, groups: [])
        for line in lines.map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
            if line.hasPrefix("### ") {
                notes.groups.append(ChangelogGroup(title: String(line.dropFirst(4)), entries: []))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                if notes.groups.isEmpty { notes.groups.append(ChangelogGroup(title: nil, entries: [])) }
                notes.groups[notes.groups.count - 1].entries.append(String(line.dropFirst(2)))
            } else if notes.summary == nil, notes.groups.isEmpty {
                notes.summary = line
            }
        }
        return notes
    }
}
