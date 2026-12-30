import Foundation

/// Cuts a track into the pieces that get uploaded, one per stretch of speech.
///
/// Re-encoding to 16 kHz mono at 32 kbps costs nothing a speech model can hear and
/// buys about a hundred minutes per upload; cutting on silence keeps the long quiet
/// stretches — the ones an engine fills with invented sentences — off the wire
/// entirely, and each piece carries the offset that puts its timestamps back.
public enum AudioChunks {
    public struct Chunk: Sendable, Equatable {
        public let url: URL
        /// Where this piece begins in the original recording, so the timestamps
        /// coming back from the engine can be put back where they belong.
        public let start: TimeInterval
    }

    /// 14 MB at this bitrate, against a 25 MB ceiling.
    static let seconds: TimeInterval = 3_600

    /// ffmpeg hands every sample to every output, and `Process` crashes past 4,096 arguments.
    static let batch = 16

    public static func split(
        _ url: URL, speech regions: [Range<TimeInterval>], into directory: URL
    ) async throws -> [Chunk] {
        guard let ffmpeg = Muxer.ffmpegPath() else { throw TranscriptionError.ffmpegNotFound }
        let parts = capped(regions)
        let chunks = parts.enumerated().map { index, part in
            Chunk(url: directory.appendingPathComponent(name(index)), start: part.lowerBound)
        }
        for start in stride(from: 0, to: parts.count, by: batch) {
            let range = start..<min(start + batch, parts.count)
            let result = try await Shell.cancellableRun(
                ffmpeg, arguments(cutting: url, at: parts[range], into: chunks[range]))
            guard result.succeeded else {
                throw TranscriptionError.engineFailed(engine: "ffmpeg", log: result.combined)
            }
        }
        return chunks
    }

    /// `-ss` before an input seeks, so each region reads only its own audio, and in PCM it
    /// lands on the exact sample. In a compressed track it does not: there `-ss` goes on the
    /// output and ffmpeg decodes to the mark, which is what keeps every offset exact.
    private static func arguments(
        cutting url: URL, at parts: ArraySlice<Range<TimeInterval>>, into chunks: ArraySlice<Chunk>
    ) -> [String] {
        let cuts = parts.map { ["-ss", String($0.lowerBound), "-t", String($0.upperBound - $0.lowerBound)] }
        let outputs = chunks.map {
            ["-ar", "16000", "-ac", "1", "-c:a", "libmp3lame", "-b:a", "32k", $0.url.path]
        }
        let common = ["-nostdin", "-y", "-v", "error"]
        guard url.pathExtension.lowercased() == "wav" else {
            return common + ["-i", url.path] + zip(cuts, outputs).flatMap { $0 + $1 }
        }
        return common + cuts.flatMap { $0 + ["-i", url.path] }
            + outputs.enumerated().flatMap { ["-map", "\($0.offset):a"] + $0.element }
    }

    static func name(_ index: Int) -> String { String(format: "part-%03d.mp3", index) }

    /// A single region can outrun the upload limit on its own — a lecture, or a call
    /// nobody paused during — so anything past the cap is split again on time.
    static func capped(_ regions: [Range<TimeInterval>]) -> [Range<TimeInterval>] {
        regions.flatMap { region in
            stride(from: region.lowerBound, to: region.upperBound, by: seconds).map {
                $0..<min($0 + seconds, region.upperBound)
            }
        }
    }
}
