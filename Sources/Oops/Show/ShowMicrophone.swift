import Foundation
import OopsCore
import OSLog

/// The voice over a walkthrough, as 16 kHz mono blocks with when they were captured. It opens the microphone chosen in
/// Settings for itself, so nothing Dictate heard before can be in it. A microphone that goes away is opened again, on
/// whatever input there is by then, and what was missed is missing.
final class ShowMicrophone: @unchecked Sendable {
    private static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")
    private static let retry = 0.5

    private let source: any DictationAudioSource
    private let ring = DictationAudioRing()
    /// Everything below is used on it.
    private let queue = DispatchQueue(label: "oops.show.microphone", qos: .userInitiated)
    private var converter: DictationAudioConverter?
    private var heard: (@Sendable ([Float], CaptureInstant) -> Void)?
    private var through: CaptureInstant?
    private var timer: any DispatchSourceTimer?
    private var retryAt = DispatchTime.now()

    init(source: any DictationAudioSource) { self.source = source }

    /// The newest block's RMS level, from any thread.
    var level: Float { ring.latestLevel }

    /// Opens the microphone; `heard` is told of each block, on a thread of this one's own.
    func open(heard: @escaping @Sendable ([Float], CaptureInstant) -> Void) async throws(DictationAudioError) {
        let result: Result<Void, DictationAudioError> = await withCheckedContinuation { done in
            queue.async { [self] in
                do throws(DictationAudioError) {
                    try openSource()
                    self.heard = heard
                    let timer = DispatchSource.makeTimerSource(queue: queue)
                    timer.schedule(deadline: .now(), repeating: .milliseconds(20))
                    timer.setEventHandler { [weak self] in self?.drain() }
                    timer.resume()
                    self.timer = timer
                    done.resume(returning: .success(()))
                } catch { done.resume(returning: .failure(error)) }
            }
        }
        try result.get()
    }

    /// Closes once what was said up to `end` has come, or can't come any more.
    func close(at end: CaptureInstant) async {
        let deadline = ContinuousClock.now + .milliseconds(400)
        while ContinuousClock.now < deadline, !(await isPast(end)) { try? await Task.sleep(for: .milliseconds(10)) }
        await withCheckedContinuation { done in queue.async { [self] in closeSource(); done.resume() } }
    }

    /// Lets go of the microphone at once, and tells of nothing more.
    func cancel() { queue.async { [self] in heard = nil; closeSource() } }

    private func isPast(_ end: CaptureInstant) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                drain()
                done.resume(returning: converter == nil || through.map { $0 >= end } ?? false)
            }
        }
    }

    private func openSource() throws(DictationAudioError) {
        ring.reset()
        let rate = try source.open(into: ring)
        do { converter = try DictationAudioConverter(sourceRate: rate) } catch { source.close(); throw error }
    }

    private func closeSource() {
        timer?.cancel(); timer = nil
        source.close()
        drain()
        flush()
        heard = nil
    }

    private func drain() {
        guard let converter else { return reopen() }
        ring.drain { block, capturedThrough in
            let (samples, samplesThrough) = converter.push(block, capturedThrough: capturedThrough)
            through = capturedThrough
            if !samples.isEmpty { heard?(samples, samplesThrough) }
        }
        guard ring.isEnded else { return }
        Self.log.notice("microphone lost")
        flush()
    }

    /// The last milliseconds are still inside the converter.
    private func flush() {
        guard let converter, let through else { return self.converter = nil }
        let samples = converter.finish()
        if !samples.isEmpty { heard?(samples, through) }
        self.converter = nil
    }

    private func reopen() {
        guard timer != nil, DispatchTime.now() >= retryAt else { return }
        retryAt = .now() + Self.retry
        do throws(DictationAudioError) { try openSource(); Self.log.notice("microphone reopened") } catch {}
    }
}
