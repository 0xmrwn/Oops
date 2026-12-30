import AppKit
import OopsCore
@preconcurrency import ScreenCaptureKit
import Synchronization

typealias ShowPictures = @Sendable (CVPixelBuffer, CaptureInstant) -> Void

/// Where a walkthrough's pictures come from: the display, or frames a test draws.
protocol ShowScreenSource: AnyObject, Sendable {
    /// Starts sending what `target` shows, each picture with when it was on it: `frame` in the movie's size with the
    /// pointer, `clean` in the display's own without it. `stopped` tells of a source that ends by itself. All are called
    /// on threads of the source's own.
    func start(_ target: ShowTarget, frame: @escaping ShowPictures, clean: @escaping ShowPictures, stopped: @escaping @Sendable () -> Void) async throws
    /// Once it returns, no frame follows.
    func stop() async
}

/// One display through ScreenCaptureKit, twice: small and with the pointer for the movie, and pixel for pixel without it
/// for the marks, whose target a pointer would hide. Oops's capsule and overlays are left out; its ordinary windows, such as Settings,
/// are recorded like any app's.
final class ShowScreenStream: NSObject, ShowScreenSource, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "oops.show.screen", qos: .userInitiated)
    /// Whether the movie has the pointer in it.
    private let showsPointer: Bool
    // Set before the stream starts, and by nothing after it.
    private var frame: ShowPictures?
    private var clean: ShowPictures?
    private var cleanStream: SCStream?
    private var stopped: (@Sendable () -> Void)?
    private let running = Mutex<Running?>(nil)

    private struct Running: @unchecked Sendable { let streams: [SCStream]; let windows: any NSObjectProtocol }

    init(showsPointer: Bool = true) { self.showsPointer = showsPointer }

    func start(_ target: ShowTarget, frame: @escaping ShowPictures, clean: @escaping ShowPictures, stopped: @escaping @Sendable () -> Void) async throws {
        self.frame = frame; self.clean = clean; self.stopped = stopped
        let filter = try await Self.filter(target.id), movie = ShowMovie(display: target.display)
        let small = SCStream(filter: filter, configuration: Self.configuration(movie.width, movie.height, pointer: showsPointer), delegate: self)
        let whole = SCStream(filter: filter, configuration: Self.configuration(target.display.pixelWidth, target.display.pixelHeight, pointer: false), delegate: self)
        cleanStream = whole
        for stream in [small, whole] { try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue) }
        try await whole.startCapture()
        do { try await small.startCapture() } catch { try? await whole.stopCapture(); throw error }
        // A window of Oops's that opens meanwhile is let in.
        let windows = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            Task { await self?.letWindowsIn(target.id) }
        }
        let started = Running(streams: [small, whole], windows: windows)
        running.withLock { $0 = started }
    }

    private func letWindowsIn(_ display: CGDirectDisplayID) async {
        guard let filter = try? await Self.filter(display), let running = running.withLock({ $0 }) else { return }
        for stream in running.streams { try? await stream.updateContentFilter(filter) }
    }

    func stop() async {
        guard let running = running.withLock({ running in defer { running = nil }; return running }) else { return }
        NotificationCenter.default.removeObserver(running.windows)
        for stream in running.streams { try? await stream.stopCapture() }
        // A frame already on its way comes first.
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    private static func configuration(_ width: Int, _ height: Int, pointer: Bool) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = width; configuration.height = height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(ShowMovie.framesPerSecond))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.queueDepth = 6
        configuration.showsCursor = pointer
        return configuration
    }

    private static func filter(_ display: CGDirectDisplayID) async throws -> SCContentFilter {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let shown = content.displays.first(where: { $0.displayID == display }) else { throw ShowFailure.noDisplay }
        let ordinary = await MainActor.run { Set(NSApp.windows.filter { $0.styleMask.contains(.titled) && $0.level == .normal }.map { CGWindowID(max($0.windowNumber, 0)) }) }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        return SCContentFilter(display: shown, excludingApplications: own, exceptingWindows: content.windows.filter { ordinary.contains($0.windowID) })
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        // Idle, blank and suspended frames carry no new picture.
        guard type == .screen, let picture = CMSampleBufferGetImageBuffer(sample),
              let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let status = (info[.status] as? Int).flatMap(SCFrameStatus.init), status == .complete || status == .started else { return }
        // Its times are the host clock's, which `CaptureInstant` counts too.
        let time = CMTimeConvertScale(CMSampleBufferGetPresentationTimeStamp(sample), timescale: 1_000_000_000, method: .default)
        guard time.isValid, time.value > 0 else { return }
        (stream === cleanStream ? clean : frame)?(picture, CaptureInstant(nanoseconds: UInt64(time.value)))
    }

    /// The display went away, or macOS or the person ended the recording.
    func stream(_: SCStream, didStopWithError _: any Error) { stopped?() }
}
