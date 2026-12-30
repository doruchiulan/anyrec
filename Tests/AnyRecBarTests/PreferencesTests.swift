import Foundation
import Testing
@testable import AnyRecBar
@testable import AnyRecKit

@Suite("Preferences", .serialized)
struct PreferencesTests {
    @Test("system default clears a pinned microphone or Off across launches")
    func defaultMicrophone() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "microphoneID")
        defer {
            if let saved { defaults.set(saved, forKey: "microphoneID") }
            else { defaults.removeObject(forKey: "microphoneID") }
        }
        let device = AudioInputDevice(id: "test-usb", name: "USB microphone", isDefault: false)
        let system = AudioInputDevice(id: "test-mac", name: "Built-in microphone", isDefault: true)
        Preferences.saveMicrophone(device)
        #expect(Preferences.microphone(among: [device, system]) == device)

        var current = RecordingConfiguration()
        current.microphone = device
        current.refreshMicrophone(from: [system])
        #expect(current.microphone == system)
        current.refreshMicrophone(from: [device, system])
        #expect(current.microphone == device)
        #expect(!current.followsDefaultMicrophone)

        Preferences.followDefaultMicrophone()
        #expect(defaults.object(forKey: "microphoneID") == nil)
        #expect(!Preferences.microphoneIsOff)
        var relaunched = RecordingConfiguration()
        relaunched.refreshMicrophone(from: [device, system])
        #expect(relaunched.microphone == system)
        #expect(relaunched.followsDefaultMicrophone)

        relaunched.refreshMicrophone(from: [])
        relaunched.refreshMicrophone(from: [device])
        #expect(relaunched.microphone == device)
        #expect(relaunched.followsDefaultMicrophone)

        Preferences.saveMicrophone(nil)
        relaunched.refreshMicrophone(from: [system])
        #expect(relaunched.microphone == nil)
        #expect(!relaunched.followsDefaultMicrophone)
        #expect(Preferences.microphoneIsOff)
        Preferences.followDefaultMicrophone()
        #expect(!Preferences.microphoneIsOff)
        #expect(defaults.object(forKey: "microphoneID") == nil)
    }

}
