import AppKit
import CoreVideo
import ImageIO
import OopsCore
import OSLog
import Synchronization
import UniformTypeIdentifiers

/// Takes each mark's pictures while the walkthrough records, from the display's own pixels without the pointer on them:
/// the whole display with the mark's pin, the same one clean, and the part around the spot. Only the newest picture and
/// those of marks still being written are held. A picture that can't be written costs no mark.
final class ShowStills: @unchecked Sendable {
    /// A copy of the display's pixels, shared by the marks made on the same picture.
    private final class Still: Sendable {
        /// How many there are at once.
        static let limit = 6
        let image: CGImage
        let at: CaptureInstant
        private let count: Count

        init(_ image: CGImage, at: CaptureInstant, count: Count) {
            self.image = image; self.at = at; self.count = count
            count.value.add(1, ordering: .relaxed)
        }

        deinit { count.value.subtract(1, ordering: .relaxed) }
    }

    private final class Count: Sendable { let value = Atomic(0) }

    private struct Request { let mark: ShowMark; var pick: ShowFramePick<CVPixelBuffer> }

    private static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")
    /// How long a picture from before a mark may take to come. On a still display none does.
    private static let latency = 0.25

    private let folder: URL
    private let display: ShowDisplay
    /// Everything below is used on it.
    private let queue = DispatchQueue(label: "oops.show.stills", qos: .userInitiated)
    private let encoder = DispatchQueue(label: "oops.show.stills.encoder", qos: .utility)
    private var clock: ShowClock?
    private var newest: (picture: CVPixelBuffer, at: CaptureInstant)?
    private var requests: [Request] = []
    private weak var last: Still?
    private let count = Count()
    private var isOver = false
    private let isCancelled = Atomic(false)
    /// Used on `encoder`.
    private var frames: [ShowFrame] = []

    init(folder: URL, display: ShowDisplay) { self.folder = folder.appending(path: "frames"); self.display = display }

    func begin(_ clock: ShowClock) { queue.async { [self] in self.clock = clock } }

    func shown(_ picture: CVPixelBuffer, at instant: CaptureInstant) {
        nonisolated(unsafe) let picture = picture
        queue.async { [self] in
            guard !isOver else { return }
            newest = (picture, instant)
            var settled: [Request] = []
            requests = requests.compactMap { request in
                var request = request
                guard request.pick.offer(picture, at: instant) else { return request }
                settled.append(request)
                return nil
            }
            settled.forEach(take)
        }
    }

    func mark(_ mark: ShowMark, at instant: CaptureInstant) {
        queue.async { [self] in
            guard !isOver else { return }
            requests.append(Request(mark: mark, pick: ShowFramePick(moment: instant, newest: newest)))
            queue.asyncAfter(deadline: .now() + Self.latency) { [self] in settle { $0.mark.number == mark.number } }
        }
    }

    /// Returns every picture taken, once they are written, for a walkthrough that lasted `durationMs`.
    func finish(durationMs: Int = .max) async -> [ShowFrame] {
        await withCheckedContinuation { done in
            queue.async { [self] in
                settle { _ in true }
                isOver = true; newest = nil
                encoder.async { [self] in
                    let within = frames.map { frame in
                        ShowFrame(mark: frame.mark, requestedMs: frame.requestedMs, capturedMs: min(frame.capturedMs, durationMs),
                                  file: frame.file, cleanFile: frame.cleanFile, detail: frame.detail)
                    }
                    done.resume(returning: within.sorted { ($0.mark ?? 0) < ($1.mark ?? 0) })
                }
            }
        }
    }

    /// Writes nothing more. What was written goes with the folder.
    func cancel() {
        isCancelled.store(true, ordering: .releasing)
        queue.async { [self] in isOver = true; newest = nil; requests = [] }
        // The one being written ends first, so that nothing appears once the folder is deleted.
        encoder.sync {}
    }

    private func settle(_ which: (Request) -> Bool) {
        let settled = requests.filter(which)
        requests.removeAll(where: which)
        settled.forEach(take)
    }

    private func take(_ request: Request) {
        guard let picked = request.pick.picked, let clock else { return Self.log.error("no picture for a mark") }
        guard let still = still(picked.picture, at: picked.at) else { return Self.log.error("no room for a mark's picture") }
        // On the display since before the start: that is when it was first there to see.
        let captured = clock.milliseconds(at: picked.at) ?? 0
        encoder.async { [self] in write(request.mark, image: still.image, capturedMs: captured) }
    }

    /// A copy, so the stream gets its buffer back however long the writing takes. A burst of marks on a moving display
    /// can outrun the writing: past the limit a mark goes without a picture rather than the Mac without memory.
    private func still(_ picture: CVPixelBuffer, at instant: CaptureInstant) -> Still? {
        if let last, last.at == instant { return last }
        guard count.value.load(ordering: .relaxed) < Still.limit, let image = Self.image(picture) else { return nil }
        let still = Still(image, at: instant, count: count)
        last = still
        return still
    }

    private func write(_ mark: ShowMark, image: CGImage, capturedMs: Int) {
        guard !isCancelled.load(ordering: .acquiring) else { return }
        do {
            // The recorder makes the walkthrough's folder: once it is gone, so is the walkthrough.
            if !FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            let name = "mark-\(mark.number)", scale = Double(image.width) / display.bounds.width
            guard let position = mark.position else {
                let file = try save(image, "\(name).jpg", .jpeg)
                return frames.append(ShowFrame(mark: mark.number, requestedMs: mark.atMs, capturedMs: capturedMs, file: file))
            }
            let area = ShowDetailArea(around: position, on: display), pixel = position.pixel(width: image.width, height: image.height)
            let spot = CGPoint(x: Double(pixel.x) + 0.5, y: Double(pixel.y) + 0.5)
            guard let pinned = ShowPin.draw(mark.number, on: image, at: spot, scale: scale),
                  let part = image.cropping(to: CGRect(x: area.x, y: area.y, width: area.width, height: area.height)),
                  let detail = ShowPin.draw(mark.number, on: part, at: CGPoint(x: spot.x - Double(area.x), y: spot.y - Double(area.y)), scale: scale)
            else { throw CocoaError(.fileWriteUnknown) }
            try frames.append(ShowFrame(mark: mark.number, requestedMs: mark.atMs, capturedMs: capturedMs, file: save(pinned, "\(name).jpg", .jpeg),
                                        cleanFile: save(image, "\(name)-clean.jpg", .jpeg),
                                        detail: ShowDetail(file: save(detail, "\(name)-detail.png", .png), area: area.area)))
        } catch {
            Self.log.error("could not write a mark's picture (\((error as NSError).code, privacy: .public))")
        }
    }

    private func save(_ image: CGImage, _ name: String, _ type: UTType) throws -> ShowPath {
        guard let path = ShowPath(rawValue: "frames/" + name),
              let file = CGImageDestinationCreateWithURL(folder.appending(path: name) as CFURL, type.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        return path
    }

    private static func image(_ picture: CVPixelBuffer) -> CGImage? {
        guard CVPixelBufferLockBaseAddress(picture, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        let height = CVPixelBufferGetHeight(picture), row = CVPixelBufferGetBytesPerRow(picture)
        guard let base = CVPixelBufferGetBaseAddress(picture), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = CGDataProvider(data: Data(bytes: base, count: height * row) as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: CVPixelBufferGetWidth(picture), height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
                       space: space, bitmapInfo: info, provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
