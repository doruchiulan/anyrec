import Foundation
import Testing

@testable import AnyRecKit

@Suite("Stopping a provider's process")
struct ShellCancellationTests {
    @Test("Cancelling the task stops the child instead of waiting for it to finish")
    func cancelStopsChild() async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        let run = Task {
            try await Shell.cancellableRun("/bin/sh", ["-c", #": > "$1"; exec /bin/sleep 30"#, "test", marker.path])
        }
        defer { run.cancel() }
        while !FileManager.default.fileExists(atPath: marker.path), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(FileManager.default.fileExists(atPath: marker.path))
        let cancelled = ContinuousClock.now
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(ContinuousClock.now - cancelled < .seconds(5))
    }

    @Test("A task cancelled before the child starts never lets it run")
    func cancelledBeforeStart() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let run = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Shell.cancellableRun(missing.path, [])
        }
        await #expect(throws: CancellationError.self) { try await run.value }
    }
}

@Suite("Cancelling a transcription pass")
struct TranscriptPassCancellationTests {
    @Test("A cancelled pass reports that it was cancelled, not that it failed, and writes nothing")
    func cancelledOutcome() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-pass-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pass = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await TranscriptPass.run(OutputPlan(directory: directory), engine: .parakeet)
        }
        let outcome = await pass.value
        guard case .cancelled = outcome else {
            Issue.record("expected .cancelled, got \(outcome)")
            return
        }
        #expect(TranscriptStore.current(in: directory) == nil)
    }
}
