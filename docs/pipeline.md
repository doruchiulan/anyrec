# Recording, transcription and summary

Stopping a recording, or closing its captured window, finalises its three tracks and
frees the recorder. Everything after that runs in a background queue, one recording at
a time, keyed by its folder; the next call can be recorded meanwhile. The app,
`anyrec transcribe`, `anyrec record --transcribe` and the terminal UI all run the same
Kit pass, `TranscriptPass`.

```mermaid
flowchart TD
    Stop["Stop or window closed: finalise tracks, write microphone-live.json and call-participants.json, release capture"] --> Decide
    Manual["Generate / Regenerate Transcript"] --> Prepare

    Decide["Decide the mix once: envelopes for bleed, ebur128 loudness → mix.json"] --> Merge["Merge into the named file, verify, delete screen.mov (reads mix.json)"]
    Decide --> Prepare

    subgraph Pass["TranscriptPass · runs alongside the merge"]
        Prepare["Prepare: mix.wav from mix.json; speech regions from the track envelopes"] --> Engines["Chosen engine; with review + second engine, the comparison engines too, in parallel"]
        Engines --> Attribute["Me vs call from the two track envelopes"]
        Attribute --> Diarize["Diarize the mix (diarization.json, keyed by the mix's hash)"]
        Diarize --> Identity["Voiceprints vs library; call-window evidence; owner's voice back to Me; Call lines named"]
        Identity --> Sources["Publish: one source per engine run + speakers layer → selected"]
        Sources --> Review{"Review on?"}
        Review -->|Yes| Wording["Wording review: 30-line patches, 3 at a time"]
        Wording --> Names["Resolve competing names"]
        Names --> Layer["Wording layer + new speakers layer → selected"]
        Review -->|No| Summary
        Layer --> Summary{"Summary on?"}
        Summary -->|Yes| Write["Summary by label, with its basis → selected"]
    end

    Write --> Shown["Shown: Markdown, SRT, app, MCP — rendered from the layers"]
    Summary -->|No| Shown
    Shown --> Owner["Owner names a voice / accepts a correction → speakers layer only"]
```

## Stages, in order

1. **Capture ends** (`RecordingSession.finishCapture`). Writes `Tracks/screen.mov`,
   `Tracks/system-audio.m4a`, `Tracks/microphone.m4a`, `Data/microphone-live.json` (when the call could
   hear the microphone) and `Data/call-participants.json` (what the call window showed).
   The recorder is released before anything below starts.
2. **Mix decision** (`MixPlan.decided(for:)`). Decodes both track envelopes (shared,
   and remembered for the rest of the pass), checks bleed, measures each track with
   ffmpeg `ebur128=peak=true` (both at once, and only when the microphone does not
   bleed), and writes `Cache/mix.json`, keyed to the tracks' and `microphone-live.json`'s
   size and modification time. A later run reads it instead.
3. **Merge and transcript, side by side** (`RecordingJobs`).
   - **Merge** (`Muxer`): reads `mix.json`, copies the video from `screen.mov` (or, on a
     re-merge, from the merged file) and writes the merged file named from `recording.json`;
     once AVFoundation confirms every frame and the whole mix are there, it is moved into
     place, its name recorded in `recording.json`, and `screen.mov` deleted. A video's
     audio is then stream-copied into the `.m4a` of the same name beside it.
   - **Transcript** (`TranscriptPass`):
     1. *Prepare*: builds `mix.wav` (16 kHz mono, scratch) from the same plan; speech
        regions come from the mix's envelope worked out from the two track envelopes.
     2. *Recognise*: the chosen engine. With review and "Review with a second engine",
        the comparison engines run on the same mix concurrently.
     3. *Attribute*: each line to "Me" or the call from which track was louder.
     4. *Diarize*: FluidAudio over the mix, or `diarization.json` when its SHA-256 of
        the mix matches.
     5. *Identity*: voiceprints against the library; call-window evidence per voice
        (agreement, alias, conflict, fused voice); the owner's own voice given back to
        "Me" where the microphone spoke; "Call" lines named from the window.
     6. *Publish*: one `transcript-<engine>-<UUID>.json` per engine run (never
        rewritten) and a `speakers-<UUID>.json`, selected in `Data/transcription.json` (all under `Data/Transcripts/`); `Transcript.md` at the top of the folder is rendered from it.
        The transcript is usable from here.
     7. *Review* (opt-in): wording patches in sections, three in flight; then competing
        names resolved. Writes `wording-<UUID>.json` and a new speakers layer, selected
        together. A failure is recorded in the wording layer; the source stays.
     8. *Summary* (opt-in): written from the transcript as it reads now, unnamed
        speakers by label, with the digest and names it was written from, as
        `summary-<…>.json` and `.md`, selected.
