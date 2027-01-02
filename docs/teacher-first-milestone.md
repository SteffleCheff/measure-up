# First teacher milestone: Au clair de la lune

The teacher should tell a hard start from a broken join, offer the right small exercise, and check later whether it held. Today it mixes the two: after two wrong starts **at** bar 13 it offers bars 12–14, although the learner never played from 12 into 13.

This design covers one piece, played with both hands at the learner's own pace. It is built in [four steps](#build-steps).

- **Passage**: bar 9 (left thumb takes over on D) or bar 13 (right thumb returns to C).
- **Start**: the take begins at that bar. **Join**: the learner plays into it from an earlier bar.
- **Take**: everything played between starting and finishing, restarting or leaving.
- **Attempt**: one start or join inside a take.

## Choices

Decided:

| # | Question | Decision |
|---|---|---|
| 1 | Does trouble count when the learner recovers alone? | **No.** Only an attempt that gets the learner stuck (result "broken") counts towards an offer. A recovered attempt always means silence. |
| 2 | A learner skips a note and plays on. The live score then stays behind and the result card may never appear. | **Leave the score as it is.** The take is judged when it is closed, and an offer waits for the next card. |
| 3 | Where are takes stored? | **One JSON file.** Approved with the build. SwiftData would change the progress database, and UserDefaults is for small settings. |

Still open, decided after the first piano test:

| # | Question | Options | I recommend |
|---|---|---|---|
| 4 | What happens to the old rules at bars 9 and 13? | a) Replace them for free practice with both hands. b) Run both. | **a.** b can give two different suggestions. Practice in time keeps the old rules for now. |
| 5 | How long does "Not now" last? | a) Rest of the day. From the next day, two new broken attempts are needed. b) Until the next breakdown. | **a** |
| 6 | How does the later check happen? | a) Home starts once at a place that tests the passage. b) Wait until it happens by itself. | **a.** Otherwise a start at bar 13 may never come back. |

I would change your proposals in two places:

- **Exercise takes do not count as attempts.** Otherwise a clean exercise would look like success in the piece.
- **Clear microphone input may cancel an offer, never cause one.** The recogniser listens more easily for the notes it expects (`NoteRecognizer.swift:104-118`), so a clean result is weaker evidence too.

## 1. Recording key presses

MIDI, microphone and screen keys all arrive in `NoteInput.noteOn` with a time (`NoteInput.swift:43`), then in `SongPracticeView.handle` (`:1049`). One line there, right after the guard at `:1065`, sees every press of the take, also in "Play the whole piece". The follower stays as it is.

Lost today:

- **Pitch and time.** The follower keeps only a count of wrong notes per position (`ScoreFollower.swift:83`).
- **Fast corrections.** A right note within 0.2 s of a wrong one is ignored (`:88`).
- **Stopped takes.** They only move the bookmark (`SongPracticeView.swift:1016`).
- **The whole-piece run.** It is unguided (`PlayThrough.swift:7`), so the teacher sees nothing (`SongPracticeView.swift:310`).
- **Wrong first keys at the piano.** On Home and on the result card, only the *right* first note starts a take (`PieceToday.swift:71`, `SongPracticeView.swift:1061`). A hard start then looks clean. Fix: keep the keys pressed on Home and on the result card of this piece, read those from the 5 s before the start, and call that start "not sure" if one was wrong.

Microphone notes can arrive out of order, so sort by time. If a take has both MIDI and microphone notes, judge the MIDI notes only.

## 2. What is stored

**Take:** score id, date, bars, hands, tempo (none = own pace), exercise or not, hints used, how it ended, interruptions, and the presses. **Press:** note, milliseconds from the start, source.

**Attempt:** passage, start or join, result, reason. It is calculated from the take, so a better rule also improves old takes. The file keeps the attempts next to each take to save time; when the rules change (`PassageTeacher.rules`), they are calculated again.

**Offer:** passage, start or join, date offered, date declined.

