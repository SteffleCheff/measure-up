# Content format

MeasureUp ships with songs. Each song is one score file with its sheet music.
The learner picks a song in the Songs tab and practises any part of it.
To add a song, add its score file. It shows up in the list, sorted by title.

All songs live in `MeasureUp/Resources/Content/Scores/<id>.json`. Keep an id
once a song is out: the app saves the practice settings of a song by its
id, and a later skill map will link to songs by id.

Check all songs with `python3 -I tools/check-content.py MeasureUp/Resources/Content`.
It must report no errors. Fix warnings unless there is a reason.

## Writing rules

- Simple English, short sentences. Many learners are not native speakers.
- Every song is public domain (composer dead > 70 years, traditional, or
  your own). Arrangements are your own and simple. Never copy a modern
  arrangement or a copyrighted melody. Name the source in `source`.
- No Christmas or birthday songs.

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
- `timeSignature`: `[4,4]`, `[3,4]`, `[2,4]`, `[3,8]`, `[6,8]` or `[12,8]`.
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
- `beats` must be one of 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4.
- A note never crosses a bar line. Split it and mark the second part with
  `"tie": true` (same `midi`, starts exactly where the first one ends). A tied
  note is drawn with a tie and is not played again.
- `midi`: one note, or several for a chord that starts together. Middle C = 60.
- `hand`: `R` (treble staff) or `L` (bass staff). Keep R in 55–96 and L in 28–67.
- One voice per hand: an event in a hand ends before the next one in that hand
  starts. Write a held note under moving notes as repeated or broken notes instead.
- Gaps are rests and are drawn by the app. A pickup is written as a full
  first bar that starts with rests.
- `difficulty`: optional, 1 to 4. The app computes a rough difficulty from the
  score to sort songs in the skill path. Set it only for a song the formula
  places clearly wrong.
- `stage`: optional, 1 to 8. The stage of the learning map the song belongs to, taken from a
  published list of an exam board. Name the list in `source`. Without it the app estimates the stage.
- `finger`: optional, 1–5. Add fingers where they help, not on every note.
- `chords`: optional chord names shown above the staff, from `start` until
  the next one. Use them on every song with a harmony. Names: root + optional
  `m`, `7`, `maj7`, `m7`, `dim`, `sus2`, `sus4`, `add9`, and `/bass`.
  Roots use `#` or `b`. The left-hand notes at a chord's start must belong to it.
- No triplets. Write swing as dotted eighth + sixteenth.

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
