# App UI

`AnyRec.app`: the menu bar helper, the library window, the welcome flow and call detection. The code is in `Sources/AnyRecBar`.

## Rules to keep

- The menu bar's recording panel is one line — red dot, clock, "title · app · audio
  only", a small bar per track — then a full-width, labelled Stop Recording button (an
  icon-only round button read as decoration). The bars are drawn, not `NSLevelIndicator`:
  its warning colour covered the whole bar from 80% of its range, −12 dB on the −60…0
  scale, so ordinary speech showed yellow. Green is healthy, orange is `MeterScale`'s hot
  zone (above −1 dB), grey is quiet or muted; no dB figures. "Muted in Teams" is shown
  while `MicrophoneLive.Monitor.hearsMicrophone` is false (published behind its own lock,
  read through `RecordingSession.callHearsMicrophone`). Quit AnyRec is not offered under
  Stop while recording; Open AnyRec is.
- The menu bar app owns Quit the same way: `applicationShouldTerminate` returns
  `.terminateLater` while a recording is running and replies only once the
  writers have finalised. Terminating outright is the same `ftyp`+`mdat` with no
  `moov`, reached by ⌘Q instead of Ctrl-C. Background work holds a quit back too.
  A quit that waits always opens the Quitting AnyRec window (`QuitWindow`). It lists
  what is still running and offers Stop and Quit, which cancels everything a cancel
  can stop, and Don't Quit, which leaves it all running. A quit that waits without
  saying why looks like a hang. A recording is always saved and a merge always
  finishes, whichever is chosen.
- `RecordingController` is owned by the app delegate, never by a view, and so is
  `StatusItem`. The panel's `MenuPanel` is made afresh each time it opens and torn down
  when it closes, and a recording has to outlive that.
- The menu bar helper shows a panel, not a menu, which the HIG allows only for
  functionality a menu cannot carry — live meters are that. It is an AppKit
  `NSStatusItem` and a borderless non-activating `NSPanel` hosting `MenuPanel`, not
  SwiftUI's `MenuBarExtra`: a `MenuBarExtra` cannot be opened from code (its button has
  no action or target, and synthetic clicks either did nothing or hung the main thread
  in its tracking loop), so a launch by hand had nothing to show. The panel hangs from
  the bottom of the menu bar under the icon, its leading edge at the icon's and kept on
  the screen; on another display it opens under the pointer in that display's menu bar,
  because the system draws a copy of the item there while the button's own window is on
  one screen. The icon's window starts somewhere arbitrary and is moved into the menu bar
  after launch, so nothing hangs from it until it reaches the top of its screen and holds
  still. The panel grows downwards with its content (`NSHostingController`'s preferred
  size, applied a turn of the run loop later), closes when it loses key status, on a
  click in another app (a global monitor), on Escape and on a Space change, and never
  activates the app: the app in front keeps its menu bar. Pressing Record closes it
  before macOS's picker comes up (`willPresentPicker`). Nothing in the panel may use
  SwiftUI's scene environment: it is outside every scene, where `openWindow` and
  `openSettings` do nothing, so it goes through the `openLibrary` and `openSettings`
  closures `AnyRecCommands` leaves on `RecordingController`.
- The menu bar picks with `SCContentSharingPicker`, not a list of titles. Two
  windows called "Meet — Meeting" are one word apart in a menu and a screen apart
  in front of you. `PickedContent` reads the selection back to a `CaptureTarget`
  and throws the filter away, so `TargetResolver` stays the only place a recording's
  filter is built. The terminal keeps `CaptureCatalogue` because it has no screen to
  point at — the Kit says what is recordable, each interface says how it is chosen.
- `allowedPickerModes` is `[.singleWindow, .singleDisplay]`. The picker offers
  applications otherwise, and an application filter is the display recording this
  refuses to disguise.
- Picking is the first half of Start, not a row above it. The panel has no capture
  row: pressing the button opens the picker and a selection starts the recording, so
  what is recorded is always what was pointed at a second ago. A pick that sits in
  the panel goes stale — the window closes while the menu is shut — and the check
  for that was code paid for by a step nobody wanted. Closing the picker without
  choosing records nothing, which is what closing it means. Opened from one of AnyRec's
  own windows, AnyRec hides while the picker is up (`pickAndStart`): the picker leaves
  AnyRec's windows out, so it dimmed the library and pulled forward whatever window lay
  behind it. Cancelling brings AnyRec back; a pick leaves it hidden so the call stays in view.
