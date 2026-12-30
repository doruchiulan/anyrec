# Participant identification rules

The rules that speaker naming, the voice library and the People panel must keep. [Participant identification](participant-identification.md) describes the design.

## Rules to keep

- Undo restores an answer only while the same transcript and speaker assignments
  are active. It changes the speakers layer and reverses the corresponding voice
  library edit. Later summaries, translations and reviews stay on disk.

- For local transcription, the tracks say *who*. `SpeakerAttribution` compares the two
  envelopes, aligned and of the microphone the mix used, over each line's span, so attribution stays exact without the engine
  knowing anything about the participants. It is also why bleed no longer
  misattributes: an echo is quieter than what caused it, so an echoed line still
  scores for the caller. Two more checks, both from a muted speakerphone call that
  came back with six lines of "Me": the mic has to clear `SpeechRegions`' own
  threshold, because against a digitally silent call any room noise wins the
  ratio; and in a bleeding recording the mic is read with the duck replayed on its
  envelope, as the engine heard it, because a cue that lands inside the far end's
  sentence ran 1.9× the wire copy in the raw mic and was nothing but the room.
- For local transcription, only the far end needs diarising. Slack
  pre-mixes every remote participant into system audio, so energy can answer "me
  or the call" and nothing finer; `VoiceSeparation` runs FluidAudio over the mix
  after a local engine has written the words, letters the voices by first appearance
  and lays them over the lines by overlap, cutting a paragraph at sentence ends
  when its halves disagree. Energy keeps the last word on "Me".
- OpenAI diarization keeps its speaker labels and segment times through attribution
  and speaker processing, including on merged-only recordings. `SpeakerRecognition`
  samples clean passages for each supplied label; `SpeakerEmbedding` uses the pinned
  local model's FBANK and embedding stages without segmentation or clustering.
  Voiceprints match against the existing library without changing speaking turns.
  Short, overlapping or inconsistent samples remain unnamed. Missing models or
  extraction failures retain nameable labels with no reusable print.
- A voice named once is found on the next call. The diarizer's centroid per voice
  is its print, the speakers layer keeps each letter's print beside the
  tracks, and naming a letter — `anyrec speakers`, the prompt after a transcript,
  the Speakers panel — files the print under the name in
  `~/Library/Application Support/anyrec/voices/`. The next recording matches every
  voice against the library by cosine similarity and names what it recognises.
  Nothing caps the library: OpenAI's known-speaker references stop at four, which
  is why they are not used — a meeting here can be twenty people. The 0.5 match
  threshold is provisional, set from FluidAudio's own table, and only ever moves
  up until it has been measured on real calls: the wrong name is the worse mistake.
  A match also needs a margin (`VoiceLibrary.margin`, 0.05) over the next person: a real
  call matched one voice to a colleague at 0.68 and to the owner at 0.68, and named it by
  which came first.
- The owner's word is necessary but not enough to file a print (`VoiceLibrary.consider`,
  in `VoiceSafeguards`). It is refused — the lines still take the name — when the voice
  spoke for under 20 s, when the call window saw several people in it (`fusedNames`), or
  when it sounds like someone else in the library more than like the person named; a
  print unlike all of its person's others (below 0.3) waits (`Person.waiting`), is never
  matched or exported, and joins only when a second waiting print agrees. Each voice
  records what happened (`Voice.kept`), and the Speakers panel says "named for this call
  only" and why. Naming or giving away a voice the library had recognised as someone sends
  the print of theirs that made the match to probation (`VoiceNaming.repair`). The library
  checks itself (`issues`): two records 0.8 alike are asked about once in People ("Same
  Person" merges with `mergePerson`, the other name kept as a nickname; "Different People"
  is remembered in `notSameAs`), and a print unlike the rest of its person's is offered for
  removal. Found on the owner's real library: two of their own prints 0.10 alike, one
  matching their microphone at 0.77 and the other at 0.15; a nickname and a full name, twice, each one
  person under two records.
