import AppKit
import ApplicationServices
import Foundation
import Testing
@testable import AnyRecKit

/// Issue #1: a stand-in call window, owned by the test process, carrying the labels the
/// Teams parser reads. It drives the real `ParticipantMonitor` and
/// `ParticipantAccessibility` with no call app. Needs the Accessibility grant on whatever
/// runs the tests; without it the suite is skipped.
@MainActor
final class StandInCallWindow {
    private final class Labelled: NSView {
        var label = ""
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .group }
        override func accessibilityLabel() -> String? { label }
    }

    private static var launched = false
    let window: NSWindow

    /// Lets the main run loop answer accessibility requests for `seconds`: the reader
    /// asks from another queue, and this process is also the app being asked.
    static func pump(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02),
                                           inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
    }

    /// `zoomButton`: AppKit's own zoom button answers a children request with
    /// `kAXErrorFailure` here, so it is hidden unless a test wants exactly that element.
    init(zoomButton: Bool = false) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        if !Self.launched {
            NSApp.finishLaunching()
            Self.launched = true
        }
        let frame = NSRect(x: 40, y: 40, width: 260, height: 120)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "AnyRec test window"
        window.standardWindowButton(.zoomButton)?.isHidden = !zoomButton
        let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
        let mute = NSButton(title: "Mute mic", target: nil, action: nil)
        mute.frame = NSRect(x: 8, y: 8, width: 100, height: 24)
        let stage = Labelled(frame: NSRect(x: 8, y: 40, width: 240, height: 70))
        stage.label = "Shared content view"
        let tile = Labelled(frame: NSRect(x: 4, y: 4, width: 100, height: 60))
        tile.label = "Test Person, Context menu is available"
        stage.addSubview(tile)
        content.addSubview(mute)
        content.addSubview(stage)
        window.contentView = content
        window.orderFrontRegardless()
    }

    var selection: ParticipantAccessibility.Selection {
        .init(processID: getpid(), windowID: CGWindowID(window.windowNumber), bundleID: "com.microsoft.teams2")
    }

    /// One read by the production reader, with a deadline generous enough that only the
    /// reader's own rules can refuse it.
    func snapshot(within seconds: TimeInterval = 30) -> ParticipantLabels.Snapshot? {
        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var done = false
            var value: ParticipantLabels.Snapshot?
        }
        let box = Box()
        let selection = selection
        DispatchQueue.global().async {
            let value = ParticipantAccessibility(selection: selection)?
                .snapshot(deadline: ProcessInfo.processInfo.systemUptime + seconds)
            box.lock.withLock { box.value = value; box.done = true }
        }
        while !box.lock.withLock({ box.done }) { Self.pump(0.05) }
        return box.lock.withLock { box.value }
    }

    func close() { window.close() }
}

@Suite("Issue #1: the participant monitor and a call window it cannot read",
       .enabled(if: AXIsProcessTrusted()), .serialized)
@MainActor
struct Issue1MonitorGapTests {
    private func monitor(_ call: StandInCallWindow) -> ParticipantMonitor {
        let started = ProcessInfo.processInfo.systemUptime
        return ParticipantMonitor(selection: call.selection, allowDiscovery: false,
                                  clock: { ProcessInfo.processInfo.systemUptime - started })
    }

    @Test("Harness check: the stand-in window is read like a call window while it is on screen")
    func readable() {
        let call = StandInCallWindow()
        defer { call.close() }
        StandInCallWindow.pump(0.5)
        let monitor = monitor(call)
        monitor.start()
        StandInCallWindow.pump(2.5)
        let evidence = monitor.stop()
        #expect(evidence.observations.count >= 2)
        #expect(evidence.observations.allSatisfy { $0.participants == ["Test Person"] })
        #expect(call.snapshot()?.hasCallControls == true)
    }

    @Test("One element that refuses its children does not blank the whole reading")
    func oneRefusingElement() {
        let call = StandInCallWindow(zoomButton: true)
        defer { call.close() }
        StandInCallWindow.pump(0.5)
        #expect(call.snapshot()?.participants == ["Test Person"])
    }
}
