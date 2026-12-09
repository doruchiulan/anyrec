import Foundation

/// Undo of one answer, applied to the library as it is now rather than restoring a copy
/// taken before it: another writer may have added, forgotten or changed people since.
extension VoiceLibrary {
    /// Puts back each person the change from `before` to `after` touched, as they were
    /// before it. A person changed again since `after` is left as they are now.
    public mutating func takeBack(from before: VoiceLibrary, to after: VoiceLibrary) {
        for name in Set(before.names + after.names) {
            let was = before.people.first { $0.name == name }
            let became = after.people.first { $0.name == name }
            let index = people.firstIndex { $0.name == name }
            guard was != became, index.map({ people[$0] }) == became else { continue }
            if let index { people.remove(at: index) }
            if let was { people.append(was) }
        }
        people.sort { $0.name < $1.name }
    }
}
