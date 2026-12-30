import Foundation
import Testing
@testable import AnyRecKit

@Suite("Read-only meeting library")
struct MeetingReaderTests {
    @Test("Reads selected transcript, names, summary and participant evidence without exposing voiceprints")
    func selected() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let reader = try MeetingReader(root: fixture.root)
        let meeting = try reader.meeting(fixture.id)
        #expect(meeting.title == "Planning call")
        #expect(meeting.transcriptAvailable && meeting.summaryAvailable)
        let transcript = try reader.transcript(fixture.id)
        #expect(transcript.lines.map(\.text) == ["Ședință about shipping.", "Deploy on Friday."])
        #expect(transcript.lines.first?.speaker == "Speaker A")
        #expect(transcript.lines.first?.speakerName == "Alex")
        #expect(transcript.lines.last?.start == 10)
        let participants = try reader.participants(fixture.id)
        #expect(participants.observedInCall == ["Alex", "Silent guest"])
        #expect(participants.transcriptSpeakers.map(\.name) == ["Alex"])
        let encoded = String(decoding: try JSONEncoder().encode(participants), as: UTF8.self)
        #expect(!encoded.contains("\"print\"") && !encoded.contains("\"sample\""))
        let summary = try reader.summary(fixture.id).summary
        #expect(summary?.actions.first?.at == 10 && summary?.actions.first?.done == true)
        #expect(summary?.decisions == ["Ship Friday"])
    }

    @Test("Search finds current text and summary actions with timestamped excerpts and literal matching")
    func search() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let reader = try MeetingReader(root: fixture.root)
        #expect(try reader.search("sedinta", scope: "transcript").items.first?.start == 0)
        #expect(try reader.search("OBSOLETE").items.isEmpty)
        #expect(try reader.search("ship.*").items.isEmpty)
        #expect(try reader.search("Silent", scope: "participants").items.first?.field == "participants")
        #expect(try reader.search("release checklist", scope: "summary").items.count == 1)
        let first = try reader.search("Friday", limit: 1)
        #expect(first.items.count == 1 && first.nextOffset == 1)
        let second = try reader.search("Friday", offset: 1, limit: 1)
        #expect(second.items.first?.field == "transcript" && second.nextOffset == nil)
    }

    @Test("Listing and transcript pagination respect filters and return stable line indices")
    func pages() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let reader = try MeetingReader(root: fixture.root)
        #expect(try reader.list(filter: .init(query: "planning", participant: "SILENT")).items.count == 1)
        #expect(try reader.list(filter: .init(participant: "Unknown")).items.isEmpty)
        let date = try reader.meeting(fixture.id).startedAt
        #expect(try reader.list(filter: .init(after: date)).items.count == 1)
        #expect(try reader.list(filter: .init(before: date)).items.isEmpty)
        let first = try reader.transcript(fixture.id, limit: 1)
        #expect(first.nextOffset == 1 && first.lines.first?.index == 0)
        let second = try reader.transcript(fixture.id, offset: 1, limit: 1)
        #expect(second.nextOffset == nil && second.lines.first?.index == 1)
        #expect(try reader.transcript(fixture.id, start: 7, end: 12).lines.map(\.index) == [1])
        #expect(try reader.transcript(fixture.id, offset: Int.max).lines.isEmpty)
        #expect(throws: (any Error).self) { try reader.transcript(fixture.id, start: 12, end: 7) }
        #expect(throws: (any Error).self) { try reader.list(limit: 101) }
    }

    @Test("Regeneration immediately selects the new generation and does not resurrect an old summary")
    func regeneration() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let reader = try MeetingReader(root: fixture.root)
        let old = try reader.transcript(fixture.id)
        let revised = Transcript(utterances: [.init(start: 3, end: 5, text: "Monday instead", speaker: .me)],
                                 language: "en", engine: "whisper")
        try TranscriptStore.publish(revised, voices: nil, in: fixture.directory)
        let new = try reader.transcript(fixture.id)
        #expect(new.generation != old.generation)
        #expect(new.lines.first?.text == "Monday instead")
        #expect(try reader.summary(fixture.id).summary == nil)
        #expect(try reader.search("Friday").items.isEmpty)
        #expect(try reader.participants(fixture.id).transcriptSpeakers.first?.label == "Me")
    }

    @Test("All queries preserve every library file byte for byte")
    func noWrites() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.contents()
        let reader = try MeetingReader(root: fixture.root)
        _ = try reader.list()
        _ = try reader.search("Friday")
        _ = try reader.meeting(fixture.id)
        _ = try reader.transcript(fixture.id)
        _ = try reader.summary(fixture.id)
        _ = try reader.participants(fixture.id)
        #expect(try fixture.contents() == before)
    }

    @Test("Traversal, symlinked meetings and symlinked artifacts cannot escape the configured library")
    func confinement() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let reader = try MeetingReader(root: fixture.root)
        for id in ["../outside", "/tmp/rec-private", "rec-../..", "recording.json", "rec-missing"] {
            #expect(throws: (any Error).self) { try reader.meeting(id) }
        }
        let outside = fixture.root.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        try FileManager.default.createSymbolicLink(at: fixture.root.appendingPathComponent("rec-escape"), withDestinationURL: outside)
        #expect(try reader.list().items.count == 1)
        #expect(throws: (any Error).self) { try reader.meeting("rec-escape") }
        let file = try #require(TranscriptStore.activeTranscript(in: fixture.directory))
        let secret = outside.appendingPathComponent("secret.json")
        try FileManager.default.moveItem(at: file, to: secret)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: secret)
        #expect(throws: (any Error).self) { try reader.transcript(fixture.id) }
        #expect(try reader.meeting(fixture.id).warnings.contains("Blocked a file outside this meeting."))
    }

    @Test("Corrupt selection is reported and never falls back to stale artifacts")
    func corruptSelection() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try Data("bad JSON".utf8).write(to: RecordingLayout(directory: fixture.directory).writeURL(RecordingLayout.selectionName))
        let reader = try MeetingReader(root: fixture.root)
        let entry = try #require(reader.list().items.first)
        #expect(!entry.transcriptAvailable && !entry.warnings.isEmpty)
        #expect(try reader.summary(fixture.id).summary == nil)
        let search = try reader.search("OBSOLETE")
        #expect(search.items.isEmpty && !search.warnings.isEmpty)
    }

    @Test("Legacy recordings without a selection can return a Markdown summary and unnamed voices")
    func legacy() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let selected = RecordingLayout(directory: fixture.directory).selection
        try FileManager.default.removeItem(at: selected)
        try "Old summary".write(to: fixture.directory.appendingPathComponent("summary-apple.md"), atomically: true, encoding: .utf8)
        try "Other engine".write(to: fixture.directory.appendingPathComponent("summary-whisper.md"), atomically: true, encoding: .utf8)
        let reader = try MeetingReader(root: fixture.root)
        let transcript = try reader.transcript(fixture.id)
        #expect(transcript.engine == "apple")
        #expect(transcript.generation == "transcript-apple.json")
        #expect(try reader.summary(fixture.id).markdown == "Old summary")
        #expect(try reader.participants(fixture.id).transcriptSpeakers.first?.name == nil)
    }

    @Test("An unreadable legacy transcript warns once and keeps its generation and fallback summary")
    func corruptLegacyTranscript() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let layout = RecordingLayout(directory: fixture.directory)
        try FileManager.default.removeItem(at: layout.selection)
        try Data("bad JSON".utf8).write(to: layout.readURL("transcript-apple.json"))
        try Data("Fallback".utf8).write(to: layout.legacyURL("summary-whisper.md"))
        let reader = try MeetingReader(root: fixture.root)
        let summary = try reader.summary(fixture.id)
        #expect(summary.generation == "transcript-apple.json")
        #expect(summary.markdown == "Fallback")
        let warning = "Unreadable transcript-apple.json."
        #expect(summary.warnings == [warning])
    }

    @Test("A generation written before layers is read as it was")
    func legacyGeneration() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let directory = fixture.directory
        let name = "transcript-parakeet-\(UUID())"
        try TranscriptionService.write(Transcript(utterances: [.init(start: 0, end: 4, text: "Generation text", speaker: .voice("A"))],
                                                  language: "en", engine: "parakeet"), into: directory, named: name)
        try RecordingVoices(voices: [.init(letter: "A", print: [], sample: "", start: 0, end: 4, name: "Maria")])
            .write(to: directory.appendingPathComponent("voices-g.json"))
        try Data(#"{"transcript":"\#(name).json","voices":"voices-g.json"}"#.utf8)
            .write(to: RecordingLayout(directory: directory).writeURL(RecordingLayout.selectionName))
        let reader = try MeetingReader(root: fixture.root)
        let transcript = try reader.transcript(fixture.id)
        #expect(transcript.lines.map(\.text) == ["Generation text"])
        #expect(transcript.lines.first?.speakerName == "Maria")
        #expect(try reader.summary(fixture.id).summary == nil)
    }

    @Test("A flat folder and a migrated one read the same, side by side, and the old id still finds the renamed folder")
    func bothLayouts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-mcp-\(UUID())").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        func make(_ name: String, flat: Bool) throws -> URL {
            let directory = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let info = RecordingInfo(title: "Planning call - Slack", bundleID: "com.tinyspeck.slackmacgap", width: 1, height: 1, fps: 1,
                                     id: flat ? nil : "rec-2026-11-02-100000", startedAt: flat ? nil : Date(timeIntervalSince1970: 1_793_000_000))
            let transcript = Transcript(utterances: [.init(start: 0, end: 5, text: "Ship on Friday.", speaker: .me)], language: "en", engine: "apple")
            if flat {
                try JSONEncoder().encode(info).write(to: directory.appendingPathComponent("recording.json"))
                try JSONEncoder().encode(transcript).write(to: directory.appendingPathComponent("transcript-apple.json"))
            } else {
                try info.write(to: directory)
                try TranscriptStore.publish(transcript, voices: nil, in: directory)
            }
            return directory
        }
        _ = try make("rec-2026-11-01-120000", flat: true)
        _ = try make("2026-11-02 10.00 Planning call – Slack", flat: false)
        let flatBefore = try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted()
        let reader = try MeetingReader(root: root)

        let listed = try reader.list().items
        #expect(listed.count == 2)
        for item in listed {
            #expect(try reader.transcript(item.id).lines.map(\.text) == ["Ship on Friday."])
            #expect(try reader.meeting(item.id).title == "Planning call - Slack")
        }
        #expect(try reader.meeting("rec-2026-11-02-100000").id == "2026-11-02 10.00 Planning call – Slack")
        #expect(try reader.search("Friday").items.count == 2)
        #expect(throws: (any Error).self) { try reader.meeting("rec-2026-11-09-000000") }
        #expect(try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted() == flatBefore, "the reader moves and writes nothing")
    }

    @Test("Layers render for agents as for the app: wording applied, labels in the summary filled, staleness said")
    func layers() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let directory = fixture.directory
        let source = Transcript(utterances: [.init(start: 0, end: 4, text: "We ship on fry day", speaker: .voice("A")),
                                             .init(start: 4, end: 8, text: "Agreed", speaker: .voice("B"))],
                                language: "en", engine: "parakeet")
        let voices = RecordingVoices(voices: [.init(letter: "A", print: [], sample: "", start: 0, end: 4, name: "Alex"),
                                              .init(letter: "B", print: [], sample: "", start: 4, end: 8)])
        let candidates = TranscriptionCandidates(primary: .init(transcript: source, voices: voices), transcripts: [source], failures: [])
        var options = TranscriptionOptions()
        options.review = true
        _ = try await TranscriptPass.publish(candidates, in: directory, options: options, summary: SummaryRequest(provider: .claude),
                                             library: { VoiceLibrary() }, progress: { _ in }) { instructions, _, _ in
            if instructions.contains("summary") {
                return #"{"overview":"Speaker B agreed with Alex.","decisions":[],"actions":[{"task":"Ship","owner":"Speaker B"}]}"#
            }
            return #"{"changes":[{"id":0,"text":"We ship on Friday."}],"suggestions":[]}"#
        }
        let reader = try MeetingReader(root: fixture.root)
        #expect(try reader.transcript(fixture.id).lines.map(\.text) == ["We ship on Friday.", "Agreed"])
        #expect(try reader.summary(fixture.id).summary?.overview == "Speaker B agreed with Alex.")
        try VoiceNaming.apply(["B": "Maria"], in: directory, library: directory.appendingPathComponent("library"))
        let named = try reader.summary(fixture.id)
        #expect(named.summary?.overview == "Maria agreed with Alex." && named.summary?.actions.first?.owner == "Maria")
        #expect(named.stale == nil)
        #expect(try reader.transcript(fixture.id).lines.last?.speakerName == "Maria")
        try VoiceNaming.apply(["A": "Alexandra"], in: directory, library: directory.appendingPathComponent("library"))
        #expect(try reader.summary(fixture.id).stale == "nameChanged")
    }

    private struct Fixture {
        let root: URL
        let id = "rec-2026-11-01-120000"
        var directory: URL { root.appendingPathComponent(id) }

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-mcp-\(UUID())").resolvingSymlinksInPath()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try RecordingInfo(title: "Planning call", bundleID: "com.tinyspeck.slackmacgap", width: 100, height: 100, fps: 30).write(to: directory)
            let old = Transcript(utterances: [.init(start: 0, end: 5, text: "OBSOLETE")], language: "en", engine: "apple")
            try JSONEncoder().encode(old).write(to: directory.appendingPathComponent("transcript-apple.json"))
            let current = Transcript(utterances: [
                .init(start: 0, end: 5, text: "Ședință about shipping.", speaker: .voice("A")),
                .init(start: 10, end: 15, text: "Deploy on Friday.", speaker: .voice("A")),
            ], language: "en", engine: "reviewed")
            let voices = RecordingVoices(voices: [.init(letter: "A", print: [1, 0], sample: "Voice sample", start: 0, end: 5, name: "Alex")])
            let files = try TranscriptStore.publish(current, voices: voices, in: directory)
            let summary = TranscriptStore.summaryDestination(for: files[1])
            try Summary(overview: "Release planning", decisions: ["Ship Friday"],
                actions: [.init(task: "Prepare release checklist", owner: "Alex", at: 10, done: true)], provider: "test").write(to: summary)
            try TranscriptStore.selectSummary(summary, for: files[1])
            try CallParticipants(observations: [.init(at: 1, source: "slack", participants: ["Alex", "Silent guest"], speaking: ["Alex"])]).write(in: directory)
        }

        func remove() { try? FileManager.default.removeItem(at: root) }

        func contents() throws -> [String: Data] {
            let walker = try #require(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]))
            var found: [String: Data] = [:]
            for case let url as URL in walker where (try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                found[String(url.path.dropFirst(directory.path.count))] = try Data(contentsOf: url)
            }
            return found
        }
    }
}
