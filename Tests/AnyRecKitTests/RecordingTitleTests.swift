import Foundation
import Testing
@testable import AnyRecKit

@Suite("Recording titles")
struct RecordingTitleTests {
    @Test("Renaming keeps the captured title, media path, and meeting ID")
    func rename() throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let original = RecordingLibrary.entry(at: fixture.recording)
        let reader = try MeetingReader(root: fixture.library)
        #expect(original.title == "Incoming call")
        #expect(try reader.meeting(original.name).title == "Incoming call")

        try RecordingTitle.write("  Trip recap / Q&A  ", in: fixture.recording)
        let renamed = RecordingLibrary.entry(at: fixture.recording)
        #expect(renamed.title == "Trip recap / Q&A")
        #expect(renamed.info == original.info)
        #expect(renamed.directory == original.directory)
        #expect(renamed.media == original.media)
        #expect(try reader.meeting(original.name).title == renamed.title)
        #expect(try reader.search("Trip recap", scope: "title").items.map(\.meetingID) == [original.name])
    }

    @Test("Legacy folders are renameable and invalid input keeps the saved title")
    func legacy() throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let legacy = fixture.library.appendingPathComponent("rec-20261118-151212", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: false)
        try RecordingTitle.write("Archived notes", in: legacy)

        for invalid in ["  \n  ", "First\nSecond"] {
            #expect(throws: RecordingTitle.Failure.invalidTitle) { try RecordingTitle.write(invalid, in: legacy) }
        }
        #expect(RecordingLibrary.entry(at: legacy).title == "Archived notes")
        let missing = fixture.library.appendingPathComponent("rec-20261118-150000", isDirectory: true)
        #expect(throws: RecordingTitle.Failure.missingRecording) { try RecordingTitle.write("Missing", in: missing) }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }

    @Test("A title change reaches an existing shared meeting at the same path")
    func sync() async throws {
        let fixture = try Fixture()
        defer { fixture.clean() }
        let team = fixture.root.appendingPathComponent("Team", isDirectory: true)
        try FileManager.default.createDirectory(at: team, withIntermediateDirectories: false)
        let owner = MeetingSync(stateFile: fixture.root.appendingPathComponent("owner.json"))
        let reader = MeetingSync(stateFile: fixture.root.appendingPathComponent("reader.json"))
        try await reader.setLocation(team)
        try await owner.sync(fixture.recording, to: team)
        let first = try #require(try await reader.refresh().meetings.first)

        try RecordingTitle.write("Team planning", in: fixture.recording)
        #expect(try await owner.refresh().failures.isEmpty)
        let renamed = try #require(try await reader.refresh().meetings.first)
        #expect(renamed.meeting.title == "Team planning")
        #expect(renamed.id == first.id)
        #expect(renamed.directory == first.directory)
        #expect(renamed.meeting.mediaStamp == first.meeting.mediaStamp)
    }

    private struct Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-title-\(UUID())", isDirectory: true)
        var library: URL { root.appendingPathComponent("Recordings", isDirectory: true) }
        var recording: URL { library.appendingPathComponent("2026-11-18 15.12 Incoming call", isDirectory: true) }

        init() throws {
            try FileManager.default.createDirectory(at: recording, withIntermediateDirectories: true)
            try RecordingInfo(title: "Incoming call", bundleID: nil, width: 64, height: 64, fps: 24).write(to: recording)
            try Data("fixture".utf8).write(to: recording.appendingPathComponent("call.mp4"))
        }

        func clean() { try? FileManager.default.removeItem(at: root) }
    }
}
