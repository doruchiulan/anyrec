import Foundation
import Testing
import AnyRecKit
@testable import AnyRecBar

@MainActor
struct QuitTests {
    @Test("Quitting with nothing running does not wait")
    func idleQuit() {
        let controller = RecordingController(processing: RecordingJobs { _, _ in RecordingJobs.Result() }, completedSetup: true)
        #expect(!controller.requestQuit { _ in Issue.record("replied to a quit that never waited") })
        #expect(!controller.isQuitting)
    }

    @Test("Don't Quit leaves the transcription running and Stop and Quit ends it")
    func waitingQuit() async throws {
        let request = RecordingJobs.Request(transcribing: URL(fileURLWithPath: "/tmp/anyrec-quit-\(UUID())"), engine: .whisper)
        let directory = request.directory
        let jobs = RecordingJobs { _, progress in
            progress(RecordingJobs.Update(stage: .transcribing, message: "Transcribing…"))
            try? await Task.sleep(for: .seconds(30))
            return RecordingJobs.Result(transcript: Task.isCancelled ? .cancelled : .nothingHeard)
        }
        let controller = RecordingController(processing: jobs, completedSetup: true)
        jobs.onCompletion = nil
        jobs.enqueue(request)
        try await until { jobs.items[directory]?.stage == .transcribing }

        var replies: [Bool] = []
        #expect(controller.requestQuit { replies.append($0) })
        #expect(controller.isQuitting && !controller.acceptsProcessing)
        #expect(controller.quitBlockers == ["\(directory.lastPathComponent): Transcribing…"])
        controller.keepRunning()
        #expect(replies == [false])
        #expect(!controller.isQuitting && jobs.items[directory]?.isWorking == true)

        #expect(controller.requestQuit { replies.append($0) })
        controller.cancelAllWork()
        try await until { replies.count == 2 }
        #expect(replies == [false, true])
        if case .cancelled = jobs.items[directory]?.result?.transcript {} else { Issue.record("not cancelled") }
    }

    private func until(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
