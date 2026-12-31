import AVFoundation
import Foundation
import Testing

@testable import AnyRecKit

@Suite("WhisperTranscriber")
struct WhisperTranscriberTests {
    @Test(
        "language detection and transcription use the same open model and audio",
        .enabled(if: ProcessInfo.processInfo.environment["ANYREC_TEST_WHISPER"] == "1"))
    func reuseModel() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let model = root.appendingPathComponent("model.bin")
        let audio = root.appendingPathComponent("audio.wav")
        let installed = try #require(WhisperTranscriber.defaultModel())
        try fm.createSymbolicLink(at: model, withDestinationURL: installed)
        try writeSilence(to: audio)
        let job = TranscriptionService.Job(tracks: [], engine: .whisper, model: model)
        let source = TranscriptionService.Source(
            url: audio, regions: [], microphone: nil, systemAudio: nil, only: .others, mix: nil)
        let result = try await TranscriptionService.recognize(job, source: source) { step in
            if step.hasPrefix("Transcribing") {
                try? FileManager.default.removeItem(at: model)
                try? FileManager.default.removeItem(at: audio)
            }
        }
        #expect(!fm.fileExists(atPath: model.path))
        #expect(!fm.fileExists(atPath: audio.path))
        #expect(result.language != nil)
    }

    private func writeSilence(to url: URL) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_000))
        buffer.frameLength = 32_000
        let samples = try #require(buffer.floatChannelData?[0])
        samples.update(repeating: 0, count: 32_000)
        try file.write(from: buffer)
    }

    @Test("reads whisper's centisecond segment times as seconds")
    func times() throws {
        let line = try #require(WhisperTranscriber.utterance(from: 1_107, to: 1_696, text: " Sună bine."))
        #expect(line.start == 11.07)
        #expect(line.end == 16.96)
    }

    @Test("trims the leading space whisper puts on every segment, and drops empty ones")
    func text() {
        #expect(WhisperTranscriber.utterance(from: 0, to: 508, text: " Bună ziua.")?.text == "Bună ziua.")
        #expect(WhisperTranscriber.utterance(from: 0, to: 100, text: "   ") == nil)
    }

    @Test("segments arrive unattributed — the service tags them")
    func defaultSpeaker() {
        #expect(WhisperTranscriber.utterance(from: 0, to: 100, text: "x")?.speaker == .others)
    }
}
