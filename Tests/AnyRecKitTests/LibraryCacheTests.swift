import Foundation
import os
import Testing

@testable import AnyRecKit

/// A reload that keeps the entries of unchanged recordings must answer what reading them
/// all again would, and read only the ones that changed.
@Suite("Library cache")
struct LibraryCacheTests {
    struct Change: CustomTestStringConvertible, Sendable {
        let testDescription: String
        var prepare: @Sendable (URL) throws -> Void = { _ in }
        let apply: @Sendable (URL) throws -> Void
    }

    private final class Reads: Sendable {
        private let names = OSAllocatedUnfairLock(initialState: [String]())
        func note(_ folder: URL) { names.withLock { $0.append(folder.lastPathComponent) } }
        func take() -> [String] { names.withLock { let taken = $0; $0 = []; return taken.sorted() } }
    }

    static let changes = [
        Change(testDescription: "a voice named") { folder in
            _ = try TranscriptStore.updateSpeakers(in: folder) { layer, _ in layer.voices?.voices[0].name = "Mara" }
        },
        Change(testDescription: "a title given") { try RecordingTitle.write("Budget", in: $0) },
        Change(testDescription: "a title removed", prepare: { try RecordingTitle.write("Budget", in: $0) }) {
            try FileManager.default.removeItem(at: title($0))
        },
        Change(testDescription: "a title rewritten in place at the same size and date",
               prepare: { try write("Alpha", to: title($0)) }) { try write("Bravo", to: title($0)) },
        Change(testDescription: "a title replaced by renaming another file of its size and date over it",
               prepare: { try write("Alpha", to: title($0)) }) { folder in
            try write("Bravo", to: aside(folder))
            try #require(rename(aside(folder).path, title(folder).path) == 0)
        },
        Change(testDescription: "a track removed") { try FileManager.default.removeItem(at: OutputPlan(directory: $0).microphone) },
        Change(testDescription: "a track put back", prepare: { try FileManager.default.moveItem(at: track($0), to: aside($0)) }) {
            try FileManager.default.moveItem(at: aside($0), to: track($0))
        },
        Change(testDescription: "a summary selected") { folder in
            let source = try #require(TranscriptStore.activeTranscript(in: folder))
            _ = try TranscriptStore.publishSummary(
                Summary(overview: "Shipped. More later.", decisions: [], actions: [], provider: "test"), for: source, names: [:])
        },
        Change(testDescription: "a translation written") {
            try Data("{}".utf8).write(to: RecordingLayout(directory: $0).writeURL(TranscriptTranslation.fileName))
        },
        Change(testDescription: "a corrupt transcript repaired", prepare: { folder in
            let source = try #require(TranscriptStore.activeTranscript(in: folder))
            try FileManager.default.copyItem(at: source, to: aside(folder))
            try Data("{".utf8).write(to: source)
        }) { folder in
            let source = try #require(TranscriptStore.activeTranscript(in: folder))
            _ = try FileManager.default.replaceItemAt(source, withItemAt: aside(folder))
        },
        Change(testDescription: "a creation date that dates the recording", prepare: { folder in
            try RecordingInfo(title: "Planning", bundleID: nil, width: 1, height: 1, fps: 1).write(to: folder)
        }) { try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: $0.path) },
    ]

    @Test("a changed recording is read again and the others are not", arguments: changes)
    func change(_ change: Change) throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try recording("Changed", in: root)
        _ = try recording("Other", in: root)
        try change.prepare(folder)
        let reads = Reads()
        var cache = cache(reads)
        let before = cache.entries(in: root)
        #expect(reads.take() == ["Changed", "Other"])
        #expect(cache.entries(in: root) == before && reads.take().isEmpty)

        try change.apply(folder)

        let after = cache.entries(in: root)
        #expect(after == RecordingLibrary.entries(in: root))
        #expect(after != before)
        #expect(reads.take() == ["Changed"])
    }

    @Test("a flat folder is kept until its files change or move into the layout")
    func flatFolder() throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("rec-2026-01-05-093000")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 1_000).write(to: folder.appendingPathComponent("microphone.m4a"))
        let reads = Reads()
        var cache = cache(reads)
        _ = cache.entries(in: root)
        _ = cache.entries(in: root)
        #expect(reads.take() == [folder.lastPathComponent])

        try Data("Archived".utf8).write(to: folder.appendingPathComponent(RecordingTitle.fileName))
        #expect(cache.entries(in: root).map(\.title) == ["Archived"])
        _ = RecordingMigration.migrateAll(in: root)
        #expect(cache.entries(in: root) == RecordingLibrary.entries(in: root))
        #expect(reads.take().count == 2)
    }

    @Test("recordings added, renamed and removed are followed, and a removed one is forgotten")
    func comingAndGoing() throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try recording("First", in: root)
        let reads = Reads()
        var cache = cache(reads)
        _ = cache.entries(in: root)
        _ = try recording("Second", in: root)
        #expect(cache.entries(in: root).count == 2)
        #expect(reads.take() == ["First", "Second"])

        let renamed = root.appendingPathComponent("Renamed")
        try FileManager.default.moveItem(at: first, to: renamed)
        #expect(cache.entries(in: root) == RecordingLibrary.entries(in: root))
        #expect(reads.take() == ["Renamed"])

        let away = root.appendingPathExtension("away")
        defer { try? FileManager.default.removeItem(at: away) }
        try FileManager.default.moveItem(at: renamed, to: away)
        #expect(cache.entries(in: root).map(\.name) == ["Second"])
        try FileManager.default.moveItem(at: away, to: renamed)
        #expect(cache.entries(in: root) == RecordingLibrary.entries(in: root))
        #expect(reads.take() == ["Renamed"])
    }

    @Test("a file changed while its recording was being read is seen by the next reload")
    func changedDuringRead() throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try recording("Call", in: root)
        var cache = LibraryCache { folder in
            let entry = RecordingLibrary.entry(at: folder)
            try? RecordingTitle.write("Budget", in: folder)
            return entry
        }
        #expect(cache.entries(in: root).map(\.customTitle) == [nil])
        #expect(cache.entries(in: root).map(\.customTitle) == ["Budget"])
    }

    @Test("a recording holding a link is read every time, because the link's target can change unseen")
    func link() throws {
        let root = try root()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try recording("Call", in: root)
        let info = RecordingLayout(directory: folder).recordingInfo
        let target = root.appendingPathComponent("elsewhere.json")
        try FileManager.default.moveItem(at: info, to: target)
        try FileManager.default.createSymbolicLink(at: info, withDestinationURL: target)
        var cache = LibraryCache()
        #expect(cache.entries(in: root).map(\.title) == ["Call"])

        try JSONEncoder().encode(RecordingInfo(title: "Elsewhere", bundleID: nil, width: 1, height: 1, fps: 1)).write(to: target)
        #expect(cache.entries(in: root).map(\.title) == ["Elsewhere"])
    }

    private func cache(_ reads: Reads) -> LibraryCache {
        LibraryCache { reads.note($0); return RecordingLibrary.entry(at: $0) }
    }

    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-reuse-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func recording(_ name: String, in root: URL) throws -> URL {
        let folder = try OutputPlan.create(in: root, named: name).directory
        try RecordingInfo(title: name, bundleID: nil, width: 1, height: 1, fps: 1,
                          startedAt: Date(timeIntervalSince1970: 1_790_000_000)).write(to: folder)
        try Data(count: 2_000).write(to: OutputPlan(directory: folder).microphone)
        let lines = [Utterance(start: 0, end: 1, text: "Hello", speaker: .voice("A"))]
        let voices = RecordingVoices(voices: [.init(letter: "A", print: [], sample: "Hello", start: 0, end: 1)])
        try TranscriptStore.publish(Transcript(utterances: lines, language: "en", engine: "parakeet"), voices: voices, in: folder)
        return folder
    }

    private static func title(_ folder: URL) -> URL { RecordingLayout(directory: folder).url(RecordingTitle.fileName) }
    private static func track(_ folder: URL) -> URL { RecordingLayout(directory: folder).url("microphone.m4a") }
    private static func aside(_ folder: URL) -> URL { folder.deletingLastPathComponent().appendingPathComponent("aside") }

    /// In place, and always with the same modification date.
    private static func write(_ text: String, to file: URL) throws {
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_790_000_000)], ofItemAtPath: file.path)
    }
}
