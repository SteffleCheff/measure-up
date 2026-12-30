# Content format

MeasureUp ships with songs. Each song is one score file with its sheet music.
The learner picks a song in the Songs tab and practises any part of it.
To add a song, add its score file. It shows up in the songbook, at its stage.

All songs live in `MeasureUp/Resources/Content/Scores/<id>.json`. Keep an id
once a song is out: the app saves the practice settings of a song by its
id, and a later skill map will link to songs by id.

Check all songs with `python3 -I tools/check-content.py MeasureUp/Resources/Content`.
It must report no errors. Fix warnings unless there is a reason.

## Writing rules

- Simple English, short sentences. Many learners are not native speakers.
- Every song is public domain (composer dead > 70 years, traditional, or
  your own). Never copy a modern arrangement or a copyrighted melody. Name the
  source in `source`.
- A digital edition must be free of rights (CC0), or CC BY or CC BY-SA. For the
  last two, name the license in `license` and give credit in
  `MeasureUp/Resources/Content/SONG-LICENSES.md`. Never use an edition that
  forbids changes or selling.
- Songs are famous piano pieces, with the composer's own notes and as long as
  they are. Do not make a hard piece easier: it belongs to a later stage.
- A tune from an orchestra piece may help to fill the first stages. Use the
  composer's own tune and bass, note for note, and say in `source` which bars
  and parts they are. Never invent a left hand.
- When the notes of a song change so much that its bars are not the same any
  more, give it a new id. Otherwise clean bars of the old notes would count for
  the new ones.
- No birthday songs, and nothing that belongs to a holiday such as Christmas,
  Easter or Halloween.

## Score: `Scores/<id>.json`

```json
{
  "id": "ode-to-joy", "title": "Ode to Joy", "composer": "Ludwig van Beethoven",
  "arranger": "MeasureUp", "source": "Public domain melody, own arrangement",
  "key": "C", "timeSignature": [4, 4], "tempo": 100,
  "chords": [{"start": 0, "name": "C"}, {"start": 12, "name": "G"}],
  "events": [{"start": 0, "beats": 1, "midi": [64], "hand": "R", "finger": 3}]
}
```

- `key`: `C`, `G`, `F`, `Bb`, `Am`, `F#m`, ... The app draws the key signature
  and spells black keys with sharps or flats to match.
- `timeSignature`: any of `[2,2]`, `[3,2]`, `[4,2]`, `[2,4]` to `[7,4]`, `[9,4]`, `[2,8]` to
  `[9,8]`, `[12,8]`, `[3,16]`, `[6,16]`, `[9,16]` and `[12,16]`.
- `changes`: optional, for a song whose key, time signature or tempo changes, in order:
  `[{"start": 32, "key": "G"}, {"start": 64, "timeSignature": [2, 4]}, {"start": 96, "tempo": 120}]`.
  Each starts on a bar line and holds until the next one. `key`,
  `timeSignature` and `tempo` above are the ones at the start. The app starts
  a new line of music at each new key or time signature.
- `tempo`: quarter notes per minute, a positive whole number.
- `start`, `beats`: in quarter-note beats from the start (0.5 = eighth).
  Bar = floor(start / beatsPerBar) + 1, where beatsPerBar is in quarter
  notes (6/8 is 3). After a time signature change, bars count on from the
  bar where it starts.
- `beats` is how long the note sounds. Without a group like a triplet it is a
  whole (4), half, quarter, eighth, sixteenth, 32nd or 64th (0.0625) note,
  with no dot, one dot (x 1.5) or two dots (x 1.75).
- Triplets and other groups: `start` and `beats` hold the real time, with **at
  least 5 decimals**. A triplet eighth is `"beats": 0.33333`, the last one of
  the beat starts at `0.66667`. The app moves each number to an exact grid of
  10080 steps in a beat, so rounding never adds up. Add `"tuplet": [3, 2]`
  (three in the time of two) to each note of the group. The printed length is
  `beats` x 3 / 2 and must be one of the lengths above. Any group works:
  `[5, 4]`, `[6, 4]`, `[7, 4]`, `[11, 8]`, `[48, 32]`. The first number is
  printed over the group. Without `tuplet` the app works it out from
  `beats` for groups of 3, 5, 7 and 9 with no dotted notes.
- A note never crosses a bar line. Split it and mark the second part with
  `"tie": true`. It starts exactly where the first one ends, and has the same
  `midi`, or some of its notes where only a part of a chord is held. A tied chord
  can also hold keys of several events that all end where it starts. A tied note is drawn with a tie and is not played again. Split a
  length that is no single note, like 2.5 beats, the same way.
- `midi`: one note, or several for a chord that starts together. Middle C = 60.
  Any key of the piano, 21 to 108, in both hands.
- `hand`: `R` or `L`, the hand that plays. It is written on its own staff, R on
  the upper and L on the lower one. `"staff": "L"` writes a note of the right
  hand on the lower staff, and `"staff": "R"` the other way round.
- `voice`: optional, where one hand plays several voices at once. 1 (or left
  out) is the upper voice with stems up, 2 the lower one with stems down, 3 one
  more in between. In each voice of a hand, a note ends before the next one
  starts. Use `voice` only in the bars that need it.
