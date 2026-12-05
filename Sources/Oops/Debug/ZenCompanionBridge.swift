#if DEBUG
import AppKit
import Darwin
import Network
import OopsCore

/// Explicit development transport only. The named socket lives in an existing owner-only directory.
@MainActor final class ZenCompanionBridge {
    static let bundleID = "app.zen-browser.zen"
    static var socketPath: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-ZenCompanionSocket"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private struct Request: Decodable, Sendable {
        let version: Int
        let source: String
    }

    private struct Reply: Encodable, Sendable {
        let ok: Bool
        let text: String?
    }

    private nonisolated static let maximum = 131_072
    private let listener: NWListener
    private let queue = DispatchQueue(label: "oops.zen-companion")
    private static let feature = DropFeature(name: "zen-fix")
    private var requestID: UUID?
    private var processing: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var provider: ProviderCorrection?

    init?() {
        guard let path = Self.socketPath, path.hasPrefix("/"), path.utf8.count < 100 else { return nil }
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent().path
        var info = stat()
        guard lstat(directory, &info) == 0, info.st_uid == getuid(),
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR), info.st_mode & 0o077 == 0,
              lstat(path, &info) == -1, errno == ENOENT else { return nil }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .unix(path: path)
        guard let listener = try? NWListener(using: parameters) else { return nil }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.accept(connection) ?? connection.cancel() }
        }
        listener.start(queue: queue)
    }

    private func accept(_ connection: NWConnection) {
        guard requestID == nil else { connection.cancel(); return }
        let id = UUID()
        requestID = id
        connection.start(queue: queue)
        processing = Task { [weak self] in await self?.process(connection, id: id) }
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            self?.finish(connection, id: id, cancel: true)
        }
    }

    private func process(_ connection: NWConnection, id: UUID) async {
        defer { finish(connection, id: id) }
        let reply: Reply
        do {
            let header = try await Self.receive(connection, count: 4)
            let size = header.reduce(0) { ($0 << 8) | Int($1) }
            guard size > 0, size <= Self.maximum else { return }
            let data = try await Self.receive(connection, count: size)
            let request = try JSONDecoder().decode(Request.self, from: data)
            reply = try await correct(request, id: id)
        } catch { reply = Reply(ok: false, text: nil) }
        guard requestID == id else { return }
        await Self.reply(connection, reply)
    }

    private func finish(_ connection: NWConnection, id: UUID, cancel: Bool = false) {
        guard requestID == id else { return }
        requestID = nil
        if cancel { processing?.cancel(); provider?.cancel() }
        deadline?.cancel()
        deadline = nil; processing = nil; provider = nil
        (NSApp.delegate as? AppDelegate)?.drop.yield(Self.feature)
        connection.cancel()
    }

    private func correct(_ request: Request, id: UUID) async throws -> Reply {
        try Task.checkCancellation()
        guard requestID == id, request.version == 1, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.bundleID,
              !AppScope.current.contains(Self.bundleID), request.source.utf16.count <= 20_000 else {
            return Reply(ok: false, text: nil)
        }
        let draft = try TextTransaction(value: request.source, selection: NSRange(location: 0, length: request.source.utf16.count))
        guard CorrectionPolicy.hasProse(draft.source) else { return Reply(ok: true, text: request.source) }
        guard let owner = NSApp.delegate as? AppDelegate,
              owner.drop.hold(Self.feature, busy: { [weak self] in self?.requestID == id }) else {
            return Reply(ok: false, text: nil)
        }
        let provider = ProviderCorrection(store: owner.preferences.providers)
        self.provider = provider
        defer { if requestID == id { provider.finish() } }
        let raw = try await provider.complete(draft.source)
        let answer = try CorrectionPolicy.reconcile(raw, original: draft.source, prefix: draft.prefix, suffix: draft.suffix).text
        _ = try draft.validatedReplacement(answer)
        return Reply(ok: true, text: draft.replacement(answer))
    }

    private nonisolated static func receive(_ connection: NWConnection, count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let error { continuation.resume(throwing: error) }
                else if let data, data.count == count { continuation.resume(returning: data) }
                else { continuation.resume(throwing: CancellationError()) }
            }
        }
    }

    private nonisolated static func reply(_ connection: NWConnection, _ reply: Reply) async {
        guard let data = try? JSONEncoder().encode(reply), data.count <= maximum else { return }
        var header = UInt32(data.count).bigEndian
        var frame = withUnsafeBytes(of: &header) { Data($0) }
        frame.append(data)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            connection.send(content: frame, completion: .contentProcessed { _ in continuation.resume() })
        }
    }
}
#endif
