import Foundation
import Testing

@testable import AnyRecKit

@Suite("Recording library")
struct RecordingLibraryTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("anyrec-library-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("lists recording folders newest first and ignores everything else")
    func ordering() throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["rec-2026-10-20-090000", "rec-2026-10-21-101500", "notes"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }

        let entries = RecordingLibrary.entries(in: root)

        #expect(entries.map(\.name) == ["rec-2026-10-21-101500", "rec-2026-10-20-090000"])
    }

    @Test("reads the start from the folder name")
    func started() throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("rec-2026-10-21-101500")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let parts = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute], from: RecordingLibrary.entry(at: folder).started)

        #expect(parts.year == 2026 && parts.month == 10 && parts.day == 21)
        #expect(parts.hour == 10 && parts.minute == 15)
    }

    @Test("finds the newest transcript and the summary beside it")
    func artefacts() throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("rec-2026-10-21-101500")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in ["transcript-apple.json", "transcript-whisper.json", "summary-whisper.md"] {
            try Data().write(to: folder.appendingPathComponent(file))
        }

        let entry = RecordingLibrary.entry(at: folder)

        #expect(entry.transcript?.lastPathComponent == "transcript-whisper.json")
        #expect(entry.summary?.lastPathComponent == "summary-whisper.md")
        #expect(entry.video == nil && entry.tracks == 0)
    }

    @Test("previews 160 characters of reviewed text until a summary supplies its first sentence")
    func preview() throws {
        let folder = try root()
        defer { try? FileManager.default.removeItem(at: folder) }
        let opening = String(repeating: "x", count: 158)
        let transcript = Transcript(utterances: [
            Utterance(start: 0, end: 1, text: opening),
            Utterance(start: 1, end: 2, text: "Original"),
            Utterance(start: 2, end: 3, text: "Later")
        ], language: "en", engine: "whisper")
        try TranscriptStore.publish(transcript, voices: nil, in: folder)
        let source = try #require(TranscriptStore.activeTranscript(in: folder))
        let wording = WordingLayer(
            source: source.lastPathComponent, lineCount: 3, provider: .codex,
            changes: [.init(line: 1, text: " \n👩🏽‍💻 ready")], compared: [], suggestions: [],
            speakerChanges: [], failures: [], batchFailures: [], batchCount: 1, notes: [])
        try TranscriptStore.publishWording(wording, voices: nil, in: folder)
        #expect(RecordingLibrary.entry(at: folder).preview == opening + " 👩🏽‍💻")

        let summary = Summary(overview: " Ready! Next steps.", decisions: [], actions: [], provider: "test")
        try TranscriptStore.publishSummary(summary, for: source, names: [:])
        #expect(RecordingLibrary.entry(at: folder).preview == "Ready!")
    }

    @Test("the waveform is read from its cache, and a cache of the wrong size is ignored")
    func waveformCache() throws {
        let folder = try root()
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent(Waveform.fileName)
        let stored = (0..<Waveform.columns).map { Float($0) / Float(Waveform.columns) }
        try JSONEncoder().encode(stored).write(to: cache)

        #expect(Waveform.of(folder, duration: 60) == stored)

        try JSONEncoder().encode([Float(1)]).write(to: cache)
        /// No audio to decode either, so a stale cache comes back empty rather than wrong.
        #expect(Waveform.of(folder, duration: 60).isEmpty)
    }
}