- `names`: optional, the name of each note in `midi`, in the same order:
  `"midi": [63], "names": ["D#"]`. Names have `#`, `##`, `b`, `bb` or no sign.
  Without it the app spells from the key, the chord and the next note. Add
  names where that comes out wrong.
- Gaps are rests and are drawn by the app, where no voice of the hand sounds. A
  pickup is written as a full first bar that starts with rests.
- Write a repeat once, without its repeat sign. Gymnopédie No. 1 is written out,
  so that the song holds both endings.
- `clefs`: optional, where a staff changes its clef, in order:
  `[{"start": 32, "hand": "L", "clef": "treble"}, {"start": 40, "hand": "L", "clef": "bass"}]`.
  `hand` is the staff. Without it the R staff has the treble clef and the L staff the bass clef.
- `marks`: optional signs, sorted by `start`. The app uses them to tell what a
  song teaches. They do not change what the learner has to play.
  `[{"kind": "p", "start": 0}, {"kind": "slur", "start": 0, "end": 4, "hand": "R"}]`
  - loudness: `ppp`, `pp`, `p`, `mp`, `mf`, `f`, `ff`, `fff`, `sf`, `fp`
  - with an `end`: `crescendo`, `diminuendo`, `slur` (`end` is where its last note ends), `pedal`
  - on a note: `staccato`, `tenuto`, `accent`, `fermata`, `trill`, `mordent`, `turn`, `arpeggio`
  - `grace`: small notes before the note at `start`, with `"midi": [71, 72]`
  - `hand`: `R` or `L`. Leave it out for loudness and pedal.
- `phrases`: optional, where each phrase begins, read from the score by hand, sorted by `start`:
  `[{"start": 1, "sure": true}, {"start": 12.75, "sure": false}]`. Include the notes that lead into the
  phrase. The first one is the first note of the song, and each starts on a played note. Use
  `"sure": false` where it is a matter of taste. Without the list the app finds the phrases by rules,
  which miss many.
  The practice teacher can offer an exercise at every start that is sure. When you change the notes of a
  song, count up `PassageTeacher.rules`.
- `difficulty`: optional, 1 to 4. The app computes a rough difficulty from the
  score to sort songs in the skill path. Set it only for a song the formula
  places clearly wrong.
- `stage`: optional, 1 to 8. The stage of the learning map the song belongs to, taken from a
  published list of an exam board. Name the list in `source`. When no list has the piece, place
  it by comparison and say so there. Without it the app estimates the stage.
  RCM levels: Preparatory A is stage 1, Preparatory B and Level 1 are 2, 2 and 3 are 3, 4 to 6
  are 4, 7 and 8 are 5, 9 and 10 are 6, ARCT is 7.
- `finger`: optional, 1–5. Add fingers where they help, not on every note.
- `chords`: optional chord names shown above the staff, from `start` until
  the next one. For simple songs; sheet music of a piano piece has none. Names: root + optional
  `m`, `7`, `maj7`, `m7`, `dim`, `sus2`, `sus4`, `add9`, and `/bass`.
  Roots use `#` or `b`. The left-hand notes at a chord's start must belong to it.

## Learning map: `learning-map.json`

Everything a pianist learns, in eight stages. Stages 1 to 6 hold the things to
learn. Stages 7 and 8 only have goals, because no exam board publishes a list.

```json
{"id": "thumb-under", "stage": 3, "area": "technique", "title": "Thumb under",
 "why": "One or two sentences.", "check": "full", "found": "notes", "was": ["old-skill"]}
```

- `id`: fixed for good. Progress is saved under it. Change the title or the
  stage when needed, never the id.
- `area`: `technique`, `reading`, `rhythm`, `harmony`, `ear`, `expression`,
  `free` or `practising`. Things are sorted by stage, then by area in this order.
- `check`: `full` when the app can check it, `partly`, or `self` when it cannot
  hear it and the learner checks it.
- `found`: how a song analysis finds it: `notes`, or `marks` when the sheet
  music must have the signs for it. Left out when no song can show it.
- `was`: the old skills it takes the place of, so earlier progress counts.

What a song asks for is never written by hand. `SongDemands(score:)` works out
the things and the bars that need them.

## Learning steps: `learning-steps.json`

One entry for each thing of the map, in the same order: how it is learned.

```json
{"id": "thumb-under", "how": "Two or three sentences.", "practice": ["song:exercise-scale-G"],
 "demo": {"key": "G", "timeSignature": [3, 4], "tempo": 80, "right": "A4e:1 B4e:2 C#5e:3 D5e:1 E5e:2 F#5e:3 G5h.:4"}}
```

- `practice`: the keys of the games and exercises that train it: `game:<game>:<level>` or `song:<exercise id>`.
  The learner must pass all of them. A key that the app does not know is a game still to be made, and is left out.
- `demo`: a phrase to see and try. Each word is a note, a chord joined by `+`, or a rest `-`; then its length
  (`w` `h` `q` `e` `s`, `t` for a third of a beat, nothing for a quarter), a dot, and a finger after a colon.
  Both hands (`right`, `left`) fill the same whole bars, and no note goes over a bar line.
