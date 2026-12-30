import AVFoundation
import Foundation
import Testing
@testable import AnyRecKit

@Suite("Team meeting sync")
struct MeetingSyncTests {
    struct Fixture {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
        let source: URL
        let folder: URL
        let other: URL
        let library: URL
        let owner: MeetingSync
        let reader: MeetingSync
        let media = Data("merged media".utf8)
        init() throws {
            source = root.appending(path: "OwnerLibrary/Call", directoryHint: .isDirectory)
            folder = root.appending(path: "Engineering", directoryHint: .isDirectory)
            other = root.appending(path: "Client", directoryHint: .isDirectory)
            library = root.appending(path: "ReaderLibrary", directoryHint: .isDirectory)
            owner = MeetingSync(stateFile: root.appending(path: "owner.json"))
            reader = MeetingSync(stateFile: root.appending(path: "reader.json"))
            for dir in [folder, other, source] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
            try media.write(to: source.appending(path: "call.mp4"))
            try RecordingInfo(title: "Weekly meeting", bundleID: nil, width: 12, height: 12, fps: 24).write(to: source)
            try Data("raw microphone".utf8).write(to: RecordingLayout(directory: source).writeURL("microphone.m4a"))
            try revise("Friday")
        }
        func revise(_ text: String) throws {
            let t = Transcript(utterances: [.init(start: 1, end: 2, text: text, speaker: .me)], language: "en", engine: "parakeet",
                               notes: ["Private diagnostic"])
            try TranscriptStore.publish(t, voices: nil, in: source)
            let url = try #require(TranscriptStore.activeTranscript(in: source))
            try TranscriptStore.publishSummary(Summary(overview: text, decisions: [], actions: [], provider: "Test"), for: url, names: [:])
        }
        func clean() { try? FileManager.default.removeItem(at: root) }
    }

    @Test("the first sync chooses the sync location; another folder for one recording, or a move, leaves it")
    func syncLocation() async throws {
        let f = try Fixture()
        defer { f.clean() }
        #expect(try await f.owner.snapshot().state.location == nil)
        try await f.owner.sync(f.source, to: f.folder)
        #expect(try await f.owner.snapshot().state.location == f.folder)
        try await f.owner.sync(f.source, to: f.other)
        #expect(try await f.owner.snapshot().state.location == f.folder)
        try await f.owner.setLocation(f.other)
        #expect(try await f.owner.snapshot().state.location == f.other)
        try await f.owner.disconnect()
        let after = try await f.owner.snapshot()
        #expect(after.state.location == nil && after.state.publications.count == 1)
    }

    @Test("an original deleted with its shared copies kept leaves them as they are, listed as shared")
    func forgetKeepsCopies() async throws {
        let f = try Fixture()
        defer { f.clean() }
        try await f.owner.sync(f.source, to: f.folder)
        try await f.owner.sync(f.source, to: f.other)
        let copies = try await f.owner.snapshot().state.copies(of: f.source)
        #expect(try await f.owner.snapshot().meetings.isEmpty)
        try FileManager.default.removeItem(at: f.source)
        try await f.owner.forget(f.source)
        let after = try await f.owner.refresh()
        #expect(after.state.publications.isEmpty && after.failures.isEmpty)
        #expect(copies.allSatisfy { FileManager.default.fileExists(atPath: $0.directory.appending(path: "Recording.mp4").path) })
        #expect(after.meetings.map(\.directory) == [copies[0].directory])
        #expect(after.meetings.first?.meeting.sharedBy == SharedMeeting.sharerName())
    }

