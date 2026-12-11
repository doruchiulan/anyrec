# AnyRec

macOS tool that records a call as separate tracks (one window or display, system audio, microphone) with ScreenCaptureKit, merges them, and can write a speaker-labelled transcript. Requires macOS 15.2 or later.

Three targets over one library:

- `Sources/AnyRecKit`: the whole application (`Capture`, `Session`, `Transcription`, `Library`, `Sharing`, `MCP`, `Readiness`).
- `Sources/anyrec`: the CLI and the terminal UI.
- `Sources/AnyRecBar`: `AnyRec.app`, with the library window and the menu bar helper.

Swift 6 in language mode 5, SwiftPM, swift-testing. `docs/architecture.md` describes ffmpeg, whisper.cpp, FluidAudio and the file map.

## Commands

```sh
swift build                    # debug
swift test                     # the ANYREC_LIVE_* suites call remote services and stay off unless the owner asks
swift build -c release
scripts/release.sh <ver>       # universal, signed: CLI tarball + app DMG + sha256s
scripts/bundle-app.sh          # dist/AnyRec.app, for testing
./.build/debug/anyrec doctor   # permissions and engine state
./.build/debug/anyrec speakers --download   # the 22 MB speaker models, no terminal UI needed
```

Releases follow `docs/github-releases.md`. Write `release-notes/X.Y.Z.md` before tagging. The release workflow fails without it.

## Standing rules

- Never replace, quit or relaunch `/Applications/AnyRec.app` unless the owner asks for that install. Build to `dist/` and say it is ready.
- The repository is public. Keep real names, meeting titles and anything said in a call out of code, tests, docs, commit messages and PRs. Use invented names.
- The owner's recordings and voice library are real meetings. Open them only when the task needs a real recording and the owner asked for it. Point a replay at a copy with `ANYREC_VOICE_LIBRARY`.
- Never commit captures (`*.mov`, `*.mp4`, `*.m4a`) or keys. The one key the tool reads is the user's own, from `OPENAI_API_KEY` or `~/Library/Application Support/anyrec/openai-key`.
- Work items are GitHub issues. `docs/ideas.md` holds ideas nobody has committed to.
- The PR that changes behaviour updates the topic doc listed below. This file changes only when a rule changes. History belongs in git and the release notes, not here.

## Rules that span the code

Architecture

- `AnyRecKit` is the only shared library. Anything two front ends need goes there, and the front ends never depend on each other.
- The Kit never prints, reads a key or words a message. It returns facts (`Advisory`, `EngineReadiness`, `TranscriptionError.Remedy`, `PermissionHost`) and each front end words them.
- There is one recording flow, `RecordingSession`, and one transcription pass, `TranscriptPass`. The CLI, the TUI and the app drive them. None grows its own.
- Remembered choices and preferences belong to `AnyRecBar`, not the Kit.
- Errors that carry a message conform to `LocalizedError`.

Files

- `RecordingLayout` is the only code that knows a recording folder's layout. Reads fall back to the old flat layout. Writes always use the new one.
- Migration only moves files. It never deletes user data and never overwrites a destination.
- `microphone.m4a` and `system-audio.m4a` are masters and are never rewritten.
- Everything in `Cache/` is derived, deletable, and keyed to the audio it was computed from.

Capture

- All stream outputs share one serial queue, which is why `Recorder` needs no locks. All writers start at the same timestamp.
- A device change never restarts the session or ends the recording. A stream that stops because its window closed has ended the recording, not failed it.
- A capture target is a window or a display, never an application.
- There is no capture-time echo cancellation. Do not add it back without solving what removed it in 0.7.2.
- Meters read the buffers already going to disk. Never add a second audio tap.
- Quit and signals wait for the writers to finalise, in the TUI and in the app.

Processing

- Background work runs at utility priority, and nothing at a higher priority awaits it.
- One engine run covers the mix of both tracks, never one run per track. Engines get the speech regions, never the gaps.
- Speaker attribution is per line, never per voice. The owner is never two speakers.
- Mute and call detection come from the call app, never from the audio. A detected call is offered, not recorded, unless automatic recording is on.
- A voice print is filed only by the owner's own action.

Privacy and downloads

- Nothing leaves the machine unless asked for by name (`--engine openai`, review, `--summarize`), and each of those says where the data goes.
- Nothing is installed or downloaded unless asked for, and the size is shown first. A downloaded model appears at its final path only after its sha256 matches.
- The OpenAI key is never stored and never appears in an error.
- For shared meetings the original stays in the owner's library, publishing is one-way, and no file in a team folder is opened before it has downloaded.

App

- The app uses system components and follows the macOS HIG.
- `RecordingController` and `StatusItem` belong to the app delegate, never to a view. Views do no work in `init` or in a body that redraws often.
- Setting an engine up must work without a terminal.
- macOS grants Screen Recording and Microphone to the app bundle for `AnyRec.app`, and to the parent terminal for the CLI. `anyrec doctor` reports the state.

## Before you change an area, read its doc

Each doc ends with the rules that area must keep.

| Area | Doc |
|---|---|
| Targets, file map, tech stack, permissions | `docs/architecture.md` |
| Capture, writers, device changes, frames | `docs/capture.md` |
| Alignment, echo, loudness, mute, merge, compression | `docs/audio-mix.md` |
| Recording folder layout, migration, caches | `docs/recording-folder.md` |
| Engines, transcript layers, review, summary | `docs/pipeline.md`, `docs/transcript-aggregation.md` |
| Speakers, voice library, People panel | `docs/participant-identification.md`, `docs/participant-identification-rules.md` |
| Menu bar, library window, welcome, call detection | `docs/app-ui.md` |
| Terminal UI | `docs/tui.md` |
| Sync and shared meetings | `docs/sharing.md` |
| MCP server | `docs/mcp.md` |
| Signing, notarisation, Homebrew, Sparkle | `docs/github-releases.md` |
