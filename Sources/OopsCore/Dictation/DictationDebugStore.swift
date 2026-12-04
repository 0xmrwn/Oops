import Foundation

/// Monthly `dictations-YYYY-MM.jsonl` files beside Fix's debug log, with each dictation's audio under
/// `audio/YYYY-MM/`, in one owner-only folder, pruned oldest first past a size cap.
public final class DictationDebugStore: @unchecked Sendable {
    public let directory: URL
    public let capacity: Int
    private let queue = DispatchQueue(label: "oops.DictationDebugLog", qos: .utility)

    /// About 4 hours of audio at 16 kHz.
    public init(directory: URL = DebugLogStore.defaultDirectory, capacity: Int = 1_000_000_000) {
        self.directory = directory; self.capacity = capacity
    }

    public var audioDirectory: URL { directory.appendingPathComponent("audio") }

    /// Writes the record and its audio off the caller's thread: encoding a minute of audio never holds up a dictation.
    public func append(_ record: DictationDebugRecord, audio samples: [Float], sampleRate: Int) {
        queue.async { [self] in
            var record = record
            let month = Self.month(of: record.date)
            if !samples.isEmpty {
                let file = "audio/\(month)/\(record.id.uuidString).wav"
                if write(DictationWAV.encode(samples, sampleRate: sampleRate), to: directory.appendingPathComponent(file), append: false) {
                    record.audio = .init(file: file, sampleRate: sampleRate, channels: 1, format: "pcm_f32le", frames: samples.count)
                }
            }
            appendLine(.dictation(record))
        }
    }

    public func append(_ cleanup: DictationDebugCleanup) {
        queue.async { [self] in appendLine(.cleanup(cleanup)) }
    }

    /// Waits for pending appends (tests).
    public func flush() { queue.sync {} }

    public func files() -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasPrefix("dictations-") && $0.hasSuffix(".jsonl") }.sorted().map { directory.appendingPathComponent($0) }
    }

    /// Every audio file, oldest month first.
    public func audioFiles() -> [URL] {
        let fm = FileManager.default
        let months = ((try? fm.contentsOfDirectory(atPath: audioDirectory.path)) ?? []).sorted()
        return months.flatMap { month in
            let folder = audioDirectory.appendingPathComponent(month)
            return ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".wav") }.sorted()
                .map { folder.appendingPathComponent($0) }
        }
    }

    public var size: Int {
        (files() + audioFiles()).reduce(0) { $0 + Self.size(of: $1) }
    }

    public func deleteAll() throws {
        flush()
        for file in files() { try FileManager.default.removeItem(at: file) }
        if FileManager.default.fileExists(atPath: audioDirectory.path) { try FileManager.default.removeItem(at: audioDirectory) }
    }

    /// Every entry, oldest first. Lines that don't decode (a newer version, a torn write) are skipped.
    public func entries() -> [DictationDebugEntry] {
        flush()
        let decoder = DebugLogStore.decoder()
        return files().flatMap { file in
            guard let data = try? Data(contentsOf: file) else { return [DictationDebugEntry]() }
            return data.split(separator: 0x0A).compactMap { try? decoder.decode(DictationDebugEntry.self, from: Data($0)) }
        }
    }

    private func appendLine(_ entry: DictationDebugEntry) {
        guard var line = try? DebugLogStore.encoder().encode(entry) else { return }
        line.append(0x0A)
        let month = Self.month(of: entry.date)
        guard write(line, to: directory.appendingPathComponent("dictations-\(month).jsonl"), append: true) else { return }
        prune(keeping: month)
    }

    /// Creates the folders owner-only and the file readable by its owner alone.
    private func write(_ data: Data, to file: URL, append: Bool) -> Bool {
        let fm = FileManager.default
        for folder in [directory, file.deletingLastPathComponent()] {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        if !append || !fm.fileExists(atPath: file.path) {
            guard fm.createFile(atPath: file.path, contents: append ? nil : data, attributes: [.posixPermissions: 0o600]) else { return false }
            if !append { return true }
        }
        guard let handle = try? FileHandle(forWritingTo: file) else { return false }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        return (try? handle.write(contentsOf: data)) != nil
    }

    /// Drops whole months, records and audio together, oldest first, until the rest fits. The current month's records
    /// always stay; past that, its oldest audio goes, and those records keep their text.
    private func prune(keeping current: String) {
        var total = size
        guard total > capacity else { return }
        let fm = FileManager.default
        let months = Set(files().map { String($0.deletingPathExtension().lastPathComponent.dropFirst("dictations-".count)) })
            .union((try? fm.contentsOfDirectory(atPath: audioDirectory.path)) ?? []).subtracting([current]).filter { $0.count == 7 }.sorted()
        for month in months where total > capacity {
            for item in [directory.appendingPathComponent("dictations-\(month).jsonl"), audioDirectory.appendingPathComponent(month)] {
                total -= Self.size(of: item)
                try? fm.removeItem(at: item)
            }
        }
        let folder = audioDirectory.appendingPathComponent(current)
        let oldest = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .sorted { Self.modified($0) < Self.modified($1) }
        for file in oldest where total > capacity {
            total -= Self.size(of: file)
            try? fm.removeItem(at: file)
        }
    }

    static func month(of date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    /// A file's size, or everything under a folder.
    private static func size(of url: URL) -> Int {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        guard values?.isDirectory == true else { return values?.fileSize ?? 0 }
        let items = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey])?.allObjects ?? []
        return items.compactMap { $0 as? URL }.reduce(0) { $0 + size(of: $1) }
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
