import Foundation
import Testing
@testable import AnyRecKit

/// "A name the call window gave to two voices cannot be both of them. Voices named by the
/// call window alone give it up" (ParticipantAttribution.rejectDuplicateNames). The check
/// compares saved names and runs before a matched voice is renamed to the display name the
/// window showed, so a display name new to the library slips past it.
@Suite("One display name on two voices, one of them a voiceprint match")
struct DuplicateDisplayNameTests {
    private let lines = [
        Utterance(start: 0, end: 6, text: "First turn", speaker: .voice("A")),
        Utterance(start: 7, end: 13, text: "Second turn", speaker: .voice("A")),
        Utterance(start: 14, end: 20, text: "Third turn", speaker: .voice("B")),
        Utterance(start: 21, end: 27, text: "Fourth turn", speaker: .voice("B")),
    ]

    private var voices: RecordingVoices {
        RecordingVoices(voices: [
            .init(letter: "A", print: [1, 0], sample: "First turn", start: 0, end: 6, name: "Alex"),
            .init(letter: "B", print: [0, 1], sample: "Third turn", start: 14, end: 20),
        ])
    }

    private var window: CallParticipants {
        CallParticipants(observations: (0...27).map {
            .init(at: Double($0), source: "teams:123:456", participants: ["Sam"], speaking: ["Sam"])
        })
    }

    private func names(library: VoiceLibrary) -> [String: String] {
        ParticipantAttribution.resolve(voices, lines: lines, evidence: window, library: library, microphone: nil)
            .voices?.names ?? [:]
    }

    @Test("Control: once the display name is the matched person's alias, the unmatched voice gives it up")
    func knownAlias() {
        let library = VoiceLibrary(people: [.init(name: "Alex", prints: [[1, 0]], aliases: ["Sam"])])
        #expect(names(library: library)["B"] == nil)
    }

    @Test("The first time the window shows that display name, the unmatched voice gives it up too")
    func newDisplayName() {
        let library = VoiceLibrary(people: [.init(name: "Alex", prints: [[1, 0]])])
        let names = names(library: library)
        #expect(names["A"] == "Sam", "the matched voice is shown under the window's name")
        #expect(names["B"] == nil, "both voices are named \(names)")
    }
}
