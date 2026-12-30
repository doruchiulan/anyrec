# Recording folder

What a recording folder holds, how an old folder migrates and what counts as cache.

## Rules to keep

- A recording is a folder named for the call and laid out the same way every time, and
  `RecordingLayout` is the only code that knows it:
  ```
  <yyyy-MM-dd HH.mm> <title> – <App>/       e.g. 2026-11-18 15.29 Weekly sync – Slack
    <merged file>.mp4 | .m4a   (call.mp4 in older folders; .merge-*/.compress-* temporaries here too, beside what they replace)
    <merged file>.m4a          beside a merged .mp4: its mixed audio alone (older folders have none)
    Transcript.md, Summary.md  (renderings of the CURRENT selection; no SRT, no per-generation Markdown)
    Tracks/   microphone.m4a, system-audio.m4a, screen.mov until a verified merge, microphone-clean.m4a (dead)
    Data/     recording.json, call-participants.json, microphone-live.json, transcription.json (the selection)
    Data/Transcripts/   transcript-*, speakers-*, wording-*, summary-*, and older voices-*/review-* and any
                        per-generation .md/.srt, moved as they are and never read
    Cache/    mix.json, diarization.json, waveform.json, thumbnail.jpg, mix.wav — all derived, all deletable
  ```
  The name uses `RecordingMedia`'s title cleaning, is unique in the root (" (2)", " (3)"),
  and carries only the minute; the exact start and the old `rec-YYYY-MM-DD-HHMMSS` id are
  `recording.json`'s `startedAt` and `id`. Anything that needs a date reads `recording.json`,
  then a legacy `rec-` name, then a readable name's prefix (`RecordingLibrary.knownStart`).
  A voiceprint's `PrintOrigin` and an MCP meeting id may hold the old id, which
  `LibraryEntry.recordingID` / `MeetingReader` resolve through `recording.json`.
  **Reads fall back to the flat layout** (`RecordingLayout.readURL`, `files(in:)`), so a
  folder nothing has migrated reads correctly; **writes always go to the new layout**. A
  plan (`OutputPlan`) resolves its paths when it is made, so make it after the files exist.
  **Migration** (`RecordingMigration`) is pure file moves: idempotent, resumable (the
  rename is last), never deletes user data, never overwrites a destination (a clashing file
  stays where it was), keeps modification times (a rename does, which `mix.json`'s keys
  rely on), renders the missing `Transcript.md`/`Summary.md`, adds `id`/`startedAt`, and
  renames only a `rec-` folder that has a `recording.json` to name it from. The app runs
  it once at launch before the library is first read, off the main thread, skipping a
  folder being recorded or processed (`RecordingController.migrateRecordings`); the CLI
  migrates the one folder `transcribe`, `speakers` or `compress` is about to write to; the
  MCP server and the library's readers never migrate. The default root is
  `~/Library/Application Support/anyrec/Recordings`; recordings still in
  `~/Desktop/AnyRec Recordings` are moved into it when the default is in use (the old
  folder removed only if nothing but `.DS_Store` is left), and Settings › Recording ›
  Storage › Change… moves them to a chosen folder the same way (`Preferences` keeps it;
  refused while anything is recording or processing, or when the folder is inside the
  current one, around it or not writable).
- What is derived from the audio is kept in the recording's `Cache/` and keyed to what it came from:
  `mix.json` to the tracks and the mute record, `diarization.json` to a hash of the mix,
  `waveform.json` and `thumbnail.jpg` to the recording. (The merged file is not one of
  these once it has replaced `screen.mov`: it then holds the only copy of the picture.) Each is deleted and made again
  freely, and none is ever used for audio it was not computed from. A pass decodes each
  track's envelope once and reads it for bleed, speech regions and attribution; speech
  regions come from the mix's envelope worked out from the tracks, not from decoding the
  mix. On the 76-minute call preparation went from 230 s to 30 s, and a regeneration with
  the diarization kept costs 10 s of preparation plus the engine.
- The merged file is named from `recording.json` — the title without unread counters
  or a trailing app segment, the app, and the start (`recording.json`'s `startedAt`, else the folder's name), as
  "Design review – Slack – 2026-11-03 10.08.mp4" — and the name is kept in
  `recording.json`, which every reader resolves through `RecordingMedia`, never by
  naming a file. A later merge keeps the stored name. A folder without `recording.json`
  has nowhere to keep one, so its merge is `call.mp4`. Slack's workspace segment stays in the name: nothing in
  the title marks which segment it is.
- A merge with a picture also leaves the mixed audio alone beside the video, under the
  video's name with `.m4a`, for an editor. The name is derived, never kept:
  `RecordingMedia.mixedAudio` finds it only beside a merged `.mp4`, so it is never what
  plays, never the picture, and an audio-only recording (whose merged file is the `.m4a`)
  has none. It is a stream copy of the verified video's audio (`MixedAudioFile`), checked
  to run as long and moved into place from a `.merge-*` temporary, after the video is in
  place; it cannot fail the merge (`MuxOutcome.mixedAudio` says why it is missing). One
  that could not be made is removed rather than left holding an earlier mix, and the one
  beside a merged file the merge replaced goes with it. Compression copies the audio, so
  the pair still match. Older folders are not given one.
- `LibraryCache` keeps an entry while the app runs and hands it back only when nothing
  `RecordingLibrary.entry` reads has changed: the inode, size and both times of every file
  in the five places, the folder itself and the time zone. A folder holding a link or a
  file still in the cloud is read every time. A new input to `entry` that lies elsewhere
  has to join `FolderSignature`. It writes nothing, and the CLI and MCP do not use it.
