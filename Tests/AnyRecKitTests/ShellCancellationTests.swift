import Foundation
import Testing

@testable import AnyRecKit

@Suite("Stopping a provider's process")
struct ShellCancellationTests {
    @Test("Cancelling the task stops the child instead of waiting for it to finish")
    func cancelStopsChild() async throws {
        let started = ContinuousClock.now
        let run = Task { try await Shell.cancellableRun("/bin/sleep", ["30"]) }
        try await Task.sleep(for: .milliseconds(300))
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test("A task cancelled before the child starts never lets it run")
    func cancelledBeforeStart() async throws {
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-shell-\(UUID())")
        defer { try? FileManager.default.removeItem(at: marker) }
        let run = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Shell.cancellableRun("/bin/sh", ["-c", "sleep 1; touch '\(marker.path)'"])
        }
        await #expect(throws: CancellationError.self) { try await run.value }
        try await Task.sleep(for: .milliseconds(1_500))
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }
}
