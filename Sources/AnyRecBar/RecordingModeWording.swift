extension Wording {
    static func recordingMode(video: Bool) -> String { video ? "Audio & Video" : "Audio Only" }

    static func otherWindow(video: Bool) -> String {
        "Other Window (\(recordingMode(video: video)))…"
    }

    static func recordCall(_ call: OngoingCall, video: Bool) -> String {
        "Record \(call.app.name) Call (\(recordingMode(video: video)))"
    }

    static func newRecording(video: Bool) -> String {
        "New Recording (\(recordingMode(video: video)))…"
    }

    static func recordHelp(video: Bool) -> String {
        video
            ? "Choose a window or display and record its sound and picture"
            : "Choose a window or display and record its sound, without the picture"
    }

    static let automaticRecordingModes: [(AutomaticRecordingMode, String)] = [
        (.window, recordingMode(video: true)),
        (.audioOnly, recordingMode(video: false)),
    ]
}
