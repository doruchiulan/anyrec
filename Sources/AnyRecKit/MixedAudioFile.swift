import Foundation

/// A merged video's mixed audio as a file of its own beside it, `<merged name>.m4a`, to lay
/// under another picture in an editor. A stream copy of the verified merge's audio, so the
/// two hold the same samples; never a second run of the mix.
enum MixedAudioFile {
    /// Writes it under a hidden temporary name, checks it runs as long as `merged`'s audio,
    /// and moves it into place. Never throws: the merged file is the recording, and this is
    /// a copy of part of it. One that could not be made is removed rather than left holding
    /// an earlier mix. A file of this kind beside a merged file that `superseded` lists goes too.
    static func write(beside merged: URL, audio length: TimeInterval, superseded: [URL],
                      using ffmpeg: String) async -> MuxOutcome.MixedAudio? {
        guard let target = RecordingMedia.mixedAudio(beside: merged) else { return nil }
        let manager = FileManager.default
        for old in superseded.compactMap(RecordingMedia.mixedAudio(beside:)) where old.standardizedFileURL != target.standardizedFileURL {
            try? manager.removeItem(at: old)
        }
        do {
            try await make(target, from: merged, audio: length, using: ffmpeg)
            return .written(target)
        } catch {
            try? manager.removeItem(at: target)
            return .failed(error.localizedDescription)
        }
    }

    static func arguments(from merged: URL, writingTo output: URL) -> [String] {
        ["-nostdin", "-y", "-i", merged.path, "-map", "0:a:0", "-vn", "-c:a", "copy", output.path]
    }

    private static func make(_ target: URL, from merged: URL, audio length: TimeInterval, using ffmpeg: String) async throws {
        let manager = FileManager.default
        let temporary = target.deletingLastPathComponent().appendingPathComponent(".merge-\(UUID().uuidString).m4a")
        defer { try? manager.removeItem(at: temporary) }
        try Muxer.run(ffmpeg, arguments(from: merged, writingTo: temporary))
        let facts = try await Muxer.read(temporary)
        if let problem = MergeVerification.problem(with: facts, video: nil, audio: length) {
            throw MuxError.unverifiedAudio(problem)
        }
        if manager.fileExists(atPath: target.path) {
            _ = try manager.replaceItemAt(target, withItemAt: temporary)
        } else {
            try manager.moveItem(at: temporary, to: target)
        }
    }
}
