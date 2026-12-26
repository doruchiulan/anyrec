import AnyRecKit
import Foundation
import Observation

struct SavedRecording {
    let capture: CapturedRecording
    let title: String
    let duration: TimeInterval
    let note: String?

    var directory: URL { capture.summary.plan.directory }
}

@MainActor
@Observable
final class RecordingJobs {
    struct Request: Sendable {
        let capture: CapturedRecording?
        let plan: OutputPlan
        let merge: Bool
        let engine: TranscriptionEngine?
        let options: TranscriptionOptions?
        var imported = false
        /// The summary the Kit's pass writes after the transcript, when one is wanted.
        var summary: SummaryRequest?
        let translation: TranscriptTranslation.Request?

        var directory: URL { plan.directory }

        init(capture: CapturedRecording, merge: Bool, engine: TranscriptionEngine?,
             options: TranscriptionOptions? = nil, summary: SummaryRequest? = nil,
             translation: TranscriptTranslation.Request? = nil) {
            self.capture = capture
            plan = capture.summary.plan
            self.merge = merge
            self.engine = engine
            self.options = options
            self.summary = summary
            self.translation = translation
        }

        init(transcribing directory: URL, engine: TranscriptionEngine, imported: Bool = false,
             options: TranscriptionOptions? = nil, summary: SummaryRequest? = nil,
             translation: TranscriptTranslation.Request? = nil) {
            capture = nil
            self.imported = imported
            plan = OutputPlan(directory: directory)
            merge = false
            self.engine = engine
            self.options = options
            self.summary = summary
            self.translation = translation
        }

        /// The same recording with only its merge left: what a cancelled job still owes.
        var mergeOnly: Request? {
            capture.map { Request(capture: $0, merge: merge, engine: nil) }
        }

        init(translating directory: URL, request: TranscriptTranslation.Request) {
            capture = nil
            plan = OutputPlan(directory: directory)
            merge = false
            engine = nil
            options = nil
            summary = nil
            translation = request
        }
    }

    struct Result: Sendable {
        let recording: RecordingOutcome?
        let transcript: TranscriptOutcome?
        let translationFailure: String?

        init(recording: RecordingOutcome? = nil, transcript: TranscriptOutcome? = nil,
             translationFailure: String? = nil) {
            self.recording = recording
            self.transcript = transcript
            self.translationFailure = translationFailure
        }

        var issue: String? {
            if case .failed = transcript { return transcript.map(Wording.transcript) }
            guard let recording else { return nil }
            switch recording.merge {
            case .failed, .ffmpegMissing: return Wording.merge(recording.merge)
            case .merged, .notRequested: return nil
            }
        }
    }

    enum Stage: Int, Sendable { case queued, merging, transcribing, translating, finished }

    struct Update: Sendable {
        let stage: Stage
        let message: String
    }

    struct Item {
        let id: UUID
        var request: Request
        var stage: Stage = .queued
        var message = "Waiting to process…"
        var result: Result?

        var isWorking: Bool { stage != .finished }
    }

    typealias Operation = @Sendable (Request, @escaping @Sendable (Update) -> Void) async -> Result
    private(set) var items: [URL: Item] = [:]
    @ObservationIgnored var prepareRequest: ((Request) -> Request?) = { $0 }
    @ObservationIgnored var onCompletion: ((Request, Result) async -> Void)?
    @ObservationIgnored private var pending: [URL] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var running: (directory: URL, task: Task<Result, Never>)?
    @ObservationIgnored private let operation: Operation

    init(operation: @escaping Operation = { request, progress in
        await RecordingJobs.process(request, progress: progress)
    }) {
        self.operation = operation
    }

    var working: Set<URL> { Set(items.filter { $0.value.isWorking }.keys) }

    func enqueue(_ request: Request) {
        guard items[request.directory]?.isWorking != true else { return }
        items[request.directory] = Item(id: UUID(), request: request)
        pending.append(request.directory)
        /// At utility priority, like the work it awaits. Made from the main actor without
        /// one, it ran at user-initiated, and awaiting the detached `.utility` work raised
        /// that work to user-initiated too — Swift lifts an awaited task to its waiter's
        /// priority. Parakeet's chunks then ran on every thread of the shared pool at the
        /// priority of the app's own work, and the main actor went unscheduled: measured on
        /// an M3 Pro, three seconds without a turn while the chunks ran. On an Intel Mac,
        /// where they run on the CPU for minutes, the app froze for the whole transcription.
        if worker == nil { worker = Task(priority: .utility) { await drain() } }
    }

