import Foundation
import Testing

@testable import AnyRecKit

/// A recording folder from before the subfolder layout, not migrated yet: every file is in
/// the folder itself. Its size and its file list must count each file once.
@Suite("Flat folder counted once")
struct FlatFolderCountTests {
    private func flatFolder() throws -> (URL, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-flat-\(UUID())")
        let folder = root.appendingPathComponent("rec-2026-01-05-093000")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 1_000).write(to: folder.appendingPathComponent("microphone.m4a"))
        try Data(count: 2_000).write(to: folder.appendingPathComponent("system-audio.m4a"))
        try Data(count: 300).write(to: folder.appendingPathComponent("mix.json"))
        return (root, folder)
    }

    @Test("the library's size of a flat folder is the bytes on disk")
    func sizeCountsEachFileOnce() throws {
        let (root, folder) = try flatFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(RecordingLibrary.entry(at: folder).bytes == 3_300)
    }

    @Test("listing every place of a flat folder names each file once")
    func listingNamesEachFileOnce() throws {
        let (root, folder) = try flatFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let layout = RecordingLayout(directory: folder)

        let names = RecordingLayout.Place.allCases.flatMap { layout.files(in: $0) }.map(\.lastPathComponent)

        #expect(names.sorted() == ["microphone.m4a", "mix.json", "system-audio.m4a"])
    }
}
