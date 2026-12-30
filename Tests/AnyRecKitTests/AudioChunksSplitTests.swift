import Foundation
import Testing

@testable import AnyRecKit

@Suite("Cutting speech out for upload", .enabled(if: Muxer.ffmpegPath() != nil))
struct AudioChunksSplitTests {
    /// A tone that keeps rising, so no two moments of it sound the same.
    private static let sweep = "aevalsrc='0.3*sin(2*PI*(200+10*t)*t)':s=48000:d="

    private static func scratch() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-chunks-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func ffmpeg(_ arguments: [String]) throws {
        let result = try Shell.run(try #require(Muxer.ffmpegPath()), ["-nostdin", "-y", "-v", "error"] + arguments)
        try #require(result.succeeded, "\(result.combined)")
    }

    private static func track(_ name: String, seconds: Int, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        let format = url.pathExtension == "wav" ? ["-ar", "16000", "-ac", "1"] : ["-c:a", "aac"]
        try ffmpeg(["-f", "lavfi", "-i", sweep + String(seconds)] + format + [url.path])
        return url
    }

    @Test("Every piece is the audio that decoding the whole track to its mark gives",
          arguments: ["mix.wav", "microphone.m4a"])
    func exactPieces(name: String) async throws {
        let directory = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let track = try Self.track(name, seconds: 60, in: directory)
        let speech = (0..<18).map { index -> Range<TimeInterval> in
            let start = Double(index) * 3.02 + Double(index) / 7
            return start..<start + 0.62 + Double(index) / 9
        } + [58.9..<60, 59.98..<60.02]

        let chunks = try await AudioChunks.split(track, speech: speech, into: directory)

        #expect(chunks.map(\.start) == speech.map(\.lowerBound))
        #expect(chunks.map(\.url.lastPathComponent) == speech.indices.map(AudioChunks.name))
        for (chunk, part) in zip(chunks, speech) {
            let whole = directory.appendingPathComponent("expected.mp3")
            try Self.ffmpeg([
                "-i", track.path, "-ss", String(part.lowerBound), "-t", String(part.upperBound - part.lowerBound),
                "-ar", "16000", "-ac", "1", "-c:a", "libmp3lame", "-b:a", "32k", whole.path,
            ])
            #expect(try Data(contentsOf: chunk.url) == Data(contentsOf: whole), "\(part)")
        }
    }

    @Test("A call with hundreds of stretches of speech is cut instead of crashing the app")
    func manyPieces() async {
        await #expect(processExitsWith: .success) {
            let directory = try Self.scratch()
            defer { try? FileManager.default.removeItem(at: directory) }
            let track = try Self.track("mix.wav", seconds: 33, in: directory)
            let speech = (0..<320).map { Double($0) / 10..<Double($0) / 10 + 0.06 }
            let chunks = try await AudioChunks.split(track, speech: speech, into: directory)
            try #require(chunks.count == speech.count)
            for chunk in chunks { try #require(try Data(contentsOf: chunk.url).count > 200) }
        }
    }

    @Test("A cancelled call is not cut to the end")
    func cancelled() async throws {
        let directory = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let track = try Self.track("mix.wav", seconds: 30, in: directory)
        let split = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await AudioChunks.split(track, speech: (0..<40).map { Double($0) / 2..<Double($0) / 2 + 0.3 }, into: directory)
        }
        await #expect(throws: CancellationError.self) { try await split.value }
        let last = directory.appendingPathComponent(AudioChunks.name(39))
        #expect(!FileManager.default.fileExists(atPath: last.path))
    }

    @Test("Silence gives nothing to upload")
    func noSpeech() async throws {
        #expect(try await AudioChunks.split(URL(fileURLWithPath: "/nonexistent.wav"), speech: [], into: URL(fileURLWithPath: "/")).isEmpty)
    }
}
