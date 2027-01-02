# Milestone 5: You need it less

**Goal:** you can play more without the app. The teacher helps less as you get better, checks that you can play new music alone, and starts to listen to how you play, not only which keys.

## What you notice

- Lit keys, finger numbers and note names disappear in phrases you play well, and come back when you get stuck.
- Now and then the one suggestion below your piece on Home is a short new exercise to play once, without help.
- After a take, the teacher can say one thing about sound, like "Bar 11 was as loud as bar 10. The score asks for soft."

## What the app can measure

| | MIDI piano | Microphone |
|---|---|---|
| Which key, and when | Yes | Yes, but it can miss notes |
| How hard a key is pressed | Yes | No |
| How long a key is held | Yes | Only roughly |

So advice about sound needs MIDI. The Touch game already uses these facts, but saved takes of a piece do not keep them yet. Songs without sound marks, like Au clair de la lune, get no advice about sound.

## Steps, in order

One pull request each. The numbers are first guesses to test at the piano.

1. **Help goes away phrase by phrase.** After two clean takes of a phrase, its help is hidden. Two wrong keys at one note light that note again, and **Show hints** brings everything back. Today hints go away only for whole pieces, and lit keys do not always count as help. This step corrects both.
   *Try:* play bars 9–12 of Au clair cleanly twice, then again. Then press two wrong keys at one note.
2. **New music, alone.** The app writes a short exercise. Look at it, then play it once without help or **Listen**, at your own pace, or with the beat when it checks a rhythm skill. Afterwards you read what went well and one thing to work on. A bad result takes nothing away.
   *Try:* make one mistake on purpose and keep going. Is the result fair?
3. **Loud and soft in a piece.** The teacher compares parts of the same take, because every piano sends different values. After the same thing happened in two takes, it says what it measured and offers one more try. Sound never blocks a piece or a skill.
   *Try:* play Eine kleine Nachtmusik twice at one loudness, then once with a clear change to soft at bar 11.
4. **Joined and short notes in a piece.** The same idea, for how long you hold the keys. Joined notes are not judged while the pedal is down.
   *Try:* play the Symphony No. 7 theme twice with all notes long, then once with the short notes short.
5. **Less help in the next piece too.** A new piece starts without the help you no longer need, and your path chooses when to suggest new music to play alone. Help is left out only for skills you have shown without it.
   *Try:* open a piece you never played that uses a skill you have shown. Did it start with the right help?

Left out: free timing, pedal and phrase shape in pieces, and any judgement of beauty.

## What depends on milestone 4

Steps 1, 3 and 4 do not need it. Step 2 needs it only to count towards a skill. Step 5 needs it fully. Its decisions mean for this plan:

- **A skill counts after clean playing on two days, 3 or more days apart, once in a real piece.** New music written by the app is an exercise. It can be one of the two days, never the real piece.
- **Home shows your piece first, with one suggestion below.** New music uses that place, never an extra one. It counts as that day's exercise, so the next suggestion is simply playing.
- **A new piece comes after two good runs (80% of bars clean) on two days.** Step 5 changes only the help a new piece starts with, not when it comes.

Milestone 4 does not say if help was visible when a skill was shown. Step 1 therefore saves this with each take, and step 5 uses it. The rule for when a skill counts stays the same.

Still to check in its plan: you can skip a suggestion without losing anything.

## Decided by Stefano

1. Help goes away by itself, phrase by phrase, and comes back after two wrong keys at one note.
2. The app writes the new music, only for practice and checks, like exercises. Songs stay real music.
3. About sound, the teacher says what it measured and offers one more try. It never blocks a piece or a skill.
