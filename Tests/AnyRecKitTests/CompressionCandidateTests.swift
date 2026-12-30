import Foundation
import Testing

@testable import AnyRecKit

/// What the app's background compression picks from the library it has loaded.
@Suite("Compression candidates")
struct CompressionCandidateTests {
    private static let merged = "Design review – Slack – 2026-11-03 10.08.mp4"

    struct Case: CustomTestStringConvertible, Sendable {
        let testDescription: String
        var info: RecordingInfo?
        var files = [merged]
        var unreadable = false
        let picked: String?
    }

    static let cases = [
        Case(testDescription: "merged video", info: info(), picked: merged),
        Case(testDescription: "video merged as call.mp4", info: info(mergedFile: nil), files: ["call.mp4"], picked: "call.mp4"),
        Case(testDescription: "imported", info: info(imported: true), picked: nil),
        Case(testDescription: "already compressed", info: info(compressed: true), picked: nil),
        Case(testDescription: "audio only", info: info(audioOnly: true), picked: nil),
        Case(testDescription: "no recording.json", files: ["call.mp4"], picked: nil),
        Case(testDescription: "unreadable recording.json", files: ["call.mp4"], unreadable: true, picked: nil),
        Case(testDescription: "merged file missing", info: info(), files: [], picked: nil),
        Case(testDescription: "screen.mov still there", info: info(), files: [merged, "screen.mov"], picked: nil),
    ]

    @Test("A loaded entry picks what its folder does", arguments: cases)
    func entryMatchesFolder(_ item: Case) throws {
        let directory = try folder(item.info, files: item.files)
        defer { try? FileManager.default.removeItem(at: directory) }
        if item.unreadable {
            try Data("{".utf8).write(to: RecordingLayout(directory: directory).writeURL(RecordingInfo.fileName))
        }
        let entry = RecordingLibrary.entry(at: directory)
        #expect(Compression.candidate(for: entry)?.lastPathComponent == item.picked)
        #expect(Compression.candidate(for: entry) == Compression.candidate(in: entry.directory))
    }

    @Test("What happened to the folder since the library was loaded counts")
    func changedSinceLoaded() throws {
        let directory = try folder(nil, files: ["screen.mov"])
        defer { try? FileManager.default.removeItem(at: directory) }
        let unnamed = RecordingLibrary.entry(at: directory)
        try Self.info(mergedFile: nil).write(to: directory)
        let unmerged = RecordingLibrary.entry(at: directory)
        #expect(Compression.candidate(for: unmerged) == nil)

        try FileManager.default.removeItem(at: RecordingLayout(directory: directory).readURL("screen.mov"))
        try Data().write(to: directory.appendingPathComponent(Self.merged))
        try Self.info().write(to: directory)
        #expect(Compression.candidate(for: unnamed)?.lastPathComponent == Self.merged)
        #expect(Compression.candidate(for: unmerged)?.lastPathComponent == Self.merged)

        try Self.info(compressed: true).write(to: directory)
        #expect(Compression.candidate(for: unmerged) == nil, "compressed since")
        try FileManager.default.removeItem(at: directory)
        #expect(Compression.candidate(for: unmerged) == nil, "in the Trash since")
    }

    private static func info(audioOnly: Bool = false, mergedFile: String? = merged, compressed: Bool = false,
                             imported: Bool = false) -> RecordingInfo {
        RecordingInfo(title: "Design review", bundleID: "com.tinyspeck.slackmacgap", width: 320, height: 240, fps: 30,
                      audioOnly: audioOnly, mergedFile: mergedFile, compressed: compressed,
                      imported: imported ? .init(hasAudio: true) : nil)
    }

    private func folder(_ info: RecordingInfo?, files: [String]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-candidate-\(UUID())")
        let layout = RecordingLayout(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try layout.prepare()
        try info?.write(to: directory)
        for file in files { try Data().write(to: layout.writeURL(file)) }
        return directory
    }
}
