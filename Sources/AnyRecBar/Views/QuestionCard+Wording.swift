import AnyRecKit
import SwiftUI

/// The card's words: its title, what it says about the person, and its badge.
extension QuestionCard {
    /// On each sample: the question's own person, as the question names them.
    var notLabel: String {
        switch question.kind {
        case .wasYou: "Not you?"
        case .confirm(_, let candidate): "Not \(Wording.firstName(candidate))?"
        default: "Not them?"
        }
    }

    // MARK: Wording

    var title: String {
        switch question.kind {
        case .wasYou: "Was this you?"
        case .who: "Who is this?"
        case .confirm(_, let name): "Is this \(name)?"
        case .samePerson: "Are these the same person?"
        case .sort(_, _, let lines, _) where lines.count == 1: "Who said this line?"
        case .sort(_, let names, _, _): names.map(Wording.firstName).joined(separator: " or ") + "?"
        case .eachLine(_, let lines, _, _): lines.count == 1 ? "Who said this line?" : "Who said each of these?"
        case .unnamedBits(let lines, let seconds, _):
            seconds < 60 ? "\(lines.count) short \(lines.count == 1 ? "bit doesn't" : "bits don't") have a name"
                : "\(Wording.talk(seconds)) of the call \(seconds < 120 ? "has" : "have") no name yet"
        case .fixes(let fixes) where fixes.allSatisfy({ $0.from == .others && $0.sure == true }):
            "\(fixes.count) \(fixes.count == 1 ? "line" : "lines") nobody claimed: \(desk.reviewProvider.name) is sure who said \(fixes.count == 1 ? "it" : "them")"
        case .fixes(let fixes) where fixes.allSatisfy({ $0.from == .others }):
            "\(fixes.count) \(fixes.count == 1 ? "line" : "lines") nobody claimed \(fixes.count == 1 ? "has" : "have") a likely name"
        case .fixes(let fixes): "\(fixes.count) \(fixes.count == 1 ? "line" : "lines") may be under the wrong name"
        }
    }

    /// What answering changes, and whether it reaches beyond this call.
    var outcome: String {
        Wording.answerChanges(question.kind, lines: speakers.linesReached(by: question),
                              remembers: speakers.mayRemember(question)) { names[$0] ?? speakers.label($0) }
    }

    var detail: String? {
        switch question.kind {
        case .sort(_, _, let lines, _) where lines.count == 1, .eachLine(_, let lines, _, _) where lines.count == 1:
            return Wording.shownAround(speakers.shownTalking(during: lines[0]), at: speakers.lines[lines[0]].start, app: app)
        case .wasYou: return "It sounds like your own voice, coming back through your speakers."
        case .who(let speaker, _):
            return "AnyRec hasn't heard this person before. They spoke for \(Wording.talk(speakers.row(for: speaker)?.talkTime ?? 0))."
        case .confirm(let speaker, _):
            return "Someone new. \(Wording.shortApp(app)) showed this name while they talked, about \(Wording.talk(speakers.row(for: speaker)?.talkTime ?? 0)) in total."
        case .samePerson: return "They sound alike, so AnyRec may have heard one person as two."
        case .sort: return "They talked right after each other, so AnyRec may have mixed them up. It has guessed each line. Change the ones that are wrong."
        case .eachLine(.others, let lines, _, _):
            let count = lines.count == 1 ? "this line" : "these \(lines.count) lines"
            return "Nobody's voice matched \(count), and \(desk.reviewProvider.name) couldn't tell from the conversation. \(Wording.shortApp(app)) showed who was talking during each. Check a few, then use its guesses, or leave them as they are."
        case .eachLine(_, let lines, _, let several):
            let count = lines.count == 1 ? "this line" : "these \(lines.count) lines"
            return several
                ? "AnyRec heard \(count) as one person, but \(Wording.shortApp(app)) showed different people talking. Say who said each one. Any you leave stay as they are."
                : "AnyRec couldn't tell who said \(count). Say who said each one, or leave them as they are."
        case .unnamedBits(let lines, _, let onlyOther):
            let words = lines.prefix(2).compactMap { speakers.lines.indices.contains($0) ? "“\(speakers.lines[$0].text)”" : nil }
            return onlyOther != nil
                ? "Things like \(words.joined(separator: " and ")). Leaving them is fine."
                : "Things like \(words.joined(separator: " and ")), too short to tell apart by voice. \(desk.reviewProvider.name) can read the conversation around each and suggest who said it. Leaving them is fine."
        case .fixes(let fixes) where fixes.allSatisfy({ $0.from == .others && $0.sure == true }):
            return "Mostly words cut off the end or start of someone's sentence. Look through a few, then assign them all."
        case .fixes(let fixes) where fixes.allSatisfy({ $0.from == .others }):
            return "\(desk.reviewProvider.name)'s best reading of the conversation, but someone else could have said them. Check each one."
        case .fixes: return "AnyRec read the conversation again and thinks these belong to someone else."
        }
    }

    var badge: String {
        switch question.kind {
        case .samePerson, .sort: "2"
        case .fixes(let fixes): "\(fixes.count)"
        case .eachLine(_, let lines, _, _): "\(lines.count)"
        case .wasYou: "Me"
        case .confirm(_, let name):
            String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
        default: "?"
        }
    }

    var badgeColour: Color {
        switch question.kind {
        case .wasYou: SpeakerColour.of(.me)
        case .confirm(let speaker, _), .sort(let speaker, _, _, _): SpeakerColour.of(speaker)
        default: .gray
        }
    }
}
