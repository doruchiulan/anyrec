import AnyRecKit

enum MicrophoneChoice: Hashable {
    case systemDefault
    case off
    case device(AudioInputDevice)
}

extension RecordingController {
    var microphoneChoice: MicrophoneChoice {
        get {
            if configuration.followsDefaultMicrophone { return .systemDefault }
            if let device = configuration.microphone { return .device(device) }
            return Preferences.microphoneIsOff ? .off : .systemDefault
        }
        set {
            switch newValue {
            case .systemDefault:
                configuration.microphone = nil
                configuration.pinDefaultMicrophone(from: microphones)
                Preferences.followDefaultMicrophone()
            case .off:
                microphone = nil
            case .device(let device):
                microphone = device
            }
        }
    }
}

extension Wording {
    static func systemDefaultMicrophone(_ current: AudioInputDevice?) -> String {
        current.map { "System default (\($0.name))" } ?? "System default"
    }
}

extension RecordingConfiguration {
    mutating func refreshMicrophone(from microphones: [AudioInputDevice]) {
        microphone = Preferences.microphone(among: microphones)
        followsDefaultMicrophone = false
        if microphone == nil, !Preferences.microphoneIsOff {
            pinDefaultMicrophone(from: microphones)
        }
    }
}
