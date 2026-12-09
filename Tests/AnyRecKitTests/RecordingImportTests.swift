import AVFoundation
import Foundation
import Testing
@testable import AnyRecKit

@Suite("Media import")
struct RecordingImportTests {
    @Test("WAV becomes a playable library entry with its original left in place")
    func audio() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let source = fixture.directory.appendingPathComponent("Field notes.wav")
        try writeAudio(source)
        let original = try Data(contentsOf: source)

        let entry = try await RecordingImport.copy(source, into: fixture.library)
        let media = try #require(entry.media)
        #expect(entry.title == "Field notes")
        #expect(entry.audioOnly)
        #expect(entry.video == nil)
        #expect(abs(entry.duration - 1) < 0.1)
        #expect(media.pathExtension == "m4a")
        #expect(try Data(contentsOf: source) == original)
        #expect(RecordingLibrary.entries(in: fixture.library).map(\.directory) == [entry.directory])

        let tracks = TranscriptionService.tracks(in: OutputPlan(directory: entry.directory))
        #expect(tracks.map(\.url) == [media])
        #expect(tracks.map(\.speaker) == [nil])
        #expect(Waveform.of(entry.directory, duration: entry.duration).contains { $0 > 0 })
    }

    @Test("Imported mixed audio can be separated into distinct speakers", .enabled(if: Muxer.ffmpegPath() != nil))
    func importedSpeakers() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let source = fixture.directory.appendingPathComponent("Mixed call.wav")
        try writeAudio(source)
        let entry = try await RecordingImport.copy(source, into: fixture.library)
        let tracks = TranscriptionService.tracks(in: OutputPlan(directory: entry.directory))
        let prepared = try TranscriptionService.prepared(.init(tracks: tracks), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: prepared.scratch) }
        let lines = [
            Utterance(start: 0, end: 0.4, text: "Good morning", speaker: .others),
            Utterance(start: 0.5, end: 0.9, text: "Hello there", speaker: .others),
        ]
        let transcript = Transcript(utterances: lines, language: "en", engine: "whisper")
        let result = await TranscriptionService.separate(transcript, in: prepared.audio, progress: { _ in },
            modelsReady: true, diarize: { _ in
                ([VoiceSegment(voice: "first", start: 0, end: 0.4),
                  VoiceSegment(voice: "second", start: 0.5, end: 0.9)], [:])
            }, library: VoiceLibrary())
        #expect(result.0.map(\.speaker) == [.voice("A"), .voice("B")])
        #expect(result.1?.voices.count == 2)
    }

    @Test("A silent MP4 remains playable without enabling transcription")
    func silentVideo() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let source = fixture.directory.appendingPathComponent("Silent.mp4")
        try await writeVideo(source)

        let entry = try await RecordingImport.copy(source, into: fixture.library)
        let video = try #require(entry.video)
        #expect(try Data(contentsOf: video) == Data(contentsOf: source))
        #expect(entry.info?.width == 64)
        #expect(entry.info?.height == 64)
        #expect(TranscriptionService.tracks(in: OutputPlan(directory: entry.directory)).isEmpty)
        #expect(Compression.candidate(in: entry.directory) == nil)
    }

    @Test("Simultaneous imports get distinct folders and a corrupt file leaves no entry")
    func sameNameAndInvalidFile() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let source = fixture.directory.appendingPathComponent("Same name.wav")
        try writeAudio(source)
        let date = Date()
        async let first = RecordingImport.copy(source, into: fixture.library, at: date)
        async let second = RecordingImport.copy(source, into: fixture.library, at: date)
        let entries = try await [first, second]
        #expect(Set(entries.map(\.directory)).count == 2)

        let broken = fixture.directory.appendingPathComponent("Broken.mp4")
        try Data("invalid media".utf8).write(to: broken)
        await #expect(throws: RecordingImport.Failure.unreadable) {
            try await RecordingImport.copy(broken, into: fixture.library)
        }
        #expect(RecordingLibrary.entries(in: fixture.library).count == 2)
    }

    private func writeAudio(_ url: URL) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000))
        buffer.frameLength = 16_000
        let samples = try #require(buffer.floatChannelData?[0])
        for i in 0..<16_000 { samples[i] = Float(sin(Double(i) * 0.17)) * 0.25 }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }

    private func writeVideo(_ url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64,
        ])
        writer.add(input)
        try #require(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let pool = try #require(adaptor.pixelBufferPool)
        var pixelBuffer: CVPixelBuffer?
        try #require(CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess)
        let pixels = try #require(pixelBuffer)
        CVPixelBufferLockBaseAddress(pixels, [])
        if let address = CVPixelBufferGetBaseAddress(pixels) {
            memset(address, 0, CVPixelBufferGetDataSize(pixels))
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        try #require(adaptor.append(pixels, withPresentationTime: .zero))
        writer.endSession(atSourceTime: CMTime(seconds: 1, preferredTimescale: 600))
        input.markAsFinished()
        await writer.finishWriting()
        try #require(writer.status == .completed)
    }

    private struct Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-import-\(UUID())")
        var library: URL { directory.appendingPathComponent("Recordings") }
        init() throws { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false) }
        func remove() { try? FileManager.default.removeItem(at: directory) }
    }
}
