import CoreAudio
import Testing

@testable import AnyRecKit

@Suite("AudioProcesses")
struct AudioProcessesTests {
    /// Stands in for Core Audio: `flags` is nil for a process that quit after it was listed.
    private final class FakeHAL {
        struct Object {
            var id: AudioObjectID
            var bundleID: String
            var flags: (input: UInt32, output: UInt32)?
        }

        var objects: [Object]
        private(set) var asked: [AudioObjectID] = []

        init(_ objects: [Object]) { self.objects = objects }

        func snapshot(of apps: [String], inputOnly: Bool = false) -> [AudioProcess] {
            asked = []
            return AudioProcesses.snapshot(
                of: apps, inputOnly: inputOnly,
                reader: .init(
                    objects: { self.objects.map(\.id) },
                    bundleID: { id in self.objects.first { $0.id == id }?.bundleID ?? "" },
                    number: { id, selector in
                        self.asked.append(id)
                        let flags = self.objects.first { $0.id == id }?.flags
                        return selector == kAudioProcessPropertyIsRunningInput ? flags?.input : flags?.output
                    }))
        }
    }

    private let apps = ["com.example.call", "com.example.browser"]

    @Test("an app covers its helpers and nothing that only looks like it", arguments: [
        ("com.example.call", true),
        ("com.example.browser.helper", true),
        ("com.example.browser.helper.Renderer", true),
        ("com.example.browserx", false),
        ("com.example", false),
        ("org.com.example.call", false),
        ("", false),
    ])
    func covers(bundleID: String, included: Bool) {
        let hal = FakeHAL([.init(id: 7, bundleID: bundleID, flags: (1, 0))])
        let expected = AudioProcess(bundleID: bundleID, runningInput: true, runningOutput: false)

        #expect(hal.snapshot(of: apps) == (included ? [expected] : []))
    }

    @Test("only the apps' own processes are asked whether they run, and they keep Core Audio's order")
    func asksOnlyTheApps() {
        let hal = FakeHAL([
            .init(id: 1, bundleID: "com.example.music", flags: (0, 1)),
            .init(id: 2, bundleID: "com.example.browser.helper", flags: (1, 1)),
            .init(id: 3, bundleID: "", flags: (1, 0)),
            .init(id: 4, bundleID: "com.example.call", flags: nil),
            .init(id: 5, bundleID: "com.example.call.helper", flags: (0, 1)),
        ])

        #expect(hal.snapshot(of: apps) == [
            AudioProcess(bundleID: "com.example.browser.helper", runningInput: true, runningOutput: true),
            AudioProcess(bundleID: "com.example.call.helper", runningInput: false, runningOutput: true),
        ])
        #expect(Set(hal.asked) == [2, 4, 5])

        #expect(hal.snapshot(of: apps, inputOnly: true).map(\.runningInput) == [true, false])
        #expect(hal.asked == [2, 4, 5])
    }

    @Test("a call is seen when its object had no id, or another process's, at the last poll", arguments: [
        "", "com.example.music", "com.example.browser",
    ])
    func followsTheObject(before: String) {
        let hal = FakeHAL([.init(id: 9, bundleID: before, flags: (0, 0))])
        _ = hal.snapshot(of: apps)

        hal.objects[0] = .init(id: 9, bundleID: "com.example.call", flags: (1, 0))

        #expect(hal.snapshot(of: apps) == [
            AudioProcess(bundleID: "com.example.call", runningInput: true, runningOutput: false)
        ])
    }
}
