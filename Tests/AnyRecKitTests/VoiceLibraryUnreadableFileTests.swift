import Foundation
import Testing
@testable import AnyRecKit

/// `load` leaves out a person file it cannot read or decode. `save` then removes every
/// `.json` in the folder that it did not just write, so the next unrelated change to the
/// library deletes that person from disk.
@Suite("Voice library and a person file it cannot read")
struct VoiceLibraryUnreadableFileTests {
    @Test("Saving the library keeps a person file that could not be decoded")
    func unreadableFileSurvivesSave() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-voices-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        try VoiceLibrary(people: [.init(name: "Bob", prints: [[1, 0]])]).save(to: directory)
        // A person this build cannot decode: edited by hand, or written in a later shape.
        let alex = directory.appendingPathComponent("Alex.json")
        let unreadable = Data(#"{"name":"Alex","prints":"see backup","isOwner":true}"#.utf8)
        try unreadable.write(to: alex)

        var library = VoiceLibrary.load(from: directory)
        #expect(library.people.map(\.name) == ["Bob"], "the unreadable person is left out on load")
        _ = library.addPerson(named: "Carol")
        try library.save(to: directory)

        #expect((try? Data(contentsOf: alex)) == unreadable, "Alex.json was deleted or changed by a save that had nothing to do with Alex")
    }
}
