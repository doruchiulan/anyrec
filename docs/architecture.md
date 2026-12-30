# Architecture

What AnyRec is, what it is built on and which file holds what. The rules for one area are in that area's doc.

## Overview

macOS tool that records a call as three separate tracks: one window or display,
system audio output, and microphone input — or, audio only, the two audio tracks
with the window still picked but no picture kept. Built on ScreenCaptureKit, so no
virtual audio driver is required. Windows belonging to Slack, Teams, Zoom, Meet,
Discord and browsers are listed first; everything else follows.

It ships as two front ends over one library. `anyrec` with no arguments opens a
TUI (setup screen, interactive capture and microphone pickers, live meters);
`anyrec record` is the same thing driven by flags, and is what a non-tty falls
back to. `AnyRec.app` is a regular Mac app over the same Kit — a library window of every
recording, with Settings — and a menu bar helper that starts and watches a recording,
offering the settings worth a panel and leaving the rest at their defaults.

An optional pass turns the two audio tracks into a speaker-labelled transcript:
on-device with NVIDIA's Parakeet (through FluidAudio, in 25 languages, a download
away), with macOS 26's `SpeechAnalyzer`, with whisper.cpp, or — for people who would
rather bring a key than a model — with OpenAI's API.

## Tech stack

- Swift 6 (language mode 5), SwiftPM
- ScreenCaptureKit — capture; AVFoundation — encoding
- swift-argument-parser — CLI
- AppKit `NSStatusItem` with a SwiftUI panel — the menu bar helper
- swift-testing — tests
- ffmpeg (runtime) — merges the tracks into one file named after the call, which
  replaces `screen.mov` once verified, and makes the mix the engines
  hear; on by default, degrades to a warning plus the separate tracks when absent.
  Found on `PATH`, or fetched as a static build into
  `~/Library/Application Support/anyrec/bin` by `FFmpegSetup`, so Homebrew is not needed
- Speech (macOS 26) — `SpeechAnalyzer`/`SpeechTranscriber`, optional
- whisper.cpp (SwiftPM binary target, the xcframework its own CI builds) — linked
  into the Kit, so whisper runs in-process; its ggml model goes in
  `~/Library/Application Support/anyrec/models`. The framework is embedded in the app
  bundle and the CLI tarball by `scripts/embed-whisper.sh`
- FluidAudio (SwiftPM, pinned) — Parakeet TDT 0.6B v3 on CoreML, the default on-device
  engine (~480 MB, under `parakeet-tdt-0.6b-v3-coreml/` in the models folder), and
  pyannote community-1 diarization for telling the far end's voices apart (~22 MB,
  under `speaker-diarization/`). Attribution is in `NOTICE.md`.

Requires macOS 15.2+. `SCStreamConfiguration.captureMicrophone` and
`SCStreamOutputType.microphone` are Sequoia APIs with no fallback, and
`SCContentFilter.includedWindows` — what the menu bar's system picker is read back
through — is 15.2.

## Layout

`AnyRecKit` is the whole application: what a recording is, what it does, and what
this machine can do. `anyrec` is argument parsing, the TUI and output formatting;
`AnyRecBar` is a menu bar app. Each is a renderer over the same Kit, never another
copy of the flow, and they do not depend on each other — anything two interfaces
need belongs in the Kit. `AnyRecKit` is the only shared library; don't add a
second one for "UI-common" code.

