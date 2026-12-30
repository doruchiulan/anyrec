# Sharing

Sync and shared meetings. The code is in `Sources/AnyRecKit/Sharing` and `Sources/AnyRecBar/Sharing`.

## Rules to keep

- A recording's cloud copies are the synced ones. The original stays in the
  library on the owner's Mac and is what the app works from; `MeetingSync` publishes it
  one-way into a team folder (never reading anything back into it), the sync location's
  and any other folder it was also synced to, one copy each with its own id
  (`MeetingSyncState.publications`, a list per recording, the location's first; state files
  from before held one, which becomes the first; the recording's `sync-id` lists every
  copy's id, one a line). Each copy is made, checked and put back on its own, and one that
  fails does not hold up the others. Share Files… only
  hands files to the system share sheet — the "Save to OneDrive/iCloud" export is gone, and
  old export folders are never deleted. The cloud badge (list and header) means exactly
  "the synced copies are uploaded" (`CloudMark.uploaded`, from `TeamLibrary.marks`, with marks of
  their own for going up, failed, and someone else's not here yet); a saved Slack link or an old
  export no longer shows one. The sync button's icon is the state, filled and tinted once synced
  so it cannot be read as the action: `checkmark.icloud.fill` in the accent colour synced and
  uploaded, `arrow.clockwise.icloud.fill` uploading, orange `exclamationmark.icloud.fill` needs
  attention, the plain outline `icloud.and.arrow.up` not synced (the outline of the
  checkmark read as the same icon as the arrow). Folders are named with the cloud that keeps them
  (`CloudFolder.provider(of:)`: iCloud Drive, OneDrive with its account, Google Drive,
  Dropbox, Box, else "on this Mac"), as "AnyRec (iCloud Drive)". There is one sync location
  (`MeetingSyncState.location`): where "Sync to …" sends a recording and the one folder
  colleagues' meetings are read from. It is chosen by the Sync button's Choose Sync
  Location… (the first sync while there is none; a later "Sync to Another Location…" adds a
  copy elsewhere and leaves it), and shown, changed and disconnected in
  Settings › Recording › Sharing (`setLocation`, `disconnect`). Disconnecting clears it, so
  nothing offers it any more; recordings synced there stay synced. Older state files kept a
  default folder (`lastFolder`) and a separate list of connected team folders; the first
  stands in, else the first connected folder. The sync menu says where things stand first ("Synced to …"
  with up to date / uploading / restored / needs attention, "Synced to 2 places" with a
  submenu per place, or "Not synced"), then per copy Show in Finder and Stop Syncing (Here)…,
  which removes that copy alone; then Sync to the location if it has no copy there, and Sync
  to Another Location…. There is no Move to…: a move left in an older state file is finished
  (`previousFolder`). Deleting a synced recording asks: Remove Shared Copies (every copy
  withdrawn, then the original trashed) or Keep Shared Copies (the original trashed first,
  then `MeetingSync.forget` lets go of the copies untouched: nobody updates or restores them
  any more, and the one in the sync location is listed under Shared with You like anyone's). Each shared copy is protected: the team folder should be
  shared view-only (the folder picker says so), and each publication keeps a fingerprint of
  what AnyRec wrote (`MeetingPublication.fingerprints`: the size of the recording and its tracks, the other
  files' SHA-256); a refresh that finds the shared copy changed, partly deleted or gone publishes
  again from the original — small files rewritten only where their contents differ, the
  recording copied only when missing or the wrong size — and records `restored`.
  The check runs every ten seconds, so a small file is read again only once its size, inode,
  modification or change time has moved.
- Each launch leaves alone the copies an earlier one published whole. The state file keeps a
  digest per copy of what it was made from (`PublishBasis`, in `MeetingSyncState.bases`),
  written only after a publish that left nothing out. It is a digest because the parts hold
  names and titles. A copy is published again when the digest is absent, unreadable or
  different, when a shared file is changed, missing or not on this Mac to be read, or when the
  folder holds a conflict copy or a file that should not be shared. Raise `PublishBasis.format`
  with every change to what a publish writes from the same recording: without it, copies
  already published keep the old contents.
- File → Share Files… prepares playable media with captions and metadata through
  `RecordingShare.prepare`. Toolbar Share sends the finished summary through Slack.
- A synced meeting is everything its page needs, and opens in the same page as one's own
  (`LibraryEntry.shared`, built by `SharedMeeting.entry(in:)` from `Meeting.json` alone), read
  only: no desk writes (`SpeakerDesk.readOnly`), no summary, ticks or regeneration, and
  nothing is ever written into the team folder by a viewer. Make a Copy is how a viewer edits.
  It says who shared it by the publisher's Mac account full name (`SharedMeeting.sharerName`),
  never the transcript's or the voice library's name for them, which differ between calls.
  Published: the merged file, beside a video its mixed audio alone as `Recording.m4a` when the
  owner's recording has one (a name older readers already accept; a Make a Copy leaves it out),
  `Tracks/Call audio.m4a`, `Tracks/Microphone.m4a`, `Meeting.json`
  (transcript, summary, waveform, duration, size, roster, the call track's offset, every
  file's size), `Sources.json` (selected and compared sources, without diagnostics),
  `Preview.jpg`, `Summary.md`, `Transcript.md`. Never voiceprints, the library, the polls,
  earlier sources or the raw microphone. Fields added after `mediaStamp` are optional, so
  older manifests read and older versions ignore them.
- The shared microphone is a rendering with every stretch the call was not listening
  silenced (`SharedTrack`, the mix's own gate): the master holds what was said to the room
  while muted. It is shared only where the mute was followed (`MicrophoneLive.followedMute`:
  `muteRead`, or more than one live span in files from before that was kept); otherwise the
  call's track is published alone and offers no switch, since it would be the meeting
  without its recorder. A copy keeps the tracks to listen to, and `TranscriptionService.tracks`
  returns none for it: transcribed here, the recorder would come back as this Mac's owner.
- No file in a team folder is opened before it is here. `CloudFile` reads the file system's
  own facts (they work for OneDrive, not only iCloud), on a fresh `URL` each time because a
  `URL` caches what it was first asked; `fileExists` is true of a file that is only in the
  cloud, and opening one blocks until it has arrived. The recording is fetched when something
  is played (`Playback.ready`), the tracks when one is switched off, with the provider's own
  `Progress` for that file (`CloudProgress`, what Finder's pie is drawn from), and there is no
  time limit: a 90 s one failed on any long call. A recording missing beside its manifest has
  not been uploaded by its owner yet, and is waited for. `TeamLibrary` is the one place that
  polls (1.5 s while something moves, 8 s otherwise); rows read its `marks`, which change only
  when a mark does.
- Publishing is off `MeetingSync`'s actor, one at a time per recording, and a new meeting is
  made whole outside the team folder and moved in. JSON there is written with sorted keys:
  unsorted, Swift's per-launch hashing made an unchanged `Meeting.json` different bytes at
  every launch, so each launch uploaded every meeting again and left conflict copies
  ("Meeting-Alex's MacBook Pro.json"), which blocked Stop Syncing. A conflict copy of the
  manifest carrying the meeting's id is removed; any other file found there is not ours.
  Uploaded means every published file is (`SharedUpload`), the tracks included.
