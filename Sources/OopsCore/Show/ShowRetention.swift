import Foundation

/// How long walkthroughs are kept, and in how much room. None of it applies to one that is kept (`ShowStore.keep`).
public struct ShowRetention: Equatable, Sendable {
    /// Milliseconds after the recording until its video and any raw audio go. What is left still reads without them.
    public var mediaMs: Int
    /// Milliseconds after the recording until the rest goes too.
    public var packageMs: Int
    /// What the walkthroughs that aren't kept may take on disk together, in bytes.
    public var maxBytes: Int

    public init(mediaMs: Int = 24 * 3_600_000, packageMs: Int = 7 * 24 * 3_600_000, maxBytes: Int = 2_000_000_000) {
        self.mediaMs = mediaMs; self.packageMs = packageMs; self.maxBytes = maxBytes
    }
}

/// What a cleanup did, and what it couldn't.
public struct ShowCleanup: Equatable, Sendable {
    /// Walkthroughs finished on disk that a crash kept from being listed. They are now.
    public var recovered: [String] = []
    /// Walkthroughs that lost their video and raw audio.
    public var expired: [String] = []
    /// Walkthroughs, and interrupted recordings, removed whole.
    public var removed: [String] = []
    /// The sizes of the files deleted, added up as each one went.
    public var reclaimedBytes = 0
    /// What the kept walkthroughs take: only unkeeping or deleting them frees it.
    public var keptBytes = 0
    /// How far the others still are over `ShowRetention.maxBytes`, because they are in use or the latest.
    public var overLimitBytes = 0
    /// How much of the room asked for still isn't there, with everything that could go gone.
    public var shortfallBytes = 0
    /// Walkthroughs that couldn't be read or cleaned up this time. The next cleanup tries again.
    public var failures = 0
}
