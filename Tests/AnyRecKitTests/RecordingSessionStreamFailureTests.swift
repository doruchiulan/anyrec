import Foundation
import Testing
@testable import AnyRecKit

/// When the stream dies, `Recorder.stop` finalises the tracks and then throws. The mute and
/// participant evidence collected up to then must still be saved beside those tracks.
@Suite("Recording session when the stream dies")
struct RecordingSessionStreamFailureTests {
    struct StreamDied: Error {}

    @Test("mute and participant evidence is kept when stopping the recorder throws")
    func evidenceKeptOnFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-stream-failure-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = try OutputPlan.create(in: root, named: "call")
        let live = MicrophoneLive(duration: 60, spans: [0..<30])
        let evidence = CallParticipants(observations: [
            .init(at: 5, source: "com.microsoft.teams2:1", participants: ["Test Person"], speaking: []),
        ])

        await #expect(throws: StreamDied.self) {
            try await RecordingSession.finish(plan, live: live, evidence: evidence) { throw StreamDied() }
        }

        #expect(MicrophoneLive.read(plan.layout.readURL("microphone-live.json")) == live)
        #expect(CallParticipants.read(in: plan.directory)?.observations.count == 1)
    }
}
