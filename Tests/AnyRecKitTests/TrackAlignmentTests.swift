import Foundation
import Testing

@testable import AnyRecKit

/// A small deterministic generator, so a synthetic call is the same call every run.
private struct Seeded {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

/// A synthetic call as 20 ms envelope frames: the far end and the owner taking turns in
/// phrases of a second or two, room noise under both, and optionally the far end coming
/// back through the microphone `echoLag` frames after the system track has it.
private struct SyntheticCall {
    let system: AudioEnvelope
    let microphone: AudioEnvelope

    /// `late`: frames the system track's stamps trail the room (positive = system late).
    init(seconds: Double = 100, late: Int, echo: Double?, seed: UInt64 = 7) {
        self.init(seconds: seconds, lag: { _ in Double(late) * AudioEnvelope.frameDuration }, echo: echo, seed: seed)
    }

    /// `lag`: seconds the system track trails the room at each moment, which may step or
    /// drift over the call.
    init(seconds: Double, lag: (Double) -> Double, echo: Double?, seed: UInt64 = 7) {
        var random = Seeded(state: seed)
        let count = Int(seconds / AudioEnvelope.frameDuration)
        var far = [Double](repeating: 0, count: count)
        var owner = [Double](repeating: 0, count: count)
        var index = 0
        var farTurn = true
        while index < count {
            let length = 40 + Int(random.next() * 120)
            /// Speech: syllables of a few frames at their own loudness, with the short
            /// silences between words that give an envelope its shape.
            var frame = index
            while frame < min(count, index + length) {
                let syllable = 0.3 + 0.7 * random.next()
                for at in frame..<min(count, frame + 3 + Int(random.next() * 12)) {
                    if farTurn { far[at] = 3_000 * syllable } else { owner[at] = 2_000 * syllable }
                }
                frame += 5 + Int(random.next() * 20)
            }
            index += length + Int(random.next() * 30)
            if random.next() < 0.6 { farTurn.toggle() }
        }
        /// The system track holds the far end as heard in the room, stamped `late` frames later.
        let stamped = (0..<count).map { frame -> Double in
            let position = Double(frame) - lag(AudioEnvelope.time(of: frame)) / AudioEnvelope.frameDuration
            let low = Int(position.rounded(.down)), fraction = position - Double(low)
            let at = { (i: Int) in i >= 0 && i < count ? far[i] : 0 }
            return at(low) * (1 - fraction) + at(low + 1) * fraction
        }
        system = AudioEnvelope(frames: stamped.map { $0 + 2 })
        microphone = AudioEnvelope(frames: (0..<count).map { frame in
            let room = 30 + 20 * random.next()
            return owner[frame] + room + (echo.map { far[frame] * $0 } ?? 0)
        })
    }
}

@Suite("Track alignment")
struct TrackAlignmentTests {
    @Test("finds a late system track from the echo, to within a few milliseconds", arguments: [25, 3, 0])
    func late(frames: Int) throws {
        let call = SyntheticCall(late: frames, echo: 0.2)
        let offset = TrackAlignment.measure(reference: call.microphone, other: call.system)
        let seconds = try #require(offset.seconds)
        #expect(abs(seconds - Double(frames) * AudioEnvelope.frameDuration) < 0.005)
        #expect(offset.confidence > 0.45)
        #expect(offset.windowsUsed == offset.windowsTried)
    }

    @Test("finds an early system track: a negative offset")
    func early() throws {
        let call = SyntheticCall(late: -10, echo: 0.2)
        let seconds = try #require(TrackAlignment.measure(reference: call.microphone, other: call.system).seconds)
        #expect(abs(seconds + 0.2) < 0.005)
    }

    @Test("is not measurable without echo, turn-taking or not")
    func noEcho() {
        for seed in [1, 2, 3] as [UInt64] {
            let call = SyntheticCall(late: 25, echo: nil, seed: seed)
            let offset = TrackAlignment.measure(reference: call.microphone, other: call.system)
            #expect(offset.seconds == nil)
            #expect(offset.windowsTried > 1)
            #expect(offset.confidence < TrackAlignment.minimumCorrelation)
        }
    }

    @Test("survives turn-taking with a faint echo")
    func faintEcho() throws {
        let call = SyntheticCall(late: 25, echo: 0.1)
        let seconds = try #require(TrackAlignment.measure(reference: call.microphone, other: call.system).seconds)
        #expect(abs(seconds - 0.5) < 0.01)
    }

    @Test("a recording too short for one window is not measurable")
    func short() {
        let call = SyntheticCall(seconds: 15, late: 25, echo: 0.2)
        let offset = TrackAlignment.measure(reference: call.microphone, other: call.system)
        #expect(offset.seconds == nil && offset.windowsTried == 0)
    }

    @Test("one strong window among weak ones is a coincidence, not an offset")
    func lonelyWindow() {
        let call = SyntheticCall(seconds: 300, late: 25, echo: 0.2)
        let quiet = SyntheticCall(seconds: 300, late: 25, echo: nil)
        let cut = Int(50 / AudioEnvelope.frameDuration)
        let mic = AudioEnvelope(frames: Array(call.microphone.frames[..<cut]) + quiet.microphone.frames[cut...])
        let offset = TrackAlignment.measure(reference: mic, other: call.system)
        #expect(offset.seconds == nil)
    }

