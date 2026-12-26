import AnyRecKit

extension RecordingJobs.Request {
    func respecting(engine current: TranscriptionEngine?, options settings: TranscriptionOptions) -> Self? {
        guard let engine else { return self }
        if capture != nil, current == nil { return mergeOnly }

        var effective = options ?? TranscriptionOptions()
        let enabled = settings.enabledEngines.contains(.openai)
        let comparing = effective.comparing && settings.comparing && settings.comparisonEngines.contains(.openai)
        if !enabled || !comparing {
            effective.comparisonEngines.remove(.openai)
        }
        var primary = engine
        if engine == .openai, !enabled || ((capture != nil || imported) && current != .openai) {
            primary = current.flatMap { $0 == .openai ? nil : $0 } ?? .auto
            effective.enabledEngines = settings.enabledEngines.subtracting([.openai])
            effective.comparisonEngines.remove(.openai)
        }
        if let capture {
            return Self(
                capture: capture, merge: merge, engine: primary, options: effective,
                summary: summary, translation: translation)
        }
        return Self(
            transcribing: directory, engine: primary, imported: imported, options: effective,
            summary: summary, translation: translation)
    }
}
