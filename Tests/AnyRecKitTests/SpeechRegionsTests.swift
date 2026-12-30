import Foundation
import Testing

@testable import AnyRecKit

@Suite("SpeechRegions")
struct SpeechRegionsTests {
    /// One frame is 20 ms, so a second of anything is fifty of them.
    private func envelope(_ blocks: [(level: Double, seconds: Double)]) -> AudioEnvelope {
        AudioEnvelope(
            frames: blocks.flatMap { block in
                Array(repeating: block.level, count: Int(block.seconds / 0.02))
            })
    }

    private let quiet = 0.01
    private let loud = 1.0

    @Test("finds the speech and leaves the room tone behind")
    func findsSpeech() {
        let regions = detect([(quiet, 5), (loud, 3), (quiet, 5)])

        #expect(regions.count == 1)
        /// Padded either side, because a word starts quieter than its middle.
        #expect(regions[0].lowerBound == 4.7)
        #expect(regions[0].upperBound == 8.3)
    }

    @Test("keeps a breath inside the sentence around it")
    func keepsShortPauses() {
        #expect(detect([(loud, 2), (quiet, 0.6), (loud, 2)]).count == 1)
    }

    @Test("breaks where the quiet outlasts a pause")
    func breaksOnSilence() {
        #expect(detect([(loud, 2), (quiet, 4), (loud, 2)]).count == 2)
    }

    @Test("ignores a click too short to hold a word")
    func ignoresBlips() {
        #expect(detect([(quiet, 5), (loud, 0.1), (quiet, 5)]).isEmpty)
    }

    @Test("hands back the whole of a track that never stops talking")
    func continuousSpeech() {
        let regions = detect([(loud, 10)])

        #expect(regions.count == 1)
        #expect(regions[0].lowerBound == 0)
    }

    @Test("finds nothing in silence rather than inventing a region")
    func silence() {
        #expect(SpeechRegions.detect(in: envelope([(0, 10)])).isEmpty)
        #expect(SpeechRegions.detect(in: AudioEnvelope(frames: [])).isEmpty)
    }

    private func detect(_ blocks: [(Double, Double)]) -> [Range<TimeInterval>] {
        SpeechRegions.detect(in: envelope(blocks.map { (level: $0.0, seconds: $0.1) }))
    }
}

@Suite("AudioEnvelope")
struct AudioEnvelopeTests {
    @Test("reads the mean level over a span, and nothing outside the recording")
    func level() {
        let envelope = AudioEnvelope(frames: [0, 0, 4, 4, 0])

        #expect(envelope.level(from: 0.04, to: 0.06) == 4)
        #expect(envelope.level(from: 10, to: 12) == 0)
    }

    @Test("takes the noise floor low enough that a pause cannot raise it")
    func noiseFloor() {
        let frames = Array(repeating: 0.1, count: 30) + Array(repeating: 9.0, count: 70)

        #expect(AudioEnvelope(frames: frames).noiseFloor == 0.1)
    }

    @Test("squares and roots a whole frame, and drops the partial one at the end")
    func rms() {
        var samples = Array(repeating: Int16.min, count: 160)
        samples += Array(repeating: [Int16(-7), 1], count: 80).flatMap { $0 }
        samples += Array(repeating: Int16.max, count: 200)
        let bytes = samples.map { $0.littleEndian }.withUnsafeBytes { Data($0) }
        var pcm = AudioEnvelope.PCMFrames()
        pcm.append(bytes.prefix(1))
        pcm.append(bytes[1..<319])
        pcm.append(bytes.dropFirst(319))
        #expect(pcm.frames == [32768, 5, 32767])
    }

    @Test("a failed decoder cannot cache partial output before a retry")
    func retryDecode() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let audio = directory.appendingPathComponent("input")
        let decoder = directory.appendingPathComponent("decoder")
        try Data(repeating: 0, count: 320).write(to: audio)
        for status in [1, 0] {
            let script = """
                #!/bin/sh
                dd if=/dev/zero bs=320 count=\(status + 1)
                exit \(status)
                """
            try script.write(to: decoder, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: decoder.path)
            let result = AudioEnvelope.of(audio, using: decoder.path)
            #expect(result?.frames == (status == 0 ? [0.0] : nil))
        }
    }

    @Test("goes quiet while the key is loud and for the release after it")
    func held() {
        /// 20 ms frames: the key speaks for frames 2–3, the release is two more.
        let track = AudioEnvelope(frames: Array(repeating: 5, count: 8))
        let key = AudioEnvelope(frames: [0, 0, 9, 9, 0, 0, 0, 0])

        let heard = track.held(under: key, threshold: 1, release: 0.04)

        #expect(heard.frames == [5, 5, 0, 0, 0, 0, 5, 5])
    }

    @Test("keeps only the frames inside the given spans")
    func only() {
        let track = AudioEnvelope(frames: [5, 5, 5, 5, 5])

        #expect(track.only(during: [0.02..<0.06]).frames == [0, 5, 5, 0, 0])
        let spans = [0.08..<0.1, 0.02..<0.05, 0.01..<0.04, 0.06..<0.06]
        #expect(track.only(during: spans).frames == [0, 5, 5, 0, 5])
        #expect(track.only(during: []).frames == [0, 0, 0, 0, 0])
    }

    @Test("leaves the track alone past the end of the key")
    func shortKey() {
        let track = AudioEnvelope(frames: [5, 5, 5, 5])
        let key = AudioEnvelope(frames: [9])

        #expect(track.held(under: key, threshold: 1, release: 0).frames == [0, 5, 5, 5])
    }
}
