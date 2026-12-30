@preconcurrency import AVFoundation
import OopsCore
import OSLog

// The encoder settings, and holding a still picture to the end, follow Hex's `crates/capture-core/src/av_writer.rs` and
// `video_writer.rs` (github.com/anomalyco/hex at c9dc162; MIT, Copyright (c) 2026 Christopher Langton). It holds the last
// picture by editing the finished file; here the picture is written again while recording.

/// Writes a walkthrough's MP4 as it happens: the display's frames and the voice, both timed from the clock's origin.
/// Frames and audio come from threads of their own, and everything runs on one queue. A frame the encoder isn't ready
/// for is dropped and the last one stays up a little longer, so the memory in use doesn't grow with the length.
final class ShowMovieWriter: @unchecked Sendable {
    /// What the finished movie holds.
    struct Summary: Equatable, Sendable { var frames = 0, dropped = 0 }

    private static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")
    private static let timescale: CMTimeScale = 60_000
    /// macOS sends no frame while nothing on the display moves. The last one is written again after this long, or the
    /// writer would hold the voice back waiting for a picture.
    private static let stillness = 1.0
    /// How late a frame may still come after the moment it shows.
    private static let latency = 0.5
    /// How long the voice still waiting has to be written once the movie ends.
    private static let patience = Duration.seconds(10)

    private let queue = DispatchQueue(label: "oops.show.writer", qos: .userInitiated)
    private let url: URL
    private let clock: ShowClock
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let audioFormat: CMAudioFormatDescription
    /// Told once, on the writer's queue, when nothing more can be written: the disk is full, or the encoder gave up.
    private let failed: @Sendable () -> Void
    private var voice: ShowVoiceTrack
    /// Voice the writer wasn't ready for.
    private var waiting: [CMSampleBuffer] = []
    private var last: (picture: CVPixelBuffer, seconds: Double)?
    private var summary = Summary()
    private var isOver = false

