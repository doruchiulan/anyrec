import CoreAudio
import Foundation

/// A process Core Audio knows about, and whether it is running audio in or out.
public struct AudioProcess: Sendable, Equatable {
    public let bundleID: String
    public let runningInput: Bool
    public let runningOutput: Bool

    /// A browser's audio runs in a helper with the browser's id and a suffix, so an app
    /// also covers everything under it.
    public func belongs(to app: String) -> Bool {
        Self.bundleID(bundleID, belongsTo: app)
    }

    static func bundleID(_ id: String, belongsTo app: String) -> Bool {
        id == app || id.hasPrefix(app + ".")
    }
}

/// Who is doing audio right now, read from the HAL's process objects. This is the
/// list behind the orange dot: it needs no permission and hears nothing.
public enum AudioProcesses {
    /// The reads behind a snapshot, so tests can stand in for Core Audio.
    struct Reader {
        var objects: () -> [AudioObjectID]
        var bundleID: (AudioObjectID) -> String
        var number: (AudioObjectID, AudioObjectPropertySelector) -> UInt32?
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let hal = Reader(objects: objects, bundleID: bundleID, number: number)

    /// The processes of `apps`, helpers included. `inputOnly` is for a caller that asks just
    /// who holds the microphone: `runningOutput` is then not read and stays false.
    public static func snapshot(of apps: some Collection<String>, inputOnly: Bool = false) -> [AudioProcess] {
        snapshot(of: apps, inputOnly: inputOnly, reader: hal)
    }

    /// A running flag costs coreaudiod several times what a bundle id does, so only matching
    /// processes are asked. Ids are read every time: a kept one could name the wrong process.
    static func snapshot(
        of apps: some Collection<String>, inputOnly: Bool, reader: Reader
    ) -> [AudioProcess] {
        reader.objects().compactMap { object in
            let id = reader.bundleID(object)
            guard apps.contains(where: { AudioProcess.bundleID(id, belongsTo: $0) }),
                let input = reader.number(object, kAudioProcessPropertyIsRunningInput),
                let output = inputOnly ? 0 : reader.number(object, kAudioProcessPropertyIsRunningOutput)
            else { return nil }
            return AudioProcess(bundleID: id, runningInput: input != 0, runningOutput: output != 0)
        }
    }

    private static func objects() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr
        else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr
        else { return [] }
        return ids
    }

    private static func number(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector
    ) -> UInt32? {
        var address = address(selector)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var value: UInt32 = 0
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
        else { return nil }
        return value
    }

    /// Empty for a process without a bundle, such as a command-line tool.
    private static func bundleID(of object: AudioObjectID) -> String {
        var address = address(kAudioProcessPropertyBundleID)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var string: Unmanaged<CFString>? = nil
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &string) == noErr,
            let string
        else { return "" }
        return string.takeRetainedValue() as String
    }

    private static func address(
        _ selector: AudioObjectPropertySelector
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    }
}
