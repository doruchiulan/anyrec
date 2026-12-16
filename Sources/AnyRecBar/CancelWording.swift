extension Wording {
    static func cancelProcessingHelp(_ item: RecordingJobs.Item?) -> String {
        guard let item else { return "Stop processing this recording." }
        if item.request.engine == nil || item.stage == .translating {
            return "Stop translating. The transcript stays as it is."
        }
        if item.request.capture != nil, item.stage.rawValue <= RecordingJobs.Stage.merging.rawValue {
            return "Stop transcribing. The recording is still merged into one file."
        }
        return "Stop transcribing. Anything already written stays."
    }
}
