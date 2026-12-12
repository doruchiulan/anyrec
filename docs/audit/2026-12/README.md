# anyRec audit, December 2026

On 9 December 2026, agents audited anyRec at `868b55d` (`origin/main`, the 0.14.1 Homebrew merge). Two bug hunts verified twelve bugs, ten with a failing test and two by a code trace. Two are rated high: the participant monitor gaps behind issue #1 (01), and `anyrec record` leaving files that do not play after a second Ctrl-C (02). Two more, 06 and 12, can delete people from the voice library in the released app. Every bug has a fix in its own draft PR, #37 to #48, and none is merged yet; #48 fixes only part of issue #1, which stays open. Separately, an instruction audit found that `CLAUDE.md` had grown into a 125 KB change log that Codex never loaded, and open PR #49 replaces it.

PR and issue status is as of 12 December 2026.

## Reports

| File | What it is | Date | Related PRs, issues and patches |
|---|---|---|---|
| [bug-hunt.md](bug-hunt.md) | First bug hunt: issue #1 and bugs 01 to 08 in capture, participant identification and transcripts, plus ten suspicions it could not reproduce | 9 Dec 2026 | [Issue #1](https://github.com/doruchiulan/anyrec/issues/1), open. Repro patches 01 to 03 and 05 to 08. Fix PRs #37, #38, #42 to #46 and #48, all draft |
| [bug-hunt-2.md](bug-hunt-2.md) | Second bug hunt: bugs 09 to 12 in the merge, the MCP server and the Speakers panel; checks of summaries, concurrency and releases | 9 Dec 2026 | Repro patches 09 to 11. Fix PRs #39, #40, #41 and #47, all draft |
| [fixes.md](fixes.md) | The fix for each bug: what it changes, its tests, what it leaves open, and choices for the owner | 9 Dec 2026 | PRs #37 to #48, all draft. Its fix patches are not kept |
| [fix-prs.md](fix-prs.md) | The twelve draft PRs: tests run, CI, decisions left and a suggested merge order | 9 Dec 2026 | PRs #37 to #48, all draft |
| [prs.md](prs.md) | Review of PRs #9 and #10, and PR #36 built for todo #4 (a tracker todo, not a GitHub issue) | 9 Dec 2026 | [#9](https://github.com/doruchiulan/anyrec/pull/9), [#10](https://github.com/doruchiulan/anyrec/pull/10) and [#36](https://github.com/doruchiulan/anyrec/pull/36), all open |
| [instruction-audit.md](instruction-audit.md) | How Claude and Codex used the project's instructions over 30 days, and what to change | 9 Dec 2026 | [#49](https://github.com/doruchiulan/anyrec/pull/49), open. No patches |

## Bugs, patches and fix PRs

Bugs 01 to 08 come from [bug-hunt.md](bug-hunt.md), 09 to 12 from [bug-hunt-2.md](bug-hunt-2.md). Severity is the hunt's. Every fix PR is a draft.

| Bug | Severity | Repro patch | Fix PR |
|---|---|---|---|
| 01 Participant monitor gaps ([issue #1](https://github.com/doruchiulan/anyrec/issues/1)) | high | [`01-issue1-monitor-gaps.patch`](patches/repro/01-issue1-monitor-gaps.patch) | [#48](https://github.com/doruchiulan/anyrec/pull/48), one of four causes; the issue stays open |
| 02 `anyrec record` restores signals before finalising | high | [`02-record-signals-restored-before-finalise.patch`](patches/repro/02-record-signals-restored-before-finalise.patch) | [#37](https://github.com/doruchiulan/anyrec/pull/37) |
| 03 A refused audio buffer shortens the track | medium | [`03-refused-audio-buffer-shortens-track.patch`](patches/repro/03-refused-audio-buffer-shortens-track.patch) | [#42](https://github.com/doruchiulan/anyrec/pull/42) |
| 04 Mute and participant data lost when the stream dies | medium | none, trace only | [#44](https://github.com/doruchiulan/anyrec/pull/44) |
| 05 One display name on two voices | low | [`05-duplicate-display-name.patch`](patches/repro/05-duplicate-display-name.patch) | [#46](https://github.com/doruchiulan/anyrec/pull/46) |
| 06 A save deletes a person file the library could not read | medium | [`06-voice-library-deletes-unreadable-person.patch`](patches/repro/06-voice-library-deletes-unreadable-person.patch) | [#38](https://github.com/doruchiulan/anyrec/pull/38) |
| 07 An alias filed beside a refused print is not taken back | medium | [`07-alias-not-taken-back.patch`](patches/repro/07-alias-not-taken-back.patch) | [#45](https://github.com/doruchiulan/anyrec/pull/45) |
| 08 OpenAI speaker letters merged across uploads | medium | [`08-openai-diarize-letters-merged-across-uploads.patch`](patches/repro/08-openai-diarize-letters-merged-across-uploads.patch) | [#43](https://github.com/doruchiulan/anyrec/pull/43) |
| 09 A ducked mix ends with the call track | medium | [`09-ducked-mix-ends-with-call-track.patch`](patches/repro/09-ducked-mix-ends-with-call-track.patch) | [#40](https://github.com/doruchiulan/anyrec/pull/40) |
| 10 A flat recording folder is counted twice | low | [`10-flat-folder-counted-twice.patch`](patches/repro/10-flat-folder-counted-twice.patch) | [#47](https://github.com/doruchiulan/anyrec/pull/47) |
| 11 A missing restricted MCP folder serves the whole library | medium | [`11-mcp-restricted-folder-falls-back-to-library.patch`](patches/repro/11-mcp-restricted-folder-falls-back-to-library.patch) | [#41](https://github.com/doruchiulan/anyrec/pull/41) |
| 12 Speakers panel Undo restores the whole voice library | medium | none, trace only | [#39](https://github.com/doruchiulan/anyrec/pull/39) |

[fix-prs.md](fix-prs.md) suggests merging #38 and #39 first, because the bugs they fix can delete voice-library data.

## Patches

Only repro patches are kept, in [`patches/repro/`](patches/repro/). Each adds one test file and changes no source. At `868b55d` the test fails for the reason its report gives; that failure is the evidence for the bug. All ten apply to `868b55d` alone or together, in any order (checked again with `git apply --check` on 12 Dec).

To run one from the repository root at `868b55d`:

```sh
git apply docs/audit/2026-12/patches/repro/02-record-signals-restored-before-finalise.patch
ANYREC_VOICE_LIBRARY="$(mktemp -d)" swift test --no-parallel --filter <SuiteName>
```

The variable keeps the tests away from a real voice library. Patch 01 needs the Accessibility grant and an unlocked screen, and skips itself without the grant. Patch 09 needs ffmpeg and skips itself without it.

The fix PRs add the same test files, so a repro patch does not apply on top of its fix. The fix patches themselves are not kept. Each one is the diff of its PR, except that #39 also updates a line of `CLAUDE.md`.

Not kept in the repo: the fix patches, hunt logs, raw test output, scripts and agent briefs.
