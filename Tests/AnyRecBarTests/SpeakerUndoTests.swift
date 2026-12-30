import Foundation
import Testing
@testable import AnyRecBar
@testable import AnyRecKit

struct SpeakerUndoTests {
    @Test("Undo changes only the speakers and keeps a refreshed summary")
    func laterSummary() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let line = Utterance(start: 0, end: 1, text: "Hello", speaker: .others)
        let source = Transcript(utterances: [line], language: "en", engine: "whisper")
        let url = try TranscriptStore.publish(source, voices: nil, in: directory)[1]
        let before = try #require(SpeakerUndo.capture(in: directory))
        try SpeakerEditing.reassign([0], to: .me, in: directory)
        let undo = SpeakerUndo(before: before, after: try #require(SpeakerUndo.capture(in: directory)))
        let summary = try TranscriptStore.publishSummary(
            Summary(overview: "New", decisions: [], actions: [], provider: "test"), for: url, names: [:])
        #expect(try undo.restore(in: directory))
        #expect(RecordingTranscript.read(in: directory)?.transcript.utterances.first?.speaker == .others)
        #expect(TranscriptStore.activeSummary(in: directory) == summary)
        #expect(Summary.read(summary)?.overview == "New")
    }

    @Test("Undo cannot discard a later transcript or its summary")
    func laterTranscript() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let line = Utterance(start: 0, end: 1, text: "Hello", speaker: .others)
        let source = Transcript(utterances: [line], language: "en", engine: "whisper")
        try TranscriptStore.publish(source, voices: nil, in: directory)
        let before = try #require(SpeakerUndo.capture(in: directory))
        try SpeakerEditing.reassign([0], to: .me, in: directory)
        let undo = SpeakerUndo(before: before, after: try #require(SpeakerUndo.capture(in: directory)))
        let later = try TranscriptStore.publish(source, voices: nil, in: directory)[1]
        let summary = try TranscriptStore.publishSummary(
            Summary(overview: "New", decisions: [], actions: [], provider: "test"), for: later, names: [:])
        #expect(try !undo.restore(in: directory))
        #expect(TranscriptStore.activeTranscript(in: directory) == later)
        #expect(TranscriptStore.activeSummary(in: directory) == summary)
        #expect(Summary.read(summary)?.overview == "New")
    }
}
