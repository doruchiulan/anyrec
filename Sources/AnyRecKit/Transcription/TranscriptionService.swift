import Foundation

/// Picks an engine, runs it over the call, and works out who said each line.
public enum TranscriptionService {
    public struct Track: Sendable {
        public let url: URL
        public let speaker: Speaker

        public init(url: URL, speaker: Speaker) {
            self.url = url
            self.speaker = speaker
        }
    }

    public struct Job: Sendable {
        public var tracks: [Track]
        public var engine: TranscriptionEngine
        public var language: String?
        public var model: URL?
        public var enabledEngines: Set<TranscriptionEngine>?
        public var diarize: Bool
        /// When the call could hear the microphone, if anything watched. Nil leaves
        /// the microphone alone.
        public var live: MicrophoneLive?
        public var participants: CallParticipants?

        public init(
            tracks: [Track], engine: TranscriptionEngine = .auto, language: String? = nil,
            model: URL? = nil, diarize: Bool = true, live: MicrophoneLive? = nil,
            participants: CallParticipants? = nil
        ) {
            self.tracks = tracks
            self.engine = engine
            self.language = language
            self.model = model
            self.diarize = diarize
            self.live = live
            self.participants = participants
        }
    }

    /// What the engine is pointed at, plus what is needed afterwards to tell the two
    /// sides of the call apart.
    struct Source: Sendable {
        let url: URL
        let regions: [Range<TimeInterval>]
        let microphone: AudioEnvelope?
        let systemAudio: AudioEnvelope?
        /// Set only when there is a single track, where who spoke is not in question.
        let only: Speaker?
        /// How the tracks went into the mix. Nil when there was no mix.
        let mix: MixPlan?
        /// The recording folder, where diarization of this exact mix can be kept.
        var cache: URL? = nil
    }

    /// Audio tracks of a recording, microphone first. Empty files are skipped —
    /// a track that was switched off still leaves a zero-length placeholder.
    public static func tracks(in plan: OutputPlan) -> [Track] {
        /// A copy of someone else's recording keeps their microphone to listen to, but
        /// transcribed here it would come back as this Mac's owner.
        guard !SharedCopy.exists(in: plan.directory) else { return [] }
        let separate = [Track(url: plan.microphone, speaker: .me), Track(url: plan.systemAudio, speaker: .others)]
            .filter { hasAudio($0.url) }
        if !separate.isEmpty { return separate }
        let info = RecordingInfo.read(plan.directory)
        guard info?.imported?.hasAudio != false, let merged = RecordingMedia.merged(in: plan.directory, info: info) else {
            return []
        }
        if info?.imported?.hasAudio == true { return [Track(url: merged, speaker: .others)] }
        return hasAudio(merged) ? [Track(url: merged, speaker: .others)] : []
    }

    /// The transcript, with the far end lettered, and what is known about each letter.
    public struct Transcribed: Sendable {
        public let transcript: Transcript
        /// Nil when the far end was one voice throughout, or nothing told it apart.
        public let voices: RecordingVoices?
    }

    public static func run(
        _ job: Job, progress: @Sendable (String) -> Void = { _ in }
    ) async throws -> Transcribed {
        let source = try prepared(job, progress: progress)
        defer { try? FileManager.default.removeItem(at: source.scratch) }
        return try await transcribe(job, source: source.audio, progress: progress)
    }

    static func prepared(_ job: Job, progress: @Sendable (String) -> Void) throws -> (audio: Source, scratch: URL) {
        guard !job.tracks.isEmpty else { throw TranscriptionError.noAudio }
        guard let ffmpeg = Muxer.ffmpegPath() else { throw TranscriptionError.ffmpegNotFound }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-transcribe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        do { return (try prepare(job, in: scratch, using: ffmpeg, progress: progress), scratch) }
        catch {
            try? FileManager.default.removeItem(at: scratch)
            throw error
        }
    }

    static func transcribe(_ job: Job, source: Source, progress: @Sendable (String) -> Void) async throws -> Transcribed {
        let transcript = try await recognize(job, source: source, progress: progress)
        let (lines, voices) = await separate(transcript, in: source, useDiarization: job.diarize, progress: progress,
                                             evidence: job.participants)
        return Transcribed(transcript: Transcript(utterances: lines, language: transcript.language,
                           engine: transcript.engine, notes: transcript.notes), voices: voices)
    }

