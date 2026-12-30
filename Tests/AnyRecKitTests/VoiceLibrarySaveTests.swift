import Foundation
import Testing
@testable import AnyRecKit

/// `save` used to replace every person's file for a change to one of them.
@Suite("Voice library save")
struct VoiceLibrarySaveTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-voices-\(UUID())")

    private func url(_ name: String) -> URL { directory.appendingPathComponent(name + ".json") }

    /// An atomic write replaces the file, so a file that was written again has a new number.
    private func fileNumber(_ name: String) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url(name).path)[.systemFileNumber] as? Int
    }

    private func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    /// The files are written out here because key order may differ between two runs of the app.
    @Test("One person's change leaves the files another run wrote for everyone else alone")
    func writesOnlyWhoChanged() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(#"{"aliases":["Zoë"],"isOwner":true,"name":"Ștefan","origins":[{"filed":801234567.123456,"recording":"rec-2026-11-16-095833","seconds":61.7}],"prints":[[0.1,-0.033333335]]}"#.utf8)
            .write(to: url("Ștefan"))
        try Data(#"{"aliases":[],"isOwner":false,"name":"Bob","prints":[[1,0]]}"#.utf8).write(to: url("Bob"))
        let untouched = try fileNumber("Ștefan"), changed = try fileNumber("Bob")

        var library = VoiceLibrary.load(from: directory)
        library.addAlias("Robert", to: "Bob")
        try library.save(to: directory)

        #expect(try fileNumber("Ștefan") == untouched)
        #expect(try fileNumber("Bob") != changed)
        #expect(VoiceLibrary.load(from: directory) == library)
    }

    @Test("A person's file that went missing since the library was read is written again")
    func recreatesMissingFile() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = VoiceLibrary(people: [.init(name: "Bob", prints: [[1, 0]]), .init(name: "Eve", prints: [[0, 1]])])
        try library.save(to: directory)
        try FileManager.default.removeItem(at: url("Eve"))

        try library.save(to: directory)

        #expect(VoiceLibrary.load(from: directory) == library)
    }

    @Test("A file changed by someone else ends up as the saved library has it, even when its size and date did not move")
    func replacesFileChangedElsewhere() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = VoiceLibrary(people: [.init(name: "Bob", prints: [[1, 0]])])
        try library.save(to: directory)
        let written = try FileManager.default.attributesOfItem(atPath: url("Bob").path)[.modificationDate] as Any
        let other = try String(contentsOf: url("Bob"), encoding: .utf8).replacingOccurrences(of: "[1,0]", with: "[0,1]")
        try Data(other.utf8).write(to: url("Bob"))
        try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: url("Bob").path)
        #expect(VoiceLibrary.load(from: directory) != library)

        try library.save(to: directory)

        #expect(VoiceLibrary.load(from: directory) == library)
    }

    @Test("A person saved under a new name leaves no file under the old one")
    func renamedPerson() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let eve = VoiceLibrary.Person(name: "Eve", prints: [[0, 1]])
        try VoiceLibrary(people: [.init(name: "Bob", prints: [[1, 0]]), eve]).save(to: directory)

        let renamed = VoiceLibrary(people: [eve, .init(name: "Robert", prints: [[1, 0]])])
        try renamed.save(to: directory)

        #expect(try files() == ["Eve.json", "Robert.json"])
        #expect(VoiceLibrary.load(from: directory) == renamed)
    }

    @Test("Of two names that share a file name, the later one is on disk after every save")
    func sharedFileName() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = VoiceLibrary(people: [.init(name: "A/B", prints: [[1, 0]]), .init(name: "A:B", prints: [[0, 1]])])
        for _ in 0..<2 {
            try library.save(to: directory)
            #expect(try files() == ["A-B.json"])
            #expect(VoiceLibrary.load(from: directory).names == ["A:B"])
        }
    }
}