    func retry(_ directory: URL) {
        guard let item = items[directory], item.result?.issue != nil else { return }
        enqueue(item.request)
    }

    /// Transcribing, reviewing, summarising and translating stop; a merge always finishes,
    /// since it is what makes the recording one file.
    func canCancel(_ directory: URL) -> Bool {
        guard let item = items[directory], item.isWorking else { return false }
        return item.request.engine != nil || item.request.translation != nil
    }

    func cancel(_ directory: URL) {
        guard canCancel(directory), let item = items[directory] else { return }
        if let running, running.directory == directory {
            running.task.cancel()
        } else if let mergeOnly = item.request.mergeOnly {
            items[directory]?.request = mergeOnly
        } else {
            pending.removeAll { $0 == directory }
            items[directory] = nil
        }
    }

    var canCancelAny: Bool { items.keys.contains(where: canCancel) }

    func cancelAll() {
        items.keys.filter(canCancel).forEach(cancel)
    }

    func waitUntilIdle() async {
        while let worker { await worker.value }
    }

    private func drain() async {
        while !pending.isEmpty {
            let directory = pending.removeFirst()
            guard let item = items[directory] else { continue }
            guard let request = prepareRequest(item.request) else {
                items[directory] = nil
                continue
            }
            items[directory]?.request = request
            let operation = operation
            let report: @Sendable (Update) -> Void = { [weak self] update in
                Task { @MainActor [weak self] in
                    self?.update(update, directory: directory, id: item.id)
                }
            }
            let task = Task.detached(priority: .utility) { await operation(request, report) }
            running = (directory, task)
            let result = await task.value
            running = nil
            items[directory]?.result = result
            items[directory]?.stage = .finished
            await onCompletion?(request, result)
        }
        worker = nil
    }

    private func update(_ update: Update, directory: URL, id: UUID) {
        guard let item = items[directory], item.id == id, item.isWorking,
            update.stage.rawValue >= item.stage.rawValue else { return }
        items[directory]?.stage = update.stage
        items[directory]?.message = update.message
    }

    /// The mix is decided first, once, and kept beside the tracks; then the merge and the
    /// transcript run side by side, since neither needs what the other makes. Capture has
    /// already been released by the time a request is queued.
    nonisolated private static func process(
        _ request: Request, progress: @escaping @Sendable (Update) -> Void
    ) async -> Result {
        guard let capture = request.capture else {
            guard let engine = request.engine else {
                return Result(translationFailure: await translate(request, progress: progress))
            }
            progress(Update(stage: .transcribing, message: "Transcribing…"))
            let transcript = await transcribe(request, engine: engine, progress: progress)
            return Result(transcript: transcript, translationFailure: await translateWritten(transcript, request, progress: progress))
        }
        progress(Update(stage: .merging, message: "Preparing the recording…"))
        if (request.merge || request.engine != nil), let ffmpeg = Muxer.ffmpegPath() {
            _ = await Task.detached(priority: .utility) { MixPlan.decided(for: request.plan, using: ffmpeg) }.value
        }
        let merged = Task.detached(priority: .utility) { await capture.merged(enabled: request.merge) }
        guard let engine = request.engine else { return Result(recording: await merged.value, transcript: nil) }
        progress(Update(stage: .transcribing, message: "Transcribing…"))
        let transcript = await transcribe(request, engine: engine, progress: progress)
        let translationFailure = await translateWritten(transcript, request, progress: progress)
        return Result(recording: await merged.value, transcript: transcript, translationFailure: translationFailure)
    }

    nonisolated private static func translateWritten(
        _ outcome: TranscriptOutcome, _ request: Request, progress: @escaping @Sendable (Update) -> Void
    ) async -> String? {
        guard case .written = outcome else { return nil }
        return await translate(request, progress: progress)
    }

    nonisolated private static func translate(
        _ request: Request, progress: @escaping @Sendable (Update) -> Void
    ) async -> String? {
        guard let translation = request.translation else { return nil }
        do {
            _ = try await TranscriptTranslation.write(in: request.directory, request: translation) {
                progress(Update(stage: .translating, message: $0))
            }
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    nonisolated private static func transcribe(
        _ request: Request, engine: TranscriptionEngine, progress: @escaping @Sendable (Update) -> Void
    ) async -> TranscriptOutcome {
        await TranscriptPass.run(request.plan, engine: engine, options: request.options, summary: request.summary) {
            progress(Update(stage: .transcribing, message: $0))
        }
    }
}
