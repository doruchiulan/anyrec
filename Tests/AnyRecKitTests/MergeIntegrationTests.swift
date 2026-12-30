import AVFoundation
import Foundation
import Testing

@testable import AnyRecKit

/// The real merge, through ffmpeg and AVFoundation, over a few seconds of generated
/// picture and tone: the named file replaces `screen.mov`, and merging again without
/// `screen.mov` keeps every frame.
@Suite("Merge replaces screen.mov", .enabled(if: Muxer.ffmpegPath() != nil))
struct MergeIntegrationTests {
    private static let frames = 90

    private func ffmpeg(_ args: [String]) throws -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: try #require(Muxer.ffmpegPath()))
        process.arguments = ["-nostdin", "-v", "error", "-y"] + args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// A folder named like a real one, with three seconds of 30 fps picture, two tones and
    /// a `recording.json`; `video` picks the encoder, and nil means none could be used.
    private func recording(video codec: [String] = ["-c:v", "mpeg4"]) throws -> (OutputPlan, URL)? {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-merge-\(UUID())")
        let plan = try OutputPlan.create(in: root, named: "rec-2026-11-03-100842")
        let inputs = [
            "-f", "lavfi", "-i", "testsrc=size=64x48:rate=30:duration=3",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=3",
            "-f", "lavfi", "-i", "sine=frequency=660:sample_rate=48000:duration=3",
        ]
        let video = ["-map", "0:v"] + codec + ["-frames:v", "\(Self.frames)", plan.screen.path]
        guard try ffmpeg(inputs + video + [
            "-map", "1:a", "-c:a", "aac", plan.systemAudio.path,
            "-map", "2:a", "-c:a", "aac", plan.microphone.path,
        ]) else {
            try? FileManager.default.removeItem(at: root)
            return nil
        }
        try RecordingInfo(title: "Design review - Acme - 2 new items - Slack", bundleID: "com.tinyspeck.slackmacgap",
                          width: 64, height: 48, fps: 30).write(to: plan.directory)
        return (plan, root)
    }

    private func capture(_ plan: OutputPlan) -> CapturedRecording {
        CapturedRecording(summary: RecordingSummary(
            plan: plan, screenFrames: Self.frames, systemAudioSamples: 100, microphoneSamples: 100,
            droppedSamples: 0, systemAudioPeak: -12, microphonePeak: -12, endedEarly: nil))
    }

    private func merge(_ plan: OutputPlan) async throws -> MuxOutcome {
        let outcome = await capture(plan).merged(enabled: true)
        guard case .merged(let file) = outcome.merge else {
            throw MuxError.unverified("merge did not succeed: \(outcome.merge)")
        }
        return file
    }