- **Place:** `Application Support/Teacher/au-clair-de-la-lune.json`. UI tests use a temporary folder, as imported songs do (`MeasureUpApp.swift:39`).
- **Size and deletion:** at most 10 KB for a take of 1000 keys. Keep 50 takes with at least one press, each with every key of the piece. The file is compressed; older files without compression are still read. When there are more, the oldest take without an attempt goes first (one that reached neither passage, an exercise, practice in time or with one hand), then the oldest of the rest. The newest 5 takes with the beat always stay. So short takes of the opening do not push out the ones needed for the check on a later day. The inspector gets a "Delete recorded takes" button. No audio is stored.
- **Existing progress:** the database and the saved keys (`phrase.1.*`, `teacher.last.*`, `teacher.journal.*`) keep their format. The new file starts empty. New fields in `PieceJournal` must be optional: if decoding fails, the journal silently starts empty (`PiecePlan.swift:19-22`).

## 3. The rules

After the take, line up the presses with the score using the fewest possible differences (extra, missing or replaced note). Notes after the last press are "not played", never "missed".

| Result | Rule |
|---|---|
| **Clean** | The first note of the passage is right at the first try, without a long gap (joins only), and the next 3 notes are clean. |
| **Recovered** | Trouble at the first note, then the next 3 notes are clean. Trouble is a wrong key (corrected or not), a long gap, or skipping the whole group of repeated notes. |
| **Broken** | Trouble, and the next 3 notes are not clean. Or at least 2 wrong keys and then a stop. The reason tells if the learner stopped, or made more mistakes and played on. |
| **Not sure** | Everything else. For example: trouble heard by microphone, a pause for listening or settings, under 80% of the notes before a join matching, a stop before the passage, or a slip just after a clean first note. |

**Keys written together** count as one step, and the learner may play them in any order. In the table, "note" means such a step. A wrong key among them counts as a wrong key. A key or a whole chord struck again within 0.3 s is no mistake. A stop between the keys of the first chord counts like a long gap: from 2.5 s it is trouble, over 15 s "not sure". When a key of a chord is missing and the learner plays on, the attempt is "not sure".

**The next 3 notes** become the rest of the beat when that has more notes. A beat is the lower number of the time signature, so an eighth note in 3/8.

**A phrase that starts inside a bar**, as in Für Elise, is judged from the beat where it really starts (`Score.phraseStarts()`). All steps up to the next bar line lead into it: a wrong key at any of them is trouble at the start of this phrase, not of the phrase before. The next 3 notes come after that bar line. It is a start when the take begins in that bar, although a take begins at the bar line and so has a few keys of the phrase before. When the learner leaves those keys out, the result is often "not sure". Going back to the bar line of that bar counts like starting the phrase over, not like going back to an earlier bar.

**The same music counts as one place**, the first one in the piece. Two starts are the same when all notes match from the start of the phrase to the end of the next bar. Two joins also need the same bar before, because the way in is part of the join: in Für Elise bars 15 and 52 are one join, bar 38 is another. An offer names the first place.

These rules leave the results in Au clair as they were: it has one key per step, one step per beat, bars 9 and 13 start on the bar line, and their music differs. They are tested with other pieces, but the teacher judges only Au clair.

Two broken attempts at the same passage, both starts or both joins, with no clean one between them, make an offer due. A recovered or "not sure" attempt is silent: it neither counts nor resets the count. If both passages are due, bar 9 goes first. If a start and a join at the same bar are due, the start goes first.

The inspector still records and shows recovered attempts, and says how many there were at the same passage. The piano test can then show if ignoring them is right.

**Long gap:** the wait is more than 1.5 times the expected time *and* at least 2.5 s longer than it. Expected time is the written length at the learner's own median pace in this take, from at least 4 other notes. More than 15 s extra is "not sure". With fewer notes the pace is unknown, and an otherwise clean join is "not sure". The wait before a start is recorded but not judged.

The current pause rule (`PhraseFlow.swift:21`) needs 3 times the expected time and ignores gaps from 15 s. Bars 9 and 13 both follow a four-beat note. At half speed it fires there only between 14.4 and 15 s, and below that speed never.

