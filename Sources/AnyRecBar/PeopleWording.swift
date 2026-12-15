import AnyRecKit
import Foundation

/// What a People question's answer changes, said on the card before it is answered: a
/// whole voice, a few lines, or two people joined, and whether that only fixes this call's
/// transcript or may also teach the library the voice for later calls.
extension Wording {
    static let voiceSaved = "Voice saved for future calls."

    static func answerChanges(_ kind: RecordingSpeakers.Question.Kind, lines: Int, remembers: Bool,
                              name: (Speaker) -> String) -> String {
        let reach = lines == 1 ? "the 1 line" : "all \(lines) lines"
        let thisCall = "Only this call's transcript changes."
        switch kind {
        case .wasYou:
            return "Yes moves \(reach) from this voice to you. "
                + (remembers ? "AnyRec can also learn your voice better for future calls." : thisCall)
        case .who:
            return "Choose a name once for \(reach) from this voice. "
                + (remembers ? "AnyRec can also remember the voice for future calls." : thisCall)
        case .confirm(_, let person):
            return "Yes keeps \(firstName(person)) on \(reach) from this voice. "
                + (remembers ? "AnyRec can also remember the voice for future calls." : thisCall)
        case .samePerson(let a, _):
            let who = name(a).hasPrefix("Person ") ? "one person" : firstName(name(a))
            return "If both clips are \(who), their \(lines) lines come together under one name in People and the transcript. \(thisCall)"
        case .sort, .eachLine:
            return (lines == 1 ? "Your answer moves only this line. " : "Each answer moves only that line. ") + thisCall
        case .unnamedBits(_, _, let onlyOther?):
            return "One answer gives \(reach) to \(firstName(name(onlyOther))). \(thisCall)"
        case .unnamedBits:
            return "Nothing moves until you accept a suggestion, one line at a time. \(thisCall)"
        case .fixes(let fixes) where fixes.count > 1:
            return "Each fix moves only its own line, or take them all at once. \(thisCall)"
        case .fixes:
            return "The fix moves only this line. \(thisCall)"
        }
    }

    /// Lines of a mixed voice given to whoever the call window showed talking alone.
    static func clearLinesAssigned(_ count: Int, app: String?) -> String {
        "\(count == 1 ? "1 line" : "\(count) lines") assigned from who \(shortApp(app)) showed talking."
    }

    /// Who the call window showed around a line it could not settle on its own.
    static func shownAround(_ names: [String], at seconds: TimeInterval, app: String?) -> String {
        let window = shortApp(app).prefix(1).uppercased() + shortApp(app).dropFirst(), time = clock(seconds)
        switch names.count {
        case 0: return "\(window) didn't show anyone talking around \(time)."
        case 1: return "\(window) showed \(firstName(names[0])) talking around \(time)."
        case 2: return "\(window) showed both \(firstName(names[0])) and \(firstName(names[1])) talking around \(time)."
        default: return "\(window) showed \(firstName(names[0])), \(firstName(names[1])) and others talking around \(time)."
        }
    }
}