4. **Afterwards**. Naming a voice or accepting a speaker correction rewrites the
   speakers layer and nothing else, then re-renders the Markdown, SRT and the summary's
   Markdown. The summary is never dropped; it is marked stale when the words, who said
   them, or a name it used changed, and can be refreshed.

What reads what: Markdown, SRT, the app's transcript and MCP results are all rendered
from the selected source + speakers layer + wording layer (`RecordingTranscript`).
Generations written before layers (`transcript-…`, `voices-…`, `review-…` selected
together) and older recordings without a selection read the same way and are moved
into layers only when the owner changes something.

## Timings

Measured on a 76-minute Slack call (M3 Pro, Parakeet, no review): preparation went
from 230 s to 30 s, the whole transcript from 331 s to 138 s, and a regeneration with
the mix decision and diarization kept from 331 s to 36 s. In the app the merge used to
measure the tracks again (another ~186 s) and ran before the transcript; it now reads
`mix.json` and runs beside it.

## Review and speakers

Settings › Transcription has the engine switches, **Review transcripts with an LLM**,
the review provider, **Review with a second engine** with the engines it runs, and the
Speakers section. Review sends transcript text to the chosen provider; a checked OpenAI
comparison engine uploads audio. Details are in
[transcript-aggregation.md](transcript-aggregation.md) and
[participant-identification.md](participant-identification.md).

## Implementation

