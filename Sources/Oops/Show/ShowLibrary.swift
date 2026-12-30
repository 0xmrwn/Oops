import AppKit
import OopsCore
import OSLog

/// The recorded walkthroughs as Settings and the menu see them, and what can be done with one. The store reads and writes
/// off the main thread. Nothing here logs what a walkthrough holds.
@MainActor @Observable final class ShowLibrary {
    static let shared = ShowLibrary(defaults: .standard)
    private static let log = Logger(subsystem: "dev.0xmrwn.oops", category: "Show")
    private enum Key {
        static let media = "ShowKeepVideosDays", package = "ShowKeepDays", room = "ShowGigabytes", model = "ShowSpeechModel"
        static let all: Set = [media, package, room, model]
    }

    /// Newest first; nil until they are read.
    private(set) var walkthroughs: [ShowStoredSession]?
    /// Those something is being done with: their buttons wait.
    private(set) var busy: Set<String> = []
    /// What the last action couldn't do.
    private(set) var error: String?
    /// The last read failed: `walkthroughs` is what was there before, if anything.
    private(set) var isUnreadable = false
    /// All walkthroughs…: Settings opens on their page.
    var wantsPage = false
    private(set) var retention: ShowRetention
    /// The speech model picked for walkthroughs, by id; nil follows Dictate's.
    private(set) var model: String?

    @ObservationIgnored private var store: ShowStore?
    @ObservationIgnored private var clipboard = NSPasteboard.general
    /// How Settings reads and asks for what Show needs from macOS.
    @ObservationIgnored private(set) var access: any ShowAccessSource = ShowSystemAccess()
    @ObservationIgnored private let defaults: UserDefaults
    /// A test launch that passes one of these choices or its own models, or records somewhere else, saves none of them.
    @ObservationIgnored private var saves: Bool
    @ObservationIgnored private var isTest = false
    @ObservationIgnored private var reads = 0

    /// `domain`: where the choices are saved. The limits are read there alone: one passed at launch would delete
    /// walkthroughs for good, whatever the person had chosen.
    init(defaults: UserDefaults, domain: String = Bundle.main.bundleIdentifier ?? "") {
        self.defaults = defaults
        saves = defaults.volatileDomain(forName: UserDefaults.argumentDomain).keys.allSatisfy { !Key.all.contains($0) } && !FeatureModels.held(defaults)
        let saved = defaults.persistentDomain(forName: domain) ?? [:]
        retention = ShowRetention(mediaDays: saved[Key.media] as? Int, packageDays: saved[Key.package] as? Int, gigabytes: saved[Key.room] as? Int)
        model = defaults.string(forKey: Key.model)
    }

    /// `isTest`: the store or the clipboard isn't the person's, so neither are the choices made meanwhile.
    func open(_ store: ShowStore, access: any ShowAccessSource, clipboard: NSPasteboard = .general, isTest: Bool = false) {
        self.store = store; self.access = access; self.clipboard = clipboard
        self.isTest = isTest
        if isTest { saves = false }
        store.retention = retention
    }

    // MARK: Choices

    /// Applies at once, as Dictate's history does: what is now past its time goes. The person's own walkthroughs only
    /// follow a limit that is saved.
    func setRetention(_ new: ShowRetention) {
        guard new != retention else { return }
        retention = new
        if saves {
            defaults.set(new.mediaDays, forKey: Key.media)
            defaults.set(new.packageDays, forKey: Key.package)
            defaults.set(new.gigabytes, forKey: Key.room)
        }
        guard let store, saves || isTest else { return }
        store.retention = new
        Task {
            do { _ = try await Task.detached(priority: .userInitiated) { try store.cleanUp() }.value } catch { Self.note(error, "clean up") }
            await refresh()
        }
    }

    func setModel(_ id: String) {
        model = id
        if saves { defaults.set(id, forKey: Key.model) }
    }

    // MARK: Reading

