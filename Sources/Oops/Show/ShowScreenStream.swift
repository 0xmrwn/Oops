import AppKit
import OopsCore
@preconcurrency import ScreenCaptureKit
import Synchronization

/// Where a walkthrough's pictures come from: the display, or frames a test draws.
protocol ShowScreenSource: AnyObject, Sendable {
    /// Starts sending what `target` shows, each picture with when it was on it. `stopped` tells of a source that ends by
    /// itself. Both are called on threads of the source's own.
    func start(_ target: ShowTarget, frame: @escaping @Sendable (CVPixelBuffer, CaptureInstant) -> Void, stopped: @escaping @Sendable () -> Void) async throws
    /// Once it returns, no frame follows.
    func stop() async
}

/// One display through ScreenCaptureKit, with its pointer and at its own resolution: the movie is scaled down from it, and
/// a mark's detail needs every pixel. Oops's capsule and overlays are left out; its ordinary windows, such as Settings,
/// are recorded like any app's.
final class ShowScreenStream: NSObject, ShowScreenSource, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "oops.show.screen", qos: .userInitiated)
    // Set before the stream starts, and by nothing after it.
    private var frame: (@Sendable (CVPixelBuffer, CaptureInstant) -> Void)?
    private var stopped: (@Sendable () -> Void)?
    private let running = Mutex<Running?>(nil)

    private struct Running: @unchecked Sendable { let stream: SCStream; let windows: any NSObjectProtocol }

    func start(_ target: ShowTarget, frame: @escaping @Sendable (CVPixelBuffer, CaptureInstant) -> Void, stopped: @escaping @Sendable () -> Void) async throws {
        self.frame = frame; self.stopped = stopped
        let configuration = SCStreamConfiguration()
        configuration.width = target.display.pixelWidth
        configuration.height = target.display.pixelHeight
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(ShowMovie.framesPerSecond))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.queueDepth = 6
        configuration.showsCursor = true
        let stream = SCStream(filter: try await Self.filter(target.id), configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        // A window of Oops's that opens meanwhile is let in.
        let windows = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            Task { await self?.letWindowsIn(target.id) }
        }
        let started = Running(stream: stream, windows: windows)
        running.withLock { $0 = started }
    }

    private func letWindowsIn(_ display: CGDirectDisplayID) async {
        guard let filter = try? await Self.filter(display), let running = running.withLock({ $0 }) else { return }
        try? await running.stream.updateContentFilter(filter)
    }

    func stop() async {
        guard let running = running.withLock({ running in defer { running = nil }; return running }) else { return }
        NotificationCenter.default.removeObserver(running.windows)
        try? await running.stream.stopCapture()
        // A frame already on its way comes first.
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    private static func filter(_ display: CGDirectDisplayID) async throws -> SCContentFilter {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let shown = content.displays.first(where: { $0.displayID == display }) else { throw ShowFailure.noDisplay }
        let ordinary = await MainActor.run { Set(NSApp.windows.filter { $0.styleMask.contains(.titled) && $0.level == .normal }.map { CGWindowID(max($0.windowNumber, 0)) }) }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        return SCContentFilter(display: shown, excludingApplications: own, exceptingWindows: content.windows.filter { ordinary.contains($0.windowID) })
    }

    func stream(_: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        // Idle, blank and suspended frames carry no new picture.
        guard type == .screen, let picture = CMSampleBufferGetImageBuffer(sample),
              let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let status = (info[.status] as? Int).flatMap(SCFrameStatus.init), status == .complete || status == .started else { return }
        // Its times are the host clock's, which `CaptureInstant` counts too.
        let time = CMTimeConvertScale(CMSampleBufferGetPresentationTimeStamp(sample), timescale: 1_000_000_000, method: .default)
        guard time.isValid, time.value > 0 else { return }
        frame?(picture, CaptureInstant(nanoseconds: UInt64(time.value)))
    }

    /// The display went away, or macOS or the person ended the recording.
    func stream(_: SCStream, didStopWithError _: any Error) { stopped?() }
}
