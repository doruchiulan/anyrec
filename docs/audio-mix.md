# Audio mix

How the microphone and system audio tracks are aligned, cleaned, levelled and merged after a recording.

## Rules to keep

- `AudioEnvelope` reads mono 8 kHz PCM from ffmpeg in chunks. Each complete group
  of 160 samples gives one 20 ms RMS level. A frame can cross a read boundary.
  Drop the incomplete final frame and cache the levels only after a successful exit.
  The microphone gate keeps a frame when its start falls in any live span, including
  the start of the span and excluding its end.
- The two audio tracks are lined up wherever they are combined or compared, and nowhere
  are the masters rewritten. ScreenCaptureKit stamps `.audio` and `.microphone` buffers
  differently: on a speakerphone Slack call the far end's echo in `microphone.m4a` sat
  505 ms *ahead* of the same words in `system-audio.m4a`, constant for ten minutes (it
  drifts by about 30 ms an hour); on a Teams call, 61 ms. An echo cannot precede its
  source, so this is stamping, not acoustics. Unaligned, the duck keyed on the system
  track opened half a second after each far-end phrase began: 29% of far-end moments
  carried echo less than 20 dB under the far end, and 24% of each phrase's first
  half-second less than 12 dB under it; aligned, 3–4% and 0–1%. `TrackAlignment` measures the lag from the
  echo: the frame-to-frame change in log loudness of each 20 ms envelope frame,
  correlated over up to eight 50 s windows at lags within ±2 s, the peak refined between
  frames. Changes rather than levels because turn-taking (mic loud while the call is
  quiet) drags a level correlation to zero. Echo windows correlate at 0.53–0.80, headphone calls at about
  0.05 and never above 0.27, so a lag is accepted only from windows above 0.35 when at
  least two and a third of all windows agree (within 40 ms) and they are most of the strong
  ones; otherwise "not measurable" and nothing moves. The lag is measured per stretch:
  the call is cut at the device changes in `recording.json` (`CaptureTiming.changeTimes`),
  since a change can move it, and each stretch gets its own windows (kept 2 s clear of its
  edges) and the rules above. Within a stretch it is a straight line when at least four
  windows agree around one and it moves more than 10 ms across the stretch (and less than
  0.5 s an hour); otherwise held. The measured drift is 12–34 ms an hour, so only calls
  past about twenty minutes follow it; on one ten-minute call forcing it on changed
  nothing in `anyrec echo` (−34.6 dB, 4%, 1% either way). A stretch with no echo
  (switched to AirPods) takes the lag its nearest measured neighbour has at their shared
  edge, so one measured stretch is one constant for the call, the simple case. Kept in
  `mix.json` as `TrackOffset.sections` (version 3; older versions are decided again, which
  is how existing recordings are lined up; an offset without sections reads as one lag).
  The *system* track moves (advanced by the lag, a `TrackShift`; a constant one trimmed or
  delayed in ffmpeg, a changing one restamped with `asetpts` and followed by
  `aresample=async=100:min_hard_comp=0.02:first_pts=0`, which cuts or pads a step over
  20 ms and resamples anything smaller; shifted on the envelope),
  because the microphone, the video and the call window's times share the clock, and the
  far end is then placed where it was heard in the room, which is where its lips are in a
  WebRTC call's video. The microphone stays fixed. Applied in both mixes' filter graphs, the bleed
  check, the mix envelope speech regions are found on, `SpeakerAttribution`, the owner
  merge, the echo check, and the masters player's call track (cut into held stretches no
  more than 5 ms off the line); the merge is verified against each track's
  length once moved. The echo check's mic-only ducked graph has no branch ending in a sink:
  with a drifting shift ffmpeg 7.1 asserted on one (`best_input >= 0`). The cause is not established. Each output's first buffer stamps
  against the host clock, and the default devices' reported latencies, go into
  `recording.json` (`CaptureTiming`). On the machine they were checked on, ScreenCaptureKit
  stamps on the host clock (screen frames arrive within a few ms of their stamp, audio
  about 36 ms after). The built-in microphone reports 61.7 ms of total latency, which is
  the Teams call's offset, but nothing confirms that call used it. Until a speaker
  call's timing facts tie the offset to a device figure, it is measured from echo only.
  Headphone recordings have no echo to measure from, so they are not moved.