- A person keeps at most six prints (`VoiceLibrary+Curation`): every print joins through
  `Person.admit`, which refuses a near-copy (0.92 alike) of one they have unless it was made
  from more speech (it then takes that one's place), and past the cap sets aside the most
  redundant print weighed against its quality (speech it was made from, up to two minutes,
  and agreement with the person's other prints), never the best. Set-aside prints are kept
  (`Person.retired`, ten at most), never matched or exported, and People brings one back.
  A print records the seconds of speech behind it (`PrintOrigin.seconds`; older prints count
  as 30). One print per confirmed call used to pile up without limit, and every extra print
  was one more chance for a wrong match.
- A print is filed only by the owner: naming a whole voice, or giving one to Me. And
  what a naming filed can be taken back, because a wrong pick otherwise goes on matching
  that voice to that person on every later call — the owner once picked a "sounds like"
  name for their own voice, and the other person's record then held the owner's print.
  The voice records what its naming filed (`Voice.filed`: saved name, whether the record
  was made by it, the alias it added). Renaming an owner-named voice, or giving all its
  lines to Me, Call or another speaker (`SpeakerEditing.give`), first removes that exact
  print and that alias (`VoiceNaming.takeBack`); prints from other recordings are never
  touched; a voice named before `filed` existed is looked up by name and only its exact
  print removed. A record left empty is removed only when that naming made it; a person
  who existed before is kept, empty or not. Given to Me, the print joins the library
  owner's record, and with no owner it is filed nowhere. A print a person already has is
  not filed twice. Each print filed carries a `PrintOrigin` (recording folder, when;
  nil folder for an import), older files read without it ("earlier") and exports leave
  it out; People in Settings, a People row's context menu and `anyrec speakers --people`
  / `--remove-print` list a person's prints and remove one.
- Nothing is left as "Me", "Call" or a letter. The person recording is called by name:
  `RecordingVoices.meName` (in `names` under `RecordingVoices.meKey`), set when a transcript
  is written from the library's owner, or by the owner in the Me row ("Who are you?",
  `SpeakerEditing.nameMe`, which also marks that person the library's owner, making a
  print-less person if nobody has the name). Markdown, SRT, summaries (a written "Me" is
  filled too) and MCP render it; the app's transcript keeps the Me speaker, for its colour
  and choices, and only labels it with the name. Older transcripts keep "Me" until named.
  Call lines no voice claims are a row of their own (`Row.choosable`, never `nameable`, so
  the terminal does not ask about it). They are mostly fragments the voice separation could
  not place and can be anyone on the call, so the panel lists them one by one (five, then
  Show All), each with its own play button and "Who Said This?", which opens
  `LinePersonPicker` for that line only: in this call (you, the speakers and everyone else
  the call window showed, the current one ticked), then Someone else… with the voice library
  searchable A to Z and a new person (`RecordingSpeakers.lineChoices`). A transcript label
  opens the same picker. It replaced two sections that read alike — names that renamed and
  speakers that took the line — where a speaker in the call appeared only in the second. Giving them all to one person is offered only when the
  transcript has exactly one other speaker and the call window listed nobody else. In a call of two whose window was
  readable for half the recording, leftover Call lines go to the one other person when the
  transcript is written (`ParticipantAttribution.nameCallLinesForOnlyOther`), except lines
  the window showed the owner on, and not while an unnamed voice could still be them.
- Speakers are checked and changed in one place: the recording page's "People in this call"
  (`PeoplePanel`), Fable's design, which replaced the Speakers panel's five flows (a Call
  row, review cards, auto-opened voice rows with rename and "give every line" sections, the
  same behind Change…, and "Change who you are") because the owner could not tell them apart.
  It asks one plain question at a time (`RecordingSpeakers.questions`) and answers by picking
  a person; whether that renames or joins two rows is `SpeakerDesk.assign`'s business. Each
  question says what its answer moves and whether it can teach the library the voice (only a
  whole voice of one person with a print and 20 s of speech) or fixes this call only. A mixed
  voice's lines the call window showed one of its people alone on are assigned as its question
  appears, once and undoably, so only the lines it could not settle are asked. A
  transcript label opens `LinePersonPicker`, which moves that one line only. What follows
  describes the older panel and still holds for the Kit's rows. The panel lists every
  speaker with lines, Me included, those needing a look first (unnamed, conflicting,
  possibly two people, with pending line corrections, or probably you), each with how it was named,
  its talk time, up to three clips, candidate names and the review's corrections of its
  lines; then the Call lines no voice claims and the call window's roster. Every row
  but Me, once expanded, also offers "Or give every line of … to" Me, Call and every
  other speaker — `GiveToChoices` — through `SpeakerEditing.give`; Me is left out of it where the names above
  already offer Me, so a probably-you row keeps its one Me button and remember tick. It
  replaced the naming card, the corrections card and the roster card. Nothing in it
  sends anything anywhere or calls a model.
- A clip is a line of that speaker at least 2 s long that no other speaker's line
  overlaps and that has no pending correction, at most 8 s, centred in the line; up to
  three, one from each third of the call where one qualifies. Playing one plays exactly
  its span and stops (a boundary observer, removed by any seek, toggle or other clip),
  and its line lights up through `currentLine`. A voice's longest line is no longer its
  sample: it played on into the next speaker and was the line most likely to hold two.
- Candidate names come from `RecordingSpeakers`, the same list for the app and the
  terminal, best first: the call window's names for the voice (with "only one left" —
  the one roster name not yet given to a voice or the owner — ahead of them when the
  call window named nobody for this voice, and right after when it did), the library
  match (shown name) and the review's resolution, names the voice introduced itself
  by, the rest of the roster, the Slack title's first segment (Slack only), and up to
  two saved voices with similarity in [0.3, 0.5) worded as a question — only people in
  the roster when the call window was readable for at least half the recording, since
  anyone else was not in the call. A name another
  speaker carries (by any of a person's names), the owner's names and the speaker's
  own name are never offered, and one person is offered once.
- A speaker is probably you (`YourVoiceEvidence`, read at display time so it holds for
  transcripts from before the owner merge) when its name or saved person is the library
  owner, its saved person answers to the owner's name in the call window (their tile, or
  whoever it showed during Me lines), or the window showed the owner for most of its
  indicated time. Its first candidate is Me (`.yourVoice`), which gives every line to Me
  (`SpeakerEditing.giveToMe`); it counts as one to check and is offered no sounds-like
  names. On call-window evidence, with no library owner yet and a name the owner did
  not type, an "I'm <name>" tick beside Me (on by default) also sets that
  person as owner and files the window's name as their alias. The owner flag is never
  set without that tick or the owner choosing who Me is; the terminal never sets it. A real Slack 1:1 showed the owner's
  own voice as a third speaker offered two strangers from other calls and no Me. Picking a whole-voice
  name goes through `VoiceNaming` and marks it `namedByOwner` ("named by you"); the
  call window's name is learned as an alias only for a typed name or the call window's
  own. Giving one line to Me, Call or another speaker changes the speakers layer only;
  giving every line of a voice also takes back what naming it filed (and files it under
  the owner when given to Me); either way the summary then says it is stale. Naming keeps the
  voice's identity evidence (conflict cleared) so its candidates survive for "Change…".
