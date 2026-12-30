import Foundation
import Testing
@testable import AnyRecKit

@Suite("Meetings in a date range")
struct MeetingDateRangeTests {
    @Test("A range includes its first instant and excludes its last, however a meeting's start is known")
    func boundaries() throws {
        let library = try Library()
        defer { library.remove() }
        try library.add("2026-11-06 10.00 Exact start – Slack", started: library.day(6, second: 30))
        try library.add("Renamed by hand", started: library.day(5))
        try library.add("2026-11-04 10.00 Damaged – Slack", corrupt: true)
        try library.add("rec-2026-11-03-100000", started: nil)
        try library.add("Renamed and damaged", corrupt: true, created: library.day(2))
        let starts = [("2026-11-06 10.00 Exact start – Slack", library.day(6, second: 30)), ("Renamed by hand", library.day(5)),
                      ("2026-11-04 10.00 Damaged – Slack", library.day(4)), ("rec-2026-11-03-100000", library.day(3)),
                      ("Renamed and damaged", library.day(2))]
        let reader = try MeetingReader(root: library.root)
        #expect(try reader.list().items.map(\.id) == starts.map(\.0))

        for (id, start) in starts {
            let only = MeetingFilter(after: start, before: start.addingTimeInterval(1))
            #expect(try reader.list(filter: only).items.map(\.id) == [id])
            #expect(try reader.search("shipping", filter: only).items.map(\.meetingID) == [id])
            #expect(try !reader.list(filter: .init(before: start)).items.contains { $0.id == id })
            #expect(try !reader.list(filter: .init(after: start.addingTimeInterval(1))).items.contains { $0.id == id })
        }
        #expect(try reader.list(filter: .init(after: library.day(7))).items.isEmpty)
    }

    @Test("Pages of a range skip nothing and end where the range ends")
    func pages() throws {
        let library = try Library()
        defer { library.remove() }
        for day in 1...6 { try library.add("Call \(day)", started: library.day(day)) }
        let reader = try MeetingReader(root: library.root)
        let range = MeetingFilter(after: library.day(2), before: library.day(5))
        let first = try reader.list(filter: range, limit: 2)
        #expect(first.items.map(\.id) == ["Call 4", "Call 3"] && first.nextOffset == 2)
        let last = try reader.list(filter: range, offset: 2, limit: 2)
        #expect(last.items.map(\.id) == ["Call 2"] && last.nextOffset == nil)
    }

    @Test("A search warns about unreadable files in its range and in meetings nobody can date, not about the rest")
    func warnings() throws {
        let library = try Library()
        defer { library.remove() }
        for day in [2, 5] {
            let directory = try library.add("Call \(day)", started: library.day(day))
            try Data("bad JSON".utf8).write(to: directory.appendingPathComponent("transcript-apple.json"))
        }
        try library.add("2026-11-01 10.00 Damaged – Slack", corrupt: true)
        try library.add("Renamed and damaged", corrupt: true, created: library.day(1))
        let reader = try MeetingReader(root: library.root)
        let page = try reader.search("shipping", filter: .init(after: library.day(4)))
        #expect(page.items.isEmpty)
        #expect(Set(page.warnings) == ["Call 5: Unreadable transcript-apple.json.", "Renamed and damaged: Unreadable recording.json."])
    }

    private struct Library {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-range-\(UUID())").resolvingSymlinksInPath()

        init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }

        func remove() { try? FileManager.default.removeItem(at: root) }

        func day(_ day: Int, second: Int = 0) -> Date {
            Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: day, hour: 10, second: second))!
        }

        @discardableResult
        func add(_ name: String, started: Date? = nil, corrupt: Bool = false, created: Date? = nil) throws -> URL {
            let directory = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try RecordingInfo(title: name, bundleID: "com.tinyspeck.slackmacgap", width: 1, height: 1, fps: 1, startedAt: started)
                .write(to: directory)
            if corrupt { try Data("bad JSON".utf8).write(to: RecordingLayout(directory: directory).recordingInfo) }
            let transcript = Transcript(utterances: [.init(start: 0, end: 5, text: "About shipping.")], language: "en", engine: "apple")
            try JSONEncoder().encode(transcript).write(to: directory.appendingPathComponent("transcript-apple.json"))
            if let created { try FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: directory.path) }
            return directory
        }
    }
}
