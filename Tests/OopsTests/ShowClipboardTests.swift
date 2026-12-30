import AppKit
@testable import Oops
import OopsCore
import Testing

/// What a walkthrough does to the clipboard, on one of the test's own.
@MainActor struct ShowClipboardTests {
    /// Records, stops, and waits until it is being written.
    private func stopped(_ bench: ShowBench) async throws {
        try await bench.record()
        bench.show.toggle()
        try await until { bench.capture.finishing }
    }

    private func finished(_ bench: ShowBench) async throws {
        bench.capture.finish(nil)
        try await until { bench.show.take.phase == .ready }
    }

    private func copy(_ text: String, on board: NSPasteboard) { board.clearContents(); board.setString(text, forType: .string) }
    private func text(_ bench: ShowBench) -> String? { bench.clipboard.string(forType: .string) }

    @Test func `the handoff replaces what was copied before the stop, once`() async throws {
        let bench = ShowBench()
        defer { bench.clipboard.releaseGlobally() }
        try await bench.record()
        copy("while recording", on: bench.clipboard)
        bench.show.toggle()
        let before = bench.clipboard.changeCount
        try await until { bench.capture.finishing }
        #expect(text(bench) == "while recording", "nothing is copied before it is written")
        try await finished(bench)
        #expect(text(bench) == "handoff" && bench.clipboard.availableType(from: [.rtf, .html, .fileURL, .png, .tiff]) == nil, "plain text only")
        #expect(bench.clipboard.changeCount == before + 1)
        #expect(bench.drop.states.last == .copied(nil) && bench.drop.action == nil)
        #expect(bench.recalled.isEmpty)
    }

    @Test func `something copied since the stop stays, and the capsule offers the handoff`() async throws {
        let bench = ShowBench()
        defer { bench.clipboard.releaseGlobally() }
        try await stopped(bench)
        copy("mine", on: bench.clipboard)
        bench.capture.shortfall = .voice
        try await finished(bench)
        #expect(text(bench) == "mine")
        #expect(bench.drop.states.last == .ready(.voice))
        #expect(bench.drop.states.last?.text(marks: 0) == "Ready, some voice is missing")

        try #require(bench.drop.action).perform()
        try await until { bench.drop.states.last == .copied(.voice) }
        #expect(text(bench) == "stored handoff" && bench.recalled == ["walkthrough"], "made again from what is stored")
    }

    @Test func `a discarded or failed walkthrough leaves the clipboard and the last one alone`() async throws {
        let bench = ShowBench()
        defer { bench.clipboard.releaseGlobally() }
        copy("mine", on: bench.clipboard)
        #expect(!bench.show.canCopyAgain)
        try await stopped(bench)
        bench.show.discard()
        bench.capture.finish(nil)
        await settle()
        #expect(text(bench) == "mine" && !bench.show.canCopyAgain)

        try await stopped(bench)
        bench.capture.finish(.saving)
        try await until { bench.show.take.phase == .failed(.saving) }
        #expect(text(bench) == "mine" && !bench.show.canCopyAgain)

        try await stopped(bench)
        try await finished(bench)
        copy("later", on: bench.clipboard)
        try await stopped(bench)
        #expect(!bench.show.canCopyAgain, "not while another is at work")
        bench.show.discard()
        #expect(bench.show.canCopyAgain, "the one before is still there")
        #expect(text(bench) == "later")
    }

    @Test func `a walkthrough started while the last is looked up keeps the clipboard as it is`() async throws {
        let bench = ShowBench()
        defer { bench.clipboard.releaseGlobally() }
        try await stopped(bench)
        try await finished(bench)
        copy("mine", on: bench.clipboard)
        bench.show.copyAgain()
        bench.show.toggle()
        await settle()
        #expect(bench.recalled == ["walkthrough"] && text(bench) == "mine")
        #expect(bench.show.take.phase == .starting)
        #expect(bench.drop.states.last == .starting)
    }

    @Test func `one deleted since says so and copies nothing`() async throws {
        let bench = ShowBench()
        defer { bench.clipboard.releaseGlobally() }
        try await stopped(bench)
        try await finished(bench)
        copy("mine", on: bench.clipboard)
        bench.stored = nil
        bench.show.copyAgain()
        try await until { bench.drop.states.last == .gone }
        #expect(text(bench) == "mine" && !bench.show.canCopyAgain && bench.drop.action == nil)
    }

    @Test func `one that can't be read for now can still be copied later`() async throws {
        let bench = ShowBench()
        defer { bench.clipboard.releaseGlobally() }
        try await stopped(bench)
        try await finished(bench)
        copy("mine", on: bench.clipboard)
        bench.isStoreBusy = true
        bench.show.copyAgain()
        try await until { bench.drop.states.last == .ready(nil) }
        #expect(text(bench) == "mine" && bench.show.canCopyAgain)
        bench.isStoreBusy = false
        try #require(bench.drop.action).perform()
        try await until { self.text(bench) == "stored handoff" }
    }

    @Test func `the copy is made though another feature has the capsule`() async throws {
        let bench = ShowBench()
        defer { bench.clipboard.releaseGlobally() }
        try await stopped(bench)
        try await finished(bench)
        bench.drop.free = false
        bench.show.copyAgain()
        try await until { self.text(bench) == "stored handoff" }
        #expect(bench.drop.states.count { $0.isReady } == 1)
    }
}
