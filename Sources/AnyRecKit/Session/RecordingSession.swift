import Foundation

public enum SessionError: Error, LocalizedError, CustomStringConvertible {
    case nothingToRecord
    case noTracks

    public var description: String {
        switch self {
        case .nothingToRecord: "Nothing was picked to record."
        case .noTracks: "Video and both audio tracks are off, so there is nothing to record."
        }
    }

    public var errorDescription: String? { description }
}

/// How the merge into the named, playable file went, when it was asked for at all.
public enum MergeOutcome: Sendable {
    case merged(MuxOutcome)
    case notRequested
    case ffmpegMissing
    /// The tracks, `screen.mov` included, are untouched; only the merge failed.
    case failed(String)
}

public struct RecordingOutcome: Sendable {
    public let summary: RecordingSummary
    public let merge: MergeOutcome
    /// When the call could hear the microphone. Nil when no call app was seen.
    public let microphoneLive: MicrophoneLive?

    public init(
        summary: RecordingSummary, merge: MergeOutcome, microphoneLive: MicrophoneLive? = nil
    ) {
        self.summary = summary
        self.merge = merge
        self.microphoneLive = microphoneLive
    }
}

/// One recording, start to finish: the stream, the folder it writes into, the merge
/// that follows and the transcript after that. Every interface drives this same
/// object, so what a recording *does* cannot drift between them.
public final class RecordingSession {
    public let configuration: RecordingConfiguration
    public let target: ResolvedTarget
    public let plan: OutputPlan

    /// Stamped when the stream is running, not when the object is made, so the clock
    /// counts recorded time rather than the wait for ScreenCaptureKit.
    public private(set) var startedAt = Date()
    private var stoppedAt: Date?

    private let recorder: Recorder
    /// Whether the call app is holding the microphone, for as long as the stream runs.
    /// The window's own app is watched alongside the known ones, so a call in
    /// something unlisted still gets its mute read.
    private let microphone: MicrophoneLive.Monitor
    private let participants: ParticipantMonitor

    public var levels: LevelMonitor { recorder.levels }
    /// Whether the call can hear the microphone right now, from the mute monitor; nil until
    /// a call app has done any audio. What the menu bar's "Muted in Teams" note reads.
    public var callHearsMicrophone: Bool? { microphone.hearsMicrophone }
    public var captureEnded: Bool { recorder.captureEnded }

    public var elapsed: TimeInterval { (stoppedAt ?? Date()).timeIntervalSince(startedAt) }

    public var remaining: TimeInterval? {
        configuration.stopAfter.map { max(0, $0 - elapsed) }
    }

    /// Whether a configured `stopAfter` has passed. Enforced by whoever is driving the
    /// session, since only it knows when it next looks — but the arithmetic lives here,
    /// so a second interface cannot round it differently.
    public var reachedDeadline: Bool {
        guard let limit = configuration.stopAfter else { return false }
        return elapsed >= limit
    }

    /// What is happening during `stop`, for anything drawing a status line.
    public enum Stage: Sendable {
        case finishing
        case merging
    }

    private init(
        configuration: RecordingConfiguration, target: ResolvedTarget, plan: OutputPlan,
        recorder: Recorder
    ) {
        self.configuration = configuration
        self.target = target
        self.plan = plan
        self.recorder = recorder
        microphone = MicrophoneLive.Monitor(
            watching: CallApps.watchList(including: target.bundleID))
        let isDisplay: Bool
        if case .display? = configuration.capture?.target { isDisplay = true } else { isDisplay = false }
        let window = isDisplay ? nil : target.filter.includedWindows.first
        let selection = window.flatMap { window -> ParticipantAccessibility.Selection? in
            guard let owner = window.owningApplication else { return nil }
            return .init(processID: owner.processID, windowID: window.windowID, bundleID: owner.bundleIdentifier)
        }
        participants = ParticipantMonitor(selection: selection, allowDiscovery: isDisplay,
                                          clock: { [weak recorder] in recorder?.timelineTime })
    }

    public static func start(
        _ configuration: RecordingConfiguration
    ) async throws -> RecordingSession {
        guard let capture = configuration.capture else { throw SessionError.nothingToRecord }
        guard configuration.recordsAnything else { throw SessionError.noTracks }

        let target = try await TargetResolver.resolve(capture.target, ownerPID: capture.ownerPID)
        let started = Date()
        let info = RecordingInfo(
            title: target.describing, bundleID: target.bundleID, width: target.width,
            height: target.height, fps: configuration.fps, audioOnly: !configuration.video,
            id: OutputPlan.folderName(for: started), startedAt: started)
        let plan = try OutputPlan.create(
            in: configuration.outputDirectory, at: started,
            title: info.title, app: RecordingMedia.appName(for: info))
        let session = RecordingSession(
            configuration: configuration, target: target, plan: plan,
            recorder: Recorder(options: configuration.options, target: target, plan: plan)
        )
        try? info.write(to: plan.directory)
        try await session.recorder.start()
        session.startedAt = Date()
        session.microphone.start()
        session.participants.start()
        return session
    }

    public func progress() -> RecordingProgress { recorder.progress() }

    /// Stops the stream, finalises the three tracks, and merges them when asked to.
    ///
    /// Transcription is deliberately not part of this. It runs over files that are
    /// already closed, and an interface may need to do something in between — the TUI
    /// hands the terminal back first, so the pass reports in a normal terminal rather
    /// than into a raw-mode screen.
    public func stop(progress: (Stage) -> Void = { _ in }) async throws -> RecordingOutcome {
        progress(.finishing)
        let captured = try await finishCapture()
        if configuration.mux { progress(.merging) }
        return await captured.merged(enabled: configuration.mux)
    }

    public func finishCapture() async throws -> CapturedRecording {
        stoppedAt = Date()
        let live = microphone.stop()
        let summary = try await Self.finish(plan, live: live, evidence: participants.stop()) {
            try await recorder.stop()
        }
        return CapturedRecording(summary: summary, microphoneLive: live)
    }

    /// The mute and participant evidence is written before the tracks are finalised: a
    /// stream that died throws from `stop`, and the tracks it kept still need it.
    static func finish(_ plan: OutputPlan, live: MicrophoneLive?, evidence: CallParticipants,
                       stop: () async throws -> RecordingSummary) async throws -> RecordingSummary {
        try? live?.write(to: plan.layout.writeURL("microphone-live.json"))
        if evidence.observations.contains(where: { !$0.participants.isEmpty }) {
            try? evidence.write(in: plan.directory)
        }
        let summary = try await stop()
        if var info = RecordingInfo.read(plan.directory), let timing = summary.timing {
            info.timing = timing
            try? info.write(to: plan.directory)
        }
        return summary
    }

    /// Nil when no transcript was asked for.
    public func transcript(
        progress: @escaping @Sendable (String) -> Void = { _ in }
    ) async -> TranscriptOutcome? {
        guard let engine = configuration.transcribe else { return nil }
        return await TranscriptPass.run(plan, engine: engine, options: configuration.transcription,
                                        summary: configuration.summary, progress: progress)
    }
}
