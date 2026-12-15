import Foundation
import Testing

@testable import AnyRecBar
@testable import AnyRecKit

/// Every People question says what its answer changes, and whether that reaches beyond this call.
@Suite("People question outcomes")
struct PeopleWordingTests {
    typealias Kind = RecordingSpeakers.Question.Kind

    private static let names: [Speaker: String] = [.voice("A"): "Sam Reyes", .voice("B"): "Person 2"]
    private static let fix = SpeakerCorrection(line: 3, from: .others, to: .voice("A"), reason: "", quote: "", evidenceLine: 3)

    @Test("each question names its reach and whether the library learns anything", arguments: [
        ("who, voice can be kept", Kind.who(.voice("B"), candidates: []), 18, true,
         "Choose a name once for all 18 lines from this voice. AnyRec can also remember the voice for future calls."),
        ("who, too little to keep", .who(.voice("B"), candidates: []), 1, false,
         "Choose a name once for the 1 line from this voice. Only this call's transcript changes."),
        ("was this you", .wasYou(.voice("B")), 6, true,
         "Yes moves all 6 lines from this voice to you. AnyRec can also learn your voice better for future calls."),
        ("confirm a call-window name", .confirm(.voice("A"), name: "Sam Reyes"), 9, false,
         "Yes keeps Sam on all 9 lines from this voice. Only this call's transcript changes."),
        ("same person, named", .samePerson(.voice("A"), .voice("B")), 24, false,
         "If both clips are Sam, their 24 lines come together under one name in People and the transcript. Only this call's transcript changes."),
        ("same person, unnamed", .samePerson(.voice("B"), .voice("A")), 24, false,
         "If both clips are one person, their 24 lines come together under one name in People and the transcript. Only this call's transcript changes."),
        ("one line left of a mixed voice", .sort(.voice("A"), names: ["Sam Reyes", "Lena Ortiz"], lines: [4], guesses: [:]), 1, false,
         "Your answer moves only this line. Only this call's transcript changes."),
        ("lines one at a time", .eachLine(.voice("B"), lines: [1, 2], guesses: [:], severalPeople: true), 2, false,
         "Each answer moves only that line. Only this call's transcript changes."),
        ("bits for the only other person", .unnamedBits(lines: [1, 2, 3], seconds: 4, onlyOther: .voice("A")), 3, false,
         "One answer gives all 3 lines to Sam. Only this call's transcript changes."),
        ("one review fix", .fixes([fix]), 1, false, "The fix moves only this line. Only this call's transcript changes."),
    ] as [(String, Kind, Int, Bool, String)])
    func answerChanges(_ row: (String, Kind, Int, Bool, String)) {
        let text = Wording.answerChanges(row.1, lines: row.2, remembers: row.3) { Self.names[$0] ?? "?" }
        #expect(text == row.4, "\(row.0)")
    }

    @Test("lines settled by the call window, and what it showed around a line it could not settle")
    func callWindowEvidence() {
        #expect(Wording.clearLinesAssigned(9, app: "Microsoft Teams") == "9 lines assigned from who Teams showed talking.")
        #expect(Wording.shownAround(["Lena Ortiz", "Sam Reyes"], at: 311, app: "Microsoft Teams")
                == "Teams showed both Lena and Sam talking around 05:11.")
        #expect(Wording.shownAround(["Sam Reyes"], at: 3_725, app: "Slack") == "Slack showed Sam talking around 1:02:05.")
        #expect(Wording.shownAround([], at: 5, app: nil) == "The call window didn't show anyone talking around 00:05.")
    }
}
