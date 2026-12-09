import Foundation
import Testing

@testable import AnyRecKit

/// `docs/mcp.md`: "Use a separate recordings folder to restrict which meetings the client
/// can read." A client given such a folder must never be served the whole library.
@Suite("MCP restricted folder")
struct MCPRestrictedRootTests {
    @Test("a restricted folder that is missing does not open the whole library")
    func missingRestrictedFolderStaysClosed() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-mcp-root-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        let library = base.appendingPathComponent("Recordings")
        let meeting = library.appendingPathComponent("rec-2026-01-05-093000")
        try FileManager.default.createDirectory(at: meeting, withIntermediateDirectories: true)
        try RecordingInfo(title: "Private planning", bundleID: "com.tinyspeck.slackmacgap",
                          width: 100, height: 100, fps: 30).write(to: meeting)
        /// The folder the client was restricted to: on a volume that is not mounted right now.
        let restricted = base.appendingPathComponent("Shared subset").path

        let served = MCPTools.root(requested: restricted, library: library.path)
        let visible = (try? MeetingReader(root: URL(fileURLWithPath: served)).list().items.map(\.id)) ?? []

        #expect(served != library.path)
        #expect(visible.isEmpty)
    }
}
