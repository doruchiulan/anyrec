import Foundation
import Testing
@testable import AnyRecKit

@Suite("Transcript translation")
struct TranscriptTranslationTests {
    private let request = TranscriptTranslation.Request(language: "English", provider: .openai)
    private let transcript = Transcript(utterances: [
        .init(start: 0, end: 2, text: "Bună, Alex.", speaker: .voice("A")),
        .init(start: 2, end: 4, text: "I'll send it Friday.", speaker: .me),
    ], language: "ro", engine: "parakeet")

    @Test("Translating reviewed text preserves the timeline and later speaker assignments")
    func preservesTimeline() async throws {
        let directory = try fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try #require(TranscriptStore.selection(in: directory)?.transcript)
        let wording = wording(source: source, text: "Bună, Sasha.")
        try TranscriptStore.publishWording(wording, voices: nil, in: directory)
        _ = try await TranscriptTranslation.write(in: directory, request: request) { prompt, input, provider in
            #expect(prompt.contains("into English"))
            #expect(input.contains("Bună, Sasha."))
            #expect(provider == .openai)
            return Self.reply
        }
        try TranscriptStore.publishWording(wording, voices: nil, speakers: [.voice("B"), .me], in: directory)
        let current = try #require(TranscriptStore.current(in: directory))
        let translation = try #require(TranscriptTranslation.read(for: current))
        let lines = translation.utterances(for: current.named.utterances)
        #expect(lines.map(\.start) == [0, 2])
        #expect(lines.map(\.end) == [2, 4])
        #expect(lines.map(\.speaker) == [.voice("B"), .me])
        #expect(lines.map(\.text) == ["Hello, Sasha.", "I'll send it Friday."])
        #expect(current.transcript.utterances[0].text == "Bună, Sasha.")

        let changed = self.wording(source: source, text: "Bună tuturor.")
        try TranscriptStore.publishWording(changed, voices: nil, in: directory)
        #expect(TranscriptStore.current(in: directory).flatMap(TranscriptTranslation.read) == nil)
    }

    @Test("Incomplete and duplicate replies leave a previous translation intact",
          arguments: [#"{"lines":[{"id":0,"text":"Hello"}]}"#,
                      #"{"lines":[{"id":0,"text":"Hello"},{"id":0,"text":"Again"}]}"#])
    func incompleteReply(reply: String) async throws {
        let directory = try fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try await TranscriptTranslation.write(in: directory, request: request) { _, _, _ in Self.reply }
        let saved = try Data(contentsOf: url)
        await #expect(throws: (any Error).self) {
            _ = try await TranscriptTranslation.write(in: directory, request: request) { _, _, _ in reply }
        }
        #expect(try Data(contentsOf: url) == saved)
    }

    @Test("A new source published during translation cannot receive the old translation")
    func changingSource() async throws {
        let directory = try fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        await #expect(throws: (any Error).self) {
            _ = try await TranscriptTranslation.write(in: directory, request: request) { _, _, _ in
                try TranscriptStore.publish(transcript, voices: nil, in: directory)
                return Self.reply
            }
        }
        #expect(TranscriptStore.current(in: directory).flatMap(TranscriptTranslation.read) == nil)
    }

    @Test("A flat legacy transcript can be translated without regenerating")
    func legacy() async throws {
        let directory = try fixture(publish: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacy = directory.appendingPathComponent("transcript-parakeet.json")
        let bytes = try JSONEncoder().encode(transcript)
        try bytes.write(to: legacy)
        let entry = RecordingLibrary.entry(at: directory)
        _ = try await TranscriptTranslation.write(in: directory, request: request) { _, _, _ in Self.reply }
        let after = RecordingLibrary.entry(at: directory)
        #expect(try Data(contentsOf: legacy) == bytes)
        #expect(after.revision != entry.revision)
        #expect(TranscriptStore.current(in: directory).flatMap(TranscriptTranslation.read)?.language == "English")
    }

    @Test("The translated transcript saves as Markdown with the translation in each turn")
    func markdownDocument() async throws {
        let directory = try fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try await TranscriptTranslation.write(in: directory, request: request) { _, _, _ in Self.reply }
        let current = try #require(TranscriptStore.current(in: directory))
        let translation = try #require(TranscriptTranslation.read(for: current))
        let document = translation.document(of: current.named, title: "Weekly sync: 3/4")
        #expect(document.fileName == "Weekly sync- 3-4 (English).md")
        #expect(document.markdown.hasPrefix("# Weekly sync: 3/4 (English)\n"))
        #expect(document.markdown.contains("transcribed by parakeet, translated into English"))
        #expect(document.markdown.contains(":** Hello, Sasha."))
        #expect(document.markdown.contains(":** I'll send it Friday."))
        #expect(!document.markdown.contains("Bună"))
    }

    @Test("Batches run a few at a time and keep the transcript's order and a rising count")
    func concurrentBatches() async throws {
        let directory = try fixture(long)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sent = Sent(), messages = Messages()
        _ = try await TranscriptTranslation.write(in: directory, request: request, progress: messages.add) { _, input, _ in
            await sent.add(Self.batch(input))
            try await Task.sleep(for: .milliseconds(Self.batch(input) % 3 == 0 ? 60 : 10))
            await sent.finish()
            return try Self.translated(input)
        }
        let current = try #require(TranscriptStore.current(in: directory))
        let translation = try #require(TranscriptTranslation.read(for: current))
        #expect(translation.utterances(for: long.utterances).map(\.text) == long.utterances.map { "T:" + $0.text })
        #expect(messages.all == (1...10).map { "Translating with OpenAI API · \($0) of 10…" })
        let peak = await sent.peak
        #expect(peak > 1 && peak <= TranscriptReviewer.concurrency)
    }

    enum Retry: CaseIterable { case same, otherLanguage, otherProvider, changedTranscript }

    @Test("Trying again after a failure sends only what is missing for the same request", arguments: Retry.allCases)
    func retry(_ retry: Retry) async throws {
        let directory = try fixture(long)
        defer { try? FileManager.default.removeItem(at: directory) }
        let unfinished = UnfinishedTranslation(), first = Sent(), second = Sent()
        let error = await #expect(throws: (any Error).self) {
            try await TranscriptTranslation.write(in: directory, request: request, unfinished: unfinished) { _, input, _ in
                await first.add(Self.batch(input))
                if Self.batch(input) == 5 {
                    try await first.wait(for: 8)
                    throw URLError(.networkConnectionLost)
                }
                if Self.batch(input) > 5 { try await Task.sleep(for: .seconds(60)) }
                return try Self.translated(input)
            }
        }
        #expect(error?.localizedDescription == "OpenAI API couldn’t translate the transcript. Check the provider and try again.")
        #expect(TranscriptStore.current(in: directory).flatMap(TranscriptTranslation.read) == nil)
        #expect(await first.batches.sorted() == Array(0..<8))

        var next = request
        switch retry {
        case .same: break
        case .otherLanguage: next = .init(language: "German", provider: .openai)
        case .otherProvider: next = .init(language: "English", provider: .codex)
        case .changedTranscript: try TranscriptStore.publish(long, voices: nil, in: directory)
        }
        _ = try await TranscriptTranslation.write(in: directory, request: next, unfinished: unfinished) { _, input, _ in
            await second.add(Self.batch(input))
            return try Self.translated(input)
        }
        #expect(await second.batches.sorted() == Array(retry == .same ? 5..<10 : 0..<10))
        let current = try #require(TranscriptStore.current(in: directory))
        let translation = try #require(TranscriptTranslation.read(for: current))
        #expect(translation.utterances(for: long.utterances).map(\.text) == long.utterances.map { "T:" + $0.text })
    }