    /// Starts the movie at `url`, which must not exist.
    init(url: URL, movie: ShowMovie, clock: ShowClock, failed: @escaping @Sendable () -> Void) throws {
        self.url = url; self.clock = clock; self.failed = failed
        voice = ShowVoiceTrack(clock: clock)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // The header goes first, so a browser plays the file as it arrives.
        writer.shouldOptimizeForNetworkUse = true
        video = AVAssetWriterInput(mediaType: .video, outputSettings: Self.settings(movie))
        video.expectsMediaDataInRealTime = true
        video.mediaTimeScale = Self.timescale
        audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: DictationCapture.sampleRate, AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: ShowMovie.audioBitsPerSecond,
        ])
        audio.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        audioFormat = try CMAudioFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
            mSampleRate: Double(DictationCapture.sampleRate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1,
            mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0
        ))
        guard writer.canAdd(video), writer.canAdd(audio) else { throw ShowFailure.screen }
        writer.add(video); writer.add(audio)
        guard writer.startWriting() else { throw writer.error ?? ShowFailure.saving }
        writer.startSession(atSourceTime: .zero)
    }

    private static func settings(_ movie: ShowMovie) -> [String: Any] {
        [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: movie.width, AVVideoHeightKey: movie.height,
         AVVideoColorPropertiesKey: [
             AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
             AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
         ],
         AVVideoCompressionPropertiesKey: [
             AVVideoQualityKey: 0.7, AVVideoExpectedSourceFrameRateKey: ShowMovie.framesPerSecond,
             AVVideoMaxKeyFrameIntervalDurationKey: 2, AVVideoAllowFrameReorderingKey: false,
             AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
             // Encoding for a live input spends more bytes on less detail with a screen's content, as Hex measured.
             "RealTime": false, "DataRateLimits": [movie.peakBitsPerSecond / 8, 1],
         ] as [String: Any]]
    }

    /// Adds what the display showed at `instant`.
    func append(_ picture: CVPixelBuffer, at instant: CaptureInstant) {
        nonisolated(unsafe) let picture = picture
        queue.async { [self] in write(picture, seconds: seconds(instant)) }
    }

    /// Adds 16 kHz audio whose last sample was captured at `capturedThrough`.
    func append(_ block: [Float], capturedThrough: CaptureInstant) {
        queue.async { [self] in
            guard !isOver else { return }
            hold(until: seconds(capturedThrough) - Self.latency)
            let from = voice.written, samples = voice.place(block, capturedThrough: capturedThrough)
            guard !samples.isEmpty else { return }
            guard let buffer = buffer(samples, from: from) else { return fail() }
            waiting.append(buffer)
            flushVoice()
        }
    }

    /// Ends the movie at `instant` and returns once the file is whole. Nothing may be added after it.
    func finish(at instant: CaptureInstant) async throws(ShowFailure) -> Summary {
        let end = seconds(instant)
        let summary: Summary? = await withCheckedContinuation { done in
            queue.async { [self] in
                guard !isOver, last != nil else { abandon(); return done.resume(returning: nil) }
                // The last picture lasts to the end, however long ago it came.
                if let last, end - last.seconds > 1 / Double(ShowMovie.framesPerSecond) {
                    waitUntilReady(video)
                    write(last.picture, seconds: end - 1 / Double(ShowMovie.framesPerSecond))
                }
                video.markAsFinished()
                // The last words are written, or the movie isn't whole.
                let deadline = ContinuousClock.now + Self.patience
                while !isOver, !waiting.isEmpty, ContinuousClock.now < deadline { waitUntilReady(audio); flushVoice() }
                guard !isOver, waiting.isEmpty else { abandon(); return done.resume(returning: nil) }
                isOver = true
                last = nil
                audio.markAsFinished()
                writer.endSession(atSourceTime: CMTime(seconds: end, preferredTimescale: Self.timescale))
                writer.finishWriting { [self] in
                    queue.async { [self] in
                        if writer.status != .completed { try? FileManager.default.removeItem(at: url) }
                        done.resume(returning: writer.status == .completed ? self.summary : nil)
                    }
                }
            }
        }
        guard let summary else { throw .saving }
        return summary
    }

    /// Stops at once and deletes the file, finished or not.
    func cancel() { queue.sync { abandon() } }

    private func abandon() {
        isOver = true
        last = nil; waiting = []
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: url)
    }

    private func seconds(_ instant: CaptureInstant) -> Double {
        instant >= clock.origin ? Double(instant.nanoseconds - clock.origin.nanoseconds) / 1e9 : 0
    }

    private func write(_ picture: CVPixelBuffer, seconds: Double) {
        guard !isOver else { return }
        // A frame from before the start shows what was still on the display when it came.
        guard last.map({ seconds > $0.seconds }) ?? true else { return }
        guard video.isReadyForMoreMediaData else {
            if writer.status == .failed { return fail() }
            summary.dropped += 1
            return
        }
        guard adaptor.append(picture, withPresentationTime: CMTime(seconds: last == nil ? 0 : seconds, preferredTimescale: Self.timescale)) else {
            return fail()
        }
        last = (picture, last == nil ? 0 : seconds)
        summary.frames += 1
        flushVoice()
    }

    private func hold(until seconds: Double) {
        guard let last, seconds - last.seconds >= Self.stillness else { return }
        write(last.picture, seconds: seconds)
    }

    private func flushVoice() {
        while !isOver, let next = waiting.first, audio.isReadyForMoreMediaData {
            guard audio.append(next) else { return fail() }
            waiting.removeFirst()
        }
        if writer.status == .failed { fail() }
    }

    private func buffer(_ samples: [Float], from: Int) -> CMSampleBuffer? {
        let bytes = samples.count * MemoryLayout<Float>.size
        guard let block = try? CMBlockBuffer(length: bytes) else { return nil }
        let copied = samples.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }
        guard copied == noErr else { return nil }
        return try? CMSampleBuffer(dataBuffer: block, formatDescription: audioFormat, numSamples: samples.count,
                                   presentationTimeStamp: CMTime(value: CMTimeValue(from), timescale: CMTimeScale(DictationCapture.sampleRate)),
                                   packetDescriptions: [])
    }

    /// Only as the movie ends, when the encoder has nothing left to wait for but itself.
    private func waitUntilReady(_ input: AVAssetWriterInput) {
        for _ in 0..<400 where !input.isReadyForMoreMediaData && writer.status == .writing { Thread.sleep(forTimeInterval: 0.005) }
    }

    private func fail() {
        guard !isOver else { return }
        Self.log.error("movie failed: \(self.writer.error.map { String(describing: $0) } ?? "no reason", privacy: .public)")
        abandon()
        failed()
    }
}
