/// Runs `work` on every batch, a few at a time, and hands over each result as it arrives.
/// The first error cancels what is running and starts nothing more.
enum ConcurrentBatches {
    static func run<Batch: Sendable, Output: Sendable>(
        _ batches: [Batch],
        work: @escaping @Sendable (Batch) async throws -> Output, finished: (Output) -> Void
    ) async throws {
        try await withThrowingTaskGroup(of: Output.self) { group in
            var waiting = batches.makeIterator()
            func start() {
                guard let batch = waiting.next() else { return }
                group.addTask {
                    try Task.checkCancellation()
                    return try await work(batch)
                }
            }
            for _ in 0..<TranscriptReviewer.concurrency { start() }
            while let output = try await group.next() {
                finished(output)
                start()
            }
        }
    }
}