- A typed name completes from everyone already named (`RecordingSpeakers.completions`,
  matching in `PersonCompletion`), the same list for the "Someone else…" field — the
  panel's and the transcript label's, a native `textInputSuggestions` list — and the
  terminal prompt. Every name a person answers to is matched (shown, saved, aliases,
  display name) ignoring case, diacritics ("ș", "ş" and "s" alike) and spacing: a
  whole name first, then the start of any word, then anywhere, each tier nearest voice
  first. The owner, people another speaker carries and the speaker's own person are left
  out unless the text is exactly one of their names; with nothing typed, the saved voices
  nearest this one, with no threshold. A name that is exactly one person's
  (`person(for:typed:)`) — what a picked completion fills in — is filed under that
  person's saved name through `SpeakerEditing.name(…, person:)` and `VoiceNaming`'s
  `people`, never as a new record, even when two people are shown under one name; the
  terminal lists matches as numbered choices first and uses a unique exact match
  directly. A name nobody answers to is a new person. The call window's alias is filed
  under the saved name the print went to. Nothing in it calls a model.
- A person is one library record: saved name, aliases, prints, owner flag, and the
  display name a call window showed most recently. A call window's display name that
  corroborates a voiceprint match is agreement, filed as an alias and as that display
  name (names only — call evidence never enrols a print); it is a conflict only when
  the display name belongs to someone else or two compete. The saved name stays the key
  the library is filed and matched under, but transcripts call a person what the call
  window showed in this recording, else the display name learned on an earlier call,
  else the saved name — so a nickname typed once ("Alex") reads as the call's name
  ("Alex Example") from then on, even in calls whose window was unreadable. A name
  typed for a voice in a recording beats all three. Names are settled when a
  transcript is written; older transcripts keep theirs. Old library files and
  `.anyrecvoices` read without aliases, owner or display name; exports carry the
  display name but never the owner flag, and an import never replaces a display name
  already learned.
  Call evidence is scored by consistency where it exists, not by coverage: the Slack
  windows in real calls were readable for 13 s and 106 s, and a coverage rule threw
  away evidence that pointed at exactly one person per voice. Polls marking several
  people agree with a name but never supply one.
