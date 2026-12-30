import CryptoKit
import Darwin
import Foundation

/// What a shared copy was made from, kept as one digest in the state file so the next launch
/// knows a copy it need not make again. A digest, because the parts carry names and titles.
enum PublishBasis {
    /// Raise it with every change to what `MeetingPublication.publish` writes from the same
    /// recording, or copies already published keep the old contents.
    static let format = 1

    /// What every copy depends on besides its recording: whose Mac shares it, whether a
    /// microphone can be rendered, and the names that decide who was silent.
    static func surroundings(_ library: VoiceLibrary, format: Int) -> [String] {
        [String(format), SharedMeeting.sharerName() ?? "", String(Muxer.ffmpegPath() != nil)]
            + library.people.flatMap { [$0.isOwner ? "owner" : "person", $0.name, $0.displayName ?? ""] + $0.aliases }
    }

    /// `signature` with what it leaves out and `publish` reads: every transcript version, the
    /// selection, the call window's people, and the folder's name.
    static func digest(_ signature: String, of source: URL, surroundings: [String]) throws -> String {
        let layout = RecordingLayout(directory: source)
        let files = layout.files(in: .transcripts).sorted { $0.lastPathComponent < $1.lastPathComponent }
            + [layout.selection, layout.readURL(CallParticipants.fileName)]
        let stamps = files.map { $0.lastPathComponent + ((try? SharedMeeting.stamp($0)) ?? "") }
        let parts = try JSONEncoder().encode([surroundings, stamps, [source.lastPathComponent, signature]])
        return SHA256.hash(data: parts).map { String(format: "%02x", $0) }.joined()
    }
}

/// One file's facts, read without opening it. The change time moves with every write, even
/// one that puts the modification date back.
struct FileStamp: Equatable, Sendable {
    private let facts: [Int]

    init?(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        facts = [Int(info.st_size), Int(truncatingIfNeeded: info.st_ino), info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec,
                 info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec]
    }
}
