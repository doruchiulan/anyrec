import AppKit
import Sparkle
import Testing
@testable import AnyRecBar

@MainActor
struct UpdateWaitingTests {
    @Test("The installer acknowledges the click while transcription is running, and Stop Processing lets it install")
    func confirmsDeferredInstall() async throws {
        NSApplication.shared.finishLaunching()
        let work = AsyncStream<Void>.makeStream()
        defer { work.continuation.finish() }
        let jobs = RecordingJobs { _, _ in
            for await _ in work.stream {}
            return RecordingJobs.Result(transcript: nil)
        }
        let controller = RecordingController(processing: jobs, completedSetup: true)
        jobs.onCompletion = nil
        let updates = Updates(recording: controller)
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: updates)
        defer { driver.dismissUpdateInstallation() }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        jobs.enqueue(.init(transcribing: folder, engine: .whisper))
        var installCount = 0
        let priorWindows = Set(NSApp.windows.map(ObjectIdentifier.init))
        let approval = Task { await driver.showReadyToInstallAndRelaunch() }
        let ready = try await eventually {
            NSApp.windows.first { $0.isVisible && !priorWindows.contains(ObjectIdentifier($0)) }
        }
        let install = try #require(ready.defaultButtonCell?.controlView as? NSButton)
        let action = try #require(install.action)
        #expect(NSApp.sendAction(action, to: install.target, from: install))
        #expect(await approval.value == .install)
        #expect(updates.postponeRelaunch(using: driver) { installCount += 1 })

        #expect(!ready.isVisible)
        let status = try #require(NSApp.windows.first { $0.identifier == UpdateStatusWindow.identifier })
        let labels = try #require(status.contentView?.subviews.first as? NSStackView)
        let heading = try #require(labels.arrangedSubviews.first as? NSTextField)
        #expect(status.isVisible && heading.stringValue == "Update queued")
        status.close()
        updates.checkForUpdates()
        #expect(status.isVisible)
        #expect(installCount == 0)
        let stop = try #require(labels.arrangedSubviews.last?.subviews.compactMap { $0 as? NSButton }.first)
        #expect(!labels.arrangedSubviews.last!.isHidden && stop.title == "Stop Processing")
        #expect(NSApp.sendAction(try #require(stop.action), to: stop.target, from: stop))
        await jobs.waitUntilIdle()
        _ = try await eventually { installCount == 0 ? nil : installCount }
        #expect(installCount == 1)
        #expect(heading.stringValue == "Installing update…")
        driver.dismissUpdateInstallation()
        #expect(!status.isVisible)
    }

    private func eventually<Value>(_ value: () -> Value?) async throws -> Value {
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            if let result = value() { return result }
            await Task.yield()
        }
        return try #require(value())
    }
}
