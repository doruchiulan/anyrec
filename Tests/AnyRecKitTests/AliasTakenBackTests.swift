import Foundation
import Testing
@testable import AnyRecKit

/// "Renaming a voice the owner named ... first takes back what the earlier naming filed:
/// that exact print ... and that alias" (docs/participant-identification.md). When the
/// library refuses the print (the voice spoke for under 20 s), the alias is still filed but
/// nothing records it, so the rename cannot take it back.
@Suite("The call window's name filed as an alias by a naming that was then corrected")
struct AliasTakenBackTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-alias-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return OutputPlan(directory: folder).directory
    }

    /// Names voice A "Bob", then corrects it to "Carol"; returns who answers to the call
    /// window's name afterwards.
    private func correctedNaming(spoken seconds: Double) throws -> (afterFirst: String?, afterCorrection: String?) {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = folder.appendingPathComponent("library")
        try VoiceLibrary(people: [.init(name: "Bob", prints: [[1, 0]])]).save(to: library)
        var voice = RecordingVoices.Voice(letter: "A", print: [1, 0], sample: "Hello", start: 0, end: seconds)
        voice.identityEvidence = SpeakerIdentityEvidence(callNames: ["Bob Jones"], voiceprintName: nil, conflict: false)
        voice.identityEvidence?.callName = "Bob Jones"
        let lines = [Utterance(start: 0, end: seconds, text: "Hello", speaker: .voice("A"))]
        _ = try TranscriptStore.publish(Transcript(utterances: lines, language: "en", engine: "parakeet"),
                                        voices: RecordingVoices(voices: [voice]), in: folder)

        try VoiceNaming.apply(["A": "Bob"], in: folder, library: library)
        let first = VoiceLibrary.load(from: library).person(answering: "Bob Jones")?.name
        try VoiceNaming.apply(["A": "Carol"], in: folder, library: library)
        return (first, VoiceLibrary.load(from: library).person(answering: "Bob Jones")?.name)
    }

    @Test("Control: a voice long enough to file a print gives the alias back when it is renamed")
    func longVoice() throws {
        let result = try correctedNaming(spoken: 30)
        #expect(result.afterFirst == "Bob")
        #expect(result.afterCorrection != "Bob")
    }

    @Test("A voice too short to file a print gives the alias back too")
    func shortVoice() throws {
        let result = try correctedNaming(spoken: 10)
        #expect(result.afterFirst == "Bob")
        #expect(result.afterCorrection != "Bob", "\"Bob Jones\" still answers to Bob after the voice was renamed Carol")
    }
}
