import Foundation
import Testing

@testable import AnyRecBar
@testable import AnyRecKit

@Suite("Library search")
@MainActor
struct LibrarySearchTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "anyrec-search-\(UUID())", directoryHint: .isDirectory)

    private func recording(_ minute: Int, saying text: String) throws -> URL {
        let folder = root.appending(path: "2026-01-05 10.0\(minute) Planning", directoryHint: .isDirectory)
        try RecordingLayout(directory: folder).prepare()
        try RecordingInfo(title: "Planning", bundleID: nil, width: 0, height: 0, fps: 0, startedAt: Date(timeIntervalSince1970: 1_767_600_000 + Double(minute) * 60))
            .write(to: folder)
        try TranscriptStore.publish(
            Transcript(utterances: [Utterance(start: 0, end: 1, text: text, speaker: .voice("A"))], language: "en", engine: "parakeet"),
            voices: RecordingVoices(voices: [.init(letter: "A", print: [0.1], sample: "sample", start: 0, end: 1, name: "Mara")]), in: folder)
        return RecordingLibrary.entry(at: folder).directory
    }

    private func found(_ query: String, _ search: LibrarySearch, _ entries: [LibraryEntry]) -> [URL] {
        search.results(for: query, in: entries).map(\.directory)
    }

    @Test("a renamed voice is found by its new name only, and recordings that did not change are not read again")
    func renamedVoice() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try recording(1, saying: "The invoice is late."), second = try recording(2, saying: "The invoice went out.")
        let search = LibrarySearch()
        var library = RecordingLibrary.entries(in: root)
        await search.read(library)
        #expect(found(" INVOICE ", search, library) == [second, first])
        #expect(found("mara", search, library) == [second, first])
        #expect(found("planning", search, library) == [second, first])
        #expect(found("zebra", search, library).isEmpty)

        try TranscriptStore.updateSpeakers(in: first) { layer, _ in layer.voices?.name("A", "Lena") }
        try FileManager.default.removeItem(at: try #require(library.first { $0.directory == second }?.transcript))
        library = library.map { $0.directory == first ? RecordingLibrary.entry(at: first) : $0 }
        await search.read(library)
        #expect(found("lena", search, library) == [first])
        #expect(found("mara", search, library) == [second])
    }

    @Test("a meeting published again into the same folder is searched by its new transcript")
    func republishedMeeting() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID(), started = Date(timeIntervalSince1970: 1_767_600_000)
        let folder = root.appending(path: "Meeting \(id.uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func publish(ending: String) throws {
            let lines = (0..<10).map { Utterance(start: Double($0), end: Double($0) + 1, text: $0 == 9 ? ending : "Right.", speaker: .named("Mara")) }
            let meeting = SharedMeeting(id: id, title: "Roadmap", started: started, audioOnly: true,
                                        transcript: Transcript(utterances: lines, language: "en", engine: "shared"),
                                        summary: nil, legacySummary: nil, mediaStamp: "0/0")
            try meeting.encoded().write(to: folder.appending(path: SharedMeeting.manifest))
        }
        try publish(ending: "Ship the invoice.")
        let state = root.appending(path: "state.json")
        try await MeetingSync(stateFile: state).setLocation(root)
        let team = TeamLibrary(stateFile: state), search = LibrarySearch()
        await team.relocate([])
        await search.read(team.meetings)
        let before = team.entries
        #expect(before.count == 1 && search.results(for: "invoice", in: before) == before)

        try publish(ending: "Ship the receipt.")
        await team.relocate([])
        try #require(team.entries == before)
        await search.read(team.meetings)
        #expect(search.results(for: "receipt", in: team.entries) == before)
        #expect(search.results(for: "invoice", in: team.entries).isEmpty)
    }

    private struct Source: Equatable, Identifiable, Sendable {
        let id: URL
        let text: String
        init(_ name: String, _ text: String) { id = URL(filePath: "/\(name)"); self.text = text }
    }

    private final class Reads: @unchecked Sendable {
        private let lock = NSLock()
        private var texts: [String] = []
        private let started = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0)
        func waitForOld() { _ = started.wait(timeout: .now() + 10) }
        func finishOld() { resume.signal() }
        var all: [String] { lock.withLock { texts } }
        func read(_ source: Source) -> String? {
            lock.withLock { texts.append(source.text) }
            guard source.text == "old" else { return source.text }
            started.signal()
            _ = resume.wait(timeout: .now() + 10)
            return source.text
        }
    }

    @Test("a superseded run that finishes late gives no texts, and what it read is kept for the next run")
    func supersededRun() async {
        let reads = Reads(), texts = SearchTexts<Source> { reads.read($0) }
        let same = Source("a", "same"), old = Source("b", "old"), new = Source("b", "new")
        let superseded = Task.detached { await texts.texts(for: [same, old, Source("c", "never")]) }
        await Task.detached { reads.waitForOld() }.value
        superseded.cancel()
        let current = Task.detached { await texts.texts(for: [same, new]) }
        reads.finishOld()
        #expect(await superseded.value == nil)
        #expect(await current.value == [same.id: "same", new.id: "new"])
        #expect(reads.all == ["same", "old", "new"])
    }

    @Test("a removed recording's text is dropped, and one that could not be read is tried again")
    func removedAndUnreadable() async {
        let reads = Reads(), unreadable = Source("b", "unreadable"), gone = Source("a", "gone")
        let texts = SearchTexts<Source> { reads.read($0) == "unreadable" ? nil : $0.text }
        #expect(await texts.texts(for: [gone, unreadable]) == [gone.id: "gone"])
        #expect(await texts.texts(for: [unreadable]) == [:])
        #expect(await texts.texts(for: [gone]) == [gone.id: "gone"])
        #expect(reads.all == ["gone", "unreadable", "unreadable", "gone"])
    }
}
