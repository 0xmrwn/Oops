import Testing

/// Tests that encode or read a movie take turns, across their suites. Together they keep a small machine so busy that the
/// tests beside them, which wait for something to happen in time, fail.
struct OneRecordingAtATime: SuiteTrait, TestTrait, TestScoping {
    private actor Turn {
        private var taken = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func take() async {
            guard taken else { taken = true; return }
            await withCheckedContinuation { waiting.append($0) }
        }

        /// Straight to the next in line, so nobody slips in between.
        func pass() {
            if waiting.isEmpty { taken = false } else { waiting.removeFirst().resume() }
        }
    }

    private static let turn = Turn()
    /// Each test of the suite takes its own turn.
    let isRecursive = true

    func provideScope(for _: Test, testCase _: Test.Case?, performing function: @concurrent @Sendable () async throws -> Void) async throws {
        await Self.turn.take()
        do { try await function() } catch { await Self.turn.pass(); throw error }
        await Self.turn.pass()
    }
}

extension Trait where Self == OneRecordingAtATime {
    static var oneRecordingAtATime: Self { Self() }
}
