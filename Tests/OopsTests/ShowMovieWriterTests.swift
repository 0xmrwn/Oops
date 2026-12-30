@preconcurrency import AVFoundation
@testable import Oops
import OopsCore
import Testing

/// The MP4 itself, from drawn frames and generated sound: no display, no microphone.
@Suite(.oneRecordingAtATime) struct ShowMovieWriterTests {
    private let origin = CaptureInstant(nanoseconds: 90_000_000_000)
    private func at(_ milliseconds: Int) -> CaptureInstant { origin + .milliseconds(milliseconds) }

    private func writer(failed: @escaping @Sendable () -> Void = {}) throws -> (ShowMovieWriter, URL) {
        let url = FileManager.default.temporaryDirectory.appending(path: "show-\(UUID().uuidString).mp4")
        let display = ShowDisplay(bounds: ShowRect(x: 0, y: 0, width: 640, height: 360), pixelWidth: 640, pixelHeight: 360)
        return (try ShowMovieWriter(url: url, movie: ShowMovie(display: display), clock: ShowClock(origin: origin), failed: failed), url)
    }

    @Test func `a flash and a beep at the same moment stay together, and before the start nothing is kept`() async throws {
        let (writer, url) = try writer()
        defer { try? FileManager.default.removeItem(at: url) }
        // Loud sound before the start, then silence with one beep from 2,000 to 2,100 ms.
        writer.append(tone(100), capturedThrough: at(-10))
        for block in 0..<300 {
            let from = block * 10
            writer.append((2_000..<2_100).contains(from) ? tone(10) : silence(10), capturedThrough: at(from + 10))
            if block.isMultiple(of: 4) { writer.append(try frame(white: (2_000..<2_200).contains(from)), at: at(from)) }
            try await Task.sleep(for: .milliseconds(1))
        }
        let summary = try await writer.finish(at: at(3_000))
        #expect(summary.frames + summary.dropped >= 75)

        let asset = AVURLAsset(url: url)
        #expect(abs(try await asset.load(.duration).seconds - 3) < 0.05)
        let flash = try #require(try await firstBright(asset)), beep = try #require(try await firstLoud(asset))
        #expect(abs(flash - 2) < 0.05, "\(flash)")
        #expect(abs(beep - 2) < 0.05, "\(beep)")
    }

    @Test func `one frame of a still display lasts as long as the voice over it`() async throws {
        let (writer, url) = try writer()
        defer { try? FileManager.default.removeItem(at: url) }
        writer.append(try frame(white: true), at: at(0))
        for block in 0..<80 {
            writer.append(tone(100), capturedThrough: at((block + 1) * 100))
            try await Task.sleep(for: .milliseconds(1))
        }
        _ = try await writer.finish(at: at(8_000))
        let asset = AVURLAsset(url: url)
        for type in [AVMediaType.video, .audio] {
            let track = try #require(try await asset.loadTracks(withMediaType: type).first)
            let range = try await track.load(.timeRange)
            #expect(range.start.seconds < 0.05)
            #expect(abs(range.end.seconds - 8) < 0.1, "\(type.rawValue) ends at \(range.end.seconds)")
        }
    }

    @Test func `a voice the encoder is behind on is written to its last word`() async throws {
        let (writer, url) = try writer()
        defer { try? FileManager.default.removeItem(at: url) }
        writer.append(try frame(white: true), at: at(0))
        // Two minutes at once, with only the last tenth of a second loud.
        for block in 1...1_200 { writer.append(block == 1_200 ? tone(100) : silence(100), capturedThrough: at(block * 100)) }
        _ = try await writer.finish(at: at(120_000))
        let beep = try #require(try await firstLoud(AVURLAsset(url: url)))
        #expect(abs(beep - 119.9) < 0.05, "\(beep)")
    }

    @Test func `a cancelled movie leaves no file, and neither does one that never had a picture`() async throws {
        let (cancelled, first) = try writer()
        cancelled.append(try frame(white: true), at: at(0))
        cancelled.cancel(); cancelled.cancel()
        #expect(!FileManager.default.fileExists(atPath: first.path))
        await #expect(throws: ShowFailure.saving) { try await cancelled.finish(at: at(100)) }

        let (empty, second) = try writer()
        empty.append(tone(100), capturedThrough: at(100))
        await #expect(throws: ShowFailure.saving) { try await empty.finish(at: at(100)) }
        #expect(!FileManager.default.fileExists(atPath: second.path))
    }

    private func silence(_ milliseconds: Int) -> [Float] { Array(repeating: 0, count: milliseconds * 16) }
    private func tone(_ milliseconds: Int) -> [Float] { (0..<milliseconds * 16).map { 0.6 * sin(Float($0) * 2 * .pi * 1_000 / 16_000) } }

    private func frame(white: Bool) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        let buffer = try #require(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer), white ? 255 : 20, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }

    /// When the first frame that is mostly white shows.
    private func firstBright(_ asset: AVAsset) async throws -> Double? {
        try await first(asset, .video, [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]) { sample in
            guard let image = CMSampleBufferGetImageBuffer(sample) else { return nil }
            CVPixelBufferLockBaseAddress(image, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            return CVPixelBufferGetBaseAddress(image)!.load(fromByteOffset: 4 * 100, as: UInt8.self) > 180 ? 0 : nil
        }
    }

    /// When the voice first gets loud.
    private func firstLoud(_ asset: AVAsset) async throws -> Double? {
        try await first(asset, .audio, [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true]) { sample in
            guard let block = CMSampleBufferGetDataBuffer(sample), let bytes = try? block.dataBytes() else { return nil }
            let loud = bytes.withUnsafeBytes { $0.bindMemory(to: Float.self).firstIndex { abs($0) > 0.25 } }
            return loud.map { Double($0) / 16_000 }
        }
    }

    private func first(_ asset: AVAsset, _ type: AVMediaType, _ settings: [String: Any], _ find: (CMSampleBuffer) -> Double?) async throws -> Double? {
        let track = try #require(try await asset.loadTracks(withMediaType: type).first)
        let reader = try AVAssetReader(asset: asset), output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        reader.add(output)
        reader.startReading()
        while let sample = output.copyNextSampleBuffer() {
            if let offset = find(sample) { return CMSampleBufferGetPresentationTimeStamp(sample).seconds + offset }
        }
        return nil
    }
}