    static func recognize(_ job: Job, source: Source, progress: @Sendable (String) -> Void) async throws -> Transcript {
        let language = try language(for: job, of: source.url, progress: progress)
        let transcriber = try await transcriber(for: job, language: language ?? "en")
        progress("Transcribing with \(transcriber.name)…")
        let spoken = try await transcriber.speech(of: source.url, in: source.regions, language: language)
        return Transcript(utterances: attribute(lines(of: spoken, in: source), in: source,
                          preservingSpeakers: transcriber.name == "openai" && job.diarize),
                          language: language ?? spoken.language, engine: transcriber.name, notes: source.mix?.notes ?? [])
    }

    /// One mixed file is what gets transcribed. Two tracks handed to an engine
    /// separately come back as two timelines, and an engine's timestamps are only
    /// honest about the audio it was given — merging them shuffles the conversation,
    /// which is the whole reason attribution moved out of the file names.
    private static func prepare(
        _ job: Job, in scratch: URL, using ffmpeg: String, progress: @Sendable (String) -> Void
    ) throws -> Source {
        let track = { (speaker: Speaker) in job.tracks.first { $0.speaker == speaker }?.url }
        let microphone = track(.me)
        let systemAudio = track(.others)

        progress("Preparing the audio…")
        guard
            let mix = try AudioMix.build(
                microphone: microphone, systemAudio: systemAudio, live: job.live, into: scratch,
                using: ffmpeg)
        else {
            let single = job.tracks[0]
            let audio = try singleAudio(single.url, in: scratch, using: ffmpeg)
            return Source(
                url: audio, regions: AudioEnvelope.of(audio, using: ffmpeg).map(SpeechRegions.detect) ?? [],
                microphone: nil, systemAudio: nil, only: single.speaker, mix: nil
            )
        }

        /// Each track is decoded once and read three ways — bleed, speech and who said
        /// each line. Speech is found on the mix as the plan builds it, worked out from
        /// the two envelopes rather than by decoding the mix a third time. The microphone
        /// is the one the mix took, and both are moved into line as the mix moved them,
        /// so everything after this reads one timeline: the raw microphone's.
        let envelopes = AudioEnvelope.of([mix.microphone, systemAudio].compactMap { $0 }, using: ffmpeg)
        var (mic, system) = (envelopes[0], envelopes[1])
        let regions: [Range<TimeInterval>]
        if let heard = mic, let call = system {
            let lined = mix.plan.aligned(systemAudio: call, microphone: heard)
            (system, mic) = (lined.systemAudio, lined.microphone)
            regions = SpeechRegions.detect(in: mix.plan.envelope(systemAudio: lined.systemAudio, microphone: lined.microphone))
        } else {
            regions = AudioEnvelope.of(mix.url, using: ffmpeg).map(SpeechRegions.detect) ?? []
        }
        return Source(
            url: mix.url, regions: regions, microphone: mic, systemAudio: system,
            only: nil, mix: mix.plan, cache: cacheDirectory(for: job)
        )
    }

    private static func singleAudio(_ url: URL, in scratch: URL, using ffmpeg: String) throws -> URL {
        guard url.pathExtension.lowercased() == "mp4" else { return url }
        let output = scratch.appendingPathComponent(AudioMix.name)
        // Keep any delay before the first audio sample so transcript timestamps match playback.
        let result = try Shell.run(ffmpeg, [
            "-nostdin", "-v", "error", "-i", url.path, "-map", "0:a:0",
            "-af", "aresample=async=1:first_pts=0", "-ar", "\(AudioMix.sampleRate)", "-ac", "1", output.path,
        ])
        guard result.succeeded else { throw TranscriptionError.engineFailed(engine: "ffmpeg", log: result.combined) }
        return output
    }

    /// Where a recording's derived analysis is kept: its own folder, when the tracks are
    /// that folder's. Nil for loose audio files, which keep nothing.
    static func cacheDirectory(for job: Job) -> URL? {
        guard let microphone = job.tracks.first(where: { $0.speaker == .me })?.url,
              let system = job.tracks.first(where: { $0.speaker == .others })?.url else { return nil }
        let plan = OutputPlan(directory: RecordingLayout.containing(microphone).directory)
        guard plan.microphone == microphone.standardizedFileURL.resolvingSymlinksInPath(),
              plan.systemAudio == system.standardizedFileURL.resolvingSymlinksInPath() else { return nil }
        return plan.directory
    }

