import CryptoKit
import Foundation

/// Fetching a file the tool needs but does not ship: whisper models, which are
/// hundreds of megabytes and have to arrive intact.
public enum AssetDownload {
    public struct Asset: Sendable, Equatable {
        public let name: String
        public let url: URL
        public let sha256: String
        public let bytes: Int64

        public init(name: String, url: URL, sha256: String, bytes: Int64) {
            self.name = name
            self.url = url
            self.sha256 = sha256
            self.bytes = bytes
        }
    }

    public enum Failure: Error, LocalizedError, CustomStringConvertible {
        case refused(name: String, status: Int)
        case corrupt(name: String)

        public var description: String {
            switch self {
            case .refused(let name, let status):
                "\(name) could not be downloaded — the server answered HTTP \(status)."
            case .corrupt(let name):
                "\(name) arrived damaged and was discarded. Try again."
            }
        }

        public var errorDescription: String? { description }
    }

    /// The file only appears at its final path once its checksum matches: a half-written
    /// model is worse than no model, because whisper picks the largest one it finds.
    /// `pauses` are the waits before each automatic retry of a dropped connection.
    public static func fetch(
        _ asset: Asset, into directory: URL,
        pauses: [Duration] = [.milliseconds(500), .seconds(1), .seconds(2), .seconds(4)],
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(asset.name)
        let arrived = try await ResumableDownload.file(for: asset, pauses: pauses, progress: progress)
        defer { try? FileManager.default.removeItem(at: arrived) }
        guard try digest(of: arrived) == asset.sha256.lowercased() else {
            throw Failure.corrupt(name: asset.name)
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: arrived, to: destination)
        /// A model is not a secret, and the file URLSession hands over is private to
        /// the process — left alone, a downloaded model differs from a fetched one.
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o644], ofItemAtPath: destination.path)
        return destination
    }

    public static func describe(_ bytes: Int64) -> String {
        let megabytes = Double(bytes) / 1_000_000
        return megabytes < 1
            ? "\(max(1, bytes / 1_000)) KB"
            : "\(Int(megabytes.rounded())) MB"
    }

    private static func digest(of url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }

        var hasher = SHA256()
        while let chunk = try file.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
