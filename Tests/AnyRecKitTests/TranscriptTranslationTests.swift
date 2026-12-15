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

    private static let reply = #"{"lines":[{"id":1,"text":"I'll send it Friday."},{"id":0,"text":"Hello, Sasha."}]}"#

    private func wording(source: String, text: String) -> WordingLayer {
        WordingLayer(source: source, lineCount: 2, provider: .codex, changes: [.init(line: 0, text: text)],
                     compared: [], suggestions: [], speakerChanges: [], failures: [], batchFailures: [],
                     batchCount: 0, notes: [])
    }

    private func fixture(publish: Bool = true) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-translation-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        if publish { try TranscriptStore.publish(transcript, voices: nil, in: directory) }
        return directory
    }
}