**Going back in one take:** playing an earlier bar again is not a mistake. When the keys that count as wrong at the passage are the notes from the start of an earlier bar on (the first 4 notes, or all until the learner stops), only the last pass is judged. So bars 5–8, back to 5 and on to 16 is a clean join at 9. The last C of bar 8 bouncing before a clean bar 9 is clean too. If the take begins at bar 9 or 13 but the learner played from an earlier bar, the start is "not sure".

A learner who gets stuck, starts the bar over or goes back, and then plays into the passage cleanly in the same take got going alone: recovered, not broken.

This has a price: a few real mistakes sound like going back, for example C C and a stop at bar 9 (the start of bar 5). They are "not sure". Bars 5–8 and 13–16 are the same tune, so stuck at 13, back to 5 and stuck at 13 again in one take counts as recovered.

**Limit:** bar 9 opens with four Ds and bar 13 with three Cs. If one is skipped, nobody can tell which one. The inspector says "one repeated note skipped, played on", and the result is "not sure". This also holds after trouble at the first note: a long wait before bar 9, then three of the four Ds and a clean rest, is not sure. Another wrong key in the next 3 notes still makes it broken.

**Keys before the start:** a wrong key in the 5 s before a start makes it "not sure", never trouble. Keys within 1 s after the last press of the take before are left out, because they still belong to that take, like a bouncing last C.

**Guesses to test:** that a recovered attempt does not reset the count, two attempts, 3 notes, 1.5 times, 2.5 s, 15 s, 5 s, 1 s and 80%. The 2.5 s, 15 s and 80% come from existing rules.

## 4. Living with the old rules

One new file, `PassageTeacher.swift`, holds the rules. `PracticeTeacher.next` stays the only place that picks a suggestion and receives the due offer as input.

| Existing part | Change for Au clair, free practice, both hands |
|---|---|
| `PracticeTeacher` | A due offer comes before the repeated-problem rule (`:92`). That rule skips the first beats of bars 9 and 13 and still covers the other bars. |
| `PhraseFlow` | Its gaps at those two beats are ignored. |
| `PhraseMemory` | Stays the bookmark. Slips at those two beats no longer set `revisit`, which today mixes starts and joins (`PilotPiece.swift:308-314`). |
| `PieceJournal`, `PiecePlan` | Reused. An unanswered offer appears on Home as today. A withdrawn or declined one is removed there too. |
| `RunReport` | Unchanged. After "Play the whole piece" the learner sees only this card; an offer waits for the next guided result. |

## 5. What the learner sees

The existing result card (`TeacherInspector.swift:47`) shows the offer. Nothing appears while playing.

| Case | Button | Text |
|---|---|---|
| Start at 9 | Practise bars 9–10 | The start of bar 9 was hard twice. Start on D with your left thumb and play on. |
| Join into 9 | Practise bars 8–10 | The change into bar 9 was hard twice. Hold the long C and get your left thumb ready over D. |
| Start at 13 | Practise bars 13–14 | The start of bar 13 was hard twice. Hear the tune return, then start on middle C. |
| Join into 13 | Practise bars 12–14 | The change into bar 13 was hard twice. Hold the long G and get your right thumb ready over middle C. |

- **Decline:** the app has no decline today. Add a "Not now" text button to the card, and to its menu on a phone in landscape. The card then shows the normal next step, and Home does too.
- **Check in the piece:** after a clean exercise, the existing "Back to the piece" restores the original bars. The next attempt of the same kind is the check. A join is checked by playing through it. A start can only be checked by starting there again and playing on.
- **Later visit** (another calendar day): Home starts once at the passage for a start, or one phrase earlier for a join. It uses the existing "Continue from bar …" button, and "Play the whole piece" stays available. Clean means "held". A broken attempt counts as the first of two again.

## 6. Replaying takes in tests

The rules are one function: take and score in, attempts and reasons out. Times are stored, so tests need no waiting. A helper builds a clean take from the score and changes it. "Copy take" in the inspector exports real takes as test files.

