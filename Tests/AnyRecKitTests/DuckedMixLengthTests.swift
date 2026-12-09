import Foundation
import Testing

@testable import AnyRecKit

/// A ducked (speaker-bleed) mix through the real `Muxer.mux`: the microphone runs on after
/// the call track ends, and the mix must keep it.
@Suite("Ducked mix length", .enabled(if: Muxer.ffmpegPath() != nil))
struct DuckedMixLengthTests {
    private func ffmpeg(_ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try #require(Muxer.ffmpegPath()))
        process.arguments = ["-nostdin", "-v", "error", "-y"] + args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }

    /// An audio-only folder: a call track of `call` seconds, a microphone of `mic` seconds,
    /// and a `mix.json` that says the microphone bleeds, so the merge ducks it.
    private func recording(call: Double, mic: Double, bleeding: Bool, offset: Double? = nil) throws -> (OutputPlan, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-duck-\(UUID())")
        let plan = try OutputPlan.create(in: root, named: "rec-2026-12-09-100000")
        try ffmpeg(["-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=\(call)",
                    "-c:a", "aac", plan.systemAudio.path])
        try ffmpeg(["-f", "lavfi", "-i", "sine=frequency=660:sample_rate=48000:duration=\(mic)",
                    "-c:a", "aac", plan.microphone.path])
        let measured = offset.map { TrackOffset(seconds: $0, confidence: 0.7, windowsUsed: 8, windowsTried: 8) }
        MixDecision(basis: .of(plan), bleeding: bleeding, microphoneLoudness: nil, systemAudioLoudness: nil,
                    systemAudioOffset: measured)
            .write(in: plan.directory)
        return (plan, root)
    }

    @Test("a ducked merge keeps the microphone after the call track ends")
    func duckedKeepsMicrophoneTail() async throws {
        let (plan, root) = try recording(call: 3, mic: 6, bleeding: true)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(MixPlan.decided(for: plan, using: try #require(Muxer.ffmpegPath())).balance == .duckedMicrophone)

        let outcome = try await Muxer.mux(plan)

        let facts = try await MediaFacts.read(outcome.output)
        #expect(abs((facts.audio.first ?? 0) - 6) < 0.25)
    }

    /// Equal tracks, the call trailing the microphone by 510 ms: the lag `TrackAlignment`'s
    /// own notes measured on a speakerphone call, which is the case that ducks.
    @Test("a ducked merge of equal tracks survives a 510 ms system-audio offset")
    func duckedSurvivesMeasuredOffset() async throws {
        let (plan, root) = try recording(call: 6, mic: 6, bleeding: true, offset: 0.51)
        defer { try? FileManager.default.removeItem(at: root) }

        let outcome = try await Muxer.mux(plan)

        let facts = try await MediaFacts.read(outcome.output)
        #expect(abs((facts.audio.first ?? 0) - 6) < 0.25)
    }

    @Test("the transcript's ducked mix keeps the microphone after the call track ends")
    func transcriptMixKeepsMicrophoneTail() async throws {
        let (plan, root) = try recording(call: 3, mic: 6, bleeding: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let work = root.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        let ffmpeg = try #require(Muxer.ffmpegPath())
        let mixed = try AudioMix.build(
            microphone: plan.microphone, systemAudio: plan.systemAudio, live: nil, into: work, using: ffmpeg)
        let built = try #require(mixed)

        #expect(built.plan.balance == .duckedMicrophone)
        let facts = try await MediaFacts.read(built.url)
        #expect(abs((facts.audio.first ?? 0) - 6) < 0.25)
    }

    @Test("control: the matched merge of the same tracks keeps the microphone tail")
    func matchedKeepsMicrophoneTail() async throws {
        let (plan, root) = try recording(call: 3, mic: 6, bleeding: false)
        defer { try? FileManager.default.removeItem(at: root) }

        let outcome = try await Muxer.mux(plan)

        let facts = try await MediaFacts.read(outcome.output)
        #expect(abs((facts.audio.first ?? 0) - 6) < 0.25)
    }
}
