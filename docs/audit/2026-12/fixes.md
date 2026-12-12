# anyRec fixes, 9 December 2026

**Related PRs and patches** (status on 12 Dec 2026)

- The fix patches named below are working files, not kept in the repo. Each fix is a draft PR, and every bug has one.
- 01: [#48](https://github.com/doruchiulan/anyrec/pull/48) "Read a call window element that refuses its children as a leaf", draft. Part of [issue #1](https://github.com/doruchiulan/anyrec/issues/1), which stays open.
- 02: [#37](https://github.com/doruchiulan/anyrec/pull/37) "Keep signals caught until anyrec record finishes its files", draft.
- 03: [#42](https://github.com/doruchiulan/anyrec/pull/42) "Write a refused audio buffer's time as silence", draft.
- 04: [#44](https://github.com/doruchiulan/anyrec/pull/44) "Keep mute and participant data when the stream dies", draft.
- 05: [#46](https://github.com/doruchiulan/anyrec/pull/46) "Check duplicate speaker names against the names shown", draft.
- 06: [#38](https://github.com/doruchiulan/anyrec/pull/38) "Keep person files the voice library cannot read", draft.
- 07: [#45](https://github.com/doruchiulan/anyrec/pull/45) "Take back an alias filed beside a refused voiceprint", draft.
- 08: [#43](https://github.com/doruchiulan/anyrec/pull/43) "Keep OpenAI speaker letters of separate uploads apart", draft.
- 09: [#40](https://github.com/doruchiulan/anyrec/pull/40) "Keep the end of the microphone in a ducked mix", draft.
- 10: [#47](https://github.com/doruchiulan/anyrec/pull/47) "Count a flat recording folder's files once", draft.
- 11: [#41](https://github.com/doruchiulan/anyrec/pull/41) "Refuse a missing restricted MCP folder instead of serving the library", draft.
- 12: [#39](https://github.com/doruchiulan/anyrec/pull/39) "Undo on the Speakers panel takes back only its own answer", draft.
- Repro tests: [`patches/repro/`](patches/repro/), from [bug-hunt.md](bug-hunt.md) and [bug-hunt-2.md](bug-hunt-2.md). Bugs 04 and 12 have none.

All twelve bugs have a patch. For 01 (issue #1) the patch fixes one of the four mechanisms, and its test could not run in this session. Nothing was pushed, committed to `main` or opened as a pull request.

- Base: `origin/main` at `868b55d`, unchanged after `git fetch`, so the hunt's failing tests applied as they were.
- Patches: `NN-fix-*.patch` (working files, not kept in the repo; each fix is in its PR, listed above), one per bug, each with its test. Each passed `git apply --check` on a clean `868b55d`, and I built and tested each one alone before saving it.
- All twelve together: they apply in any order with no conflict. With all of them applied, `swift test --no-parallel` passes 674 tests (28 + 559 + 87): the baseline's 655 plus 19 new. I skipped the Accessibility suite from 01 in that run. It opens a window on screen and cannot read it in this session (see 01).
- 06 and 12 both touch how the voice library is saved. They change different code (06 changes `save`, 12 adds `VoiceLibrary+Undo.swift` and changes the Speakers desk) and neither depends on the other.
- Tests ran with `ANYREC_VOICE_LIBRARY` pointed at an empty scratch folder. The OpenAI test (08) runs against a local stub and refuses to send audio unless the stub answered first. No model or transcription API was called.

## What to decide or check before shipping

- **11 changes behaviour for some users.** An AI-app entry that names a `--recordings` folder that no longer exists now gets served the library only if that folder was the old Desktop folder, the default folder, or a folder that Settings › Change… moved the recordings out of. Only builds with this patch record those moves. Someone who moved a custom folder with an older build has an entry that stops working ("Connection closed") until they press Connect again in Settings › AI Apps. That is the price of not serving a restricted client the whole library. Say if you would rather keep the old fallback for this group.
- **07 has a choice in it.** I followed the hunt test's expectation: the alias stays and gets recorded so a rename can take it back. The other option was to file no alias when the print is refused.
- **01 needs a run on an unlocked Mac.** Run `swift test --filter Issue1MonitorGapTests` with the Accessibility grant. It puts a small window in a screen corner for about four seconds.
- **Voice-library data in the released app.** 06 and 12 can delete people from the library until the fix ships. Before then, a user should keep a copy of the voice library folder, `~/Library/Application Support/anyrec/voices` (a Finder copy, or the app's `.anyrecvoices` export), before naming speakers. They should not hand-edit person files. On the Speakers panel they should avoid Undo after changing people elsewhere (People section, Settings, the CLI, or another transcription finishing). Recordings merged with a ducked mix before 09 have already lost the end of the microphone in the merged file. The separate tracks are kept when the merge was refused, but not when it was kept at a shorter length.
- Two files the patches touch were already over the 300-line limit and grow a little: `ParticipantAttribution.swift` (464 to 476, patch 05) and `AgentConnections.swift` (455 to 458, patch 11). I did not split them, since the brief said no refactoring.

## 02, signals held through finalise

`Interrupt.wait` is now an instance method. `anyrec record` creates the watch, waits on it, and keeps it alive until `session.stop` has finalised the tracks.
- Files: `Sources/anyrec/Interrupt.swift`, `Sources/anyrec/RecordCommand.swift`, test `Tests/AnyRecTests/InterruptFinaliseTests.swift` (the hunt's test, moved to the new API).
- Tests: `Interrupt` suite 2/2 pass.
- Not covered: the test checks the watch survives `wait`; nothing drives `RecordCommand.run` itself, which needs a live capture. If `session.stop` throws, the watch is released then, which is harmless since the command exits.
- Patch: `02-fix-record-signals-held-through-finalise.patch` (working file, not kept in the repo). The fix is in [#37](https://github.com/doruchiulan/anyrec/pull/37).

## 06, unreadable person file survives a save

`save` still removes the files of people the caller removed, but only files that decode as a person. A file `load` could not read was never in the library, so its absence is no longer treated as a removal.
- Files: `Sources/AnyRecKit/Transcription/VoiceLibrary.swift`, test `Tests/AnyRecKitTests/VoiceLibraryUnreadableFileTests.swift`.
- Tests: the new suite passes; the 96 tests matching voice library, speaker and people suites pass.
- Not covered: an unreadable file stays invisible to the app (no warning). A person added by another writer while a caller holds an old copy is still deleted by that caller's save (hunt suspicion 6); that needs `save` to know what it loaded, a larger change.
- Patch: `06-fix-voice-library-keeps-unreadable-person.patch` (working file, not kept in the repo). The fix is in [#38](https://github.com/doruchiulan/anyrec/pull/38).

## 12, Speakers panel Undo takes back only its own answer

Each answer on the Speakers desk now records the library before and after it. Undo loads the library as it is now and calls the new `VoiceLibrary.takeBack(from:to:)`, which puts back only the people that answer changed, and only if nobody changed them again since. People added, forgotten or edited by anyone else since the answer are left alone.
- Files: new `Sources/AnyRecKit/Transcription/VoiceLibrary+Undo.swift`, `Sources/AnyRecBar/Views/SpeakerDesk.swift`, new test `Tests/AnyRecKitTests/VoiceLibraryUndoTests.swift`.
- Tests: written first. With `takeBack` replaced by the old behaviour (restore the snapshot whole) both tests fail: the person added by another writer is deleted and the forgotten one comes back. With the fix both pass; the 78 speaker-related tests pass.
- Not covered: the desk itself has no test (it needs a live `RecordingController`); the logic sits in the Kit and is tested there. Undo works person by person, so if someone else touched the same person after the answer, Undo leaves that person as is rather than merging fields. It does not enforce the one-owner rule if another writer moved the owner flag in between.
- Independent of 06: different code, each patch applies alone and both apply together.
- Patch: `12-fix-speaker-undo-takes-back-only-its-answer.patch` (working file, not kept in the repo). The fix is in [#39](https://github.com/doruchiulan/anyrec/pull/39).

## 09, ducked mix keeps the end of the microphone

The ducked graph splits the call into a key and the call itself, and now pads the key with `apad`, so `sidechaincompress` runs until the microphone ends instead of stopping with the call track. The echo check's microphone-only graph gets the same padding.
- Files: `Sources/AnyRecKit/MixPlan.swift`; four exact graph strings in `Tests/AnyRecKitTests/MixPlanTests.swift` and `TrackAlignmentTests.swift` updated; new `Tests/AnyRecKitTests/DuckedMixLengthTests.swift` (the hunt's test).
- Tests: `Ducked mix length` 4/4 pass with ffmpeg 7.1.1 from Homebrew (it skips without ffmpeg). The 85 tests in the mux, mix plan, mix decision, alignment, piecewise, echo and audio-only suites pass.
- Not covered: checked only against the Homebrew ffmpeg on this machine, not the static build `FFmpegSetup` downloads. Recordings already merged without the tail stay as they are.
- Patch: `09-fix-ducked-mix-keeps-microphone-tail.patch` (working file, not kept in the repo). The fix is in [#40](https://github.com/doruchiulan/anyrec/pull/40).

## 11, a missing restricted MCP folder is refused

`MCPTools.root` falls back to the library only when the missing folder is where the library used to be: the old Desktop folder, the default folder, or a folder that Settings › Change… moved the recordings out of. The app now records that last kind in a new preference, `formerRecordingsFolders`. Any other missing folder is passed through, so `MeetingReader` refuses to start, as the CLI already does. Settings › AI Apps uses the same rule, so such an entry no longer shows as plain "Connected".
- Files: `Sources/AnyRecKit/MCP/MCPTools.swift`, `Sources/AnyRecKit/MCP/AgentConnections.swift`, `Sources/AnyRecBar/AnyRecBarApp.swift`, `Sources/AnyRecBar/Preferences.swift`, `Sources/AnyRecBar/RecordingController.swift`, `Sources/AnyRecBar/Views/AgentSettings.swift`, the rule in `CLAUDE.md`; tests: the hunt's `Tests/AnyRecKitTests/MCPRestrictedRootTests.swift`, and `AgentConnectionsTests.swift` updated to the new rule plus two cases for an unknown missing folder.
- Tests: the 51 MCP, agent-connection and meeting-reader tests pass.
- Not covered, and a behaviour change the owner should weigh: someone who connected an AI app with a custom folder named in the entry, and later moved the recordings with a build older than this fix, has no record of that move. Their entry now stops serving ("Connection closed") instead of quietly serving the new library. Reconnecting in Settings › AI Apps fixes it, because Connect writes plain `mcp`. `AgentConnections.swift` was already 455 lines; this adds three, it does not split the file.
- Patch: `11-fix-mcp-missing-restricted-folder-refused.patch` (working file, not kept in the repo). The fix is in [#41](https://github.com/doruchiulan/anyrec/pull/41).

## 03, a refused audio buffer keeps its time

`TrackWriter` moves the track's clock on only for a buffer it actually wrote. After a refused buffer, or one that could not be converted to the track's format, the next buffer fills the hole with silence, even when it is under the 50 ms gap tolerance.
- Files: `Sources/AnyRecKit/TrackWriter.swift`, test `Tests/AnyRecKitTests/TrackWriterRefusedBufferTests.swift` (the hunt's).
- Tests: the new test passes (run twice); the 36 tests in the track writer, recorder, conformer, timing and device-change suites pass.
- Not covered: a refused stretch is now written as silence and listed in `timing` as a gap, like a device switch. Under sustained load every refusal leads to a fill, and `fill` already waits up to 200 ms per silent piece for the input on the capture queue, so heavy load could block that queue more often than before. I have not measured that on a real recording. Hunt suspicion 2 (a writer that fails mid-recording is never reported) is separate and not touched.
- Patch: `03-fix-refused-audio-buffer-keeps-time.patch` (working file, not kept in the repo). The fix is in [#42](https://github.com/doruchiulan/anyrec/pull/42).

## 08, speaker letters of separate OpenAI uploads kept apart

A new `UploadLetters` keeps the first upload's letters and gives each later upload's letters ones no earlier upload used, so speaker A of the second hour becomes, say, C instead of merging with A.
- Files: `Sources/AnyRecKit/Transcription/OpenAITranscriber.swift`, new `Sources/AnyRecKit/Transcription/UploadLetters.swift`, test `Tests/AnyRecKitTests/OpenAIDiarizeUploadsTests.swift` (the hunt's, plus a guard: a request with no audio must be answered by the stub before anything else is sent, so a stub that fails to register cannot upload audio).
- Tests: the new test passes with the endpoint stubbed (no request left the machine); the 14 OpenAI, chunking and voice-separation tests pass.
- Not covered: the same unknown person who speaks in both hours now shows as two speakers. Naming one of them, or a voiceprint match against the library, names that letter only. Joining the two by voiceprint is the second half of the hunt's direction and is not done. The claim that the API restarts its letters per request still rests on the code's own comment.
- Patch: `08-fix-openai-upload-letters-kept-apart.patch` (working file, not kept in the repo). The fix is in [#43](https://github.com/doruchiulan/anyrec/pull/43).

## 04, mute and participant data kept when the stream dies

`finishCapture` now writes `microphone-live.json` and `call-participants.json` before it asks the recorder to finalise, so the throw from `Recorder.stop` after a stream failure no longer skips them. The ordering lives in a small static `RecordingSession.finish`, which takes the stop as a closure so a test can drive it without a live stream.
- Files: `Sources/AnyRecKit/Session/RecordingSession.swift`, new test `Tests/AnyRecKitTests/RecordingSessionStreamFailureTests.swift`.
- Tests: the new test was written first against the old order (evidence written after `stop`) and fails there with both files missing; with the fix it passes. The 16 session, recorder, mute and participant tests pass.
- Not covered: the timing (`recording.json`'s `timing`) is still lost on a stream failure, because it comes from the summary that `Recorder.stop` throws away. Keeping it means having `stop` return the summary with the failure in it, which changes its callers in the app and the CLI.
- Patch: `04-fix-stream-failure-keeps-mute-and-participants.patch` (working file, not kept in the repo). The fix is in [#44](https://github.com/doruchiulan/anyrec/pull/44).

## 07, an alias filed beside a refused print is taken back

When the library refuses a voice's print (under 20 s of speech) but files the call window's name as an alias, the naming now records that alias in `Voice.filed`. A later rename then takes it back through the existing `takeBack` and `VoiceLibrary.retract`.
- Files: `Sources/AnyRecKit/Transcription/SpeakerNames.swift`, test `Tests/AnyRecKitTests/AliasTakenBackTests.swift` (the hunt's).
- Tests: both tests pass; the 133 naming, speaker, people, voice-library, participant and sort tests pass.
- Choice made: the hunt offered two directions. I first tried "file no alias when the print is refused"; the hunt's own test expects the alias to be filed and then taken back, and that keeps the alias learning for short voices, so I used "record it in `filed`". Side effect: such a voice now has `filed` set, so `SpeakerEditing+Sort`'s majority rename, which only acts on voices with no `filed`, leaves it alone. That matches what `filed` means (this naming put something in the library), but it is a behaviour change.
- Patch: `07-fix-alias-taken-back-after-refused-print.patch` (working file, not kept in the repo). The fix is in [#45](https://github.com/doruchiulan/anyrec/pull/45).

## 05, one display name no longer lands on two voices

The duplicate check now compares the names each voice can end up shown under. For a voiceprint match with no conflict that includes the call window's name, which `showDisplayNames` puts on it at the end. A second voice that only the window named then gives that name up, as the code's own rule says.
- Files: `Sources/AnyRecKit/Transcription/ParticipantAttribution.swift`, test `Tests/AnyRecKitTests/DuplicateDisplayNameTests.swift` (the hunt's).
- Tests: both pass; the 130 participant, attribution, speaker, people and owner tests pass.
- Not covered: `ParticipantAttribution.swift` was 464 lines and is now 476; it was already over the 300-line limit and this does not split it.
- Patch: `05-fix-duplicate-check-uses-shown-names.patch` (working file, not kept in the repo). The fix is in [#46](https://github.com/doruchiulan/anyrec/pull/46).

## 10, a flat folder is counted once

`RecordingLayout.files(in: .top)` lists only the files whose place is the top level. A flat folder's tracks, data and cache files are still listed under their own places, as before, so each file appears once.
- Files: `Sources/AnyRecKit/RecordingLayout.swift`, test `Tests/AnyRecKitTests/FlatFolderCountTests.swift` (the hunt's).
- Tests: both pass; the 76 layout, library, migration and meeting-reader tests pass.
- Patch: `10-fix-flat-folder-counted-once.patch` (working file, not kept in the repo). The fix is in [#47](https://github.com/doruchiulan/anyrec/pull/47).

## 01, issue #1: what is fixed and what still needs a live call

Fixed: an element whose children read fails is now read as a leaf. Before, one such element threw away the whole poll, including a mute button and tiles already read. `children(of:)` returns no children on any failed read, and the walk goes on.
- Files: `Sources/AnyRecKit/ParticipantAccessibility.swift`; test `Tests/AnyRecKitTests/Issue1MonitorGapTests.swift`, cut down from the hunt's to the harness check and the refusing-element test. The other three tests cover mechanisms this patch leaves alone and would fail.
- Tests: not verified. This shell holds the Accessibility grant, so the suite runs instead of skipping. But the harness check fails at `868b55d` too: the stand-in window cannot be read from this session, probably because the display was locked or asleep. The hunt ran the same test at night on an unlocked session. The 15 parser and monitor unit tests pass.
- Patch: `01-fix-monitor-element-refusing-children-read-as-leaf.patch` (working file, not kept in the repo). The fix is in [#48](https://github.com/doruchiulan/anyrec/pull/48).

Not fixed, with reasons:
- The 1,500-element cap. Keeping a partial tree when the budget runs out looks easy, but the roster is the union of every poll. A big window whose tiles sit past the cap would give a roster that always misses those people. `ParticipantAttribution.onlyOther` would then name every call line after the one other person it did read, which is worse than a gap. A safe fix marks observations from a truncated read and keeps them out of roster-based inference. That changes `CallParticipants` and the attribution code, so it is not a contained change. The same risk applies in theory to the leaf fix above, if an element that holds tiles refuses its children on every poll. The known trigger (AppKit's zoom button) is a control with no children.
- The minimised window, the same-frame window and the other-Space window. Which window to follow when the picked one is minimised needs a capture of Teams' small meeting view from a live call. The hunt's ten-minute test call (start a recording, share your screen, watch whether the meeting window goes to the Dock) still settles the likely cause.
- Storing a reason with every gap (the hunt's first suggestion) is not done. It would make the next long gap explain itself and is worth doing before the live test.

## Turning one patch into a branch and a pull request

From the repository root, with `NN-name` the patch:

```sh
git fetch origin
git worktree add -b fix/NN-name .worktrees/fix-NN-name origin/main
cd .worktrees/fix-NN-name
git apply NN-name.patch  # working file, not kept in the repo
ANYREC_VOICE_LIBRARY="$(mktemp -d)" swift test --no-parallel
git add -A && git commit -m "Fix: <one line>"
git push -u origin fix/NN-name
gh pr create --fill --base main
```

If `origin/main` has moved, use `git apply --3way` and rerun the tests. Patches 06 and 12 can go in either order.

## Cleanup

The worktree `.worktrees/fixes-20261209`, its build output and the branch `fixes/20261209` are removed. The root checkout is still on `main` at `2582174` with no changes. The installed app, recordings, the real voice library and the two sibling checkouts were not touched. Sixteen empty `anyrec-mux-*` folders appeared in the user temp folder during my runs. They are most likely from the mux tests, which seem to leave an empty work folder behind. The installed app could also have made them, so I left them.