| Test take | Expected |
|---|---|
| Clean 1–16 | Two clean joins, silence |
| Start at 13: D, then C, plays on; once | Recovered, silence |
| The same twice | Recovered, silence |
| Two wrong keys at 13, then restart; twice | Broken, offer 13–14, not 12–14 |
| Stuck, recovered, stuck at 13 | Offer 13–14 |
| From bar 5, two wrong keys before D at bar 9, then stop; twice | Offer 8–10 |
| One broken start and one broken join at 13 | Silence: not comparable |
| Broken, clean, broken | Silence |
| Long gap into 9 at half speed, then plays on; twice | Recovered, silence |
| Slow but even playing | Clean, silence |
| Bars 5–8, back to 5, then 5–16 without a mistake | Clean, silence |
| Bars 5–8, back to 5, three Cs, then a stop; twice | Not sure, silence |
| Take 9–16, but played from bar 1 or 5 | Start at 9 not sure, silence |
| Any clean replay: stop at any note, back to the start of any earlier bar | Never broken |
| Wrong key at 13, starts the bar over, plays on; twice | Recovered, silence |
| One of four Ds skipped, plays on | Not sure, silence |
| Long gap into 9, one of four Ds skipped, plays on; twice | Not sure, silence |
| One wrong key instead of the first D, then the other three Ds, plays on; twice | Recovered, silence |
| Wrong key before a clean start; or the last note bounces, then a clean start | Not sure; clean |
| All four Ds skipped, plays on; twice | Recovered, silence |
| Stop after bar 8; or wrong notes by microphone, twice | Not sure, silence |
| Offer due for a join, then a clean whole-piece run | Offer withdrawn, also on Home |
| "Not now", then two more broken attempts that day | Silence |
| "Not now", then two more broken attempts the next day | New offer |
| Clean exercise, then a clean join in the piece; clean again on a later day | "Improved in the piece", then "held" |

## 7. First piano test

The new rules only watch. The old suggestions still appear, so ignore them and choose "Play again".

**You need:** the iPad with a MIDI piano and the inspector switched on.

1. Play the whole piece normally, then slowly but evenly.
2. Start at bar 13 twice with a wrong first key and play on, then once cleanly. Also try a wrong key first from Home and from the result card.
3. Start at bar 13, play two wrong keys and press Restart. Do this twice.
4. Play from bar 5 and hesitate before bar 9, twice. Do the same from bar 9 into 13.
5. Correct a slip quickly, then one slowly. Skip a note and keep playing.
6. Disconnect MIDI and repeat steps 1 to 3 with the microphone.

**Watch for:** Does the inspector say what you felt? Does a musical pause count as trouble? Does the score get stuck after a skipped note? Would an offer after two breakdowns have helped or annoyed you? Were the recovered attempts fine to ignore? Copy every take that was judged wrongly.

## Build steps

One PR each, into `feat/new-path` until that branch is merged.

| PR | Scope | Accepted when |
|---|---|---|
| **1. Record** | Take, file, the line in `handle`, saving on finish, restart, leave and background | Tests show that ignored presses are stored, the 50-take limit works, and old progress still loads. The follower tests pass unchanged. |
| **2. Understand** | `PassageTeacher` rules and test takes. Takes without an attempt are dropped first. No visible change. | Every test take that needs no offer history gives the expected result. |
| **3. Inspector** | Results and reasons for both passages, including silence and "would offer", and the number of recovered attempts at each passage. Also after "Play the whole piece" when the developer switch is on. Copy and delete buttons. | Each take shows one reason per passage it reached. With the switch off, all screens are the same as before. |
| *Piano test 1* | Section 7 | You agree with the results, or we change the values and add your takes as tests. |
| **4. Offer and check** | Section 4 changes, texts, "Not now", check in the piece, later visit | All test takes pass. UI tests cover accept and decline on iPhone and iPad. |
| *Piano test 2* | 2 to 7 days after an accepted offer | The first attempt is judged without a new hint. |

PR 4 deliberately changes `testRepeatedChangeAndReconnect` (`TeacherUITests.swift:141`), which expects bars 12–14 after two wrong starts at 13. `TEACHER-TESTING.md` needs the same update; it also still uses the old names Today and Your playing.

## Left out

Other pieces, one-hand practice, new rules for practice in time, loudness and key release, trouble at other bars, a second kind of exercise when the first does not help, and any general skill score.
