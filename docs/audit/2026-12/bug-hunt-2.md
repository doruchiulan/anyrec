# anyRec bug hunt 2, 9 December 2026

**Related PRs and patches** (status on 12 Dec 2026)

- 09, ducked mix ends with the call track: repro [`09-ducked-mix-ends-with-call-track.patch`](patches/repro/09-ducked-mix-ends-with-call-track.patch); fix [#40](https://github.com/doruchiulan/anyrec/pull/40) "Keep the end of the microphone in a ducked mix", draft.
- 10, flat folder counted twice: repro [`10-flat-folder-counted-twice.patch`](patches/repro/10-flat-folder-counted-twice.patch); fix [#47](https://github.com/doruchiulan/anyrec/pull/47) "Count a flat recording folder's files once", draft.
- 11, restricted MCP folder falls back to the library: repro [`11-mcp-restricted-folder-falls-back-to-library.patch`](patches/repro/11-mcp-restricted-folder-falls-back-to-library.patch); fix [#41](https://github.com/doruchiulan/anyrec/pull/41) "Refuse a missing restricted MCP folder instead of serving the library", draft.
- 12, Undo restores the whole voice library: no repro patch (trace only); fix [#39](https://github.com/doruchiulan/anyrec/pull/39) "Undo on the Speakers panel takes back only its own answer", draft.
- Suspicions 1 and 2: no PR or patch.
- What each fix changes: [fixes.md](fixes.md).

Four bugs verified, three with a failing test and one with a trace. The worst of them hits speakerphone calls: the mix that ducks the microphone cuts off the end of what you said, and with a larger track offset the merge is refused. The MCP server is read-only, but the app's copy of it serves the whole library when a restricted folder is missing. Nothing was fixed, pushed or filed, and the installed app, recordings and voice library were not touched.

- Base commit: `868b55d` (`origin/main`).
- Worktree: `.worktrees/bug-hunt-20261209b`.
- Patches: [`patches/repro/`](patches/repro/), numbered from 09. Each adds one test file and applies to `868b55d` with `git apply`.

## Verified bugs

| Id | Severity | Area | What is wrong | Where | Patch | Direction of a fix |
|---|---|---|---|---|---|---|
| 09 | medium | Merge, speaker-bleed mix | When the mix ducks the microphone, it ends where the call track ends. The alignment trim shortens the call track, so a speakerphone call loses the end of the microphone, silently up to 0.5 s and with the merge refused beyond that. | `AnyRecKit/MixPlan.swift:123-128`, `:165` | [`09-ducked-mix-ends-with-call-track.patch`](patches/repro/09-ducked-mix-ends-with-call-track.patch) | Pad the key input (`apad` on `[key]`, or `[call]` split after padding to the microphone's length) so `sidechaincompress` runs to the longer input. |
| 11 | medium | MCP server | The app binary's `mcp --recordings <folder>` serves the whole library when that folder is missing at launch, so a client restricted to a subset (as `docs/mcp.md` recommends) can read every meeting. | `AnyRecKit/MCP/MCPTools.swift:21-24`; `AnyRecKit/MCP/AgentConnections.swift:41-46` | [`11-mcp-restricted-folder-falls-back-to-library.patch`](patches/repro/11-mcp-restricted-folder-falls-back-to-library.patch) | Fall back only when the requested folder is a previous location of the library (recorded by the app when it moves recordings), else refuse to start like the CLI. |
| 12 | medium | Voice library, Speakers panel | Undo on a recording's Speakers panel writes back the whole voice library as it was before that answer, so it reverts every library change made since by anyone else and deletes people added since. | `AnyRecBar/Views/SpeakerDesk.swift:173-180`, `:187`; `AnyRecKit/Transcription/VoiceLibrary.swift:481-483` | none, trace below | Keep what the answer changed (the print, alias and person it filed, as `SpeakerNames` already records in `Voice.filed`) and take back only that, as `VoiceLibrary.retract` does. |
| 10 | low | Library | An unmigrated flat recording folder is counted twice in the library's size and listed twice in the inspector. | `AnyRecKit/RecordingLayout.swift:139-153`; `AnyRecKit/Session/RecordingLibrary.swift:69`; `AnyRecBar/Views/RecordingInspector.swift:154` | [`10-flat-folder-counted-twice.patch`](patches/repro/10-flat-folder-counted-twice.patch) | In `files(in: .top)`, list only the names whose place is `.top`. |

### Detail

**09, the ducked mix ends with the call track.** `sidechaincompress` stops when either of its inputs ends, and the ducked graph feeds the microphone through it keyed on the call. `amix=duration=longest` cannot bring back what the compressor already cut. The test runs the real `Muxer.mux` and `AudioMix.build` on generated tones, with `mix.json` saying the microphone bleeds:

- Call track 3 s, microphone 6 s: the merge is refused ("the merged audio runs 3.01 s, not 6.00 s"), and the transcript's `mix.wav` is 3 s long.
- Both tracks 6 s, system track measured 0.51 s late: the merge is kept at 5.51 s. The last half second of the microphone is gone, with no error.
- Control: the same 3 s and 6 s tracks with the matched mix give a 6 s file.

Why it happens on real calls: a ducked mix is chosen when the microphone hears the call, which is a speakerphone call, and that is the case where the track offset can be measured. A positive offset becomes `atrim=start=<offset>` on the call track (`MixPlan.swift:165`), so the call track ends early by the offset. `TrackAlignment.swift:5-11` records a real speakerphone Slack call where the system track trailed the microphone by 510 ms, and a Teams call at 60 ms. Offsets are accepted up to ±2 s (`TrackAlignment.swift`). So on such a call the transcript always loses the last `offset` seconds of what you said, and the merge is refused once the offset passes about 0.5 s (`MergeVerification.audioTolerance`). A refused merge keeps the original files (`CapturedRecording.swift:19-20`). The 3 s case also needs ScreenCaptureKit to stop delivering system audio before the recording stops, which I could not confirm or rule out. `TrackWriter` does not pad a track to the stop time (`TrackWriter.swift:240-251`). A fresh agent tried to disprove this and found the alignment trigger above.

**11, a restricted MCP folder falls back to the whole library.** `docs/mcp.md:47` says: "Use a separate recordings folder to restrict which meetings the client can read", and line 45 says the folder must exist. The CLI (`anyrec mcp`) keeps that promise: `MeetingReader.init` refuses a missing folder. The app binary does not. `MCPTools.root` returns the app's library whenever the folder after `--recordings` is not there, and logs nothing. The test points `MCPTools.root` at a missing folder and lists meetings from what it returns: it gets the library and the library's meeting. Settings › AI Apps then shows such an entry as plain "Connected", because `AgentConnections.serves(like:)` counts an entry with a missing folder as the app's own. The fallback is deliberate (an existing test and a `CLAUDE.md` rule, added so entries pointing at an old library location keep working), but it cannot tell an old library path from a restricted subset. Reaching it needs a hand-edited client entry, because Connect and Copy Configuration write plain `mcp` with no folder; the folder then has to be missing at launch, for example on a volume that is not mounted. A fresh agent tried to disprove this and confirmed it.

**12, Undo restores the whole voice library.** Trace only. A test would need the app's `SpeakerDesk` with a live `RecordingController`, and `undo` saves to the default voice library folder.

1. A recording's page is open in the library window. Its `SpeakerDesk` lives as long as the page shows that recording (`RecordingDetail.swift:80-83`).
2. You name a speaker. `perform` first stores `snapshot()` (`SpeakerDesk.swift:201`), which holds `VoiceLibrary.load()`, the whole library as it is now (`:179`). The naming then files the print and alias.
3. The library then changes some other way while the desk stays alive. Picking People in the library window's sidebar swaps only the middle column and keeps the recording's desk (`LibraryWindow.swift:192-195`), so Forget, Same Person, Import… or This Is Me there (`LibraryPeople.swift:37-124`) all count. So do Forget in the separate Settings window (`SpeakerSettings.swift:46`), `anyrec speakers` in a terminal, and a transcription of another recording that finishes and saves what it learned. Nothing clears `history` when the library changes, and the Undo button has no timer (`PeoplePanel.swift:23`, `:53`).
4. You press Undo. `undo()` calls `last.library.save()` (`SpeakerDesk.swift:187`). `save` writes every person in the snapshot and deletes every `.json` that is not in it (`VoiceLibrary.swift:481-483`).
5. Result: a person added in step 3 is deleted with all their prints, a forgotten person comes back, and any other edit since the snapshot is reverted. Up to 20 answers are kept (`:202`), so the snapshot can be old. Expected: Undo takes back only what that answer changed. `CLAUDE.md` describes Undo as working from a snapshot of the layers and the library, and says nothing about reverting other writers. A fresh agent tried to disprove this and found the People-section path above.

**10, flat folder counted twice.** `RecordingLayout.files(in: .top)` lists every file in the folder itself. A flat folder keeps its tracks, data and cache files there, and `files(in: .tracks)`, `.data` and `.cache` also pick them up from the same place. `RecordingLibrary.entry(at:)` and the inspector add up all places. The test: a flat folder with three files totalling 3,300 bytes reports 6,600 bytes, and listing every place gives each name twice. The app migrates every folder once per launch before it reads the library, so this needs a folder that stays flat: one with a file that could not be moved (`RecordingMigration.swift:63` ignores the error), or one put into the library folder while the app runs, for example restored from a backup or copied from another Mac. That one shows doubled until the next launch, because `reloadLibrary` does not migrate. The busy-folder skip cannot cause it, because nothing is busy at launch. The inspector does not remove duplicates, and its `ForEach` then gets duplicate ids. A fresh agent tried to disprove this and confirmed the reachable paths above.

## The MCP server is read-only

It holds as read-only. I established that three ways:

1. No call on the server path writes. I searched `Library/MeetingReader.swift`, `MeetingQueries.swift`, `MeetingResult.swift`, `MCP/MCPTools.swift`, `MCPArguments.swift`, `TolerantTransport.swift` and `anyrec/MCP/MCPCommand.swift` for every file-changing API (`write`, `createDirectory`, `removeItem`, `moveItem`, `copyItem`, `replaceItem`, `setAttributes`, `createFile`, write handles, `Shell.run`, `Process`). None appears. The helpers it calls (`RecordingInfo.read`, `TranscriptStore.selection` and `activeTranscript`, `RecordingLayout.readURL` and `files(in:)`, `RecordingLibrary.isRecording` and `started`, `RecordingTranscript.render`, `Summary.named` and `staleness`) only read. None of the 25 `RecordingLayout.writeURL` callers, the one helper that creates folders, is reachable from it.
2. The existing tests pass at `868b55d`: every query leaves a layered meeting byte for byte unchanged, and a flat folder beside a migrated one leaves the root's file tree unchanged.
3. Paths: a meeting id must be a single path component not starting with a dot, the folder must sit directly in the root and not be a symlink, and every artifact goes through one reader that refuses names with separators and any file whose resolved path differs. Tool arguments are checked against the schema, with unknown names refused.

What it can return beyond the request is bug 11, plus two small things I dropped (below).

## Suspicions not reproduced

1. A summariser that never exits blocks Quit for good. `Shell.run` waits on the child with no deadline and ignores task cancellation (`AnyRecKit/Shell.swift:55-60`). `LLMClient` adds none (`AnyRecKit/Transcription/LLMClient.swift:19-31`), the app cannot cancel a summary, and quitting waits for every summary task (`AnyRecBar/RecordingController.swift:989`). The folder also shows "Writing summary…" until the child exits. Blocked: I have no evidence that `claude`, `gemini` or `codex` hang in this mode. I could not substitute a hanging fake, because `Shell.path` checks the Homebrew and system folders before `PATH`, so a test risked starting a real CLI.
2. Suspicion 6 of the first report, two writers of the voice library, is likely within the app too. A transcription loads the library before speaker separation, which takes minutes, and saves its copy when it finishes (`learn` in `AnyRecKit/Transcription/TranscriptionService+Speakers.swift:14`, loaded at `:21`). A name you give on the main actor during that window would be overwritten, and a person you add would be deleted, because `save` removes files it did not write. The People panel, Settings and the CLI each load, change and save in one step, so they lose changes only to such a long-held copy, or to bug 12. Blocked: reproducing it means interleaving a real transcription run with a naming. I ran out of budget before building that test.

## Checked and dropped

- Summaries: `Summary.parse` takes the text between the first `{` and the last `}` and needs `overview`, so truncated or chatty output is refused, not saved as complete. The summary's staleness stamp is taken from the transcript as it was when the summary started, so a name changed while it runs is reported as stale. Nothing to reproduce.
- MCP: a search with a participant or date filter still returns warnings, which carry folder names, from meetings the filter excluded (`MeetingQueries.swift:96-98`). Folder names are titles a client can list anyway, so this widens nothing.
- MCP: `RecordingLibrary.started` and the `rec-` id lookup read `recording.json` without the confined reader, so a symlinked `recording.json` can still supply a start date. Planting a symlink needs write access to the library, and only a date comes back.
- Suspicion 7 of the first report (a display name two library people answer to counts as agreement with a voiceprint): when the voiceprint's person is one of the two, the name supports that match and the voiceprint has chosen between them. With no voiceprint, `VoiceLibrary.person(answering:)` returns nobody for a name two people answer to (`VoiceLibrary.swift:192-195`). Behaves as intended.
- Concurrency: one run of the full suite under Thread Sanitizer (`swift test --sanitize=thread --no-parallel`, 662 tests) reported no race. The only failures were my seven new tests. Reading `Recorder`, every field is touched on its owning queue (`queue` for writers and timing, `devices` for the stream and route), with cross-queue reads going through `sync`.
- Release: both reference recipes and the live tap name 0.14.1 with checksums that match the published DMG and tarball and the release's `SHA256SUMS`. The workflow checks the tag against the source version, builds Info.plist from the same version, requires notarisation, verifies the packages before publishing and refuses to replace a release. `CFBundleVersion` equals the marketing version, so the appcast's `sparkle:version` compares correctly. I ran no script. The cask caveat still names `call.mp4`, which merges are no longer called. That is cosmetic.

## Coverage

Covered:

- Merge: `MixPlan`, `MixDecision`, `Muxer`, `MergeVerification`, `AudioMix`, `RecordingLayout`, `RecordingMigration`, and the size and file list in `RecordingLibrary` and the inspector.
- MCP: `MeetingReader`, `MeetingQueries`, `MeetingResult`, `MCPTools`, `MCPArguments`, the app binary's `mcp` entry, and the part of `AgentConnections` that decides which folder is served.
- Summaries: `SummaryPass`, `Summarizer`, `LLMClient`, `Summary.parse`, `publishSummary`, `Shell.run`, and how `RecordingController` starts summaries and waits for them on quit. No model was called. Nothing used the network apart from downloading the public 0.14.1 release files to hash them, and reading the tap's two recipe files with `gh api`.
- Concurrency: the Thread Sanitizer run, a read of `Recorder`'s queues, and the voice library's writers.
- Release: every script in `scripts/` read and traced, `.github/workflows/release.yml`, both recipes here and in the live tap. None was run.

Not covered:

- `AnyRecBar` beyond the summary task, the Speakers desk and the voice library writers: call auto-recording, the reminder, updates, sharing and Slack.
- `SharedMeeting` and `MeetingSync` (team sharing).
- `EchoCheck` and `TrackAlignment`'s measurement itself, beyond the sign of the offset.
- `scripts/test-mcp.py` was not run, because it needs a built CLI started as a subprocess. The reader it drives is covered by the unit tests.

## How the work was done

I hunted alone. Each verified bug went to a fresh Opus agent told to disprove it, one at a time. The agent on 09 found the alignment trigger, which made the bug more serious. The agents on 10 and 11 confirmed them and narrowed how 10 is reached. The agent on 12 confirmed it and found the People-section path. The three patches apply to a clean `868b55d` alone and together. Under the Thread Sanitizer run they fail as described, and every other test passes.

To run one: apply it, then `ANYREC_VOICE_LIBRARY=<an empty folder> swift test --no-parallel --filter <Suite>`. The suites are `DuckedMixLengthTests`, `FlatFolderCountTests` and `MCPRestrictedRootTests`. 09 needs ffmpeg and skips itself without it.