    /// The engine's lines, cut again where the call started or stopped talking when the
    /// engine gave word times and there is a call track to read (`CallTurns`).
    static func lines(of speech: Speech, in source: Source) -> [Utterance] {
        guard let words = speech.words, !words.isEmpty, source.only == nil, let call = source.systemAudio
        else { return speech.utterances }
        let cuts = CallTurns.cuts(in: words, systemAudio: call)
        guard !cuts.isEmpty else { return speech.utterances }
        return ParakeetTranscriber.lines(from: words, cuts: cuts, in: source.regions)
    }

    static func attribute(
        _ utterances: [Utterance], in source: Source, preservingSpeakers: Bool = false
    ) -> [Utterance] {
        guard !preservingSpeakers else { return utterances }
        if let only = source.only {
            return utterances.map {
                var line = $0
                line.speaker = only
                return line
            }
        }
        guard let microphone = source.microphone, let systemAudio = source.systemAudio else {
            return utterances
        }
        return SpeakerAttribution.label(
            utterances, microphone: microphone, systemAudio: systemAudio,
            mix: source.mix ?? .plain)
    }

    /// The written files, in the order they were produced. The Markdown and the
    /// subtitles carry `names`; the data file keeps the letters, so naming can be
    /// redone from it.
    @discardableResult
    public static func write(
        _ transcript: Transcript, into directory: URL, named name: String,
        names: [String: String] = [:]
    ) throws -> [URL] {
        let markdown = directory.appendingPathComponent("\(name).md")
        let subtitles = directory.appendingPathComponent("\(name).srt")
        let data = directory.appendingPathComponent("\(name).json")
        let title = directory.lastPathComponent
        let shown = transcript.named(names)
        try shown.markdown(title: title).write(to: markdown, atomically: true, encoding: .utf8)
        try shown.srt.write(to: subtitles, atomically: true, encoding: .utf8)
        try JSONEncoder().encode(transcript).write(to: data, options: .atomic)
        return [markdown, subtitles, data]
    }

    /// Nil means nobody has decided yet — the remote engines detect as they go, and
    /// running whisper locally first would defeat the point of not having it installed.
    private static func language(
        for job: Job, of mix: URL, progress: @Sendable (String) -> Void
    ) throws -> String? {
        if let language = job.language { return language }
        if job.engine.hearsLanguage { return nil }
        if job.engine == .auto, job.enabledEngines?.contains(.parakeet) != false, ParakeetSetup.isReady { return nil }
        guard job.enabledEngines?.contains(.whisper) != false,
              let whisper = try? WhisperTranscriber(model: job.model) else { return "en" }

        progress("Detecting the language…")
        if let detected = try whisper.detectLanguage(of: mix) { return detected }
        progress("  Could not tell — assuming English. Pass --language to override.")
        return "en"
    }

    private static func transcriber(for job: Job, language: String) async throws -> Transcriber {
        switch job.engine {
        case .parakeet:
            return try ParakeetTranscriber()
        case .whisper:
            return try WhisperTranscriber(model: job.model)
        case .apple:
            return try await appleTranscriber(language: language)
        case .openai:
            return try OpenAITranscriber(model: job.diarize ? .diarize : .whisper)
        case .auto:
            /// Deliberately local-only: `auto` must never start uploading a call
            /// because a model happened to be missing.
            /// `TranscriptionOptions.localOrder`: Parakeet, Whisper, Apple. Whisper missing
            /// its model falls through to Apple; when nothing else can run, the last enabled
            /// engine's own error says what is missing.
            let enabled = { (engine: TranscriptionEngine) in job.enabledEngines?.contains(engine) != false }
            if enabled(.parakeet), let parakeet = try? ParakeetTranscriber() { return parakeet }
            if enabled(.whisper), let whisper = try? WhisperTranscriber(model: job.model) { return whisper }
            if enabled(.apple) { return try await appleTranscriber(language: language) }
            if enabled(.whisper) { return try WhisperTranscriber(model: job.model) }
            throw TranscriptionError.engineFailed(engine: "auto", log: "No enabled on-device engine is set up.")
        }
    }

    private static func appleTranscriber(language: String) async throws -> Transcriber {
        guard #available(macOS 26, *), AppleTranscriber.isAvailable else {
            throw TranscriptionError.appleUnavailable
        }
        guard let locale = await AppleTranscriber.locale(for: language) else {
            throw TranscriptionError.unsupportedLanguage(engine: "apple", language: language)
        }
        return try AppleTranscriber(locale: locale)
    }

    private static func hasAudio(_ url: URL) -> Bool { size(of: url) > 1_024 }

    private static func size(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
}