- The idle panel offers Record Window, Record Audio Only and recent recordings. While a
  call is detected (`CallWatch`) and its window found (`OngoingCallFinder`, every two
  seconds while idle), the call is listed first with its own Record Call and Audio Only,
  which start at once with no picker, and the picker commands become Other Window… and
  Other Window, Audio Only…; File carries "Record <App> Call" copies. A listed call is
  re-found continuously, so it is not the stale pick the rule above refuses. The two
  Record commands are the whole choice — there is no video switch or sheet before the
  picker — and both are also in File (New Recording… ⌘N, New Audio-Only Recording…
  ⌥⌘N), the Dock menu and the call banner; ⌘⇧R is Record Window. Both go through the
  one `RecordingController.pickAndStart(video:)` / `start(video:)` path. Microphone,
  transcript, stop time and system audio live in Settings. The app always merges the tracks,
  so `screen.mov` is always replaced by the named merged file once it is verified;
  merging is not a user option. `anyrec record` keeps the flags (`--no-mux` keeps
  `screen.mov` and makes no merged file).
- Setting an engine up must be possible without a terminal. The app installs on its
  own through a cask, so "run anyrec in a terminal" was a way out that a whole class
  of user could not take — `Settings › Transcription` is `EngineSetup`'s counterpart,
  a sibling renderer over `WhisperSetup`, `AssetDownload` and `OpenAIKey`, never a
  shared view with it.
- The setup task is owned by `RecordingController`, not by the settings window. A
  `brew install` and a model download outlive the window being closed, exactly as a
  recording outlives the panel.
- `Readiness` is re-probed after a setup run. It is a stored property filled once at
  launch, so an engine installed from Settings would otherwise still read as missing
  in Settings and in the panel's advisory.
- What a download costs is on the button, before it is pressed — `Wording.install`
  carries `downloadSize`, as the terminal's page does. Nothing is fetched otherwise.
- A window opened from the menu bar helper is reached after `NSApplication.activate`:
  the helper is clicked while another app is in front, and the window would open behind
  it otherwise.
- The app is a regular app (Dock icon), not an `LSUIElement` agent, and closing the last
  window must not quit it: `applicationShouldTerminateAfterLastWindowClosed` is false,
  because a recording and the menu bar helper outlive the window. The library window is
  not opened at launch (`.defaultLaunchBehavior(.suppressed)`, and `.restorationBehavior(.disabled)`,
  or macOS reopens it when it was open at quit): people work from the menu bar, and a
  window at every launch was one more thing to close. A launch by hand, once setup is
  complete, drops the menu bar panel open instead, so starting the app is not invisible;
  with the menu bar item switched off (or nowhere on screen) it opens the library. A
  launch at login opens nothing — told apart by the launch event's `keyAEPropData` being
  `keyAELaunchedAsLogInItem`. Before setup the welcome window is the whole launch. The
  library opens from the Dock icon, the helper's Open AnyRec and the Window menu. A
  `Window` scene suppressed at launch is not reopened by a Dock click on its own, so
  `applicationShouldHandleReopen` opens it when nothing but the panel is on screen
  (closing the panel), through the `openWindow` the menu bar's commands leave on
  `RecordingController` (`openLibrary`) — commands are built at launch, the window's
  views are not.
- The recording page and the inspector show no scroll bars (`.scrollIndicators(.never)`,
  which also overrides the system's "always show"); the list keeps its own.
- The recording page does not use `ViewThatFits`. It built both alternatives in the
  window's minimum-size pass on every frame of a resize (about 15% of main-thread time,
  found by sampling); `WrappingRow` and `HeaderRow` in `RecordingDetail.swift` decide one
  row or two arithmetically from one set of children. `CompactColumns` is a class so the
  width it remembers each frame does not redraw the window. During a window drag, `ResizeViewport`
  temporarily displays in-memory images of the document and inspector, keeping the video
  and captions live. Both panes fit their exact sizes on release. Editing and assistive
  access keep the live controls throughout the drag.
- The library window does no work in a view's `init` or in a body that redraws often.
  `LibraryView` makes the selected recording's `OpenRecording` (its `Playback` and what was
  read from its folder, shared by the page and the inspector) in `.task(id:)`: made in `init`, a player was a new
  `AVPlayer`, a new time observer and a fresh decode of the call's audio on every redraw
  of the list, none of them ever stopped, and a search keystroke started another. The
  playhead moves ten times a second, so only the views that show it read it — the clock,
  the waveform, and the transcript's highlight through `Playback.currentLine`, which
  changes once a line. What has to be found on disk (summary providers, free space) is
  read into `RecordingController` and held, like `readiness`, and `library` is only
  assigned when what is on disk changed.
