import AVFoundation
import Darwin
import Foundation

public enum RecordingImport {
    public enum Failure: LocalizedError, Equatable {
        case unreadable, unsupported, incomplete

        public var errorDescription: String? {
            switch self {
            case .unreadable: "This file doesn't contain playable audio or video."
            case .unsupported: "This file couldn't be converted to M4A or MP4."
            case .incomplete: "The converted file is missing part of the original media."
            }
        }
    }

    public static func copy(_ source: URL, into root: URL, at date: Date = Date()) async throws -> LibraryEntry {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let file = source.resolvingSymlinksInPath()
        guard file.isFileURL, try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure.unreadable
        }
        let asset = localAsset(file)
        let original: Media
        do {
            original = try await inspect(asset)
        } catch is AVError {
            try Task.checkCancellation()
            throw Failure.unreadable
        }
        try Task.checkCancellation()

        let manager = FileManager.default
        let root = RecordingLayout(directory: root).directory
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        let stage = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: root, create: true)
        defer { try? manager.removeItem(at: stage) }

        let title = source.deletingPathExtension().lastPathComponent
        let audioOnly = original.video.isEmpty
        let name = RecordingMedia.fileName(title: title, app: nil, started: date, audioOnly: audioOnly)
        let output = stage.appendingPathComponent(name)
        try await write(asset, from: file, to: output, audioOnly: audioOnly)
        let saved = try await inspect(localAsset(output))
        guard saved.audio.count == original.audio.count, saved.video.count == original.video.count,
              abs(saved.duration - original.duration) <= MergeVerification.audioTolerance else {
            throw Failure.incomplete
        }
        let info = try await metadata(saved, title: title, name: name, date: date)
        try info.write(to: stage)
        try Task.checkCancellation()

        let folder = RecordingMedia.folderName(title: title, app: nil, started: date)
        let destination = try publish(stage, in: root, named: folder)
        return RecordingLibrary.entry(at: destination)
    }

    private struct Media {
        let duration: TimeInterval
        let audio: [AVAssetTrack]
        let video: [AVAssetTrack]
    }

    private static func localAsset(_ url: URL) -> AVURLAsset {
        AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
            AVURLAssetPreferPreciseDurationAndTimingKey: true,
        ])
    }

    private static func inspect(_ asset: AVURLAsset) async throws -> Media {
        let (playable, protected, duration) = try await asset.load(.isPlayable, .hasProtectedContent, .duration)
        guard playable, !protected, duration.seconds.isFinite, duration.seconds > 0 else {
            throw Failure.unreadable
        }
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        guard !audio.isEmpty || !video.isEmpty else { throw Failure.unreadable }
        return Media(duration: duration.seconds, audio: audio, video: video)
    }

    private static func write(_ asset: AVURLAsset, from source: URL, to output: URL, audioOnly: Bool) async throws {
        if source.pathExtension.lowercased() == output.pathExtension {
            try FileManager.default.copyItem(at: source, to: output)
            return
        }
        let type: AVFileType = audioOnly ? .m4a : .mp4
        let preset = audioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality
        if !audioOnly, let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough),
           session.supportedFileTypes.contains(type) {
            do {
                try await session.export(to: output, as: type)
                return
            } catch {
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: output.path) {
                    try FileManager.default.removeItem(at: output)
                }
            }
        }
        guard let session = AVAssetExportSession(asset: asset, presetName: preset),
              session.supportedFileTypes.contains(type) else { throw Failure.unsupported }
        try await session.export(to: output, as: type)
    }

    private static func metadata(_ media: Media, title: String, name: String, date: Date) async throws -> RecordingInfo {
        var width = 0, height = 0, fps = 0
        if let track = media.video.first {
            let (size, transform, rate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
            let bounds = CGRect(origin: .zero, size: size).applying(transform)
            width = Int(exactly: bounds.width.rounded()) ?? 0
            height = Int(exactly: bounds.height.rounded()) ?? 0
            fps = Int(exactly: rate.rounded()) ?? 0
        }
        return RecordingInfo(title: title, bundleID: nil, width: width, height: height, fps: fps,
                             audioOnly: media.video.isEmpty, mergedFile: name, startedAt: date,
                             imported: .init(hasAudio: !media.audio.isEmpty))
    }

    private static func publish(_ stage: URL, in root: URL, named name: String) throws -> URL {
        while true {
            try Task.checkCancellation()
            let folder = RecordingLayout.uniqueName(name, in: root)
            let destination = root.appendingPathComponent(folder, isDirectory: true)
            let result = stage.withUnsafeFileSystemRepresentation { source in
                destination.withUnsafeFileSystemRepresentation { target in
                    renamex_np(source, target, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
                }
            }
            if result == 0 { return destination }
            if result == EEXIST, FileManager.default.fileExists(atPath: destination.path) { continue }
            if result == ENOTSUP {
                // Use a unique destination on volumes without exclusive rename.
                let fallback = root.appendingPathComponent("\(name) (\(UUID()))", isDirectory: true)
                try FileManager.default.moveItem(at: stage, to: fallback)
                return fallback
            }
            throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EIO)
        }
    }
}
