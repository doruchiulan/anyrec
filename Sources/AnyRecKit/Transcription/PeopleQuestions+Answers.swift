import Foundation

/// What answering a question reaches, so each interface can say so before it is answered:
/// how many lines move, whether the library may keep the voice, and which lines of a mixed
/// voice the call window already made clear.
extension RecordingSpeakers {
    /// The lines an answer to `question` gives a name or a new owner.
    public func linesReached(by question: Question) -> Int {
        switch question.kind {
        case .wasYou(let speaker), .who(let speaker, _), .confirm(let speaker, _):
            lineIndexes(of: speaker).count
        case .samePerson(let a, let b): lineIndexes(of: a).count + lineIndexes(of: b).count
        case .sort(_, _, let lines, _), .eachLine(_, let lines, _, _), .unnamedBits(let lines, _, _): lines.count
        case .fixes(let fixes): fixes.count
        }
    }

    /// Whether answering may also file the voice for later calls: only a whole voice of one
    /// person, with a print and enough speech (`VoiceLibrary.consider` still has the last
    /// word). Given to you, it is filed only under a library owner.
    public func mayRemember(_ question: Question) -> Bool {
        let speaker: Speaker
        switch question.kind {
        case .wasYou(let voice):
            guard context.library.people.contains(where: \.isOwner) else { return false }
            speaker = voice
        case .who(let voice, _), .confirm(let voice, _): speaker = voice
        default: return false
        }
        guard let row = row(for: speaker), row.fusedNames.count <= 1, row.talkTime >= VoiceLibrary.minimumSeconds,
              case .voice(let letter) = speaker,
              context.voices?.voices.first(where: { $0.letter == letter })?.print.isEmpty == false else { return false }
        return true
    }

    /// Lines of a mixed voice the call window settles on its own: for each, the one person it
    /// showed talking alone for most of it. Assigned at once, so the question asks only about
    /// the rest.
    public func clearGuesses(for question: Question) -> [Int: String] {
        switch question.kind {
        case .eachLine(_, _, let guesses, true): guesses
        case .sort(_, let names, let lines, _): shownAlone(lines).filter { names.contains($0.value) }
        default: [:]
        }
    }

    /// Who the call window showed talking around a line, most first.
    public func shownTalking(during index: Int) -> [String] {
        guard lines.indices.contains(index) else { return [] }
        let start = lines[index].start - 1, end = lines[index].end + 1
        var shown: [String: Double] = [:]
        for span in context.spans.near(start, end) {
            let overlap = min(end, span.end) - max(start, span.start)
            guard overlap > 0 else { continue }
            for name in span.names { shown[name, default: 0] += overlap }
        }
        return shown.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }
}
