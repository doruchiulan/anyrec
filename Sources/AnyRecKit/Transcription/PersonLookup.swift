import Foundation

/// Who in a library answers to a name, by position in `library.people`. Every spelling of
/// every name is indexed once and each answer is remembered, since the candidate lists ask
/// about the same few names thousands of times. Read from many places, so behind a lock.
final class PersonLookup: @unchecked Sendable {
    private let people: [String: Set<Int>]
    private let lock = NSLock()
    private var found: [String: Set<Int>] = [:]

    init(_ library: VoiceLibrary) {
        var people: [String: Set<Int>] = [:]
        for (index, person) in library.people.enumerated() {
            for key in person.names.flatMap(VoiceLibrary.nameKeys) { people[key, default: []].insert(index) }
        }
        self.people = people
    }

    /// Everyone for whom `VoiceLibrary.Person.answers(to: name)` holds.
    func people(answering name: String) -> Set<Int> {
        if let known = lock.withLock({ found[name] }) { return known }
        let matches = VoiceLibrary.nameKeys(name).reduce(into: Set<Int>()) { $0.formUnion(people[$1] ?? []) }
        lock.withLock { found[name] = matches }
        return matches
    }
}

/// Names already used for someone. Another name is taken when it is the same words, or when
/// one saved person answers to both.
struct TakenNames {
    private let lookup: PersonLookup
    private var names: Set<String> = []
    private var people: Set<Int> = []

    init(_ names: [String], lookup: PersonLookup) {
        self.lookup = lookup
        names.forEach { insert($0) }
    }

    mutating func insert(_ name: String) {
        names.insert(VoiceLibrary.normalized(name))
        people.formUnion(lookup.people(answering: name))
    }

    func contains(_ name: String) -> Bool {
        names.contains(VoiceLibrary.normalized(name)) || !lookup.people(answering: name).isDisjoint(with: people)
    }
}