| File | |
|---|---|
| `Session/RecordingConfiguration.swift` | What a recording is before it starts. Every interface edits one of these. |
| `RecordingLayout.swift` | Where every file of a recording folder lives (`Tracks/`, `Data/`, `Data/Transcripts/`, `Cache/`, the top level), the one place that knows it; `readURL` falls back to the flat layout, `writeURL` always writes the new one, `files(in:)` lists a place with the flat folder's files counted in; readable folder names (`uniqueName`, `readableDate`). Everything that names a file inside a recording goes through it. |
| `Session/RecordingMigration.swift` | Moves a flat folder into the layout and gives it its readable name (`migrate(folder:)`, `migrateAll`), and recordings from one root to another (`moveRoot`, `validateMove`, `run` for the launch-time job). Pure file moves; idempotent. |
| `Session/RecordingSession.swift` | One recording, start to finish: stream, folder, merge, transcript. |
| `Session/TranscriptPass.swift`, `TranscriptPass+Review.swift` | The optional pass over closed files and the one sequence every interface runs: engines, voices and names, publish, review, name conflicts, summary. Returns an outcome; never throws. |
| `Session/SummaryPass.swift` | The summary step: written by label for unnamed speakers, with the basis it was written from, selected in the transcript's layers. |
| `Readiness/Readiness.swift` | What is installed and available here, and the single `Advisory` worth showing for a configuration. |
| `Capture/CaptureCatalogue.swift` | Every recordable window and display, in the order worth offering them. What the terminal picks from. |
| `Capture/PickedContent.swift` | What macOS's content picker handed back, read as a `CaptureTarget`. The inverse of `TargetResolver`. |
| `Session/RecordingLibrary.swift` | Every finished recording under the output folder, newest first, and which artefacts each has left. What the app's library window lists. `media` is what plays (`RecordingMedia.playable`); `video` is the same but nil for an audio-only recording. |
| `Session/RecordingMedia.swift` | Which file plays, which holds the picture, and what the merged file is called. `playable`: the name `recording.json` keeps if that file exists, else `call.mp4` (older folders), else `screen.mov`. `video`: `screen.mov` while it exists, else the merged file. `mixedAudio`: a merged `.mp4`'s name with `.m4a`, when that file exists. `fileName`: "Design review – Slack – 2026-11-03 10.08.mp4" (`.m4a` audio only), title stripped of unread counters, a browser's "(3)" and a trailing app segment, characters Finder/zip/Windows mangle, capped. Every reader of a recording's media goes through it. |
| `Session/RecordingInfo.swift` | `Data/recording.json`, written when a recording starts: its old-style `id` (`rec-YYYY-MM-DD-HHMMSS`) and `startedAt`, the window's title, its app, the picture's size, and whether it is audio only (absent in older files, which read as video); after a verified merge, `mergedFile`, the merged file's name (absent before, and in older files); when capture stops, `timing` (`CaptureTiming`, absent in older files and ignored when unreadable). What the library titles a recording by. |
| `Session/Thumbnail.swift` | A still from a tenth of the way into the video, kept as `Cache/thumbnail.jpg`, for the library's list rows. None for an audio-only recording, decided from `recording.json` without trying. |
| `Session/Waveform.swift` | A recording's loudness cut into columns for drawing, read with AVFoundation so it needs no ffmpeg. |
| `Transcription/Summary.swift` | A summary as data (overview, decisions, actions with the second they were said), its `Basis` and `Staleness`, labels filled from names at display (`named`), `SummaryProvider` (Claude Code, Codex, OpenAI API, Gemini CLI) and `Summarizer.summary`. |
| `Recorder.swift` | Owns the `SCStream`, fans its three output types into three `TrackWriter`s — two for audio only, whose screen frames arrive at 2×2 and 1 fps and are dropped before the clock. Notes each output's buffer stamps, formats and the devices into `CaptureTiming`. Follows device changes on its `devices` queue: moves the microphone (`updateConfiguration`) and restarts a stream a change stopped. |
| `MicrophoneRoute.swift` | Which device each microphone records from as devices come and go: the default followed, a picked one kept while connected, a vanished one replaced. Pure; says what has to move. |
| `DeviceWatch.swift` | Core Audio listeners on the default input, default output and device list. |
| `AudioBuffers.swift` | `CMSampleBuffer` ↔ `AVAudioPCMBuffer`, silence, and `AudioConformer`, which converts a buffer to a track's first format. |
| `CaptureTiming.swift` | Each output's first eight buffers (presentation time, host-clock arrival, length), its last and its count; the default output and input devices (name, transport, latency, safety offset, stream latency, buffer size) via `AudioDeviceFacts`; `stampingGap`; each `DeviceChange` (session-clock time, reason, devices before and after, streams affected, problem), and per stream the gaps written as silence and the formats it arrived in. Kept in `recording.json`; all of it optional. |
| `TrackAlignment.swift` | `TrackOffset` and its measurement, per stretch between device changes (`sections`): the change in log loudness, correlated over up to eight 50 s windows a stretch at lags within ±2 s, refined between frames, accepted only when strong windows agree, a straight line when they drift. `TrackShift`, the lag over the call. `AudioEnvelope.advanced(by:)`. |
| `EchoCheck.swift` | `EchoReport`: the offset, echo left in the raw microphone and under the duck before and after alignment, and the owner's level. What `anyrec echo` prints. |
| `TimingCheck.swift` | The test signal and the offset read from a check's tracks, for `anyrec timing`. |
| `TrackWriter.swift` | One `AVAssetWriter` + input. Audio inputs are built from the first buffer's format description; later buffers are converted to it, and a gap in the stamps is written as silence. |
| `TargetResolver.swift` | `CaptureTarget` → `SCContentFilter` plus pixel dimensions. |
| `CallApps.swift` | The bundle-id registry that orders windows and puts the `*` marks in `sources`. |
| `ContentInventory.swift` | Read-only listing of windows and displays, filtered to what apps actually draw. |
| `AudioLevel.swift`, `LevelMonitor.swift` | Peak/RMS off the raw buffers; lock-guarded hand-off to the UI. |
| `MeterScale.swift` | Pure dBFS → bar/zone/verdict math. The tested part of the meters. |
| `Permissions.swift` | TCC preflight and status. |
| `Muxer.swift` | Builds and runs the optional ffmpeg merge. `job(for:)` takes the picture from `screen.mov`, or from the merged file once that has replaced it; with no picture it makes an audio-only `.m4a` from the same `MixPlan`. Writes a hidden temporary file, verifies it, moves it into place, records the name, then deletes `screen.mov` and any older merged file. |
| `MixedAudioFile.swift` | A merged video's audio stream-copied into `<merged name>.m4a` beside it, verified and moved into place; never fails the merge (`MuxOutcome.mixedAudio`). |
| `Compression.swift` | The one re-encode of a recording's video: x265 over the merged file, checked frame for frame, swapped in, marked `compressed` in `recording.json`; cancellable at any point. |
| `Session/RecordingShare.swift` | What leaves the Mac when a recording is shared: a stream copy of the merged file in `Cache/Share/` with the named transcript as a `mov_text` captions track and the title, date and summary overview as metadata, beside `Summary.md` and `Transcript.md`; reused until what it was made from changes. `CloudFolder`: the OneDrive (`~/Library/CloudStorage/OneDrive-*`) and iCloud Drive folders on this Mac, and copying a set into `AnyRec/<recording>/` there. |
| `MergeVerification.swift` | `MediaFacts` (video codec, size, frame count from a sample cursor, audio lengths, read with AVFoundation) and the check a merge's result must pass before it replaces anything. |
| `LoudnessMatch.swift` | Measures both audio tracks (ffmpeg `ebur128=peak=true`) and balances them for the merge. |
| `MixDecision.swift` | The mix decided once per recording and kept as `Cache/mix.json`, keyed to the tracks' and `microphone-live.json`'s size and modification time: the system track's offset (per stretch, version 3), bleed, loudness. Files written while the echo-cancelled microphone existed read with its keys ignored. Also the mix's envelope worked out from the two (aligned) track envelopes. |
| `MixPlan.swift` | How the two audio tracks go together — the system track moved onto the microphone's timeline (`Alignment`), matched by loudness or the mic held under the call when it bleeds, and silenced wherever the call was not listening. Both mixes are built from it; `aligned` lines up the envelopes everything else compares. |
| `MicrophoneLive.swift` | When the call could hear the microphone: the monitor that watches the call app's mic for the length of a recording, and the file it leaves. |
| `AudioProcesses.swift` | Who is doing audio right now, read from Core Audio's process objects. The list behind the orange dot. |
| `MuteButton.swift` | The call app's own mute control, found in its accessibility tree and re-read four times a second. What Teams's mute is read from. |
| `CallWatch.swift` | A call starting, read as a known call app taking the microphone. What the menu bar's offer to record, and automatic recording, come from. |
| `AnyRecBar/OngoingCalls.swift` | The detected call's window, ready to record: Slack/Teams through the mute control (focused or not, `MuteButton.Reader.callWindow`), other call apps' windows when there are at most three. What the idle panel and File menu list above Other Window…, and what the library window's record buttons offer in a popover first (`NewRecordingButton`, sharing `OngoingCallsChooser` with the panel). |
| `AnyRecBar/CallReminder.swift` | A persistent Record/Audio Only/Dismiss banner above the focused Slack or Teams call window, with native notifications as fallback; `watch` is the same window search for automatic recording, handing the window over instead of showing the banner. |
| `AnyRecBar/CallAutoRecording.swift` | Whether a call is recorded without asking (Slack or Teams, switched on, window found, nothing recording) and when that recording stops (the call over for `endGrace`). Pure state; `AutomaticRecordingMode` is Window or Audio only. |
| `AnyRecBar/CallNotifier.swift` | The native notification fallback; Record and Record Audio Only open the capture picker. Also the automatic recording's started notification, whose Stop Recording stops it. |
| `AudioEnvelope.swift` | Loudness over time, as 20 ms frames. What bleed detection, speech detection and speaker attribution all read; the last few decoded are remembered by path, size and modification time. |
| `Transcription/DiarizationCache.swift` | Diarization segments and prints kept as `Cache/diarization.json`, keyed by a SHA-256 of the exact mix the diarizer heard. |
| `SpeakerBleed.swift` | Spots the call re-entering through the microphone, and words the warning for it. |
| `Shell.swift` | Child processes, via temp files rather than pipes. `cancellableRun` sends the child SIGTERM when its task is cancelled, which is how a summary provider's call stops. |
| `OutputPlan.swift` | The recording folder and the track paths. |
| `Transcription/Transcript.swift` | `Utterance`, turn folding, Markdown and SRT rendering. The tested part. |
| `Transcription/TranscriptStore.swift` | Publishes sources and layers, selects them, migrates older generations when changed, and renders Markdown and SRT. |
| `Transcription/TranscriptLayers.swift` | `SpeakerLayer`, `WordingLayer` and `RecordingTranscript`, the transcript as it reads now — what every interface shows. |
| `Transcription/TranscriptionService.swift` | Builds the mix, finds the speech, picks the engine, labels the result. |
| `Transcription/AudioMix.swift` | Sums the two tracks into the single file the engines transcribe. |
| `Transcription/SpeechRegions.swift` | Where the talking is, so no engine is handed room tone to invent over. |
| `Transcription/SpeakerAttribution.swift` | Who said each line, from which track was louder while it was said. |
| `Transcription/AppleTranscriber.swift` | macOS 26 `SpeechAnalyzer`, `@available`-gated, plus `AppleSpeech` for callers that cannot be. |
| `Transcription/ParakeetTranscriber.swift` | Parakeet on CoreML via FluidAudio: the words with their times, cut into lines; and `ParakeetSetup`, the one place its model is fetched. |
| `FFmpegSetup.swift` | A static ffmpeg fetched into the tools folder when there is none on `PATH`, made executable and let out of quarantine. |
| `Transcription/WhisperTranscriber.swift` | whisper.cpp through its C API, in-process: model discovery, language detection, segments. |
| `Transcription/AudioSamples.swift` | A file's audio as 16 kHz mono float, read a second at a time with AVFoundation. What whisper is handed. |
| `Transcription/OpenAITranscriber.swift` | The hosted API, behind the user's own key. Multipart upload, `diarized_json`/`verbose_json` parsing. |
| `Transcription/AudioChunks.swift` | Cuts the speech regions out to mp3, under the API's 25 MB limit, keeping each part's offset. |
| `Transcription/Summarizer.swift` | Where the summary programs are found, and the timed transcript text they are handed. |
| `Transcription/TranscriptionOptions.swift` | Enabled engines, speakers on/off, review, and "review with a second engine" (the comparison engines), with the migration from Aggregator. |
| `Transcription/ParticipantAttribution.swift` | Call-window evidence over the voices: consistency scoring, agreement vs conflict, aliases, fused-voice facts, Call lines named, and the owner's voice given back to Me. |
| `CallParticipants.swift`, `ParticipantLabels.swift`, `TeamsParticipantLabels.swift`, `ParticipantMonitor.swift` | What the call window showed, polled once a second into `call-participants.json`; label shapes cleaned on parse and on read; the roster and readable time. `spans` is a pass over every poll, so work it out once; `[Span].near` finds a line's spans by binary search (a three-hour call has 10,000; scanning them per line made every People panel answer take seconds). |
| `Transcription/CallTurns.swift` | Word indices where the call track started or stopped talking (held 0.6 s), so Parakeet's lines are cut at turns with no pause or full stop before attribution. |
| `Transcription/CallSheet.swift` | What the wording review is told about the whole call, sent with every section: title, app, date, language, participants, the owner's vocabulary, and a topic and terms from one pass over the call. Kept in the wording layer. |
| `Transcription/TranscriptReview.swift`, `ReviewPrompt.swift` | The optional LLM wording review: 30-line sections, three in flight, each reply a patch of the lines it changed. |
| `Transcription/ConcurrentBatches.swift` | Sends the batches of the wording review, the unclaimed-line questions and the translation, three in flight. |
| `Transcription/TranscriptTranslation.swift`, `UnfinishedTranslation.swift` | The transcript in another language, line for line, and the finished batches of the last failed translation, in memory only. |
| `Transcription/UnclaimedLineReview.swift` | Who said the lines no voice claimed (mostly a word cut off a neighbour's sentence), asked of the review's model in batches of 40 with three lines either side and what the call window showed. Every answer is a proposal (`SpeakerCorrection` with `sure`) in the wording layer: the People panel offers the sure ones as one group with Assign All and the likely ones one by one; nothing is assigned until the owner says so. Runs in the pass after the review, and from Not sure who's Ask button for older recordings. |
| `Transcription/SpeakerIdentityReview.swift` | Picks between competing candidate names for a voice, as its own step after wording review. |
| `Transcription/WhisperSetup.swift` | What is missing before whisper can run, and how to fetch it. |
| `Transcription/AssetDownload.swift` | Downloading a model, with progress and a checksum. |
| `Transcription/OpenAIKey.swift` | Where the user's key is read from and written to. |
| `Transcription/VoiceSeparation.swift` | The far end told apart on-device, whatever engine wrote the words: FluidAudio's segments and per-voice prints, lettered and laid over the lines. |
| `Transcription/VoiceLibrary.swift` | The people anyrec has been told the names of: one record each with aliases, voiceprints (each with its `PrintOrigin`, where known), the owner flag and the last display name a call window showed, and the cosine match against them; `retract` and `removePrint` take a print back out. |
| `Transcription/SpeakerNames.swift` | Speaker letters and `VoiceNaming`, which names voices in the speakers layer from any interface, records that the owner named them (`namedByOwner`) and what it filed (`Voice.filed`), files prints and aliases in the library, and takes back an earlier naming's (`takeBack`). |
| `Transcription/PersonCompletion.swift` | `PersonSuggestion` and the match of typed text against the library's people; `RecordingSpeakers.completions(for:typing:)` and `person(for:typed:)`, which the Speakers panel's name field and the terminal prompt complete from. |
| `Transcription/RecordingSpeakers.swift` | Every speaker in the current transcript, as the Speakers panel and the terminal show them: how each was named (`SpeakerBasis`), talk time, up to three `SpeakerClip`s, ordered `SpeakerCandidate`s with reasons, whether it is probably you (`YourVoiceEvidence`, `OwnerToRemember`), pending line corrections, Call lines nobody claims. `SpeakerEditing` names a whole voice, gives lines to another speaker, or gives a whole voice to Me, Call or another speaker (`give`, `giveToMe`), taking back what naming it filed and filing a voice given to Me under the owner; only the ticked remember-me writes the library's owner. |
| `Transcription/SpeakerSetup.swift` | Whether the speaker models are here, and the one place FluidAudio is let on the network to fetch them. |
| `Transcription/ModelNetwork.swift` | FluidAudio's one process-wide network flag, counted: on while any download runs, off when the last ends; transcription's `offline()` leaves a running download alone. |
| `MCP/MCPTools.swift`, `MCPArguments.swift`, `TolerantTransport.swift` | The read-only MCP server's six tools over `MeetingReader`, served by `anyrec mcp` and by the app binary as `AnyRec mcp`, over stdio that tolerates clients' object-valued capabilities. |
| `MCP/AgentConnections.swift` | Each AI app's one `anyrec` entry: Claude Code (read from `~/.claude.json`, changed through `claude mcp`), Claude Desktop's JSON, and `~/.codex/config.toml`, which the ChatGPT app and Codex share; read, written, removed, everything else in the file kept. |
| `anyrec/TUI/` | `Terminal` (raw mode, keys), `Picker`, `Page`, `SecretPrompt`, `SetupScreen`, `EngineSetup`, `RecordingScreen`, `TUISession`, plus `ConfigurationRows` and `CapturePicker` — the terminal's wording and layout for Kit types. |
| `anyrec/Report.swift`, `anyrec/TranscriptReport.swift` | Summaries, merge outcomes and transcript outcomes, as terminal text. |
| `anyrec/CompressCommand.swift` | `anyrec compress`: the background compression, on one recording now. |
| `anyrec/EchoCommand.swift`, `anyrec/TimingCommand.swift` | `anyrec echo` (the echo check for one recording, as text) and `anyrec timing` (a test signal through the speakers while recording, then the offset and the devices). |
| `anyrec/SpeakersCommand.swift`, `anyrec/SpeakerPrompt.swift` | `anyrec speakers` (with `--people` and `--remove-print` for the library's prints), and the plain-terminal questions that put names to letters after any transcript: clips, numbered candidates from `RecordingSpeakers`, or a typed name. |
| `AnyRecBar/StatusItem.swift` | The menu bar helper: the status item, its button drawn from the controller through Observation, and the panel hung under it with `MenuPanel` (`Anchor` is where it goes). |
| `AnyRecBar/RecordingController.swift` | The menu bar's whole state: settings, the live session, and what the last one left behind. |
| `AnyRecBar/RecordingJobs.swift` | Serial background processing, keyed by recording directory, independent of capture and the saved panel. Within one job the mix is decided first, then the merge and the transcript run side by side. Any job that transcribes or translates can be cancelled (`cancel`, `cancelAll`): the running one's task is cancelled, a queued recording keeps only its merge, a queued transcription or translation is dropped. The merge runs in a detached task, so a cancel never stops it. |
| `Session/CapturedRecording.swift` | Finalized tracks and microphone timing, ready for merging after capture has been released. |
| `AnyRecBar/SystemPicker.swift` | macOS's on-screen content picker, and the configuration that holds it to windows and displays. |
| `AnyRecBar/Wording.swift` | The Kit's facts in the panel's words. The tested part of the app. |
| `AnyRecBar/Preferences.swift` | The few settings that survive a relaunch, mapped onto `UserDefaults`. The Kit has no opinion about persistence. |
| `AnyRecBar/Commands.swift` | The menu bar's File, View, Playback and Recording commands (Recording › Show Speakers scrolls the open recording to its Speakers panel). The open player reaches them as a focused value. |
| `AnyRecBar/Playback.swift`, `HotKey.swift` | One recording's player (the merged file, or the masters with a track silenced — the picture from `screen.mov` or, once that is gone, the merged file's video stream), which also plays a speaker clip's span and stops (`play(_:)`, `playingClip`), and the ⌘⇧R shortcut. |
| `AnyRecBar/CompactColumns.swift` | Which library columns give way as the window narrows: the sidebar below 1290 pt, then the inspector below 1100 pt (list fixed at 300 pt), and a column shown by hand in a window too narrow for it grows the window, each back past its higher threshold only if hidden automatically, acting only when a threshold is crossed so manual toggles stand. |
| `AnyRecBar/Views/LibraryWindow.swift`, `RecordingDetail.swift` | The library window: filters, day-grouped list, and one recording's video (or, audio only, the app's icon and title above the waveform), summary and Speakers panel, with its transcript, tracks and files in the inspector; a transcript line's speaker label opens the same chooser as the panel, and the transcript can show one speaker's lines (`OpenRecording.transcriptFilter`), which the People panel's Not sure who opens for its unclaimed lines rather than laying them all out itself. Reads files the Kit left; writes only who spoke (voice names and line speakers, via `SpeakerEditing`) and ticks on action items. Summaries are written by the Kit's `SummaryPass`, started by the pass or by `RecordingController`, which outlives the window. |
| `AnyRecBar/Views/PeoplePanel.swift` | The recording page's "People in this call" (Fable's design): one plain question at a time from `RecordingSpeakers.questions` (Was this you? / Who is this? / Is this Alex? / Are these the same person? / a mixed voice sorted line by line / "Who said each of these?" for an unnamed voice the call window showed as different people (`severalPeople`: two or more each alone on a fifth of the lines it showed anyone on), or one with less speech than the library keeps a voice from (20 s) or nothing clean to play, each line with who it showed and Someone Else…, answered one line at a time; Who is this? offers only roster people the window showed talking / bits nobody claimed / the review's line fixes with Fix All), with Skip, ‹ › and Undo; under each question one sentence from `Wording.answerChanges` (`PeopleWording.swift`) on what the answer moves (a whole voice, one line, two people joined) and whether it may also remember the voice or changes only this call's transcript; a mixed voice's lines the window settled are assigned as the question appears ("9 lines assigned", one Undo, `SpeakerDesk.assignClear`) so it asks only about the rest, with who the window showed around a single line; an answer that filed a voiceprint says "Voice saved for future calls" (`SpeakerDesk.savedVoice`); then the people, each opening to their samples and one "Not X?" button; every sample (in a question or an opened person) has its own small "Not Alex?" that moves just that line, for the one stray sample in an otherwise right person; "Not sure who"; who will be recognised next call. Never says voice, speaker or Call. |
| `AnyRecBar/Views/SpeakersPanel.swift` | `SpeakerDesk` (loads `RecordingSpeakers` off the main thread and makes every change: `assign` renames a person or joins them to someone already speaking, `assignLines`, `confirm`, `sort`, fixes, and Undo from a snapshot of the transcript's layers, and `VoiceLibrary.takeBack` for only the people that answer changed in the library), `PersonPicker` (people in this call, Me apart, Someone else… with the library searchable and a new person), `LinePersonPicker` (what a transcript label opens), clip buttons. |
| `Transcription/PeopleQuestions.swift` | `RecordingSpeakers.questions`, `state(of:)` (recognised, remembered next time, new from the call window, named for this call…), `silentPeople`, `onlyOther`: what the People panel asks and shows, pure and tested. `PeopleQuestions+Answers.swift`: what an answer reaches (`linesReached`, `mayRemember`), a mixed voice's lines the window settled (`clearGuesses`) and who it showed around a line (`shownTalking`). |
| `Transcription/VoiceLibrary+Safeguards.swift` | `consider` (the admission check before a print is filed), probation (`Person.waiting`), `demote`, `issues`, `mergePerson`, `markDifferent`. |
| `Transcription/VoiceLibrary+Curation.swift` | A few strong, varied prints per person: `admit` (near-copies refused or swapped for one made from more speech), the cap of six with the most redundant set aside (`retired`), `quality(ofPrint:)`, `bringBack`. |
| `AnyRecBar/Views/ObservedParticipants.swift` | The participant roster and observed speaking times, shown in the Speakers panel or on their own before transcription. |
| `AnyRecBar/Views/AggregatorSettings.swift` | `ComparisonSettings`: "Review with a second engine" and which engines it runs. |
| `AnyRecBar/Views/WelcomeSheet.swift`, `Welcome*.swift` | Three-step first launch: recording access (two required, two optional), on-device transcription and speaker downloads, then what happens after a call (`WelcomeAfterCall`). Opens the library on completion; Help can reopen it. |
| `AnyRecBar/Views/` | `MenuPanel` and the three it switches between (`SetupPanel`, `RecordingPanel`, `OutcomePanel`), plus `SettingsWindow`, `LevelMeter`, `Notice` and `PermissionPanel`. System components throughout, except the recording page's cards and transport, which live privately in `RecordingDetail.swift`. |
| `AnyRecBar/Views/AgentSettings.swift` | Settings › AI Apps: Connect/Disconnect per app, pointed at the app's own binary, and Copy Configuration for any other client. |
| `AnyRecBar/Views/ShareButton.swift` | AppKit anchor for File → Share Files… and the list’s file export. The toolbar Share button opens the Slack picker. |
| `AnyRecBar/RecordingController+Voices.swift` | File › Import and Export Voices: the panels, the merge into the voice library, and the alert that reports the result. |
| `AnyRecBar/RecordingController+Quit.swift`, `Views/QuitWindow.swift` | Quit: waits for a recording's save, merges and background work, and lists them in the Quitting AnyRec window with Stop and Quit and Don't Quit. |
| `AnyRecBar/Compressor.swift` | Runs `Compression` over the library in the background while nothing else is happening and the Mac is on power; stops ffmpeg the moment that changes. |
| `AnyRecBar/Updates.swift` | Sparkle: Check for Updates…, the automatic-check switch, update windows held back during a recording, call or background work (offered in the panel instead), and a relaunch postponed until nothing is recorded or saved, with Stop Processing in the waiting window (`UpdateStatusWindow`). |
| `AnyRecBar/ProcessingSteps.swift` | The checklist the post-recording panel shows: saved, prepared, transcribed (and summarised), each waiting, running, done or failed. |
| `scripts/embed-sparkle.sh`, `scripts/appcast.sh` | Sparkle.framework into the bundle (XPC services dropped: not sandboxed) and signed inside out; the one-item update feed, its download signed with the EdDSA key (`SPARKLE_PRIVATE_KEY` in CI, the keychain's `anyrec` account locally). |
| `scripts/bundle-app.sh` | Wraps the binary in `AnyRec.app`: bundle id, icon, mic usage string, signature. Universal for release, native for debug. |
| `scripts/embed-whisper.sh` | Copies whisper.framework beside a binary and repoints its rpath from `.build` to `@executable_path/../Frameworks`; both build scripts source it. |
| `scripts/signing.sh` | The identity both build scripts sign with, and the ad-hoc fallback when it is absent. |
| `Formula/anyrec.rb`, `Casks/anyrec-app.rb` | Reference copies of what the tap serves. The live ones are in `homebrew-tap`. |

## Rules to keep

- Saving capture releases the recorder before merging or transcription. New Recording (once Done) clears
  only the saved panel; starting another recording never cancels pending processing.
  Job progress and failures belong to recording directories, and stale callbacks cannot
  update completed or retried jobs. Quit waits for capture and background work.
- Background processing runs at utility priority, and nothing the app does at a higher one
  waits on it. `RecordingJobs`' worker is `Task(priority: .utility)`: made from the main
  actor without one it was user-initiated, and awaiting the detached `.utility` work lifted
  that to user-initiated as well (Swift raises an awaited task to its waiter's priority).
  Parakeet's chunks, each a synchronous CoreML prediction on a thread of the shared pool,
  then filled the pool at the windows' own priority: on an M3 Pro the main actor got no
  turn for three seconds; on Intel Macs, where the chunks run on the CPU for minutes, the
  app was frozen for the whole transcription. On Intel, Parakeet also transcribes one chunk
  at a time (`ParakeetTranscriber.chunkConcurrency`); Apple silicon keeps FluidAudio's four.
- There is one recording flow, and it is `RecordingSession`. `record`, the TUI and
  the menu bar all drive it; none may grow its own start/stop/merge/transcribe.
  When two of them had one they silently diverged three ways — `record` never
  transcribed at all, the two handled a missing ffmpeg differently, and only the
  TUI pinned the default microphone as an explicit device.
- Nothing in `AnyRecKit` prints, reads a key, or words a way out of anything. It
  answers in facts — `Advisory`, `EngineReadiness`, `TranscriptionError.Remedy`,
  `PermissionHost` — and each interface words them. "⏎ on Transcript" is true of a
  terminal and of nothing else; the app says "Settings › Transcription" for the same
  `Advisory`, because it has no ⏎ and no row to press it on.
- Anything both front ends offer lives in the Kit, including the lists they offer
  it from: `stopChoices` and `transcribeChoices` are on `RecordingConfiguration`
  so a menu and a cycling row cannot drift apart. How they are *chosen* — arrow
  keys against a popup button — stays with each interface.
- `Readiness` caches the Apple language list and nothing else. Everything else it
  reports is a live check, because whisper and ffmpeg can be installed from the
  setup screen mid-session and a cached "missing" would outlive the fix.
- Errors that carry a message conform to `LocalizedError`, not just
  `CustomStringConvertible`. Anything reported through `localizedDescription`
  otherwise prints "the operation couldn't be completed" and a case number, which
  is how a microphone that could not be encoded reached the user as
  `WriterError error 1`.

## Permissions

Screen Recording and Microphone are granted by macOS to the *parent terminal
application*, not to this binary. After granting, the terminal must be
relaunched. `anyrec doctor` reports the current state.
