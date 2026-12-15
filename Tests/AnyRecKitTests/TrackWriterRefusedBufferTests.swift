import AVFoundation
import Foundation
import Testing
@testable import AnyRecKit

/// "An audio track keeps its time across a gap" (TrackWriter's own description). A gap in
/// the stamps is written as silence; a buffer the writer refuses is not, so the track is
/// shorter by every refused buffer and all later audio plays early against the other tracks.
@Suite("TrackWriter when the writer refuses buffers")
struct TrackWriterRefusedBufferTests {
    @Test("Audio the writer refused still takes its time in the file")
    func refusedBuffersKeepTime() async throws {
        let (url, cleanup) = try TrackWriterDeviceChangeTests.scratch()
        defer { cleanup() }
        let start = CMTime(seconds: 100, preferredTimescale: 48_000)
        let writer = try TrackWriterDeviceChangeTests.writer(url, rate: 48_000, channels: 1)
        // One tone buffer restamped and fed far faster than real time: the input stops being
        // ready, as it does under load.
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let pcm = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_024))
        pcm.frameLength = 1_024
        for index in 0..<1_024 { pcm.floatChannelData![0][index] = Float(0.5 * sin(2 * .pi * 440 * Double(index) / 48_000)) }
        var end = 100.0
        for _ in 0..<Int(600 * 48_000 / 1_024) {
            let sample = try #require(AudioBuffers.sample(pcm, at: CMTime(seconds: end, preferredTimescale: 48_000 * 100)))
            writer.append(sample, sessionStart: start)
            end += 1_024.0 / 48_000
        }
        try #require(writer.samplesDropped > 0, "the writer took every buffer here, so nothing was tested")
        _ = await writer.finish()

        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        let refused = Double(writer.samplesDropped) * 1_024 / 48_000
        #expect(abs(duration - (end - 100)) < 0.1,
                "the file runs \(duration) s for \(end - 100) s of stamps; \(refused) s was refused and \(writer.gaps.count) gaps were filled")
    }
}