    @Test("A cancelled translation is not a provider failure and keeps nothing")
    func cancellation() async throws {
        let directory = try fixture(long)
        defer { try? FileManager.default.removeItem(at: directory) }
        let unfinished = UnfinishedTranslation(), first = Sent(), second = Sent()
        let run = Task {
            try await TranscriptTranslation.write(in: directory, request: request, unfinished: unfinished) { _, input, _ in
                await first.add(Self.batch(input))
                if Self.batch(input) < 4 { return try Self.translated(input) }
                do { try await Task.sleep(for: .seconds(60)) } catch { throw URLError(.cancelled) }
                return ""
            }
        }
        try await first.wait(for: 7)
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(await first.batches.sorted() == Array(0..<7))
        #expect(TranscriptStore.current(in: directory).flatMap(TranscriptTranslation.read) == nil)
        _ = try await TranscriptTranslation.write(in: directory, request: request, unfinished: unfinished) { _, input, _ in
            await second.add(Self.batch(input))
            return try Self.translated(input)
        }
        #expect(await second.batches.sorted() == Array(0..<10))
    }

    private static let reply = #"{"lines":[{"id":1,"text":"I'll send it Friday."},{"id":0,"text":"Hello, Sasha."}]}"#

    private let long = Transcript(utterances: (0..<300).map {
        .init(start: Double($0 * 2), end: Double($0 * 2 + 1), text: "line \($0)", speaker: .me)
    }, language: "ro", engine: "parakeet")

    private struct Batch: Codable {
        struct Line: Codable { let id: Int; let text: String }
        let lines: [Line]
    }

    private static func batch(_ input: String) -> Int {
        (try? JSONDecoder().decode(Batch.self, from: Data(input.utf8))).map { $0.lines[0].id / 30 } ?? -1
    }

    private static func translated(_ input: String) throws -> String {
        let batch = try JSONDecoder().decode(Batch.self, from: Data(input.utf8))
        let reply = Batch(lines: batch.lines.map { .init(id: $0.id, text: "T:" + $0.text) })
        return String(decoding: try JSONEncoder().encode(reply), as: UTF8.self)
    }

    private actor Sent {
        var batches: [Int] = []
        var peak = 0
        private var running = 0

        func add(_ batch: Int) {
            batches.append(batch)
            running += 1
            peak = max(peak, running)
        }

        func finish() { running -= 1 }

        func wait(for count: Int) async throws {
            let deadline = ContinuousClock.now + .seconds(30)
            while batches.count < count, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
        }
    }

    private final class Messages: @unchecked Sendable {
        private let lock = NSLock()
        private var messages: [String] = []
        var all: [String] { lock.withLock { messages } }
        @Sendable func add(_ message: String) { lock.withLock { messages.append(message) } }
    }

    private func wording(source: String, text: String) -> WordingLayer {
        WordingLayer(source: source, lineCount: 2, provider: .codex, changes: [.init(line: 0, text: text)],
                     compared: [], suggestions: [], speakerChanges: [], failures: [], batchFailures: [],
                     batchCount: 0, notes: [])
    }

    private func fixture(_ transcript: Transcript? = nil, publish: Bool = true) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-translation-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        if publish { try TranscriptStore.publish(transcript ?? self.transcript, voices: nil, in: directory) }
        return directory
    }
}
