import Foundation
import Observation
import Testing
@testable import AnyRecBar
@testable import AnyRecKit

@Suite("Speaker desk")
@MainActor
struct SpeakerDeskTests {
    @Test("an answer reaches the panel, then the open recording's entry, before the whole library is scanned")
    func answerBeforeScan() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-desk-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let answered = try recording("Sketch review", in: root), other = try recording("Weekly planning", in: root)
        let controller = try controller(recordings: root)
        await controller.reloadLibrary()
        let desk = SpeakerDesk(directory: answered, controller: controller)
        await desk.load()
        #expect(desk.speakers?.lines.map(\.speaker) == [.voice("A"), .voice("B")])

        /// Only a scan of the library finds this.
        try RecordingTitle.write("Budget check-in", in: other)
        let before = controller.library
        let panel = Panel()
        withObservationTracking { _ = desk.speakers } onChange: {
            MainActor.assumeIsolated { panel.libraryWhenChanged = controller.library }
        }
        desk.assignLines([1], to: .speaker(.voice("A")))

        try await until { controller.library != before }
        #expect(panel.libraryWhenChanged == before)
        #expect(desk.speakers?.lines.map(\.speaker) == [.voice("A"), .voice("A")])
        #expect(entry(answered, in: controller) == RecordingLibrary.entry(at: answered))
        #expect(entry(other, in: controller)?.customTitle == nil)
        try await until { entry(other, in: controller)?.customTitle == "Budget check-in" }
    }

    @MainActor private final class Panel { var libraryWhenChanged: [LibraryEntry]? }

    /// The argument domain wins over a saved folder and is never written to disk; set only
    /// while the controller reads it, so no other test sees it.
    private func controller(recordings root: URL) throws -> RecordingController {
        let defaults = UserDefaults.standard, arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(arguments.merging(["recordingsFolder": root.path]) { $1 }, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain) }
        let controller = RecordingController(completedSetup: true)
        try #require(controller.recordingsFolder.path == root.path)
        return controller
    }

    private func recording(_ title: String, in root: URL) throws -> URL {
        let directory = try OutputPlan.create(in: root, at: Date(), title: title, app: nil).directory
        let lines = [Utterance(start: 0, end: 2, text: "The sketches are ready.", speaker: .voice("A")),
                     Utterance(start: 2, end: 4, text: "Send them after lunch.", speaker: .voice("B"))]
        let voices = ["A", "B"].map { RecordingVoices.Voice(letter: $0, print: [1, 0], sample: "", start: 0, end: 2, name: nil) }
        try TranscriptStore.publish(Transcript(utterances: lines, language: "en", engine: "parakeet"),
                                    voices: RecordingVoices(voices: voices), in: directory)
        return directory
    }

    private func entry(_ directory: URL, in controller: RecordingController) -> LibraryEntry? {
        controller.library.first { $0.directory == directory }
    }

    private func until(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !predicate(), ContinuousClock.now < deadline { await Task.yield() }
        try #require(predicate())
    }
}