    @Test("moves an envelope earlier or later, padding with silence and interpolating fractions")
    func advanced() {
        let envelope = AudioEnvelope(frames: [1, 2, 3, 4])
        let step = AudioEnvelope.frameDuration
        #expect(envelope.advanced(by: step).frames == [2, 3, 4, 0])
        #expect(envelope.advanced(by: -2 * step).frames == [0, 0, 1, 2])
        #expect(envelope.advanced(by: step / 2).frames == [1.5, 2.5, 3.5, 2])
        #expect(envelope.advanced(by: 0) == envelope)
    }
}

@Suite("Attribution on aligned tracks")
struct AlignedAttributionTests {
    /// The owner talks 1–2 s; the far end 2–3 s in the room, loud in the microphone (a
    /// speakerphone), but stamped half a second late on the system track.
    private func tracks() -> (system: AudioEnvelope, mic: AudioEnvelope) {
        let frames = Int(4 / AudioEnvelope.frameDuration)
        let time = { (index: Int) in AudioEnvelope.time(of: index) }
        let system = AudioEnvelope(frames: (0..<frames).map { (2.5..<3.5).contains(time($0)) ? 1_000 : 1 })
        let mic = AudioEnvelope(frames: (0..<frames).map { index -> Double in
            if (1..<2).contains(time(index)) { return 800 }
            if (2..<3).contains(time(index)) { return 900 }
            return 5
        })
        return (system, mic)
    }

    @Test("a far-end line said into a late system track is the call's once lined up, and the owner's line stays theirs")
    func farEnd() {
        let (system, mic) = tracks()
        let lines = [Utterance(start: 1.0, end: 2.0, text: "Mine."), Utterance(start: 2.0, end: 3.0, text: "Theirs.")]
        let plan = MixPlan(balance: .matched(.none), alignment: .init(systemAudio: 0.5))
        let lined = plan.aligned(systemAudio: system, microphone: mic)
        let aligned = SpeakerAttribution.label(lines, microphone: lined.microphone, systemAudio: lined.systemAudio, mix: plan)
        #expect(aligned.map(\.speaker) == [.me, .others])
        /// Unaligned, half the far end's line has no call audio under it and the echo wins it.
        let unaligned = SpeakerAttribution.label(lines, microphone: mic, systemAudio: system, mix: .plain)
        #expect(unaligned.map(\.speaker) == [.me, .me])
    }

    @Test("the owner merge's microphone reads the lined-up tracks")
    func ownerMerge() throws {
        let (system, mic) = tracks()
        let plan = MixPlan(balance: .matched(.none), alignment: .init(systemAudio: 0.5))
        let lined = plan.aligned(systemAudio: system, microphone: mic)
        let microphone = try #require(SpeakerAttribution.Microphone(
            microphone: lined.microphone, systemAudio: lined.systemAudio, mix: plan))
        #expect(microphone.speaks(from: 1.0, to: 2.0))
    }
}

@Suite("Track alignment per stretch")
struct PiecewiseAlignmentTests {
    @Test("a device change that moves the offset is measured as two stretches, each with its own lag")
    func step() throws {
        let call = SyntheticCall(seconds: 200, lag: { $0 < 100 ? 0.5 : 0.12 }, echo: 0.2)
        let offset = TrackAlignment.measure(reference: call.microphone, other: call.system, boundaries: [100])
        let sections = try #require(offset.sections)
        #expect(sections.count == 2 && sections.allSatisfy(\.isMeasured))
        #expect(abs((sections[0].seconds ?? 0) - 0.5) < 0.005 && abs((sections[1].seconds ?? 0) - 0.12) < 0.005)
        #expect(sections[0].start == 0 && sections[0].end == 100 && sections[1].start == 100)
        let shift = try #require(offset.shift)
        #expect(shift.constant == nil && shift.pieces.count == 2)
        #expect(abs(shift.offset(at: 50) - 0.5) < 0.005 && abs(shift.offset(at: 150) - 0.12) < 0.005)

        /// Measured as one stretch, the same call has no lag the windows agree on.
        let whole = TrackAlignment.measure(reference: call.microphone, other: call.system)
        #expect(whole.sections?.count == 1)
        #expect(whole.seconds == nil || whole.shift?.constant != nil)
    }

    @Test("a clock drifting within a stretch is followed as a straight line")
    func drift() throws {
        /// 60 ms an hour over 90 minutes: 90 ms from start to end, beyond what the windows'
        /// agreement allows around one median.
        let call = SyntheticCall(seconds: 5_400, lag: { 0.4 + 0.06 / 3_600 * $0 }, echo: 0.2)
        let offset = TrackAlignment.measure(reference: call.microphone, other: call.system)
        let section = try #require(offset.sections?.first)
        #expect(abs((section.driftPerHour ?? 0) - 0.06) < 0.01)
        #expect(abs((section.seconds ?? 0) - 0.4) < 0.005)
        /// Every strong window, the first among them 90 ms from the last: more than one median
        /// and its 40 ms agreement would have kept.
        #expect(section.windowsUsed >= TrackAlignment.windowsForDrift)
        let shift = try #require(offset.shift)
        #expect(abs(shift.offset(at: 5_000) - (0.4 + 0.06 / 3_600 * 5_000)) < 0.006)
    }

