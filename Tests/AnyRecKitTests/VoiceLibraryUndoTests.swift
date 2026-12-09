import Foundation
import Testing
@testable import AnyRecKit

/// The Speakers panel's Undo used to save the library as it was before the answer, which
/// reverted every change made since by anyone else and deleted people added since.
@Suite("Voice library undo of one answer")
struct VoiceLibraryUndoTests {
    @Test("Undo takes back only what the answer changed and keeps later changes by others")
    func keepsLaterChanges() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-voices-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        try VoiceLibrary(people: [
            .init(name: "Bob", prints: [[1, 0]]),
            .init(name: "Eve", prints: [[0, 1]]),
        ]).save(to: directory)
        let before = VoiceLibrary.load(from: directory)
        var answer = before
        _ = answer.file("Bob", [0.3, 1])
        _ = answer.file("Carol", [0.5, 0.5])
        try answer.save(to: directory)
        let after = VoiceLibrary.load(from: directory)

        var other = after
        other.forget("Eve")
        _ = other.file("Dana", [0.2, 0.8])
        try other.save(to: directory)

        var current = VoiceLibrary.load(from: directory)
        current.takeBack(from: before, to: after)
        try current.save(to: directory)

        let saved = VoiceLibrary.load(from: directory)
        #expect(saved.names == ["Bob", "Dana"], "Carol is taken back, Dana kept, Eve stays forgotten")
        #expect(saved.people.first?.prints == [[1, 0]], "Bob's print from the answer is taken back")
    }

    @Test("A person changed again since the answer is left as they are now")
    func leavesPersonChangedSince() {
        let before = VoiceLibrary(people: [.init(name: "Bob", prints: [[1, 0]])])
        var after = before
        _ = after.addAlias("Robert", to: "Bob")
        var current = after
        _ = current.addAlias("Bobby", to: "Bob")

        let changedSince = current
        current.takeBack(from: before, to: after)
        #expect(current == changedSince)
    }
}