    @Test func explicitSyncAndUpdates() async throws {
        let f = try Fixture()
        defer { f.clean() }
        try await f.reader.setLocation(f.folder)
        #expect(try await f.reader.refresh().meetings.isEmpty)
        try await f.owner.sync(f.source, to: f.folder)
        let first = try #require(try await f.reader.refresh().meetings.first)
        #expect(first.meeting.transcript?.utterances.first?.speaker == .named("Recorder"))
        #expect(first.meeting.transcript?.notes.isEmpty == true)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: first.directory.path)) ==
            ["Meeting.json", "Transcript.md", "Recording.mp4", "Summary.md", "Sources.json"])
        try f.revise("Monday")
        let restarted = MeetingSync(stateFile: f.root.appending(path: "owner.json"))
        #expect(try await restarted.refresh().failures.isEmpty)
        let view = try await f.reader.refresh()
        let updated = try #require(view.meetings.first)
        #expect(updated.id == first.id)
        #expect(updated.meeting.summary?.overview == "Monday")
        #expect(updated.meeting.transcript?.utterances.first?.text == "Monday")
        #expect(try Data(contentsOf: updated.directory.appending(path: "Recording.mp4")) == f.media)
    }

    @Test("a changed or deleted shared file is put back from the owner's recording, and nothing is rewritten when the copy is intact")
    func repairsTheSharedCopy() async throws {
        let f = try Fixture()
        defer { f.clean() }
        try await f.owner.sync(f.source, to: f.folder)
        var view = try await f.owner.refresh()
        let publication = try #require(view.state.publications.values.first?.first)
        let summary = publication.directory.appending(path: "Summary.md")
        let original = try Data(contentsOf: summary)
        #expect(publication.restored == nil)

        /// Intact: refreshing writes nothing.
        let written = try summary.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        view = try await f.owner.refresh()
        #expect(try summary.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == written)
        #expect(view.state.publications.values.first?.first?.restored == nil)

        /// Someone with edit access rewrites the summary: it is put back, and that is noted.
        try Data("Somebody else's summary".utf8).write(to: summary)
        view = try await f.owner.refresh()
        #expect(try Data(contentsOf: summary) == original)
        #expect(view.state.publications.values.first?.first?.restored != nil)

        /// The same length and modification date do not hide a change from the next pass.
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: summary.path)
        _ = try await f.owner.refresh()
        try overwrite(summary, Data(original.reversed()), date: date)
        _ = try await f.owner.refresh()
        #expect(try Data(contentsOf: summary) == original)

        /// The recording is deleted: it is copied back.
        let media = publication.directory.appending(path: "Recording.mp4")
        try FileManager.default.removeItem(at: media)
        _ = try await f.owner.refresh()
        #expect(try Data(contentsOf: media) == f.media)

        /// The owner's own recording was never touched.
        #expect(try Data(contentsOf: f.source.appending(path: "call.mp4")) == f.media)
    }

    private func overwrite(_ file: URL, _ data: Data, date: Date) throws {
        let handle = try FileHandle(forWritingTo: file)
        try handle.write(contentsOf: data)
        try handle.close()
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }

    struct Relaunch: CustomTestStringConvertible, Sendable {
        let testDescription: String
        var publishes = true
        var format = PublishBasis.format
        /// Given the shared copy and the state file, while the app is closed.
        var meanwhile: @Sendable (URL, URL) throws -> Void = { _, _ in }

        static func state(_ name: String, _ edit: @escaping @Sendable (inout [String: Any]) -> Void) -> Self {
            Self(testDescription: name) { _, file in
                var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
                try #require(json["bases"] != nil)
                edit(&json)
                try JSONSerialization.data(withJSONObject: json).write(to: file)
            }
        }
        static let all = [
            Self(testDescription: "nothing changed", publishes: false),
            Self(testDescription: "an update publishes differently", format: PublishBasis.format + 1),
            state("state file from an older version") { $0["bases"] = nil },
            state("unreadable basis") { $0["bases"] = 7 },
            state("another basis") { $0["bases"] = ($0["bases"] as? [String])?.map { UUID(uuidString: $0) == nil ? "0" : $0 } },
            Self(testDescription: "file deleted") { copy, _ in try FileManager.default.removeItem(at: copy.appending(path: "Transcript.md")) },
            Self(testDescription: "copy deleted") { copy, _ in try FileManager.default.removeItem(at: copy) },
            Self(testDescription: "preview replaced by one as long") { copy, _ in try Data("llits".utf8).write(to: copy.appending(path: "Preview.jpg")) },
            Self(testDescription: "file that cannot be read") { copy, _ in
                try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: copy.appending(path: "Transcript.md").path)
            },
            Self(testDescription: "conflict copy") { copy, _ in
                try FileManager.default.copyItem(at: copy.appending(path: "Meeting.json"), to: copy.appending(path: "Meeting 2.json"))
            },
            Self(testDescription: "track that is not shared") { copy, _ in
                try FileManager.default.createDirectory(at: copy.appending(path: "Tracks"), withIntermediateDirectories: true)
                try Data("room".utf8).write(to: copy.appending(path: "Tracks/Microphone.m4a"))
            },
        ]
    }

    @Test("the first pass after a launch publishes again unless the copy is as it was left", arguments: Relaunch.all)
    func relaunch(_ relaunch: Relaunch) async throws {
        let f = try Fixture()
        defer { f.clean() }
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        try Data("still".utf8).write(to: RecordingLayout(directory: f.source).writeURL(Thumbnail.fileName))
        let source = try #require(TranscriptStore.activeSummary(in: f.source))
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
        try await f.owner.sync(f.source, to: f.folder)
        let copy = try #require(try await f.owner.snapshot().state.copies(of: f.source).first?.directory)
        let before = try #require(FileManager.default.subpaths(atPath: copy.path)).filter { $0 != "Tracks" }.sorted()

        /// A change no stamp shows, so it reaches the copy only if the copy is published again.
        let text = try String(contentsOf: source, encoding: .utf8)
        try overwrite(source, Data(text.replacingOccurrences(of: "Friday", with: "Monday").utf8), date: date)
        let state = f.root.appending(path: "owner.json")
        try relaunch.meanwhile(copy, state)
        let restarted = MeetingSync(stateFile: state, format: relaunch.format)
        #expect(try await restarted.refresh().failures.isEmpty)

        #expect(try SharedMeeting.read(copy).summary?.overview == (relaunch.publishes ? "Monday" : "Friday"))
        #expect(try Data(contentsOf: copy.appending(path: "Preview.jpg")) == Data("still".utf8))
        #expect(try #require(FileManager.default.subpaths(atPath: copy.path)).filter { $0 != "Tracks" }.sorted() == before)
    }

    @Test("Try Again publishes a copy an earlier launch left whole")
    func syncAgainPublishes() async throws {
        let f = try Fixture()
        defer { f.clean() }
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        let source = try #require(TranscriptStore.activeSummary(in: f.source))
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
        try await f.owner.sync(f.source, to: f.folder)
        let text = try String(contentsOf: source, encoding: .utf8)
        try overwrite(source, Data(text.replacingOccurrences(of: "Friday", with: "Monday").utf8), date: date)
        let restarted = MeetingSync(stateFile: f.root.appending(path: "owner.json"))
        try await restarted.sync(f.source, to: f.folder)
        let copy = try #require(try await restarted.snapshot().state.copies(of: f.source).first)
        #expect(try SharedMeeting.read(copy.directory).summary?.overview == "Monday")
    }

    @Test("what a copy holds changes only together with PublishBasis.format, or copies already out keep the old contents")
    func publishedContents() async throws {
        let f = try Fixture()
        defer { f.clean() }
        try await f.owner.sync(f.source, to: f.folder)
        let copy = try #require(try await f.owner.snapshot().state.copies(of: f.source).first?.directory)
        let text = { (name: String) in try String(contentsOf: copy.appending(path: name), encoding: .utf8) }
        let json = { (value: Any) in
            String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), as: UTF8.self)
        }
        var manifest = try #require(JSONSerialization.jsonObject(with: Data(text("Meeting.json").utf8)) as? [String: Any])
        for own in ["id", "mediaStamp", "sharedBy", "started"] { manifest[own] = nil }
        manifest["files"] = (manifest["files"] as? [String: Any])?.keys.sorted()
        var sources = try #require(JSONSerialization.jsonObject(with: Data(text("Sources.json").utf8)) as? [[String: Any]])
        sources[0]["written"] = nil

        #expect(PublishBasis.format == 1)
        #expect(try text("Transcript.md") == "# Weekly meeting\n\n00:02 · English · transcribed by shared\n\n**[00:01] Recorder:** Friday\n")
        #expect(try text("Summary.md") == "Friday\n")
        #expect(try json(manifest) == #"{"audioOnly":false,"files":["Recording.mp4","Sources.json","Summary.md","Transcript.md"],"#
            + #""fps":24,"height":12,"silent":[],"sourceCount":1,"summary":{"actions":[],"decisions":[],"overview":"Friday","provider":"Test"},"#
            + #""title":"Weekly meeting","trackStamps":{},"transcript":{"engine":"shared","language":"en","notes":[],"#
            + #""utterances":[{"end":2,"speaker":{"named":{"_0":"Recorder"}},"start":1,"text":"Friday"}]},"width":12}"#)
        #expect(try json(sources) == #"[{"compared":false,"engine":"parakeet","transcript":{"engine":"parakeet","language":"en","notes":[],"#
            + #""utterances":[{"end":2,"speaker":{"me":{}},"start":1,"text":"Friday"}]}}]"#)
    }

    @Test("everything a copy is made from is in its basis, and the state file names nobody")
    func publishBasis() async throws {
        let f = try Fixture()
        defer { f.clean() }
        var library = VoiceLibrary()
        let digest = { (library: VoiceLibrary) in
            try PublishBasis.digest("same", of: f.source, surroundings: PublishBasis.surroundings(library, format: 1))
        }
        var seen: Set<String> = [try digest(library)]
        library = VoiceLibrary(people: [.init(name: "Mara Voss", prints: [])])
        #expect(seen.insert(try digest(library)).inserted)
        library = VoiceLibrary(people: [.init(name: "Mara Voss", prints: [], aliases: ["Mara V"])])
        #expect(seen.insert(try digest(library)).inserted)
        try Data("[]".utf8).write(to: RecordingLayout(directory: f.source).writeURL(CallParticipants.fileName))
        #expect(seen.insert(try digest(library)).inserted)
        try Data("{}".utf8).write(to: RecordingLayout(directory: f.source).writeURL("transcript-whisper-\(UUID().uuidString).json"))
        #expect(seen.insert(try digest(library)).inserted)

        try await f.owner.sync(f.source, to: f.folder)
        let state = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: f.root.appending(path: "owner.json"))) as? [String: Any])
        let bases = try #require(state["bases"] as? [String])
        #expect(bases.count == 2 && bases[1].wholeMatch(of: #/[0-9a-f]{64}/#) != nil)
    }

    @Test("a video's mixed audio is shared beside it, and withdrawn when the owner's is gone")
    func sharesMixedAudio() async throws {
        let f = try Fixture()
        defer { f.clean() }
        let mixed = Data("mixed audio".utf8)
        let audio = f.source.appending(path: "call.m4a")
        try mixed.write(to: audio)
        try await f.owner.sync(f.source, to: f.folder)
        try await f.reader.setLocation(f.folder)

        let item = try #require(try await f.reader.refresh().meetings.first)
        #expect(!item.meeting.audioOnly && item.meeting.mediaName == "Recording.mp4")
        #expect(item.meeting.files?["Recording.m4a"] == Int64(mixed.count))
        #expect(try Data(contentsOf: item.directory.appending(path: "Recording.m4a")) == mixed)
        #expect(try Data(contentsOf: item.directory.appending(path: "Recording.mp4")) == f.media)

        try FileManager.default.removeItem(at: audio)
        #expect(try await f.owner.refresh().failures.isEmpty)
        let after = try #require(try await f.reader.refresh().meetings.first)
        #expect(after.meeting.files?["Recording.m4a"] == nil)
        #expect(!FileManager.default.fileExists(atPath: after.directory.appending(path: "Recording.m4a").path))
        #expect(try Data(contentsOf: after.directory.appending(path: "Recording.mp4")) == f.media)
    }

    @Test("a folder is named by the cloud that keeps it")
    func cloudProvider() {
        let home = URL(fileURLWithPath: "/Users/someone")
        #expect(CloudFolder.provider(of: home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/AnyRec"), home: home) == "iCloud Drive")
        #expect(CloudFolder.provider(of: home.appending(path: "Library/CloudStorage/OneDrive-Blueprint/AnyRec Team"), home: home) == "OneDrive – Blueprint")
        #expect(CloudFolder.provider(of: home.appending(path: "Library/CloudStorage/OneDrive-Personal/x"), home: home) == "OneDrive")
        #expect(CloudFolder.provider(of: home.appending(path: "Library/CloudStorage/GoogleDrive-me@x.com/My Drive"), home: home) == "Google Drive")
        #expect(CloudFolder.provider(of: home.appending(path: "Library/CloudStorage/Dropbox/Team"), home: home) == "Dropbox")
        #expect(CloudFolder.provider(of: home.appending(path: "Documents/Team"), home: home) == nil)
    }

    @Test func copyMoveAndRemove() async throws {
        let f = try Fixture()
        defer { f.clean() }
        try await f.owner.sync(f.source, to: f.folder)
        try await f.reader.setLocation(f.folder)
        let item = try #require(try await f.reader.refresh().meetings.first)
        let copy = try item.meeting.makeCopy(from: item.directory, in: f.library)
        let original = try #require(RecordingTranscript.read(in: copy)?.named)
        var lines = original.utterances
        lines[0].text = "Only in my copy"
        lines[0].speaker = .named("Alice")
        try SharedCopy.edit(in: copy, original: original, lines: lines)
        #expect(RecordingTranscript.read(in: copy)?.named.utterances == lines)
        #expect(TranscriptStore.activeSummary(in: copy).flatMap(Summary.read)?.overview == "Friday")
        let fresh = try await SummaryPass.write(in: copy, request: .init(provider: .claude)) { _, input, _ in
            #expect(input.contains("Only in my copy"))
            return #"{"overview":"Revised summary"}"#
        }
        #expect(Summary.read(fresh)?.overview == "Revised summary")
        #expect(TranscriptionService.tracks(in: OutputPlan(directory: copy)).isEmpty)
        #expect(try await f.reader.refresh().meetings.first?.meeting.transcript?.utterances.first?.text == "Friday")
        /// Another folder is another copy, with its own id; the first stays until it is stopped there.
        try await f.owner.sync(f.source, to: f.other)
        #expect(try await f.owner.snapshot().state.copies(of: f.source).map(\.folder) == [f.folder, f.other])
        #expect(try await f.reader.refresh().meetings.map(\.directory) == [item.directory])
        try await f.owner.remove(f.source, from: f.folder)
        #expect(try await f.reader.refresh().meetings.isEmpty)
        #expect(try await f.owner.snapshot().state.copies(of: f.source).map(\.folder) == [f.other])
        try await f.reader.setLocation(f.other)
        let second = try #require(try await f.reader.refresh().meetings.first)
        #expect(second.meeting.id != item.meeting.id && second.meeting.title == item.meeting.title)
        try await f.owner.remove(f.source)
        let removed = try await f.reader.refresh()
        #expect(removed.meetings.isEmpty)
        #expect(RecordingTranscript.read(in: copy)?.named.utterances == lines)
        #expect(try Data(contentsOf: f.source.appending(path: "call.mp4")) == f.media)
    }

    @Test func offlineFolderAndSafeRemoval() async throws {
        let f = try Fixture()
        defer { f.clean() }
        try await f.owner.sync(f.source, to: f.folder)
        try await f.reader.setLocation(f.folder)
        let item = try #require(try await f.reader.refresh().meetings.first)
        let parked = f.root.appending(path: "unmounted")
        try FileManager.default.moveItem(at: f.folder, to: parked)
        #expect(try await f.reader.refresh().state.location == f.folder)
        try FileManager.default.moveItem(at: parked, to: f.folder)
        let extra = item.directory.appending(path: "Budget.xlsx")
        try Data([1]).write(to: extra)
        await #expect(throws: (any Error).self) { try await f.owner.remove(f.source) }
        #expect(try Data(contentsOf: extra) == Data([1]))
        try FileManager.default.removeItem(at: extra)
        #expect(try await f.owner.refresh().state.publications.isEmpty)
    }
    @Test func storageMoveAndPrivateReplacement() async throws {
        let f = try Fixture()
        defer { f.clean() }
        try await f.owner.sync(f.source, to: f.folder)
        let moved = f.library.appending(path: "Call", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: f.library, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: f.source, to: moved)
        try await f.owner.relocate(to: [moved])
        try await f.reader.setLocation(f.folder)
        #expect(try await f.owner.refresh().state.publications.count == 1)
        let remote = try #require(try await f.reader.refresh().meetings.first)
        try FileManager.default.removeItem(at: RecordingLayout(directory: moved).url("sync-id"))
        try Data("Private replacement".utf8).write(to: moved.appending(path: "call.mp4"))
        #expect(try await f.owner.refresh().failures.keys.contains(remote.directory))
        #expect(try Data(contentsOf: remote.directory.appending(path: remote.meeting.mediaName)) == f.media)
    }

    @Test(.enabled(if: Muxer.ffmpegPath() != nil))
    func audioOnlyPlayback() async throws {
        let f = try Fixture()
        defer { f.clean() }
        let media = f.source.appending(path: "Meeting.m4a")
        let ffmpeg = try #require(Muxer.ffmpegPath())
        let result = try Shell.run(ffmpeg, ["-v", "error", "-f", "lavfi", "-i", "sine=frequency=440:duration=2", "-c:a", "aac", media.path])
        try #require(result.succeeded)
        try RecordingInfo(title: "Audio", bundleID: nil, width: 0, height: 0, fps: 0,
                          audioOnly: true, mergedFile: media.lastPathComponent).write(to: f.source)
        try await f.owner.sync(f.source, to: f.folder)
        try await f.reader.setLocation(f.folder)
        let item = try #require(try await f.reader.refresh().meetings.first)
        let remote = try await item.meeting.playableFile(in: item.directory)
        let copy = try item.meeting.makeCopy(from: item.directory, in: f.library)
        let local = try #require(RecordingLibrary.entry(at: copy).media)
        for file in [remote, local] {
            let asset = AVURLAsset(url: file)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            #expect(tracks.count == 1)
            #expect(try await asset.load(.duration).seconds >= 1.9)
        }
    }

}
