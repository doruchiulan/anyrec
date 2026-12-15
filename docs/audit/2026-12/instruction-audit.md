# Instruction audit: anyRec

**Related PRs and patches** (status on 12 Dec 2026)

- [#49](https://github.com/doruchiulan/anyrec/pull/49) "Replace CLAUDE.md with a short AGENTS.md and topic docs", open. It does recommendations 1 and 2, ignores `.worktrees/` and replaces example names in the moved text (parts of 3 and 5). Its description does not name this audit.
- [#9](https://github.com/doruchiulan/anyrec/pull/9) and [#10](https://github.com/doruchiulan/anyrec/pull/10), which recommendation 6 says to merge or close: both open.
- No issues or patches.

9 Dec 2026. Analysis only, nothing changed. Global files were read at 02:58 EET (`~/.claude/CLAUDE.md` 5,914 bytes and `~/.codex/AGENTS.md` 7,295 bytes, both modified 7 Dec; `~/AGENTS.md` 4,897 bytes, 21 Nov).

The short version: `CLAUDE.md` is a 125 KB change log that only Claude writes and only Claude receives. Codex, which ran every feature since 2 Dec, gets none of it. About 11 KB of it is rules.

## What I measured

All work ran in one Mainframe chat (opened 21 Oct) that switched provider nine times. I read all 314 messages you wrote in the window (193 to Claude, 121 to Codex) and analysed the rest by script.

| Layer | Sessions | Model calls | Input tokens |
|---|---|---|---|
| Claude orchestrator segments | 3 | 2,203 | 938M, 426K per call on average |
| Claude delegated children (Mainframe) | 12 | 795 | 169M |
| Claude built-in subagents | 6 | 131 | 20M |
| Codex orchestrator, since 9 Nov | 2 files | 2,649 | 412M, 98.7% cached |
| Codex delegated child | 1 | 42 | 2.9M |

Not opened: one Codex Desktop session that tested the MCP against your meetings.

Summary runs. The 575 `anyrec-summary` directories are the app's own summariser: one session each, one Sonnet 5.5 call, no tools, 65 MB in total (482 in November, 93 in December). Each loads only `~/.claude/CLAUDE.md`, so your PR and worktree rules ride along with every meeting summary. Median context is 11.4K tokens, 5.9M cache-write tokens in all, and 78 of 574 calls returned an error stub. Codex ran 418 more (156 still on disk): each carries `~/.codex/AGENTS.md` plus about 68K characters of Codex instructions, memory and skill list, 31.6K input tokens per run. They are left out of everything below.

## What was used

- Claude sessions load `~/.claude/CLAUDE.md` and the project `CLAUDE.md` (18 of 21 sessions; the three `web-fetch` subagents load nothing). `MEMORY.md` loaded in 6.
- Codex loads `~/.codex/AGENTS.md` and nothing from the project, because there is no `AGENTS.md`. It ran `cat CLAUDE.md` 7 times since 9 Nov, each capped at 2,900 to 8,000 output tokens, so it never saw more than about a quarter of the file. It never read the Claude memory folder.
- `CLAUDE.md` is written far more than it is cited. Claude made 55 edit calls to it across 16 sessions. In 1,453 assistant text and thinking blocks it is mentioned 106 times; 4 cite a rule to justify a decision and at least 68 are about updating it. Silent compliance is not measurable, so treat 4 as a floor.
- A bounded task touches about half of it. Across 15 child and subagent sessions, the files a task touched map to a median 48% of the file's topic text (range 0 to 76%, counted generously).
- Docs: `CLAUDE.md` links only `docs/ideas.md`. Claude agents still found `participant-identification.md` (24 calls, 6 sessions), `mcp.md` (12), `pipeline.md` (9), `github-releases.md` (5) and `transcript-aggregation.md` (5).
- Skills: Claude invoked 4 in 30 days (`artifact-diagramming`, `merging-pr-queue`, `todos`, `unslop`, once each). Codex read `unslop` 41 times, `apple-app-release` 32, `impeccable` 24, `mpocock` 15, `apple-hig` 10, `ui-design` 7.
- Agents: `fable` twice (it ran on `claude-fable-5-1`), `core-dev` once (Sonnet 5.5), `web-fetch` three times (Haiku 5.5). Never dispatched: `reviewer`, `quality-reviewer`, `qa`, `test-writer`, `planner`, `product-manager`, `investigator`, `todo-triager`, `lane-stamp`, `ui-dev`.
- Never used by anyone: `pipeline`, `live-qa`, `code-review`, `code-audit`, `feature-recorder`. Claude never loaded `apple-app-release`, though it ran releases 0.7.0 to 0.11.0, 0.12.0 and 0.12.1, or a design skill during three redesigns of the People panel.
- Hooks: none. `hooks` is null in `~/.claude/settings.json` and the project has no `.claude/`.

## Redundant

- The echo-cancellation decision is written three times: `CLAUDE.md` lines 327 to 341, a 3.3 KB memory note, and `docs/ideas.md`. The memory note links `[[track-alignment-offset]]`, which does not exist.
- The release-notes rule is in memory, in `docs/github-releases.md` step 2, and enforced by `release.yml` line 48. The check in CI is the one that works.
- `CLAUDE.md` repeats the docs. Speakers take 24.6 KB there beside a 16.7 KB `participant-identification.md`; MCP takes 2.6 KB beside a 7.3 KB `mcp.md`.
- The file table is 27 KB for 120 rows and covers 163 of 252 source files. Thirteen rows over 400 bytes hold 7.4 KB of rules that belong elsewhere.
- Briefs restate house rules. Of 19 briefs (110 KB), 13 say "Read CLAUDE.md" to children that already have it loaded, 11 repeat cautions about your real recordings, 9 say "do not revert", 7 say "Do not commit, push, branch, tag or release".

## Causes wrong decisions

1. Codex works without the project rules, and the file drifts when it does. Codex shipped PRs #21 to #35 on 2 and 3 Dec (import, rename, translation, speaker recognition for imports, new mode labels): 40 source files changed, `CLAUDE.md` untouched since 28 Nov. Lines 530 and 538 still describe "Record Window"; that string no longer exists in `Sources` on `origin/main`, which says "Audio & Video".
2. The global design rule built and removed a design system in 25 hours. On 21 Nov `~/.codex/AGENTS.md` said "Use a CI check on UI projects and make it a required check". Codex added `design/`, an artboard renderer and a required check in PR #2 (about 45 tool calls). PR #8 removed them on 22 Nov, from another session, and the rule was rewritten the same hour.
3. Worktrees beside the repo had no rule to break. One Codex session ran `git worktree add ... ../anyrec-website-audit-fixes` on 22 Nov 02:40 UTC and `.../anyrec-call-banner-icon` on 23 Nov 08:34 UTC, then nine more on 2 and 3 Dec. Claude made four on 27 Nov (`../anyrec-mix-volume` and others). Codex's base prompt suggests "creating isolated worktrees / checkouts". The `.worktrees/` rule is absent from the global Claude file as loaded on 27 Nov and from Codex's copy of 22 Nov; both files have it now. The two survivors belong to PRs #9 and #10, open for 16 days. Their work is recorded only inside that session, since Codex passed them as `workdir` and no session started there. `.worktrees/` is not in the project `.gitignore`.
4. Real meeting data reaches a public repo and no instruction says otherwise. The repo is public. Agents made 193 Claude and 49 Codex tool calls into the recordings and voice-library folders, and one subagent called `mcp__anyrec__list_meetings`. `CLAUDE.md` names colleagues or a real meeting on lines 174, 199, 302, 990, 1005, 1006, 1125 and 1126, and quotes speech from calls on 1189, 1249 and 1254. Names also appear in 17 test files. An agent noticed on 20 Nov and replaced only the names in its own diff.
5. Corrections land where the other provider cannot see them. On 27 Nov you asked agents not to reinstall the app until you say so, and that became a Claude memory note. Codex ran the next nine releases without it. I found no Codex reinstall afterwards, so no harm yet.
6. Work tracking is undefined. On 20 Nov you asked for a GitHub task and said you were not sure where work items are tracked. The repo has one issue, `docs/ideas.md`, and lists typed into chat.

## Wastes time and tokens

- One chat for seven weeks. The Claude orchestrator re-read 426K tokens per call on average and reached 969K. You ran `/compact` by hand 8 times between 20 and 28 Nov. Each provider switch handed over 16 KB and dropped between 351 and 5,837 history items.
- `CLAUDE.md` itself: 34.9K tokens today (0.281 tokens per character, fitted on 11 child sessions), 37% of a new session's 94K-token first call. Calls times size came to 81.6M tokens, 7.2% of Claude input. Edits re-inject a full copy mid-session: 16 times, and context grew 22K to 38K tokens each time I checked.
- Growth: 48.6 KB on 27 Oct, 92.2 KB on 15 Nov, 124.7 KB on 28 Nov. By a keyword count, 192 of the 559 invariant sentences (47% of the bytes) carry measurements or past-tense history. That figure is approximate.
- PR ceremony without review: 32 merged PRs, median 4 minutes open, none reviewed, 16 of them release or Homebrew bumps. Twenty-six releases in 30 days, two PRs each since 21 Nov.
- Startup overhead: 59K tokens per Claude session before `CLAUDE.md`, including a 33.8K-character skill list that is mostly for other projects.

## Contradictions

| Topic | One source | Another |
|---|---|---|
| Permissions | `CLAUDE.md` Permissions: grants go to the parent terminal | Line 656: TCC grants to the app bundle; line 1225: four grants in the welcome window |
| Recording labels | `CLAUDE.md` 530, 538: "Record Window" | `origin/main`: "Audio & Video" (PR #33) |
| Speakers UI | Line 174: never say voice, speaker or Call; line 1052: People panel replaced it | Line 1059: "What follows describes the older panel and still holds"; rows 170 and 175 still say Speakers panel |
| Worktrees | Global rule: `<repo>/.worktrees/<slug>` | Two checkouts beside the repo; `.worktrees/` not ignored |
| Pull requests | Global: write for a reviewer, 150 to 300 words | 32 PRs, 0 reviews, median 4 minutes |
| Reinstall | Claude memory: never replace the installed app unasked | Invisible to Codex; Commands section silent |
| Design artifact | Global, 21 Nov: required CI check on UI projects | Global, 22 Nov: only where one exists |
| Haiku | `~/AGENTS.md`: never use Haiku | `web-fetch` ran on Haiku 3 times; that file is not loaded |
| File size | `~/.codex/AGENTS.md`: 300 lines per file | 13 of 252 Swift files exceed it, the largest 1,013 lines |
| Root checkout | `main` at the repository root | 30 commits behind `origin/main` |

## What I would change in order

1. Cut `CLAUDE.md` to rules and give Codex the same file through an `AGENTS.md` symlink.

| Section now | Size | Proposal | Size after |
|---|---|---|---|
| Overview | 1.2 KB | Keep, trim | 1.0 KB |
| Tech Stack | 1.5 KB | Keep the stack; move model sizes and paths to `docs/pipeline.md` | 0.8 KB |
| Commands | 0.4 KB | Add the test skip flag, dev build versus install, and a pointer to the release doc | 1.2 KB |
| Architecture intro | 0.5 KB | Keep | 0.5 KB |
| File table | 27.0 KB | Replace with a 12-row directory map; fold the 13 long rows into topic docs; drop the rest | 1.2 KB |
| Invariants | 93.3 KB | Keep about 30 one-line rules that span topics, plus an index of "before changing X, read Y" | 4.5 KB |
| Permissions | 0.2 KB | Rewrite for CLI and app | 0.4 KB |
| Conventions | 0.5 KB | Add items 3 and 4 below | 1.2 KB |
| Total | 124.7 KB, 34.9K tokens | | 10.8 KB, about 3K tokens |

2. Move the detail to docs read on demand, and delete history while moving. Git and the release notes already hold it. Keep one "why" clause per rule.

| Destination | Topic | Arrives from `CLAUDE.md` |
|---|---|---|
| `docs/participant-identification.md` (exists) | Speakers, voice library, People panel | 24.6 KB |
| `docs/app-ui.md` (new) | Menu bar, library window, welcome, call detection | 23.8 KB |
| `docs/audio-mix.md` (new) | Alignment, echo, loudness, mute, merge, compression | 17.2 KB |
| `docs/pipeline.md`, `transcript-aggregation.md` (exist) | Engines, layers, review, summary | 14.9 KB |
| `docs/capture.md` (new) | Stream, writers, device changes, frames | 11.7 KB |
| `docs/sharing.md` (new) | Sync and shared meetings | 7.6 KB |
| `docs/recording-folder.md` (new) | Layout, migration, caches | 6.8 KB |
| `docs/github-releases.md` (exists) | Signing, notarisation, Homebrew, Sparkle | 4.9 KB |
| `docs/mcp.md` (exists) | MCP server | 2.6 KB |
| `docs/tui.md` (new) | Terminal UI | 2.6 KB |

   Savings: 32K tokens off every call. A child session averaged 66 calls, so about 2.1M fewer cache-read tokens per child and a first call of 62K instead of 94K. Replaying the last 30 days (3,122 calls) at today's size saves about 100M tokens, 9% of Claude input. A task that reads its topic docs gives some back: for the median task about 11K tokens, so the net is about 21K per call.

3. Put the standing rules in the repo: never replace `/Applications/AnyRec.app` unasked, worktrees in `.worktrees/` (and ignore it), where work items go, and that the repo is public so no real names or call content go into code, tests, docs or commits. Then delete the two feedback memory notes.
4. State who updates docs: the PR that changes behaviour updates the topic doc, whichever provider wrote it. `CLAUDE.md` changes only when a rule changes.
5. Scrub the names from `CLAUDE.md` and the tests.
6. Merge or close PRs #9 and #10, remove the two checkouts, and pull the root checkout.
7. Make a release one command and one PR, with no reviewer prose on version bumps.
8. Start a new chat per feature instead of switching provider inside one.
9. Run the summariser CLIs without user instructions, memory and skills.