    @Test("drift too small to matter over the stretch leaves one constant lag")
    func smallDrift() throws {
        /// 34 ms an hour over ten minutes: six milliseconds end to end.
        let call = SyntheticCall(seconds: 600, lag: { 0.5 + 0.034 / 3_600 * $0 }, echo: 0.2)
        let offset = TrackAlignment.measure(reference: call.microphone, other: call.system)
        #expect(offset.sections?.first?.driftPerHour == nil)
        let constant = try #require(offset.shift?.constant)
        #expect(abs(constant - 0.503) < 0.005)
    }

    @Test("a stretch without echo takes its measured neighbour's lag at the change; one measured stretch is one constant")
    func unmeasuredStretch() throws {
        let speakers = SyntheticCall(seconds: 200, late: 25, echo: 0.2)
        let airpods = SyntheticCall(seconds: 200, late: 25, echo: nil)
        let cut = Int(100 / AudioEnvelope.frameDuration)
        let mic = AudioEnvelope(frames: Array(speakers.microphone.frames[..<cut]) + airpods.microphone.frames[cut...])
        let offset = TrackAlignment.measure(reference: mic, other: speakers.system, boundaries: [100])
        let sections = try #require(offset.sections)
        #expect(sections[0].isMeasured && !sections[1].isMeasured)
        let shift = try #require(offset.shift)
        #expect(abs((shift.constant ?? 0) - 0.5) < 0.005, "the simple case: one lag for the call")
    }

    @Test("a stretch too short to measure is not measured, and nothing at all is measurable without echo")
    func shortAndSilent() {
        let call = SyntheticCall(seconds: 110, late: 25, echo: 0.2)
        let offset = TrackAlignment.measure(reference: call.microphone, other: call.system, boundaries: [100])
        #expect(offset.sections?.count == 2 && offset.sections?[1].isMeasured == false && offset.sections?[1].windowsTried == 0)
        #expect(abs((offset.shift?.constant ?? 0) - 0.5) < 0.005)

        let quiet = SyntheticCall(seconds: 200, late: 25, echo: nil)
        let none = TrackAlignment.measure(reference: quiet.microphone, other: quiet.system, boundaries: [100])
        #expect(none.seconds == nil && none.shift == nil && none.sections?.count == 2)
    }

    @Test("older mix.json offsets, with no stretches, still read as one lag")
    func olderOffsets() throws {
        let data = Data(#"{"seconds":0.505,"confidence":0.6,"windowsUsed":8,"windowsTried":8,"driftPerHour":0.034}"#.utf8)
        let offset = try JSONDecoder().decode(TrackOffset.self, from: data)
        #expect(offset.sections == nil && offset.shift == TrackShift(constant: 0.505))
    }

    @Test("a shift steps between pieces and drifts within one, and maps the track's time back exactly")
    func shiftArithmetic() {
        let shift = TrackShift(pieces: [.init(start: 0, seconds: 0.5), .init(start: 300, seconds: 0.1, driftPerHour: 0.036)])
        #expect(shift.offset(at: 299.9) == 0.5)
        #expect(abs(shift.offset(at: 300) - 0.1) < 1e-12 && abs(shift.offset(at: 400) - 0.101) < 1e-12)
        #expect(abs(shift.referenceTime(of: 100.5) - 100) < 1e-9)
        #expect(abs(shift.referenceTime(of: 400.101) - 400) < 1e-6)
        #expect(TrackShift(pieces: [.init(start: 0, seconds: 0.2), .init(start: 50, seconds: 0.2)]).constant == 0.2,
                "neighbours that say the same are one piece")

        let stretches = shift.stretches(until: 600, resolution: 0.005)
        #expect(stretches.first?.start == 0 && stretches.first?.end == 300 && stretches.first?.seconds == 0.5)
        #expect(stretches.last?.end == 600)
        /// 36 ms an hour moves 5 ms in 500 s: the drifting piece's 300 s is one stretch, held
        /// at its middle.
        #expect(stretches.count == 2 && abs((stretches.last?.seconds ?? 0) - 0.1015) < 1e-9)
        #expect(shift.stretches(until: 3_600).count == 8, "3,300 s of drift in 500 s stretches")
    }

    @Test("an envelope moved by a stepping shift reads each side with its own lag")
    func envelopeStep() {
        let step = AudioEnvelope.frameDuration
        let envelope = AudioEnvelope(frames: (0..<10).map(Double.init))
        let shift = TrackShift(pieces: [.init(start: 0, seconds: 2 * step), .init(start: 5 * step, seconds: step)])
        #expect(envelope.advanced(by: shift).frames == [2, 3, 4, 5, 6, 6, 7, 8, 9, 0])
    }
}
