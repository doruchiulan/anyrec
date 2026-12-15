import Foundation
import Testing

@testable import anyrec

/// `anyrec record` waits on its `Interrupt` and only then calls `session.stop`, which
/// finalises the tracks. The signals must still be held at that point: a second Ctrl-C
/// during finalisation otherwise kills the process and leaves files with no `moov`.
@Suite("Interrupt", .serialized)
struct InterruptFinaliseTests {
    /// 0 is SIG_DFL (the signal kills the process), 1 is SIG_IGN.
    private func disposition(of number: Int32) -> Int {
        let previous = signal(number, SIG_IGN)
        signal(number, previous)
        return unsafeBitCast(previous, to: Int.self)
    }

    @Test("While watching, the signals cannot kill the process")
    func heldWhileWatching() {
        let interrupt = Interrupt.watching()
        #expect(disposition(of: SIGINT) == 1)
        #expect(disposition(of: SIGTERM) == 1)
        withExtendedLifetime(interrupt) {}
    }

    @Test("After wait returns, a second Ctrl-C still cannot kill the process before the writers finalise")
    func heldAfterWait() async {
        let interrupt = Interrupt.watching()
        await interrupt.wait(until: { true })
        #expect(disposition(of: SIGINT) == 1, "SIGINT is back to its default action")
        #expect(disposition(of: SIGTERM) == 1, "SIGTERM is back to its default action")
        #expect(disposition(of: SIGHUP) == 1, "SIGHUP is back to its default action")
        withExtendedLifetime(interrupt) {}
    }
}