- There is no capture-time echo cancellation, and it is not to be added back without
  solving what removed it (0.7.2). Recording the microphone a second time through
  `AVAudioEngine` voice processing (`microphone-clean.m4a`, the approach of a browser's
  `echoCancellation`) was tried and measured: while voice processing runs, macOS lowers the
  microphone 20 to 45 dB for every other client of the device, ScreenCaptureKit's raw track
  and the call app included, so the people on the call heard the owner much quieter (a
  colleague's "I can't hear you since you started recording"); turning AGC off or bypassing
  the processing did not restore it, only stopping did. Its own track came out silent
  (voice processing delivers nine unlabelled channels, which an `AVAudioMixerNode` folds to
  nothing). Offline cancellation of the files with the call track as the reference was
  prototyped too, on a speakerphone call: ffmpeg's NLMS and SpeexDSP took 2 to 4 dB off the
  echo, because the echo is only 0.43 correlated with the call track (the MacBook's speaker
  processing is not linear). The aligned duck stays the echo handling; WebRTC's AEC3, with
  its non-linear suppression, is the one candidate left (see `docs/ideas.md`). Older
  recordings that have a `microphone-clean.m4a` keep it on disk; nothing reads it.
- The audio tracks are masters and are never rewritten: `microphone.m4a`,
  `system-audio.m4a`. The alignment, the loudness match and the mix exist only in the merged file and the transcript's mix. The video is stored once. `screen.mov` is the
  picture's master only until a merge is verified: the merge stream-copies its video
  (never re-encodes it; only `Compression`, below, does, once) beside the mix into a hidden temporary file, and checks with
  AVFoundation that the result has exactly one video stream with `screen.mov`'s codec,
  size and frame count (or its duration within a frame) and one audio stream as long as
  the longest track (±0.5 s). Only then is the file moved into place under its name,
  the name written to `recording.json`, and `screen.mov` deleted — in that order, so
  an interruption leaves at worst a stray `.merge-*` file and a playable folder. From
  then the merged file is the video master. A re-merge (a retried job, a new mix
  decision, a changed `microphone-live.json`) copies the video from it, verifies against
  it, and replaces it atomically: there is always one verified file holding the picture.
  Once the video is in place, its audio is stream-copied (never mixed again) into
  `<merged name>.m4a` beside it, checked and moved in the same way; a failure there leaves
  the merge as it is (`docs/recording-folder.md`).
  A failed merge, missing ffmpeg or `--no-mux` leaves `screen.mov` as it was. Older
  folders with `call.mp4` beside `screen.mov` keep both (`call.mp4` stays at the top
  level when a folder is migrated, `screen.mov` goes to `Tracks/`); one
  merged again follows the new rule, and both are replaced by the named file. Verification
  uses AVFoundation, not ffprobe, because the static ffmpeg anyrec fetches comes without
  ffprobe; a sample cursor counts frames from the sample table without decoding.
  Copied HEVC is tagged `hvc1`, because AVFoundation will not play `hev1`. The mix is
  96 kbps stereo AAC; earlier merges were 192.
- The screen is recorded in HEVC (hardware, about a third smaller than H.264 at no cost
  to capture), and the merged video is re-encoded exactly once, later, by `Compression`:
  x265, CRF 28, `veryfast`, full resolution, every frame (`-fps_mode passthrough`), audio
  copied. Measured on real calls: a three-minute excerpt 60 MB → 4.1 MB at SSIM 0.995,
  text in shared screens as sharp crop for crop; a 9½-minute call 68 → 17 MB, most of it
  then the old 192 kbps audio. Apple's hardware HEVC could not get near it at any bitrate
  (it spends bits on frames that do not change), and scaling a Retina capture to 1920
  pixels smudged small text, so neither is used. Only a merged file that holds the only
  picture (`screen.mov` gone) and is not marked `compressed` in `recording.json` is
  compressed; older folders with `screen.mov` beside `call.mp4` are left alone. Same
  discipline as the merge: a hidden `.compress-*` file, checked (one HEVC video stream at
  the same size with the same frame count, audio lengths unchanged), swapped in under the
  same name, then marked; kept only when under 80% of the original, else just marked. A
  later merge copies the compressed video like any other. `Compressor` (the app) runs one
  at a time, newest first, only while nothing is being recorded, started or saved, no
  merge, transcript or summary runs, the Mac is on power and Settings › Recording allows
  it; ffmpeg runs at utility priority on a third of the cores (background priority was
  2.4 times slower, so a long call interrupted by the next would rarely finish) and is
  killed with SIGKILL the moment any of that stops holding, because on SIGTERM ffmpeg
  encodes what it has queued first (14 s on a 720p test). Quit and updates stop it, never
  wait for it; leftovers are deleted before the next try. `anyrec compress` runs it on one
  recording.
- Loudness is measured with `ebur128=peak=true`, not `loudnorm`'s analysis pass: the same
  integrated loudness and true peak in about a seventh of the time.
- Balance by loudness, never by peak: speech peaks as high as continuous call
  audio and averages ~13 dB below it, so peak-matching leaves the mic buried. The quieter
  track is raised (at most 24 dB, through a limiter at −2 dBFS) and the louder is never
  lowered: taking the difference off the call put a headphone Teams call's merge at
  −46 LUFS. The microphone is measured through the mute gate, as the mix hears it
  (`MixDecision.microphoneGated`; older decisions are measured again, their alignment
  kept): measured raw, a call muted nine tenths of the time read 9 dB under the owner's speech.
- Speaker bleed is checked before the mic is boosted, on the aligned envelopes of the
  microphone, and a bleeding mic is held
  under the call rather than summed with it. On speakers the far end is already in
  the mic track: boosting it doubles the echo, and summing it as-is hands the engine
  every word twice — a 5-minute call came back as 503 lines over six "speakers",
  each sentence shared out word by word between the wire's copy and the room's. The
  duck is a sidechain compressor keyed on the system track, so it needs no estimate
  of how loud or how late the echo is; measured at −39 dB under the far end and
  0 dB where the call is silent. What it costs is anything said over the other
  side. Both mixes decide this once, through `MixPlan.decided(for:)`, which keeps the
  answer as `mix.json` beside the tracks — `mix.wav` used to skip the bleed check and
  boost the echo by the loudness difference, and later the two each measured the tracks
  with `loudnorm`, 186 s apiece on a 76-minute call. Bleed is detected as
  the microphone running *louder* while the call speaks — turn-taking makes that
  figure negative, so the sign alone separates the cases.
- Mute is read from the app, never from the audio. Two ways, both polled four times
  a second by `MicrophoneLive.Monitor`, which leaves `microphone-live.json` beside
  the tracks; both mixes silence the microphone outside the live spans, and
  attribution never claims a line there. First, Core Audio: an app that releases the
  microphone on mute shows as running no input on its process object
  (`kAudioProcessPropertyIsRunningInput`), with no permission and no integration.
  Teams does *not* release it — its log shows `InputMuteStateChangeNotification`,
  macOS 14's per-process input mute, which keeps the IO running and feeds it
  silence, and that flag is the process's own: `pmin` on another process object
  answers `who?`. So, second, the app's own mute button, read through accessibility:
  `MuteButton` carries the labels per app (Teams: "Unmute mic" / "Mute mic"; Slack:
  "Unmute microphone" / "Mute microphone", in the description with an empty title;
  all watched flipping live), the tree is walked once to find it and the one element
  re-read after that. Slack keeps the microphone open while muted too.
  `AXEnhancedUserInterface` has to be set on the app first or Chromium stops the
  tree at the close button; Electron's own switch is `AXManualAccessibility`, and
  both are set. Needs the Accessibility grant, which every front end *asks* for
  the way the app asks for Screen Recording — only asking lists the app in Privacy
  & Security — the menu bar once a launch when the panel opens, the TUI before raw
  mode, `record` in its preflight, `doctor` outright. It is never required:
  `Advisory.accessibilityMissing` says what is missing, and without it Teams reads
  as live throughout and nothing is gated, which is the safe failure. The Teams log and
  its third-party API were looked at and dropped: the log only mentions mute when
  AirPods are in, and the API needs a token and a Teams build that still has it.
  Energy could not do this: a word to someone in the room while muted *is* speech
  on the microphone, and a muted speakerphone call came back with "Me" on clicks
  the engine had turned into words. When no watched app does any audio for the
  whole recording, nothing is written and the microphone is left alone — a call
  nobody saw is not a call that was muted. The window's own app is watched along
  with the known ones, and a watched id covers the helpers under it, because a
  browser's audio runs in `com.google.Chrome.helper`.
