# Capture

How a recording is captured: streams, writers, device changes and frames. The code is in `Sources/AnyRecKit/Capture` and `Sources/AnyRecKit/Session`.

## Rules to keep

- All stream outputs use one serial queue, which is why `Recorder`'s writer
  table and session clock need no locking. Don't add a second queue for anything the
  writers own. Device changes are followed on `Recorder`'s `devices` queue, which owns
  the stream and the route and never touches a writer, the clock or the timing facts
  except by handing work to the capture queue, so the capture queue never waits on a device.
- All writers start their session at the *same* timestamp — the first
  buffer written on any ScreenCaptureKit output. Per-writer session starts would silently
  destroy A/V sync.
- A device change during a recording never restarts the session, starts a new writer or
  ends the recording. What follows: the raw microphone follows the system default input
  when nobody picked one (`RecordingConfiguration.followsDefaultMicrophone`, set by
  `pinDefaultMicrophone`, cleared by `selectMicrophone`, the app's microphone setting, the
  TUI's picker and `--mic`); a picked device is kept while it is connected. A microphone that
  disappears moves to the default input, else the device it is on, else the first input
  left, and a picked one moves back when it returns (`MicrophoneRoute`). The output is never followed: ScreenCaptureKit takes
  app audio before any output device; checked live by switching the default output twice
  during an audio-only recording, the system track's stamps ran on with no gap and the
  file was as long as they span (the playing app, afplay, went silent for a moment at each
  switch, which is what it rendered). An output change is still recorded and still a
  stretch boundary, because the echo's path changes.
  How: `DeviceWatch` listens on the default input, default output and device list; the
  recorder reads the devices 0.3 s after the last notification and asks the route. The raw
  microphone is moved with `SCStream.updateConfiguration` on the running stream (the SDK
  header limits no property; if refused, microphone capture is switched off and on with the
  new device). 2.5 s later the buffers are checked: a microphone that delivered before and
  has delivered nothing since, or one still at the old device's rate when the new device
  runs at another (ScreenCaptureKit delivers a microphone in its device's own format),
  did not move, and the stream is started again. A stream that stops with an error while
  its microphone has gone, within 10 s of a change, or with
  `failedToStartMicrophoneCapture` is started again too: a new `SCStream` with the same
  filter and outputs on the same capture queue, on the device the route names now, without
  the microphone if that will not start, at most five times a recording. If it cannot be
  started at all, the recording *ends* there (`RecorderError.deviceChangeEnded`, reported
  like a closed window), never fails.
  Gap as silence: AVAssetWriter packs audio back to back whatever the stamps say (measured:
  5 s, a 2 s gap in the stamps, 5 s, and the file ran 10 s with no silence), so without
  help a microphone that paused to switch would pull everything after it early. Every audio
  `TrackWriter` writes a gap of more than 50 ms between one buffer's end and the next
  one's stamp as that much silence, skips a buffer stamped wholly inside what is already
  written, and converts each buffer to the track's first format (`AudioConformer`):
  measured, 24 kHz buffers appended to a 48 kHz track were encoded at double speed, and
  mono to stereo failed the writer and left a file with no `moov`. Bluetooth inputs change
  both. Small jitter is left alone, so a track's timeline is what it was before.
  Facts: each change goes into `recording.json` as `CaptureTiming.DeviceChange` (seconds on
  the session clock, reason — `default-changed`, `device-gone`, `device-back`,
  `output-changed`, `stream-restarted`, and `clean-interrupted` in older files — input and output before and
  after with name, transport and reported latencies, the streams affected, and any
  problem), with each stream's `gaps` and `formats`; `anyrec echo` prints them. All optional;
  older files read without them. The alignment measures each stretch between these times on
  its own (see the alignment invariant). Mute and call watching are untouched by it:
  `MicrophoneLive` and `CallWatch` read the call app's process, not a device; a call app
  that lets go of the microphone while it switches reads, for that moment, as not
  listening (true: the call heard nothing) and as `.ended` then `.started` for the same app,
  which an automatic recording rides out within `endGrace` (10 s); released for longer, it
  stops, as for any call that ended. While Slack or Teams still holds input, a second
  app taking the microphone does not displace it in the call watcher. Not verified live: whether `updateConfiguration`
  really moves ScreenCaptureKit's microphone, and what ScreenCaptureKit does when the
  microphone vanishes. The terminal this was built in had no microphone grant.
- Audio only still picks a window (or a display), and still captures it. The window's
  filter is what carries the call's sound; its title and app go into `recording.json`;
  its accessibility tree is where the participant monitor reads names and where
  `MuteButton` reads mute. Recording "just audio" from no window would lose all four.
  `RecordingConfiguration.video` is off for the recording and never persisted;
  `recording.json` carries `audioOnly` so the library and player know without probing.
  ScreenCaptureKit needs a screen output even then — leave it out and every frame is
  logged as "stream output NOT found. Dropping frame" — so the screen output is added
  at 2×2 pixels and one frame a second, and `Recorder.accepts` refuses those frames
  before the session clock or the timeline anchor is touched, and before any screen
  `TrackWriter` could be made. The clock therefore starts at the first audio buffer
  written, and the audio tracks and the participant times share it exactly as they
  share it with video. The merge makes a named `.m4a` from the mixed audio alone, found
  through `RecordingMedia` like any merged file; no thumbnail is made or retried. Video off with
  both audio tracks off is refused (`SessionError.noTracks`), because it would record
  nothing.
- Non-`.complete` screen frames are discarded. Writing idle frames pads the
  video and drifts it against the audio.
- `scalesToFit` is on. Left off, ScreenCaptureKit only ever scales a window's
  output *down*: resize the window mid-call and the frame keeps its configured
  size with the picture in one corner and black around it. Measured on a resize to
  half: 26% of the frame with it off, 95% with it on, the remainder being the
  letterbox `preservesAspectRatio` leaves. A 78-minute call was recorded at a
  quarter frame before this was set.
- A window is recorded into a fixed 1920×1080 frame (`TargetResolver.windowFrame`), its
  picture fitted inside with its proportions kept (`scalesToFit`, `preservesAspectRatio`)
  and black around it, whatever size it starts or grows to. The frame was the window's
  size at the start, and a file cannot change size: a Slack huddle begun as a 1920×332
  strip kept that frame when the window grew to show a shared screen, which was then
  recorded 332 pixels high. 1080p because a shared screen arrives as the call's video,
  rarely sharper; 2560×1440 kept small Retina text a little sharper (compared crop for
  crop) at twice the pixels and compression time, and 1920 wide smudges only the
  smallest text drawn in the window itself. A window that stays small is scaled up and
  keeps its black bands; nothing crops them. Displays keep their own pixel size, since a
  display cannot change shape.
- A stream that stops because its window is gone has *ended* the recording, not
  failed it. `noCaptureSource` and `userStopped` are reported in the summary and
  everything finalises as usual; every other stop still throws. Throwing these hid
  a complete 78-minute recording behind an error message and skipped the summary,
  the merge and the offer to transcribe.
- A capture target is a window or a display, never an application. Application
  filters record the whole display with everything else masked out, which is a
  display recording wearing a disguise. The cost is that a huddle and its
  screen-share are separate windows: record the display to get both.
- Only windows in layer 0 and at least 120px on a side are offered. macOS shares
  wallpaper backstops, the menu bar, the Dock, every Control Center status item
  and the recording indicator, and none of them is a recording target.
- Audio tracks are never encoded below 44.1 kHz or above 48 kHz. AAC here refuses the job rather
  than resampling, and fails in whichever place is least helpful: `startWriting`
  when a source format hint is set, `append` when it is not. Bluetooth is what
  hits it — as an input, AirPods run HFP at 16 kHz — and the whole recording used
  to die on it. Anything lower is lifted to 48 kHz. Above 48 kHz it refuses as well, and
  from `AVAssetWriterInput`'s initialiser, by raising an Objective-C exception Swift cannot
  catch: a 96 kHz microphone (USB interfaces, some webcams) crashed 0.8.4 on its first
  buffer. Higher rates are encoded at 44.1 kHz when a multiple of it, else 48 kHz, and every
  input's settings go to `canApply` first, with plain 48 kHz AAC as the fallback and a
  thrown `WriterError.unsupportedSettings` after that — never the initialiser's exception.
- The meters read the buffers already on their way to disk. Never add a second
  audio tap to feed the UI.
- `TargetResolver.resolve` looks windows up with `onScreenWindowsOnly: false`. What
  is worth *offering* is on-screen only, but the picker hands back windows from other
  Spaces and `desktopIndependentWindow` follows one there, so refusing to resolve an
  id would be the one place that did not. It is also what lets `--window <id>` record
  a window on another desktop.
- There is no output-device setting to add: ScreenCaptureKit taps app audio
  before any output device.
- `sources` lists microphones even when Screen Recording is denied. Enumerating
  input devices needs no grant, so it must not be gated behind one.
