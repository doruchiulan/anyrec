# anyRec: PRs #9 and #10, and todo #4

**Related PRs and patches** (status on 12 Dec 2026)

- [#10](https://github.com/doruchiulan/anyrec/pull/10) "Use the AnyRec app icon in the call reminder", open.
- [#9](https://github.com/doruchiulan/anyrec/pull/9) "Download the Mac installer directly from the homepage", open.
- [#36](https://github.com/doruchiulan/anyrec/pull/36) "Save a translated transcript as a Markdown file", open.
- Todo #4 is an item in the project's todo tracker, not a GitHub issue.
- No patches.

Done on 9 December 2026. `origin/main` was at 868b55d (0.14.1 Homebrew recipes). I merged, closed and released nothing.

## PR #10, app icon in the call reminder

**Verdict: still needed. Merge it.**

- Evidence: `CallReminderView.swift` on `main` still draws `Image(systemName: "waveform.circle.fill")` in teal. The PR swaps it for `NSApp.applicationIconImage`.
- The checkout at `../anyrec-call-banner-icon` was clean. I merged `origin/main` into `fix/call-banner-icon` (merge commit 67732f3) and pushed it.
- Conflict: only `website/assets/banner.png`. #33 recaptured that image with the new "Audio Only" / "Audio & Video" labels, and this branch recaptured it with the new icon and the old "Record" label. Both were half right. I kept main's image so the website doesn't go back to the old label. The PR now changes one Swift file (4 lines).
- Follow-up: the website banner still shows the waveform. Recapture it from the demo app (`website/CAPTURE.md`) after merging. I didn't, because the capture needs screen recording.
- Checks: `swift test` passed 655 tests (three runs: 542, 87 and 26). GitHub reports the PR as mergeable.
- I updated the description's Validation and Visual evidence sections to match the new diff. The rest is unchanged.

## PR #9, direct installer download on the homepage

**Verdict: still needed. Merge it if you accept updating three links on every release.**

- Evidence: the homepage on `main` has no direct DMG link. The PR makes the header, opening section and install section download the DMG, and also reworks the page layout.
- The checkout at `../anyrec-website-audit-fixes` was clean. I merged `origin/main` into `website/download-and-preview` (merge commit 2df821b) and pushed it.
- Conflict: one line in `website/index.html`, the reminder screenshot. I kept the branch's full-size screenshot `aria-label` and main's alt text. I also changed two things the merge didn't flag:
  - The branch's new reminder copy said "choose Record or Audio Only". It now says "Audio & Video or Audio Only", matching #33.
  - All three download links pointed at `v0.11.2/AnyRec-0.11.2.dmg`. They now point at `v0.14.1/AnyRec-0.14.1.dmg`, which returns HTTP 200.
- Checks: 655 Swift tests and 13 release-script tests (`scripts/tests/test-release.py`) passed. `html-validate` reported only that it wants an uppercase doctype, and main's page gets the same report. I didn't re-run the earlier Chrome width checks, so the screenshots linked in the PR predate the merge.
- The cost: every release has to update three versioned URLs and redeploy the site (the PR adds that step to `docs/github-releases.md`). Nothing automates it, so the site went stale three releases in a row while this PR was open. A `releases/latest/download/AnyRec.dmg` link would need a version-free asset name, and the release script doesn't produce one today.
- I updated the description: the release link now points at 0.14.1, and Validation gained a paragraph about the merge. Everything else was kept.

## Todo #4, the user request

**What main already had.**
- Recording buttons: #33 ("Name both recording formats explicitly", merged 3 December, shipped in 0.14.1) renamed the second button from "Record" to "Audio & Video", next to "Audio Only". The same names now appear in the reminder, menu bar panel, notifications and settings. The button request was dated 2 December, so the colleague probably saw the old labels. I built nothing for the buttons. If he still finds 0.14.1 unclear, there are two cheap options:
  1. (Recommended) Add SF Symbol icons to the two reminder buttons, `waveform` for Audio Only and `video` for Audio & Video, and keep the current text.
  2. Add a short secondary caption under each, such as "sound only" and "sound and picture", where there's room (menu bar panel, not the 500 pt reminder).
  
  Check with him first that he's on 0.14.1.
- Translated transcript: main saved translations as `translation.json` inside the recording and offered only a **Copy Translation** button. The button already copied Markdown, but there was no file export.

**What I built.** PR #36: https://github.com/doruchiulan/anyrec/pull/36 (branch `feature/translated-transcript-markdown`)
- A **Save Translation as Markdown…** button beside Copy Translation. It opens a save panel with a sanitized file name such as `<title> (English).md` and writes the same layout as `Transcript.md`. Its pattern follows the existing Export Voices panel.
- `TranscriptTranslation.document(of:title:)` in AnyRecKit produces the file name and Markdown. Copy and save both use it. The header used to read "transcribed by translation". It now reads "transcribed by <engine>, translated into <language>" and keeps the transcript notes.
- Checks: `swift test` passed 656 tests, one of them new. `swift build` was clean.
- Gap: I didn't launch the app, so nobody has seen the button or the save panel yet. The PR says so. The worktree is removed. The local branch remains.

**Notion speaker matching.** The todo also says matching speaker voices from Notion didn't work for him. There are no details: no version, steps or error. I didn't investigate it. It needs a reproduction from him before anyone can act on it.

## What to do
- #10: merge, then recapture `website/assets/banner.png`.
- #9: merge if you're fine with updating the links each release. Otherwise close it and keep the layout work for later.
- #36: open a translated recording in the app, try Save, then merge.