[RecordingSession](../Sources/AnyRecKit/Session/RecordingSession.swift) finalises
capture. [RecordingJobs](../Sources/AnyRecBar/RecordingJobs.swift) decides the mix and
runs the merge beside [TranscriptPass](../Sources/AnyRecKit/Session/TranscriptPass.swift).
[MixDecision](../Sources/AnyRecKit/MixDecision.swift) keeps the mix.
[TranscriptionService](../Sources/AnyRecKit/Transcription/TranscriptionService.swift)
prepares audio and recognises speech.
[ParticipantAttribution](../Sources/AnyRecKit/Transcription/ParticipantAttribution.swift)
names voices. [TranscriptStore](../Sources/AnyRecKit/Transcription/TranscriptStore.swift)
and [TranscriptLayers](../Sources/AnyRecKit/Transcription/TranscriptLayers.swift) keep
and render the layers. [SummaryPass](../Sources/AnyRecKit/Session/SummaryPass.swift)
writes the summary.
[TranscriptTranslation](../Sources/AnyRecKit/Transcription/TranscriptTranslation.swift)
translates the current transcript batch by batch. A cancelled pass returns
`TranscriptOutcome.cancelled`: whisper stops through its abort callback, Parakeet and
OpenAI at their next step, a provider's process on SIGTERM, and nothing is published after
the stop. What was published before it (the engine's transcript, when review was running)
stays selected. A cancelled translation keeps no partial translation.

## Rules to keep

- The merge and the transcript run side by side once the mix is decided; neither needs
  the other's output.
- Transcription is a separate, optional pass over files that are already closed.
  It must never be able to fail a recording: `TranscriptPass` returns a
  `TranscriptOutcome` rather than throwing, and the interface points at
  `anyrec transcribe`. It is also why `RecordingSession.stop` and
  `.transcript()` are two calls and not one — the TUI hands raw mode back in
  between, so the engines report into a normal terminal.
- One engine run, over the mix of both tracks — never one run per track. Two
  independent runs produce two timelines that only appear comparable: an engine
  handed a quiet track invents sentences to fill it and stamps them with
  plausible times, and interleaving those against real ones scrambles the call.
  Ordering has to come from audio the engine heard whole.
- A transcript is layers, each a file recording what it was built from: sources
  (`transcript-<engine>-<UUID>.json`, one per engine run, never rewritten), speakers
  (`speakers-<UUID>.json`: per-line speakers when they differ from the source, voices,
  decided suggestions), wording (`wording-<UUID>.json`: review changes to specific
  lines, what was compared, suggestions, failures) and the summary (with its basis).
  `Data/transcription.json` selects one of each (all in `Data/Transcripts/`); files are complete before they are
  selected and nothing selected is deleted, so older versions stay viewable ("View
  Sources" lists every source). Naming a voice, accepting one speaker correction or
  re-running review changes one layer — the summary is no longer dropped by a
  correction. The app and MCP render from `RecordingTranscript`; the only Markdown kept is
  `Transcript.md` and `Summary.md` at the top of the folder, rewritten whenever the
  selection or a layer changes. There are no per-generation `.md`/`.srt` files and no kept
  SRT: `TranscriptStore.srt(in:)` renders the current transcript's subtitles on demand.
  Generations from before layers and recordings without a selection read unchanged and
  are migrated (their transcript becomes the source, their summary stays selected) only
  when the owner changes something. Regeneration uses the background queue without
  capturing or merging again, leaves the previous selection on failure, and never
  changes the default engine. A review used to embed every engine's transcript in each
  review file and republish a whole generation per correction.
- The speaker models are the documented exception to the checksum rule: they are
  several files each, fetched by FluidAudio from a pinned revision over HTTPS with
  a size check, and only from `SpeakerSetup.fetch` — the setup screen's Speakers
  row, Settings, or `anyrec speakers --download`. Transcription runs with
  `ModelHub.offlineMode` on and can never download. The flag is one per process, so it
  is only switched through `ModelNetwork`: the welcome window runs the speaker models'
  and Parakeet's downloads side by side, and the speaker models finishing used to switch
  the network off under Parakeet, which then read as never downloaded.
- Every engine is handed the speech regions, and none of them may be handed the
  gaps. whisper is the one that needs it most — without VAD its first segment
  spans the leading silence and starts at 0 — but the hosted models hallucinate
  over room tone too. Engines running their own detection ignore the argument.
- The on-device engine is Parakeet, and `auto` reaches for it first: Parakeet when its
  model is here, whisper once its model is, Apple's engine after that
  (`TranscriptionOptions.localOrder`, also the new-install default and the comparison
  order). It needs
  nothing installed — choosing it *is* the request for its model, so picking Parakeet
  in the panel or Settings starts the download, with the size on the choice, and ffmpeg
  comes with it when there is none, because the mix the engine is handed is made with
  ffmpeg. Parakeet tells the language itself, so none is detected for it beforehand,
  and the transcript carries none unless one was given. It is handed the whole file —
  a TDT model does not invent over silence as whisper does — and a line placed where
  nobody was speaking is dropped. Its words come with times and no lines; a line ends
  at a sentence end after a moment, at a pause of most of a second, or at twenty
  seconds, so attribution is never averaging two speakers. Whisper stays for its 99
  languages, and nothing about it is installed either: whisper.cpp is linked in as the
  xcframework its CI publishes on its nightly `b####` builds (the tagged releases carry
  none), pinned by build number and checksum in `Package.swift`, and only its model is
  downloaded. The framework is dynamic, so every binary that links the Kit ships with
  `whisper.framework` beside it — `Contents/Frameworks` in the app, `Frameworks` next
  to `bin` in the CLI tarball, which the formula installs into the prefix — with the
  rpath repointed from `.build` and the framework signed with the same identity, or the
  hardened runtime refuses to load it. Homebrew is needed for nothing.
- ffmpeg is fetched, not installed: a static GPL build from ffmpeg-static's releases,
  pinned by version and checksum per architecture, into the app's own tools folder,
  which `Muxer.ffmpegPath` tries after the package managers' paths. It has to be made
  executable and have the quarantine attribute removed, or Gatekeeper refuses to run
  what a download brought.
- Review knows the call, not just its section. One pass over the whole transcript
  (sampled evenly past 60k characters) gives a topic and the terms its speakers used,
  spelled as meant; with the owner's vocabulary (Settings › Transcription, `--vocabulary`),
  the roster, the title and the app it is the `CallSheet` every section carries, a few
  hundred tokens, never the whole call per section. A garbled spelling of a listed term
  counts as evidence ("autoricord" → "auto-record"); a smoother phrase still does not.
  On a Parakeet-only Romanian call the review went from no changes to fixing the product
  terms; with Whisper compared it fixed 19 of 26 lines. A failed topic pass reviews without it.
- Parakeet's lines are cut where the call starts or stops talking (`CallTurns`), as well as
  at sentence ends and pauses: turns flip with neither, and "Audio only." / the far end's
  sentence / "Păi nu…" came back as one line that all went to Me. Lines, never single words,
  are dropped for falling outside speech.
- Review cannot fail structurally. A reply is a patch (`changes`: id and text of the lines
  the model changed); a missing line is unchanged and an id outside the section is
  ignored. A section with no usable reply keeps its lines and is recorded by range; the
  review fails only when no section could be used. Name-conflict resolution is a
  separate step that runs whether or not wording succeeded. Both long real calls lost
  their whole review to one section that did not restate all thirty lines exactly.
- Nothing leaves the machine unless it was asked for by name. `--engine openai`,
  review and `--summarize` are the only ones that do, and each says where the text or
  audio goes wherever it is offered. A comparison engine is OpenAI only when it is both
  enabled and checked.
- There is one pass. The app, `anyrec transcribe`, `anyrec record` and the TUI all run
  `TranscriptPass`: engines, voices, publish, review, name conflicts, then the summary
  through `SummaryPass`. Before this, `transcribe` bypassed the pass and used a
  Markdown prompt that forbade naming speakers, and the app summarised from the
  controller once, before anyone was named, so owners read "Speaker A" for good.
- A summary refers to unnamed speakers by label and is shown with the current names
  filled in; it records the transcript digest and the names it was written with, and is
  stale — said, with an offer to refresh — when either changes. A summary without that
  basis is shown as it is and never called stale.
- An engine is enabled only once it can run (`RecordingController.isUsable`: switched on
  *and* `Readiness` ready). Without its model its switch reads off and is dimmed, the Engine
  menu dims it, and "Review with a second engine" does not list it. A finished download
  switches its engine on; one started in the welcome window also sets the default engine
  by `TranscriptionOptions.localOrder` (Parakeet, Whisper, Apple), as does finishing
  the welcome window.
- Other engines run only for a review that compares them ("Review with a second
  engine"). The chosen engine always writes the transcript; Aggregator, which picked a
  primary by fixed order before anything was compared, is migrated to this. `auto` must stay local-only: falling back to an upload because a model
  was missing would ship a call off the machine by accident.
- `openai` may only use a model that returns timestamps: `gpt-4o-transcribe-diarize`
  or `whisper-1`. Everything else answers in prose, which cannot be placed on a
  timeline or attributed. The diarising model goes up in one request — its speaker
  letters are consistent within a request and meaningless across two — and needs
  `chunking_strategy` for anything over 30s. It takes no `language`.
- The OpenAI key is read from `OPENAI_API_KEY` or the key file, never stored, and
  never put in an error: only the response body reaches `engineFailed`. The setup
  screen takes one by paste and never draws it back — a tool that records screens
  must assume its own screen is being recorded. The key is checked against the API
  before it is written, so a bad paste is caught now rather than after the call it
  was meant to transcribe; a key OpenAI rejects is never saved, but one that could
  not be checked at all is, because being offline is not a reason to ask again.
- Nothing is installed or downloaded unless it was asked for: the setup CTA is
  behind ⏎ on the Transcript row and a page saying what it will fetch and how big
  it is, and behind a button in `Settings › Transcription` that says the same on
  its face. `pending()` includes ffmpeg because whisper is fed through it — a model
  downloaded onto a machine without ffmpeg is dead weight.
- A downloaded model only appears at its final path once its sha256 matches. A
  half-written model is worse than none, because `defaultModel()` picks the largest
  `.bin` it finds and would pick the wreckage.
- A model or ffmpeg download whose connection drops continues from the bytes already here:
  four automatic retries over about eight seconds, then the next press. A timeout is not
  retried, since it has already taken a minute. What there is to continue from is held in
  memory, so a later launch never resumes by itself. Cancelling or a failed checksum
  drops it, and a server that will not continue is asked for the whole file.
- What `apple` covers is said before the recording, not after. It is the one engine
  that can be present, selected, and still have no model for the call — and it fails
  rather than degrades — so the row carries the count, the warning line says whisper
  covers the rest, and ⏎ lists the languages. The list is fetched before raw mode,
  alongside the microphones, for the same reason they are.
- Language detection is skipped for remote engines. Running whisper locally to
  label an upload defeats the point of not having whisper installed, so the
  engine reports what it heard and `Transcript` takes the answer from there — and
  drops the header segment entirely when it gets none, which is what the diarising
  model always does.
