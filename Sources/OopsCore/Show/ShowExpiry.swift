import Foundation

/// What is left of a walkthrough and until when, unless the room they share runs out first.
public enum ShowExpiry: Equatable, Sendable {
    /// No cleanup takes any of it.
    case kept
    /// The video goes then, and the rest later.
    case video(until: Date)
    /// Its pictures and words, all it has now, go then.
    case package(until: Date)
    /// Past its time: the next cleanup takes it.
    case due
}

public extension ShowStoredSession {
    /// Whether the video is still there to watch.
    var hasVideo: Bool { session.file(.recording) != nil }

    func expiry(_ retention: ShowRetention, now: Int = ShowStore.now()) -> ShowExpiry {
        if isKept { return .kept }
        func date(_ ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1_000) }
        let end = session.startedAtMs + retention.packageMs, video = min(session.startedAtMs + retention.mediaMs, end)
        if end <= now { return .due }
        return hasVideo && video > now ? .video(until: date(video)) : .package(until: date(end))
    }
}

/// The values a person chooses between. A video never outlives its walkthrough, so choosing one can move the other.
public extension ShowRetention {
    static let mediaDays = [1, 3, 7]
    static let packageDays = [1, 7, 30]
    static let gigabytes = [1, 2, 5, 10]
    private static let day = 24 * 3_600_000

    /// The choices nearest a saved one: a value none of them has gives the default.
    init(mediaDays: Int?, packageDays: Int?, gigabytes: Int?) {
        self.init()
        if let gigabytes, Self.gigabytes.contains(gigabytes) { self.gigabytes = gigabytes }
        if let packageDays, Self.packageDays.contains(packageDays) { self.packageDays = packageDays }
        if let mediaDays, Self.mediaDays.contains(mediaDays) { mediaMs = min(mediaDays * Self.day, packageMs) }
    }

    var mediaDays: Int {
        get { mediaMs / Self.day }
        set {
            mediaMs = newValue * Self.day
            if packageMs < mediaMs { packageMs = (Self.packageDays.first { $0 >= newValue } ?? newValue) * Self.day }
        }
    }

    var packageDays: Int {
        get { packageMs / Self.day }
        set {
            packageMs = newValue * Self.day
            mediaMs = min(mediaMs, packageMs)
        }
    }

    var gigabytes: Int {
        get { maxBytes / 1_000_000_000 }
        set { maxBytes = newValue * 1_000_000_000 }
    }
}
