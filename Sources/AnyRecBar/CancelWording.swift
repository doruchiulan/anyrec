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

    static func processingHeading(summarizing: Bool, stage: RecordingJobs.Stage?) -> String {
        if summarizing { return "Writing summary…" }
        switch stage {
        case .queued: return "Waiting to process…"
        case .merging: return "Preparing recording…"
        case .transcribing: return "Transcribing…"
        case .translating: return "Translating transcript…"
        case .finished, nil: return "Processing…"
        }
    }

    static func quitHeading(canStop: Bool) -> String {
        canStop ? "AnyRec will quit when this finishes" : "Finishing before AnyRec quits"
    }

    static let quitStopNote = "Stop and Quit keeps every recording. You can transcribe or summarise them again later."
}
