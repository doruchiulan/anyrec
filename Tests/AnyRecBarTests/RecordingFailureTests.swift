import AppKit
import Testing
@testable import AnyRecBar

@MainActor
struct RecordingFailureTests {
    @Test("A vanished call window raises an alert even with the recording panel closed")
    func vanishedWindow() throws {
        let controller = RecordingController(completedSetup: true)
        var presented: NSAlert?
        controller.showRecordingFailure = { presented = $0 }
        controller.recordCallWindow(nil)
        let alert = try #require(presented)
        #expect(alert.informativeText == controller.failure)
        #expect(alert.informativeText.contains("New Recording"))
        #expect(controller.canStart)
    }
}
