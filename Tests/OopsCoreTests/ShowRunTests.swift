import OopsCore
import Testing

struct ShowRunTests {
    private func begin(_ take: inout ShowRun) throws -> Int {
        let number = take.begin()
        return try #require(number)
    }

    private func recording() throws -> (ShowRun, Int) {
        var take = ShowRun()
        let number = try begin(&take)
        #expect(take.started(number) == true)
        return (take, number)
    }

    @Test func `a walkthrough goes from the press to ready, with its marks numbered`() throws {
        var (take, number) = try recording()
        #expect(take.mark() == 1)
        #expect(take.mark() == 2)
        #expect(take.finish() == true)
        #expect(take.phase == .finalizing)
        #expect(take.isBusy)
        #expect(take.mark() == nil, "nothing is recording any more")
        #expect(take.finished(number) == true)
        #expect(take.phase == .ready)
        #expect(!take.isBusy)
    }

    @Test func `nothing begins while one is at work`() throws {
        var (take, _) = try recording()
        #expect(take.begin() == nil)
        #expect(take.finish() == true)
        #expect(take.begin() == nil)
    }

    @Test func `answers for a discarded walkthrough change nothing`() throws {
        var take = ShowRun()
        let first = try begin(&take)
        #expect(take.discard() == true)
        #expect(take.started(first) == false)
        #expect(take.needs(.screen, take: first) == false)
        #expect(take.fail(.screen, take: first) == false)
        #expect(take.phase == .cancelled)

        let second = try begin(&take)
        #expect(take.started(first) == false, "the next walkthrough isn't started by the last one's capture")
        #expect(take.started(second) == true)
        #expect(take.finish() == true)
        #expect(take.discard() == true)
        #expect(take.finished(second) == false, "a file written after the discard is not ready")
        #expect(take.phase == .cancelled)
    }

    @Test func `a walkthrough's marks start again at one`() throws {
        var (take, _) = try recording()
        #expect(take.mark() == 1)
        #expect(take.discard() == true)
        let next = try begin(&take)
        #expect(take.marks == 0)
        #expect(take.started(next) == true)
        #expect(take.mark() == 1)
    }

    @Test func `a permission given leaves the start to the next press`() throws {
        var take = ShowRun()
        let first = try begin(&take)
        #expect(take.needs(.microphone, take: first) == true)
        #expect(!take.isBusy, "waiting on a permission holds nothing")
        #expect(take.isAsking(first))
        #expect(take.started(first) == false)
        #expect(take.allowed(first) == true)
        #expect(take.phase == .idle)

        let second = try begin(&take)
        #expect(take.needs(.screen, take: second) == true)
        #expect(take.allowed(first) == false, "an answer to a question no longer asked")
    }

    @Test func `there is nothing to stop or discard when nothing is at work`() {
        var take = ShowRun()
        #expect(take.finish() == false)
        #expect(take.discard() == false)
        #expect(take.phase == .idle)
    }

    @Test func `access names one need at a time and relaunches last`() {
        func need(_ screen: ShowAccess.Screen, _ microphone: ShowAccess.Microphone) -> ShowNeed? {
            ShowAccess(screen: screen, microphone: microphone).need
        }
        #expect(need(.granted, .granted) == nil)
        #expect(need(.off, .undetermined) == .screen)
        #expect(need(.granted, .undetermined) == .microphone)
        #expect(need(.granted, .denied) == .microphoneSettings)
        #expect(need(.relaunch, .undetermined) == .microphone)
        #expect(need(.relaunch, .granted) == .relaunch)
    }
}
