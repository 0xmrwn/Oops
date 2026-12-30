import CoreGraphics
import Foundation
import OopsCore

/// Notes where the pointer is while a walkthrough records. It only looks: it sees no clicks and takes none.
final class ShowPointerRecorder: @unchecked Sendable {
    /// The pointer in Core Graphics' global points.
    static let system: @Sendable () -> CGPoint? = { CGEvent(source: nil)?.location }

    let location: @Sendable () -> CGPoint?
    private let queue = DispatchQueue(label: "oops.show.pointer", qos: .userInitiated)
    /// Used on `queue`.
    private var track: ShowPointerTrack?
    private var timer: any DispatchSourceTimer?

    init(location: @escaping @Sendable () -> CGPoint? = ShowPointerRecorder.system) { self.location = location }

    func start(_ clock: ShowClock, on display: ShowDisplay) {
        queue.async { [self] in
            track = ShowPointerTrack(clock: clock, display: display)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(ShowPointerTrack.intervalMs), leeway: .milliseconds(5))
            timer.setEventHandler { [weak self] in
                guard let self, let location = location() else { return }
                track?.add(location, at: .now())
            }
            timer.resume()
            self.timer = timer
        }
    }

    @discardableResult func stop() -> [ShowPointerSample] {
        queue.sync {
            timer?.cancel(); timer = nil
            defer { track = nil }
            return track?.samples ?? []
        }
    }
}