- `LibrarySearch` keeps the text of every transcript, made off the main thread. A
  recording is read again when its `LibraryEntry` changes. A colleague's meeting is keyed
  on its content, because one published again keeps its folder and can keep an equal
  entry. Until a changed transcript's text is ready, search uses the previous one. A
  superseded run never replaces newer texts, and the next run keeps what it had read.
  The shared list is filtered once a redraw and passed down.
- The library's list is laid out the way Notes lays out its own: large bold headings
  for Today, Yesterday, Previous 7 Days, Previous 30 Days, then months, then years;
  rows of a bold title, the date and time it started (with the progress message while it
  is worked on), and whose it is ("You" for the owner's own), the app and the length where
  Notes puts the folder (`Wording.rowSource`); who still needs naming is the Unnamed Voices
  filter's business, not the row's (a badge for it read as nothing); in the leading margin the
  sidebar's mark for Mine or Shared with You, an hourglass while it is worked on; and a
  still on the right, with a cloud mark on the still's corner (`TeamLibrary.mark`).
  The sidebar's Library is All Recordings, Mine and Shared with You, three filters over one
  list: colleagues' meetings from the sync location are rows among the owner's own in All,
  by date, saying who shared them, and alone in Shared with You, which has nothing to set
  up. Speakers keeps People and Unnamed Voices.
- A recording's waveform is decoded once and kept as `Cache/waveform.json`;
  its list thumbnail likewise as `Cache/thumbnail.jpg`.
  Decoding is the cost — about 4 s of CPU for a 100-minute call, however the samples are
  summed — and like `mix.json` it is derived: delete it and it is made again.
- The app is built from the system's components and follows the macOS HIG, not a
  mockup. Text uses text styles (`.headline`, `.subheadline`, `.callout`), never point
  sizes; colours are system colours; containers are `GroupBox`, grouped `Form`s and
  `List`s. The exception is the recording's own page, which keeps its cards and its own
  transport under the video, because it was tried the system's way and read worse. Its
  Transcript/Tracks/Files tabs live in the inspector beside it, open by default, so the
  transcript stays in view while the video plays. Settings is a toolbar of panes, reopened on
  the last one. Every command is in the menu bar — toolbar items, context-menu items
  and the helper's actions are copies of menu commands, never the only way in.
- Background work can be stopped where its progress shows, and from Recording › Cancel
  Processing (the selected recording) and Cancel All Processing (every recording's
  transcription, review, summary and translation, and an import). A merge is never
  cancelled: it makes the recording one file, so a queued recording keeps only its
  merge. A cancelled job is not a failure and shows no error, and what it had already
  published stays selected. Engine and speaker-model downloads have Cancel beside their
  progress in Settings; a partial download is never installed. An accepted update that
  is waiting for processing offers Stop Processing in its window.
- The menu bar item can be switched off (Settings › General), because whether an
  item is in the menu bar is the person's call, and the system hides items when the
  menu bar is full. The switch sets the status item's `isVisible` live, and ⌘-dragging
  the item out of the menu bar (`.removalAllowed`) turns the switch off. The Dock menu
  carries New Recording and Stop Recording for that reason, and while a recording runs
  the library window's New Recording toolbar button becomes Stop with the clock.
- Persistence belongs to `AnyRecBar`, not to the Kit. A recording is configured from
  nothing every time; an app that sits in a menu bar for days is what needs to
  remember. `Preferences` maps a handful of fields onto `UserDefaults`, and the
  microphone is stored as a device id and re-resolved, because the device it names
  may be in a drawer by the next launch.
- The microphone is saved when it is *chosen*, never when it is resolved, which is why
  the panel binds `controller.microphoneChoice` rather than `configuration.microphone`. Both
  launch and reopening the panel resolve the stored id against what is plugged in, and
  a resolution that found nothing writing itself back would forget a headset for good
  the first time it was unplugged. An empty stored id is Off — a choice — as against
  no id at all, which is why `pinDefaultMicrophone` is skipped for the first and not
  the second. A microphone nobody picked is pinned again from the current default each
  time the panel reopens, because it stands for "the default", which may have moved since
  launch; one picked is only re-resolved. Choosing "System default" in Settings clears
  the saved device and restores following the default input. Off remains a separate choice.
- The meters poll at 10 Hz; the menu bar clock is held as text and only assigned
  when the second changes, so the status item redraws once a second rather than
  ten times. `StatusItem` reads the controller's `clock`, never `tick`, inside
  `withObservationTracking` (re-armed after each change) and sets the button's image and
  title only when they differ from what it shows. Don't drive the label off the tick.
- macOS grants TCC to the *bundle*, so the menu bar app is `AnyRec.app` with a
  stable `CFBundleIdentifier` and its own grants — which is what
  `PermissionHost.application` words. TCC keys off the signature too, which is why
  both build scripts sign with a Developer ID from `scripts/signing.sh` rather than
  ad-hoc: an ad-hoc signature changes every build, so every rebuild asked again.
  Machines without that identity fall back to ad-hoc and get the old behaviour.
- The panel after a recording shows what happens next as a checklist (`ProcessingSteps`),
  not a green "Saved", and no level warnings (nothing can be done about clipping afterwards;
  the levels can be measured again from the tracks). Its button is New Recording, not Done:
  processing continues in the background whatever is pressed.
- `NSMicrophoneUsageDescription` must be in the bundle's `Info.plist`. Without it
  the mic prompt terminates the app rather than failing softly.
- The app must *ask* for Screen Recording, not just preflight it.
  `CGPreflightScreenCaptureAccess` reads the answer; `CGRequestScreenCaptureAccess`
  is what registers the app with TCC. An app that has only ever preflighted does not
  appear in Privacy & Security at all, so the panel's "enable it here" pointed at a
  list with no AnyRec row in it and the only way through was the `+` button. The ask
  runs when `PermissionPanel` appears, before the button is offered, and once a
  launch — macOS replies by offering Settings rather than granting, so a second ask
  buys nothing.
- A call is detected the way mute is, and offered rather than acted on — unless the
  owner switched on automatic recording, which only Slack and Teams with a found window
  get. `CallWatch` reads Core Audio's process list every two seconds; a known call app
  running microphone input is a call beginning (Teams holds it from the join, muted or
  not), and its release is the call ending. Slack and Teams get a persistent banner above
  the focused call window, found through its mute control. It follows the window
  and hides when another window is focused. If there is no room above, it sits just
  inside the top edge. Other apps or an unidentified call window use a notification.
  The banner's Record and Audio Only buttons start its call window directly, matched by
  process, bounds and title, with ownership checked again before capture. Missing or
  ambiguous windows are rejected. Notification fallbacks (Record, Record Audio Only)
  still open the picker; Dismiss suppresses the offer for that call.
  Starting a recording or ending the call removes the reminder. An
  app testing its microphone looks like a call, which is why nothing records until
  the button is pressed. One offer per call, withdrawn when it ends, only while
  idle, off in Settings › General. Notifications are asked for the first time
  there is one to show, so the dialog arrives with its reason in view.
  "Record Slack and Teams calls automatically" (Settings › General, off by default,
  with Window or Audio only beside it, both in `Preferences`) skips the banner: while
  idle with setup complete, a Slack or Teams call's window is looked for by the banner's
  own search (`CallReminder.watch`) for as long as the call lasts, and the moment it is
  found and captured-checked it starts through `RecordingController.start(video:)`, with
  a notification that says so and carries Stop Recording. The notification offer still
  appears after three seconds without a window (when offers are on) and is withdrawn if
  the window turns up. Other apps keep the offer because there is no window to be sure
  of: an app's display recorded unasked, or a guessed window, is not something to start
  on a microphone grab. Only a recording started this way is stopped by the call ending,
  and only after the microphone has stayed released for `CallAutoRecording.endGrace`
  (10 s): a headset reconnecting or the app restarting its audio drops the microphone for
  a moment, and a call cut in two is worse than ten seconds of silence at its end. The
  call taking the microphone back within that cancels the stop. A window closing ends it
  as `noCaptureSource` like any recording. A manual recording, or one already running or
  saving, is never started over or stopped. The decisions are `CallAutoRecording`, pure
  state the controller feeds, and are tested without a call. Turning the switch on
  mid-call applies from the next call; off while looking hands the call to the offer.
- A new install opens on the welcome window, once (`Preferences.welcomed`), and Help
  brings it back. Three steps: permissions, on-device engines and speaker recognition,
  and what happens after a call. Screen Recording and Microphone must be granted before
  setup can continue, because recording needs them; Accessibility (mute tracking) and
  Notifications are optional and say what they add. Screen Recording says it is needed
  for audio-only recordings too, since system audio comes through ScreenCaptureKit.
  Parakeet's download includes ffmpeg when it is missing, so its size counts it and the
  separate Recording tools card shows only on a Mac that has Parakeet without ffmpeg. The
  last step writes the same preferences Settings does: the call-start choice (offer,
  record automatically, or nothing, which is Settings' two switches), one AI provider
  for review, summary and translation, review and summary on or off, and the transcript
  language, with a way into Settings › AI Apps. Recording entry points also require
  completed setup.
  Screen Recording granted during a run takes effect for a newly
  launched process, so the window says so and offers a relaunch. Welcome is a
  separate window so it cannot block quitting. Finishing setup opens
  the library; later launches open no window.
