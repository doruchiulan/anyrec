import Foundation

/// The finished batches of the last translation that failed, so trying again sends only the
/// rest. In memory only, and one translation at most.
final class UnfinishedTranslation: @unchecked Sendable {
    struct Key: Equatable {
        let basis: String
        let language: String
        let provider: SummaryProvider
    }

    static let shared = UnfinishedTranslation()

    private let lock = NSLock()
    private var kept: (key: Key, batches: [Int: [String]])?

    func take(_ key: Key) -> [Int: [String]] {
        lock.withLock {
            guard let kept, kept.key == key else { return [:] }
            self.kept = nil
            return kept.batches
        }
    }

    func keep(_ batches: [Int: [String]], for key: Key) {
        guard !batches.isEmpty else { return }
        lock.withLock { kept = (key, batches) }
    }
}
