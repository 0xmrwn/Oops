import CoreGraphics
import ImageIO
import OopsCore
import UniformTypeIdentifiers

/// Reads and writes the pictures of a walkthrough's folder.
enum ShowPictureFile {
    /// Writes `image` at `name` in the walkthrough's folder, as its extension says.
    static func save(_ image: CGImage, _ name: String, in folder: URL, quality: Double = 0.9) throws -> ShowPath {
        guard let path = ShowPath(rawValue: name), let type = UTType(filenameExtension: (name as NSString).pathExtension) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let url = path.url(in: folder), parent = url.deletingLastPathComponent()
        // The walkthrough's own folder is never made here: once it is gone, so is the walkthrough.
        if parent.path != folder.path, !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        guard let file = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(file) else {
            // Half a picture is worse than none.
            try? FileManager.default.removeItem(at: url)
            throw CocoaError(.fileWriteUnknown)
        }
        return path
    }

    /// The picture at `path`, no wider or higher than `side`.
    static func load(_ path: ShowPath, in folder: URL, side: Double) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(path.url(in: folder) as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}
