import Foundation
import Testing

@testable import AnyRecBar
@testable import AnyRecKit

@Suite("Transcript availability")
@MainActor
struct TranscriptAvailabilityTests {
    @Test("a saved no-speech outcome blocks generation after reload until the audio changes")
    func noSpeech() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-availability-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let plan = OutputPlan(directory: folder)
        try plan.layout.prepare()
        try Data(repeating: 0, count: 2_048).write(to: plan.microphone)
        let controller = RecordingController(completedSetup: true)
        #expect(controller.canTranscribe(RecordingLibrary.entry(at: folder)))
        try TranscriptStore.recordNoSpeech(in: folder)
        #expect(!controller.canTranscribe(RecordingLibrary.entry(at: folder)))
        let silent = RecordingLibrary.entry(at: folder)
        #expect(controller.processingMessage(for: silent) == "No speech detected.")
        try Data(repeating: 0, count: 3_072).write(to: plan.microphone)
        #expect(controller.canTranscribe(RecordingLibrary.entry(at: folder)))
        #expect(controller.processingMessage(for: silent) == nil)
        #expect(controller.processingMessage(for: RecordingLibrary.entry(at: folder)) == nil)
    }

    @Test("a job that heard nothing says so before the library is read again")
    func noSpeechBeforeReload() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-availability-\(UUID())")
        let folder = root.appendingPathComponent("rec-2026-11-03-100842")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = OutputPlan(directory: folder)
        try plan.layout.prepare()
        try Data(repeating: 0, count: 2_048).write(to: plan.microphone)
        let jobs = RecordingJobs { request, _ in
            try? TranscriptStore.recordNoSpeech(in: request.directory)
            return .init(transcript: .nothingHeard)
        }
        let controller = RecordingController(processing: jobs, completedSetup: true)
        controller.configuration.outputRoot = root.path
        let loaded = RecordingLibrary.entry(at: folder)
        #expect(controller.processingMessage(for: loaded) == nil)
        jobs.enqueue(.init(transcribing: loaded.directory, engine: .parakeet))
        await jobs.waitUntilIdle()
        #expect(!loaded.noSpeechDetected)
        #expect(controller.processingMessage(for: loaded) == "No speech detected.")
    }
}