- The owner is never two speakers. A diarized voice that is the microphone's speaker
  (mostly inside measured "Me" lines, the library owner's print, or the owner's display
  name in the call window) gives its lines back: to the person the window showed when
  it showed only someone else; to "Me" when the microphone was live (`microphone-live.json`,
  four fifths of the line) and either carried speech or the window showed the owner
  speaking; otherwise to the call. The window's clause is for speakerphone: a bleeding
  microphone is held under the call, so the duck holds it down exactly where the owner
  talks over or straight after the far end, and "carrying speech" (judged on what the
  mix heard) failed on every line the diarizer heard as the owner — a Slack 1:1 sent all
  five to Call; now four go to "Me". Never "Me" while the window showed someone else or
  the call could not hear the microphone. A real 1:1 had 16 lines as "Me" and 11 under
  the owner's own nickname. A display name the window showed for the owner is never
  filed as the alias of a non-owner whose print a voice matched. Whoever the window showed
  speaking during Me lines counts as the owner only when it labels no tile as the owner's
  (Slack); with a tile (Teams' "Myself video"), a different name is someone else at the same
  microphone. A colleague in the owner's room, shown speaking from their own laptop, was
  learned as the owner's display name and named the owner on every later call, Slack
  included. Names match across a directory's "Last, First (Contractor)" and "First Last"
  (`VoiceLibrary.nameKeys`), so one person's call name is never filed under another.
- Attribution is per line, never per voice. A diarising model fuses two people
  into one letter when they take turns quickly, and a voice weighed as a whole
  then averages out below the margin — so nothing is claimed and nobody is "Me",
  which is exactly how a three-way call came back with one speaker holding both
  sides of it. Each line is measured on its own. The letters left over are
  renumbered from the top afterwards, so a transcript never opens on "Speaker B".
- A segment holding two people is cut at its sentence ends. One letter covers a
  whole span when a reply lands inside it — "Can you hear me? Yes,
  fine." was two speakers in one cue — and no diarising engine returns word times
  to place the seam. Sharing the span out by sentence length put the cut 33 ms
  from the real handover on that recording, which is close enough that each part
  lands on its own side of it. The cut is kept only when the parts disagree about
  who was talking, so ordinary punctuation never fragments a line.
- Voices travel as one file, `.anyrecvoices`: the library's people and prints as JSON,
  no audio. Importing adds the people a library does not have and the prints it does
  not have under names it does, so a team names each person once. File › Import and
  Export Voices, the People list and the welcome window all go through the same two
  panels on `RecordingController`, which report in an alert, since the menu and the
  welcome window have nowhere else to show a result. An incoming person is matched by saved name, else by
  the one person here answering to their name, an alias or the display name; their name
  is then filed as an alias. The extension is undeclared, so `VoiceLibrary.contentType` is
  `UTType(filenameExtension:)` *without* `conformingTo:` (with it the dynamic identifier
  differs from the one Finder assigns, and the open panel greyed every voices file out),
  and import also accepts `.json`.
- `ANYREC_VOICE_LIBRARY` points the voice library at another folder. It exists so a replay
  against copies of real recordings can run without writing aliases into the owner's
  library; tests pass a library folder explicitly instead.
