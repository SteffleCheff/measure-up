# Milestone 4: Your own path

The teacher should choose what helps you most next: an exercise, a lesson, a piece, or simply playing. Today it follows a fixed list of skills, and playing at your own pace never adds to that list. This plan changes both.

A **skill** is one thing to learn, like "Broken chords". **Own pace** means that the score waits for you. **With the beat** means that the music runs on.

## What exists already

- **Lessons:** 120 skills in order, most with a game or exercise. The app finds 66 of them in the 62 built-in pieces and lists the bars.
- **Exercises inside a piece:** offered after you get stuck twice at the same phrase start.
- **Records:** finished runs, and the keys you pressed in the newest ones.
- **Memory across pieces** (PR 53, merged): follows one difficulty so far, a wide left hand. Only the tester view shows it.

What is missing:

- **Own pace counts for nothing on the skill list.** Runs of pieces and the scale and chord exercises count only with the beat, at 75% of the tempo or more. A piece is "finished" only at full tempo.
- **A skill can count without a piece.** Passing the same exercise again three days later is enough.
- **A run can count although the important bars went wrong.** The app checks 80% of the whole run, not the bars that need the skill.
- **Home suggests a lesson only when you have no current piece.**

## What you would see

Home keeps its look, and your piece keeps its button. Below it comes at most one suggestion with its reason:

> **Next for you: Broken chords** · You got stuck on them twice in Für Elise.
> Start · Not now

"Not now" hides suggestions until tomorrow. Your piece changes only when you tap. Nothing appears while you play.

The teacher takes the first line that fits:

| Situation | Suggestion |
|---|---|
| An exercise in your piece is waiting | That exercise, on your piece's button as today |
| You did a lesson or exercise today | Simply play: a piece you already play well, without advice afterwards |
| You got stuck twice in bars that need a skill you have not shown | The lesson for that skill |
| You practised a skill at least 3 days ago | A piece you know that uses it |
| Your piece goes well (decision 4) | A new piece with at most 3 new skills |
| You have no current piece | The next lesson, as today |
| None of these | No suggestion: continue your piece |

These are fixed rules on the device, without AI or internet.

## When a skill counts

**You played it cleanly on two days, at least 3 days apart, and at least once in a real piece.**

- **Cleanly:** no wrong key and no long stop in the bars that need the skill. Four such bars are enough, or all if there are fewer.
- **Not counted:** the short exercise taken from a piece, one hand when the skill needs both, and unclear microphone input.
- **Reading skills** count only without key hints.
- **If no piece near your level uses the skill,** its game or exercise on both days is enough.
- **Until then** the skill is "practised". That is enough to move on, so the path never blocks.

Skills you already have stay. The lesson page shows the proof: "Für Elise, 4 January · Mary, 9 January".

## Build steps

One pull request each. You try each one at the piano before the next.

1. **Count skills by the new rule** and show the proof on the lesson page. This adds a small file and leaves the progress database as it is.
2. **Suggest lessons and skills to show again** on Home, with reason and "Not now". Touch lessons (soft, loud, pedal) are left out without a MIDI piano.
3. **Suggest the next piece** when yours goes well.
4. **Suggest simply playing.**
5. **Use it for two weeks,** then adjust the numbers. The 3 days, 4 bars and 3 new skills come from the app today and are guesses.

**Milestone 5 needs from this:** the dated proof with the help used (hints, own pace or beat), and which suggestions you took or declined.

## Decided (2027-01-02)

1. **Proof of a skill:** clean on two days, at least once in a real piece.
2. **Own pace counts,** except for rhythm skills. Those need the beat or the rhythm game, because the app cannot judge rhythm while the score waits.
3. **Home:** your piece stays first, with one suggestion below it.
4. **A new piece** is suggested after two good runs of the whole piece (80% of the bars clean) on two days, also at your own pace. "Finished" still needs full tempo.
5. **Simply playing** is suggested after one lesson or exercise that day.
