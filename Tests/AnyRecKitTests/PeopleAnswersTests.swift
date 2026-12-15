import Foundation
import Testing

@testable import AnyRecKit

/// What a People question's answer reaches, said on the card before it is answered.
@Suite("People questions: what an answer reaches")
struct PeopleAnswersTests {
    private func observation(_ at: Double, speaking: [String]) -> CallParticipants.Observation {
        .init(at: at, source: "com.microsoft.teams2:1", participants: ["Lena Ortiz", "Sam Reyes"], speaking: speaking)
    }

    private func line(_ start: Double, _ end: Double, _ speaker: Speaker = .voice("A")) -> Utterance {
        Utterance(start: start, end: end, text: "Line", speaker: speaker)
    }

    private func speakers(_ voices: [RecordingVoices.Voice], lines: [Utterance], window: CallParticipants? = nil,
                          library: VoiceLibrary = VoiceLibrary()) -> RecordingSpeakers {
        RecordingSpeakers.build(lines: lines, voices: RecordingVoices(voices: voices), suggestions: [], corrections: [],
                                participants: window, info: nil, library: library)
    }

    private func voice(_ letter: String, print: Voiceprint = [1, 0], fused: [String]? = nil) -> RecordingVoices.Voice {
        var voice = RecordingVoices.Voice(letter: letter, print: print, sample: "Line", start: 0, end: 5)
        if let fused {
            var evidence = SpeakerIdentityEvidence(callNames: [], voiceprintName: nil, conflict: false)
            evidence.fusedNames = fused
            voice.identityEvidence = evidence
        }
        return voice
    }

    @Test("a mixed voice's lines the window showed one of them alone on are settled; the line it showed both on is asked")
    func clearLinesOfAMixedVoice() throws {
        let lines = [line(0, 4), line(5, 8), line(10, 14)]
        let window = CallParticipants(observations: (0...14).map { second in
            observation(Double(second), speaking: second < 5 ? ["Lena Ortiz"] : second < 9 ? ["Sam Reyes"] : ["Lena Ortiz", "Sam Reyes"])
        })
        let result = speakers([voice("A", fused: ["Lena Ortiz", "Sam Reyes"])], lines: lines, window: window)
        let question = try #require(result.questions.first)
        guard case .sort = question.kind else { Issue.record("expected the either-or question"); return }

        #expect(result.clearGuesses(for: question) == [0: "Lena Ortiz", 1: "Sam Reyes"])
        #expect(Set(result.shownTalking(during: 2)) == ["Lena Ortiz", "Sam Reyes"])
        #expect(result.linesReached(by: question) == 3)
    }

    @Test("only a whole voice of one person, with a print and enough speech, may be remembered", arguments: [
        ("enough speech and a print", 30.0, [Float(1), 0], true),
        ("no print to file", 30.0, [], false),
        ("too little speech", 12.0, [1, 0], false),
    ] as [(String, Double, Voiceprint, Bool)])
    func mayRemember(_ row: (String, Double, Voiceprint, Bool)) throws {
        let lines = [line(0, row.1 / 2), line(row.1 / 2 + 1, row.1 + 1), line(40, 45, .me)]
        let result = speakers([voice("A", print: row.2)], lines: lines)
        let question = try #require(result.questions.first { if case .who = $0.kind { true } else if case .eachLine = $0.kind { true } else { false } })
        #expect(result.mayRemember(question) == row.3, "\(row.0)")
    }

    @Test("two voices of one person reach both their lines and are never remembered by the join")
    func samePersonReachesBoth() {
        let lines = [line(0, 30), line(31, 40, .voice("B")), line(41, 50, .voice("B"))]
        let result = speakers([voice("A", print: [1, 0]), voice("B", print: [1, 0.01])], lines: lines)
        guard let question = result.questions.first(where: { if case .samePerson = $0.kind { true } else { false } }) else {
            Issue.record("no same-person question"); return
        }
        #expect(result.linesReached(by: question) == 3)
        #expect(!result.mayRemember(question))
    }
}
