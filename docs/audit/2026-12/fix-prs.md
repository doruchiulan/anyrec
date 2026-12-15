# anyRec fix pull requests, 9 December 2026

**Related PRs and patches** (status on 12 Dec 2026)

- [#37](https://github.com/doruchiulan/anyrec/pull/37) "Keep signals caught until anyrec record finishes its files", draft (bug 02).
- [#38](https://github.com/doruchiulan/anyrec/pull/38) "Keep person files the voice library cannot read", draft (bug 06).
- [#39](https://github.com/doruchiulan/anyrec/pull/39) "Undo on the Speakers panel takes back only its own answer", draft (bug 12).
- [#40](https://github.com/doruchiulan/anyrec/pull/40) "Keep the end of the microphone in a ducked mix", draft (bug 09).
- [#41](https://github.com/doruchiulan/anyrec/pull/41) "Refuse a missing restricted MCP folder instead of serving the library", draft (bug 11).
- [#42](https://github.com/doruchiulan/anyrec/pull/42) "Write a refused audio buffer's time as silence", draft (bug 03).
- [#43](https://github.com/doruchiulan/anyrec/pull/43) "Keep OpenAI speaker letters of separate uploads apart", draft (bug 08).
- [#44](https://github.com/doruchiulan/anyrec/pull/44) "Keep mute and participant data when the stream dies", draft (bug 04).
- [#45](https://github.com/doruchiulan/anyrec/pull/45) "Take back an alias filed beside a refused voiceprint", draft (bug 07).
- [#46](https://github.com/doruchiulan/anyrec/pull/46) "Check duplicate speaker names against the names shown", draft (bug 05).
- [#47](https://github.com/doruchiulan/anyrec/pull/47) "Count a flat recording folder's files once", draft (bug 10).
- [#48](https://github.com/doruchiulan/anyrec/pull/48) "Read a call window element that refuses its children as a leaf", draft (bug 01).
- [Issue #1](https://github.com/doruchiulan/anyrec/issues/1): open. #48 fixes part of it.
- Repro patches: [`patches/repro/`](patches/repro/). What each fix changes: [fixes.md](fixes.md).

Twelve draft pull requests against `doruchiulan/anyrec`, one per verified bug, each on its own branch from `origin/main` at `868b55d`. Nothing was merged, tagged or released.

- Workflows checked before the first push. `release.yml` runs only on a `v*` tag or a manual dispatch. `website-demo.yml` runs on pull requests and only compiles the website demo (`swift build --product AnyRecBar -Xswiftc -DANYREC_WEBSITE_DEMO`). Nothing runs on a branch push.
- The repository has no pull request template. The bodies use the global GitHub starter, which is what the recent merged pull requests (#33 and earlier) follow.
- Tests ran with `ANYREC_VOICE_LIBRARY` pointed at an empty scratch folder, one build at a time, with build output inside each worktree.

| Bug | Pull request | Tests run | CI when I left | What the owner must decide |
|---|---|---|---|---|
| 02 signals held through finalise | [#37](https://github.com/doruchiulan/anyrec/pull/37) | `--filter 'Interrupt\|Terminal\|Record\|SummaryReport'`: 144 pass. One earlier run failed `RecordingJobsTests` on a 5 s wait under machine load; that test does not link the changed CLI target and passed on three reruns, with and without the fix. | Compile website demo: pass | Nothing. |
| 06 unreadable person file kept | [#38](https://github.com/doruchiulan/anyrec/pull/38) | `--filter 'VoiceLibrary\|Speaker\|People'`: 101 pass. | Compile website demo: pass | Whether the app should warn about a person file it skipped (not done). |
| 12 Speakers panel Undo | [#39](https://github.com/doruchiulan/anyrec/pull/39) | `--filter 'VoiceLibrary\|Speaker\|People'`: 102 pass. I added a one-line `CLAUDE.md` update describing the new Undo, which the patch lacked. | Compile website demo: pass | Undo works per person and does not merge fields or re-check the one-owner rule; accept or extend. |
| 09 ducked mix keeps microphone tail | [#40](https://github.com/doruchiulan/anyrec/pull/40) | `--filter 'Ducked\|Mix\|Mux\|Align\|Piecewise\|Echo\|AudioOnly\|Merge'`: 86 pass, real-recording check skipped (needs `ANYREC_MERGE_CHECK_DIR`). Homebrew ffmpeg 7.1.1 only. | Compile website demo: pass | Whether to check against the static ffmpeg that `FFmpegSetup` downloads before merging. |
| 11 missing restricted MCP folder refused | [#41](https://github.com/doruchiulan/anyrec/pull/41) | `--filter` on `MCPRestrictedRootTests`, `MCPToolsTests`, `MeetingReaderTests`, `AgentConnectionsTests`, `PreferencesTests` and neighbours: 54 pass. No real AI client run. | Compile website demo: pass | **Behaviour change.** An entry naming a missing folder that the app never recorded as a former library home (custom folder moved with an older build) now gets "Connection closed" until Connect is pressed again. Keep that, or keep the old fallback that fails open. `AgentConnections.swift` 455 to 456 lines, already over 300. |
| 03 refused audio buffer keeps time | [#42](https://github.com/doruchiulan/anyrec/pull/42) | `--filter 'TrackWriter\|Recorder\|Conform\|Timing\|DeviceChange\|AudioBuffers'`: 39 pass. No real recording under load. | Compile website demo: pass | Whether the extra silence fills under sustained load (each can wait up to 200 ms on the capture queue) need measuring on a real recording before merge. |
| 08 OpenAI upload letters kept apart | [#43](https://github.com/doruchiulan/anyrec/pull/43) | `--filter 'OpenAI\|AudioChunk\|Chunk\|VoiceSeparation\|ParallelTranscription'`: 14 pass, endpoint stubbed, no request left the machine. | Compile website demo: pass | Whether to follow up with joining voices across uploads by voiceprint; until then one person in both hours shows as two speakers. |
| 04 stream failure keeps mute and participants | [#44](https://github.com/doruchiulan/anyrec/pull/44) | `--filter 'RecordingSession\|Recorder\|MicrophoneLive\|Mute\|CallParticipants\|Participant'`: 58 pass. No real stream failure. | Compile website demo: pass | Whether to also keep `timing` on a stream failure, which needs `Recorder.stop` to return the summary with the failure (touches app and CLI callers). |
| 07 alias taken back after refused print | [#45](https://github.com/doruchiulan/anyrec/pull/45) | `--filter 'Alias\|Naming\|Speaker\|People\|VoiceLibrary\|Participant\|Sort'`: 139 pass. | Compile website demo: pass | **Which fix.** Taken: record the alias in `Voice.filed` (keeps alias learning for short voices). Side effect: the sort majority rename now skips such voices. Alternative: file no alias when the print is refused. |
| 05 duplicate check uses shown names | [#46](https://github.com/doruchiulan/anyrec/pull/46) | `--filter 'Duplicate\|Participant\|Attribution\|Speaker\|People\|Owner'`: 130 pass. | Compile website demo: pass | `ParticipantAttribution.swift` grows 464 to 476 lines, already over 300; split later or accept. |
| 10 flat folder counted once | [#47](https://github.com/doruchiulan/anyrec/pull/47) | `--filter 'FlatFolder\|Layout\|RecordingLibrary\|Migration\|MeetingReader\|MCPTools\|Sharing\|Share\|Inspector'`: 60 pass. | Compile website demo: pass | Nothing. |
| 01 monitor element refusing children (part of #1) | [#48](https://github.com/doruchiulan/anyrec/pull/48) | `--skip Issue1MonitorGapTests --filter` on the participant parser and label suites: 15 pass. `Issue1MonitorGapTests` **not run**: it needs an unlocked screen and the Accessibility grant; run `swift test --filter Issue1MonitorGapTests` on an unlocked Mac. | Compile website demo: pass | Run that suite before merging. Whether to do the gap-reason logging next, and the ten-minute live Teams test for the minimised-window cause. The 1,500-element cap and the window-choice cases stay open in #1. |

The only CI check on a pull request is "Compile website demo". It compiles; it does not run the tests. So the tests listed above are the only test evidence.

## Notes for the owner

- **Merge order.** All twelve apply together without conflicts. #38 (06) and #39 (12) both touch the voice library but change different code, and either can go first. Merge those two first: the bug they fix can delete voice-library data in the released app today.
- **What a user should do until then**, as the bodies of #38 and #39 say: keep a copy of `~/Library/Application Support/anyrec/voices`, do not hand-edit person files, and avoid Undo on the Speakers panel after changing people elsewhere.
- **One change beyond the patches.** In #39 I updated `CLAUDE.md`'s line on `SpeakerDesk`, which still described Undo as restoring a copy of the library. Everything else matches the fix agent's patches byte for byte.
- **A flaky test.** In the first run for #37, `RecordingJobsTests` ("Done frees the recorder…") failed on a 5 s wait while other agents' Xcode builds were loading the machine. It passed on three reruns, once without the fix, and it does not link the CLI target #37 changes. It may fail again on a busy machine.
- **Test counts** differ a little from the fix report's because the filters match suite type names and display names differently. Each row gives the filter I ran.

## Cleanup

All twelve worktrees are removed with `git worktree remove`; the branches stay, local and pushed. The root checkout is still on `main` at `2582174`, untouched. The two sibling checkouts, the installed app, recordings and the real voice library were not touched, no `anyrec` MCP tool was called, and `Issue1MonitorGapTests` was never run. My scratch folder is deleted.
