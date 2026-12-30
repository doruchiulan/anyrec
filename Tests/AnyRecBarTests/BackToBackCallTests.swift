import Testing
@testable import AnyRecBar
@testable import AnyRecKit

extension CallAutoRecordingTests {
    @Test("A new call that is still active after Stop gets its own offer or automatic recording")
    func nextCall() {
        for automatic in [false, true] {
            var policy = recordingSlack()
            _ = policy.callEnded(at: start)
            _ = policy.callStarted(teams, context: context(enabled: automatic, canStart: false))
            let next = policy.recordingEnded(context: context(enabled: automatic))
            #expect(next == (automatic ? .watch(teams) : .offer(teams)))
            #expect(policy.recording == nil)
        }
    }

    @Test("Stopping a call does not restart it or a call that already ended")
    func noRestart() {
        var policy = recordingSlack()
        let stopped = policy.recordingEnded(context: context())
        #expect(stopped == .ignore)
        _ = policy.callStarted(teams, context: context(canStart: false))
        _ = policy.callEnded(at: start)
        let ended = policy.recordingEnded(context: context())
        #expect(ended == .ignore)
        _ = policy.callStarted(teams, context: context(canStart: false))
        policy.capturing(teams.bundleID)
        let manual = policy.recordingEnded(context: context())
        #expect(manual == .ignore)
    }
}