    func refresh() async {
        guard let store else { return }
        reads += 1
        let read = reads
        var found: [ShowStoredSession]?
        do { found = try await Task.detached(priority: .userInitiated) { try store.sessions() }.value } catch { Self.note(error, "list") }
        // A later read has the last word.
        guard read == reads else { return }
        isUnreadable = found == nil
        if let found, found != walkthroughs { walkthroughs = found }
    }

    /// After a cleanup or a new walkthrough: only once something has asked for them.
    func changed() { if reads > 0 { Task { await refresh() } } }

    /// What the walkthroughs that aren't kept take: what the limit is about.
    var usedBytes: Int { (walkthroughs ?? []).reduce(0) { $0 + ($1.isKept ? 0 : $1.bytes) } }
    var totalBytes: Int { (walkthroughs ?? []).reduce(0) { $0 + $1.bytes } }

    // MARK: Actions

    /// Whether its handoff, made again from what is left of it, is on the clipboard.
    func copy(_ id: String) async -> Bool {
        guard let handoff = await perform(id, "copy", { store in
            if let text = try store.handoff(id) { return text }
            // Gone, or there with nothing left to read.
            _ = try store.claim(id)
            throw NothingLeft()
        }) else { return false }
        return DictationSession.copyToClipboard(handoff, on: clipboard)
    }

    func setKept(_ id: String, _ kept: Bool) async {
        await perform(id, "keep") { try kept ? $0.keep(id) : $0.unkeep(id) }
        await refresh()
    }

    func delete(_ id: String) async {
        await perform(id, "delete") { _ = try $0.delete(id) }
        await refresh()
    }

    /// The walkthrough's folder, if it is still there.
    func folder(_ id: String) async -> URL? {
        let folder = await perform(id, "find") { store in try withExtendedLifetime(store.claim(id)) { $0.folder } }
        if folder == nil { await refresh() }
        return folder
    }

    /// Copies all of a walkthrough to a new folder in `parent`, beside whatever is there, and gives that folder.
    func export(_ id: String, named name: String, to parent: URL) async -> URL? {
        guard let (copy, missing) = await perform(id, "export", { store in
            for number in 1... {
                let copy = parent.appending(path: number == 1 ? name : "\(name) \(number)", directoryHint: .isDirectory)
                do { return (copy, try store.export(id, to: copy).count) } catch ShowStoreError.alreadyExists where number < 1_000 {}
            }
            throw ShowStoreError.alreadyExists
        }) else { await refresh(); return nil }
        if missing > 0 { error = "Exported without \(missing == 1 ? "a file that is" : "\(missing) files that are") no longer there." }
        return copy
    }

    @discardableResult private func perform<Value: Sendable>(_ id: String, _ what: StaticString,
                                                             _ work: @escaping @Sendable (ShowStore) throws -> Value) async -> Value? {
        guard let store, busy.insert(id).inserted else { return nil }
        defer { busy.remove(id) }
        error = nil
        do { return try await Task.detached(priority: .userInitiated) { try work(store) }.value } catch {
            Self.note(error, what)
            self.error = Self.message(error)
            return nil
        }
    }

    private struct NothingLeft: Error {}

    private static func message(_ error: any Error) -> String {
        switch error {
        case ShowStoreError.notFound: return "That walkthrough is no longer there."
        case is NothingLeft: return "There is nothing left to copy: its video is gone, and it has no words or pictures."
        case ShowStoreError.inUse: return "That walkthrough is in use. Try again in a moment."
        case ShowStoreError.insideStore: return "Choose a folder outside the one Oops keeps walkthroughs in."
        case let error as POSIXError where [.ENOSPC, .EDQUOT].contains(error.code): return "There isn’t enough room on the disk."
        case let error as CocoaError where error.code == .fileWriteOutOfSpace: return "There isn’t enough room on the disk."
        default: return "That didn’t work. \(error.localizedDescription)"
        }
    }

    /// Its kind and nothing else: a message could name a file.
    private static func note(_ error: any Error, _ what: StaticString) {
        let error = error as NSError
        log.warning("could not \(what, privacy: .public) (\(error.domain, privacy: .public) \(error.code, privacy: .public))")
    }
}