    private func leftovers(in plan: OutputPlan) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: plan.directory.path).filter { $0.hasPrefix(".merge-") }
    }

    @Test("the named file replaces screen.mov with every frame, and a second merge keeps them")
    func replacesAndRemerges() async throws {
        let (plan, root) = try #require(try recording())
        defer { try? FileManager.default.removeItem(at: root) }
        let expected = "Design review - Acme – Slack – 2026-11-03 10.08.mp4"

        let first = try await merge(plan)

        #expect(first.output.lastPathComponent == expected)
        #expect(first.replaced.map(\.lastPathComponent) == ["screen.mov"])
        #expect(!FileManager.default.fileExists(atPath: plan.screen.path))
        #expect(RecordingInfo.read(plan.directory)?.mergedFile == expected)
        #expect(RecordingMedia.playable(in: plan.directory) == first.output)
        #expect(RecordingMedia.video(in: plan.directory) == first.output)
        let facts = try await MediaFacts.read(first.output)
        #expect(facts.video.count == 1 && facts.video.first?.frames == Self.frames)
        #expect(facts.audio.count == 1 && abs((facts.audio.first ?? 0) - 3) < 0.25)
        let audio = plan.directory.appendingPathComponent("Design review - Acme – Slack – 2026-11-03 10.08.m4a")
        #expect(first.mixedAudio == .written(audio))
        #expect(RecordingMedia.mixedAudio(in: plan.directory) == audio)
        try await expectSameAudio(audio, duration: try #require(facts.audio.first))

        /// Again, with only the merged file to take the picture from — a retried job, or a
        /// new mix decision.
        let second = try await merge(plan)

        #expect(second.output == first.output)
        #expect(second.replaced.isEmpty)
        let again = try await MediaFacts.read(second.output)
        #expect(again.video.count == 1 && again.video.first?.frames == Self.frames)
        #expect(again.audio.count == 1)
        #expect(second.mixedAudio == .written(audio))
        try await expectSameAudio(audio, duration: try #require(again.audio.first))
        #expect(try leftovers(in: plan).isEmpty)
        #expect(RecordingLibrary.entry(at: plan.directory).tracks == 3)
    }

    /// One audio stream, no picture, and the same length as the merged file's audio.
    private func expectSameAudio(_ audio: URL, duration: TimeInterval) async throws {
        let alone = try await MediaFacts.read(audio)
        #expect(alone.video.isEmpty && alone.audio.count == 1)
        #expect(abs((alone.audio.first ?? 0) - duration) < 0.03)
    }

    @Test("mixed audio that cannot be kept leaves the merged file as it is, and no earlier mix beside it")
    func mixedAudioFailure() async throws {
        let (plan, root) = try #require(try recording())
        defer { try? FileManager.default.removeItem(at: root) }
        let merged = try await merge(plan).output
        let before = try Data(contentsOf: merged)
        try #require(RecordingMedia.mixedAudio(in: plan.directory) != nil)

        /// Checked against a length the merge does not have, the copy is refused.
        let outcome = await MixedAudioFile.write(beside: merged, audio: 30, superseded: [], using: try #require(Muxer.ffmpegPath()))

        guard case .failed(let reason) = outcome else { Issue.record("expected a refused copy, got \(String(describing: outcome))"); return }
        #expect(reason.contains("30.00"))
        #expect(RecordingMedia.mixedAudio(in: plan.directory) == nil)
        #expect(try Data(contentsOf: merged) == before)
        #expect(RecordingMedia.playable(in: plan.directory) == merged)
        #expect(try leftovers(in: plan).isEmpty)
    }

    @Test("an audio-only merge is the one .m4a, with no second file beside it")
    func audioOnlyHasNoSecondFile() async throws {
        let (plan, root) = try #require(try recording())
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.removeItem(at: plan.screen)
        try RecordingInfo(title: "Weekly sync", bundleID: nil, width: 0, height: 0, fps: 0, audioOnly: true).write(to: plan.directory)

        let file = try await merge(plan)

        #expect(file.mixedAudio == nil)
        #expect(RecordingMedia.mixedAudio(in: plan.directory) == nil)
        let top = try FileManager.default.contentsOfDirectory(atPath: plan.directory.path).filter { $0.hasSuffix(".m4a") }
        #expect(top == [file.output.lastPathComponent])
    }

    @Test("a merge that fails leaves screen.mov and recording.json as they were")
    func failureKeepsScreen() async throws {
        let (plan, root) = try #require(try recording())
        defer { try? FileManager.default.removeItem(at: root) }
        /// A microphone track that is not audio: ffmpeg refuses it after reading the picture.
        try Data("not audio".utf8).write(to: plan.microphone)
        let before = try Data(contentsOf: plan.layout.recordingInfo)

        let outcome = await capture(plan).merged(enabled: true)

        if case .failed = outcome.merge {} else { Issue.record("expected a failed merge, got \(outcome.merge)") }
        #expect(FileManager.default.fileExists(atPath: plan.screen.path))
        #expect(try Data(contentsOf: plan.layout.recordingInfo) == before)
        #expect(RecordingMedia.playable(in: plan.directory) == plan.screen)
        #expect(try leftovers(in: plan).isEmpty)
    }

    @Test("an older folder's call.mp4 and screen.mov are both replaced by the named file once it is verified")
    func olderFolder() async throws {
        let (plan, root) = try #require(try recording())
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = plan.directory.appendingPathComponent("call.mp4")
        try #require(try ffmpeg(["-i", plan.screen.path, "-i", plan.systemAudio.path, "-map", "0:v", "-map", "1:a",
                                 "-c", "copy", legacy.path]))
        let legacyAudio = plan.directory.appendingPathComponent("call.m4a")
        try Data("earlier mix".utf8).write(to: legacyAudio)

        let file = try await merge(plan)

        #expect(file.output.lastPathComponent.hasSuffix("2026-11-03 10.08.mp4"))
        #expect(Set(file.replaced.map(\.lastPathComponent)) == ["screen.mov", "call.mp4"])
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(!FileManager.default.fileExists(atPath: legacyAudio.path))
        #expect(file.mixedAudio == .written(file.output.deletingPathExtension().appendingPathExtension("m4a")))
        #expect(try await MediaFacts.read(file.output).video.first?.frames == Self.frames)
    }

    @Test("copied HEVC keeps its hvc1 tag, so the master stays playable in AVFoundation")
    func hevc() async throws {
        guard let (plan, root) = try recording(video: ["-c:v", "hevc_videotoolbox", "-tag:v", "hvc1"]) else {
            return /// No VideoToolbox HEVC encoder here; the arguments test covers the flag.
        }
        defer { try? FileManager.default.removeItem(at: root) }
        let reference = try #require(try await MediaFacts.read(plan.screen).video.first)
        try #require(reference.frames == Self.frames)

        let file = try await merge(plan)

        let video = try #require(try await MediaFacts.read(file.output).video.first)
        #expect(MergeVerification.fourCC(video.codec) == "hvc1")
        #expect(video.frames == Self.frames)
    }
}
