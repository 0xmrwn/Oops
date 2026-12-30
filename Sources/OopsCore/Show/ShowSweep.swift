import Foundation
import os

/// Cleans a walkthrough store up once at launch, then for as long as this lives, the way `DictationHistory` sweeps its own.
public final class ShowSweep: @unchecked Sendable {
    /// Times are in hours and days, so minutes late is on time, and an idle Mac is left idle.
    public static let interval: TimeInterval = 600

    private static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")
    private let timer: any DispatchSourceTimer

    /// `onSweep` is called after each cleanup, off the main thread.
    public init(store: ShowStore, interval: TimeInterval = ShowSweep.interval, onSweep: (@Sendable (ShowCleanup) -> Void)? = nil) {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "oops.ShowSweep", qos: .utility))
        timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(Int(interval * 100)))
        timer.setEventHandler {
            do {
                let cleanup = try store.cleanUp()
                if cleanup.failures > 0 { Self.log.warning("could not clean up \(cleanup.failures, privacy: .public) walkthroughs; will retry") }
                onSweep?(cleanup)
            } catch {
                // Its kind and nothing else: a message could name a file.
                let error = error as NSError
                Self.log.warning("could not clean up the walkthroughs; will retry (\(error.domain, privacy: .public) \(error.code, privacy: .public))")
            }
        }
        timer.resume()
        self.timer = timer
    }

    deinit { timer.cancel() }
}
