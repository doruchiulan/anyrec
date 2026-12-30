import Foundation
import Testing

@testable import AnyRecKit

@Suite("Alignment in the mixes")
struct AlignedMixTests {
    private let sum = "amix=inputs=2:duration=longest:normalize=0[a]"

    @Test("a late system track is trimmed before it is summed, gained or used as the duck's key")
    func trimmed() {
        let matched = MixPlan(balance: .matched(TrackGains(systemAudio: -2, microphone: 0)),
                              alignment: .init(systemAudio: 0.512))
        #expect(matched.filter(systemAudio: 1, microphone: 0)
                == "[1:a]atrim=start=0.5120,asetpts=PTS-STARTPTS[sys];[sys]volume=-2.0dB[g1];[0:a][g1]" + sum)
        let ducked = MixPlan(balance: .duckedMicrophone, alignment: .init(systemAudio: 0.512))
        #expect(ducked.filter(systemAudio: 1, microphone: 0)
                == "[1:a]atrim=start=0.5120,asetpts=PTS-STARTPTS[sys];[sys]asplit[key0][call];[key0]apad[key];"
                + "[0:a][key]\(MixPlan.duck)[mic];[call][mic]" + sum)
    }

    @Test("an early track is delayed, and a moved microphone is moved before it is gated")
    func delayedAndGated() {
        let live = MicrophoneLive(duration: 10, spans: [1..<2])
        let plan = MixPlan(balance: .matched(.none), microphoneLive: live,
                           alignment: .init(systemAudio: -0.06, microphone: 0.021))
        #expect(plan.filter(systemAudio: 1, microphone: 0)
                == "[1:a]adelay=delays=60.000:all=1[sys];"
                + "[0:a]atrim=start=0.0210,asetpts=PTS-STARTPTS[mic0];"
                + "[mic0]volume=0:enable='not(between(t,1.00,2.00))'[live];[live][sys]" + sum)
    }

    @Test("no stage at all for an offset under half a millisecond")
    func negligible() {
        let plan = MixPlan(balance: .matched(.none), alignment: .init(systemAudio: 0.0002))
        #expect(plan.filter(systemAudio: 1, microphone: 2) == "[1:a][2:a]" + sum)
    }

    @Test("the microphone alone, as the duck leaves it, for the echo check")
    func microphoneOnly() {
        let ducked = MixPlan(balance: .duckedMicrophone, alignment: .init(systemAudio: 0.5))
        #expect(ducked.microphoneFilter(systemAudio: 0, microphone: 1)
                == "[0:a]atrim=start=0.5000,asetpts=PTS-STARTPTS[sys];[sys]anull[key0];[key0]apad[key];"
                + "[1:a][key]\(MixPlan.duck)[mic];[mic]anull[a]")
        let matched = MixPlan(balance: .matched(.none), alignment: .init(systemAudio: 0.5, microphone: 0.01))
        #expect(matched.microphoneFilter(systemAudio: 0, microphone: 1)
                == "[1:a]atrim=start=0.0100,asetpts=PTS-STARTPTS[mic0];[mic0]anull[a]")
    }

    @Test("the merged file is built from the aligned plan and the microphone, never a microphone-clean.m4a an older recording left")
    func merge() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-align-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = try OutputPlan.create(in: root, named: "rec-test")
        let older = plan.directory.appendingPathComponent("microphone-clean.m4a")
        for url in [plan.systemAudio, plan.microphone, older] { try Data(count: 2_048).write(to: url) }
        let job = try await Muxer.job(for: plan)
        #expect(job.audio == [plan.systemAudio, plan.microphone])
        let mix = MixPlan(balance: .duckedMicrophone, alignment: .init(systemAudio: 0.25))
        let arguments = Muxer.arguments(for: job, mix: mix, writingTo: root.appendingPathComponent("out.m4a"))
        let graph = try #require(arguments.firstIndex(of: "-filter_complex").map { arguments[$0 + 1] })
        #expect(graph.hasPrefix("[0:a]atrim=start=0.2500,asetpts=PTS-STARTPTS[sys];[sys]asplit"))
        #expect(!arguments.contains(older.path))
    }

    @Test("the engines' mix takes the microphone and moves the tracks the same way")
    func transcriptMix() {
        let plan = MixPlan(balance: .matched(.none), alignment: .init(systemAudio: 0.3))
        let directory = URL(fileURLWithPath: "/tmp/rec-x")
        let arguments = AudioMix.arguments(microphone: directory.appendingPathComponent("microphone.m4a"),
                                           systemAudio: directory.appendingPathComponent("system-audio.m4a"),
                                           plan: plan, output: directory.appendingPathComponent("mix.wav"))
        #expect(arguments.contains("/tmp/rec-x/microphone.m4a"))
        #expect(arguments[arguments.firstIndex(of: "-filter_complex")! + 1]
                == "[1:a]atrim=start=0.3000,asetpts=PTS-STARTPTS[sys];[0:a][sys]" + sum)
    }

    @Test("a moved track is that much shorter, so the merge is verified against the right length")
    func length() {
        let plan = MixPlan(balance: .matched(.none), alignment: .init(systemAudio: 0.5, microphone: -0.1))
        #expect(plan.length(of: 60, systemAudio: true) == 59.5)
        #expect(abs(plan.length(of: 60, systemAudio: false) - 60.1) < 1e-9)
    }

    @Test("speech regions and the bleed check read the envelopes lined up")
    func envelopes() {
        let step = AudioEnvelope.frameDuration
        /// The far end in the room at frames 2–3; the system track stamps it at 4–5.
        let system = AudioEnvelope(frames: [0, 0, 0, 0, 1_000, 1_000, 0, 0])
        let mic = AudioEnvelope(frames: [0, 0, 300, 300, 0, 0, 0, 0])
        let plan = MixPlan(balance: .duckedMicrophone, alignment: .init(systemAudio: 2 * step))
        let lined = plan.aligned(systemAudio: system, microphone: mic)
        #expect(lined.systemAudio.frames == [0, 0, 1_000, 1_000, 0, 0, 0, 0])
        let heard = plan.envelope(systemAudio: lined.systemAudio, microphone: lined.microphone)
        /// The echo falls under the duck once lined up: the mix is the far end alone.
        #expect(heard.frames[2] == 1_000 && heard.frames[3] == 1_000)
        let unaligned = MixPlan(balance: .duckedMicrophone).envelope(systemAudio: system, microphone: mic)
        #expect(unaligned.frames[2] == 300)
    }
}
