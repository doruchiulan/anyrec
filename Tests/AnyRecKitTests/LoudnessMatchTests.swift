import Foundation
import Testing

@testable import AnyRecKit

@Suite("LoudnessMatch")
struct LoudnessMatchTests {
    /// The 22:31 recording: peaks 1.4 dB apart, loudness 13.4 dB apart.
    private let system = Loudness(integrated: -29.1)
    private let microphone = Loudness(integrated: -42.5)

    @Test("boosts the quieter track when it has the headroom for it")
    func boostsQuieter() {
        let gains = LoudnessMatch.gains(systemAudio: system, microphone: microphone)

        #expect(abs(gains.microphone - 13.4) < 0.001)
        #expect(gains.systemAudio == 0)
    }

    @Test("never lowers the louder track, even when the quieter one has no headroom: the mix limits it instead")
    func neverCutsTheLouder() {
        /// The headphone Teams call: the call went into the merge 29 dB down, at −46 LUFS.
        let call = Loudness(integrated: -18.1)
        let microphone = Loudness(integrated: -38.8)

        let gains = LoudnessMatch.gains(systemAudio: call, microphone: microphone)

        #expect(gains.systemAudio == 0)
        #expect(abs(gains.microphone - 20.7) < 0.001)
        #expect(LoudnessMatch.gains(systemAudio: microphone, microphone: call).microphone == 0)
    }

    @Test("raises the quieter track by at most 24 dB")
    func cappedBoost() {
        let gains = LoudnessMatch.gains(systemAudio: Loudness(integrated: -16),
                                        microphone: Loudness(integrated: -50))

        #expect(gains == TrackGains(systemAudio: 0, microphone: 24))
    }

    @Test("leaves a difference nobody would hear alone")
    func smallDifference() {
        let gains = LoudnessMatch.gains(
            systemAudio: Loudness(integrated: -24),
            microphone: Loudness(integrated: -26)
        )

        #expect(gains == .none)
    }

    @Test("never amplifies a silent track")
    func silentTrack() {
        let silent = Loudness(integrated: -70)

        #expect(LoudnessMatch.gains(systemAudio: silent, microphone: microphone) == .none)
        #expect(LoudnessMatch.gains(systemAudio: system, microphone: nil) == .none)
    }

    @Test("reads integrated loudness out of ebur128's summary, not its running figures")
    func parsesEBUR128() {
        let log = """
            [Parsed_ebur128_0 @ 0x600000] t: 12.3   TARGET:-23 LUFS    M: -30.1 S: -31.0     I: -40.2 LUFS
            [Parsed_ebur128_0 @ 0x600000] Summary:

              Integrated loudness:
                I:         -43.7 LUFS
                Threshold: -53.9 LUFS

              Loudness range:
                LRA:         1.8 LU
                Threshold: -64.9 LUFS
                LRA low:   -45.5 LUFS
                LRA high:  -43.8 LUFS
            [out#0/null @ 0x600000] video:0KiB audio:1128KiB subtitle:0KiB other streams:0KiB
            """

        #expect(LoudnessMatch.parse(log) == Loudness(integrated: -43.7))
        #expect(LoudnessMatch.parse("no summary here") == nil)
    }

    /// The tone is EBU Tech 3341's first test signal, which a correct meter reads as -23 LUFS.
    @Test("measures a real file", .enabled(if: Muxer.ffmpegPath() != nil), arguments: [
        (name: "tone", source: "sine=f=1000:r=48000:d=5,volume=-4.94dB,pan=stereo|c0=c0|c1=c0", filter: nil, expected: -23.0),
        (name: "tone, muted half the time", source: "sine=f=1000:r=48000:d=40,volume=-4.94dB,pan=stereo|c0=c0|c1=c0",
         filter: MixPlan.gate(MicrophoneLive(duration: 40, spans: [0..<20])), expected: -23.0),
        (name: "digital silence", source: "anullsrc=r=48000:cl=mono:d=5", filter: nil, expected: -70.0),
        (name: "200 ms", source: "sine=f=1000:r=48000:d=0.2", filter: nil, expected: -70.0),
    ] as [(name: String, source: String, filter: String?, expected: Double)])
    func measures(_ track: (name: String, source: String, filter: String?, expected: Double)) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-loudness-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        let ffmpeg = try #require(Muxer.ffmpegPath())
        let made = try Shell.run(ffmpeg, ["-nostdin", "-f", "lavfi", "-i", track.source, file.path])
        try #require(made.succeeded)

        let measured = try #require(LoudnessMatch.measure(file, using: ffmpeg, through: track.filter))
        #expect(abs(measured.integrated - track.expected) < 0.15)
    }
}
