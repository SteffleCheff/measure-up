# MeasureUp · Au clair de la lune

## A · Developer inspector | PR 3, before the first piano test

**8/10.** Reasons make misjudgements easy to spot. Keep finished takes stable as live notes arrive so testers copy the right example.

**Entry and layout.** Keep `SongPracticeView`’s developer switch and stethoscope, including on the unguided “Play the whole piece” report. Off means no trace of this UI. Never open it automatically. Reuse `TeacherInspector` on iPhone as a medium/large sheet in portrait and a large sheet in landscape. On regular-width iPad keep the 290 pt trailing drawer in either orientation. Use the phone sheet in narrow windows.

**Reading order.** Pin “Teacher decisions” and “Close”. In the existing scrolling stack keep passage, input and live evidence, then add “Recorded takes” above the current visit’s decision log. Label the log “This visit” below a divider. Never reset scroll or VoiceOver focus on incoming notes. Show “No recorded takes yet.” when empty.

1. Newest first, one disclosure per saved take. Example heading “27 Dec, 14:32:08 · MIDI · Bars 5–16 · Restart”. Use local date/time, actual input, range and end reason (“Finished”, “Restart”, “Left practice”, “App in background”). Open the newest on entry. Preserve manual expansions by take ID. Add finished takes only, including restarts and whole pieces.
2. Inside, show only reached passages, bar 9 then 13. Example block in reading order

   **Bar 9 · Join · Broken**<br>
   Two wrong keys, then stopped.<br>
   Would offer · Practise bars 8–10<br>
   Recovered at bar 9 so far · 2

   Use “Start” or “Join” and “Clean”, “Recovered”, “Broken” or “Not sure”. Show the rule’s single reason, e.g. “One repeated note skipped, played on.” For non-winning passages replace the offer line with “Silent” and the decision reason, e.g. “Silent · First break”, “Silent · Recovered” or “Silent · Bar 9 first”. Show the predicted winner even on a whole take. Count recoveries across starts and joins in retained history through that take, including zero. Keep historical decisions fixed. If neither passage was reached, show “No passage reached.”
3. “Copy take” copies that full replay record and judgements. Show “Copied” inline and announce it. End the recorded section with destructive “Delete recorded takes”. Confirm “Delete all recorded takes?” with “Delete” and “Cancel”. Clear recordings only, preserve progress and hide delete when empty.

**Access.** Use existing adaptive surface, primary and secondary text, accent headings and system destructive tint in both appearances. Scale headline, subheadline and footnote, wrap every line and stack controls at large sizes. Give each action at least 44 × 44 pt. VoiceOver reads the disclosure heading and state, then each passage as one group in printed order. Label copy “Copy take from [date and time]” and close “Close teacher decisions”.

## B · Learner offer | PR 4, after piano test 1

**8/10.** The range gives a clear next step. Replace “was hard twice” with a musical cue and put decline beside replay.

**When.** Free practice, both hands only. Show one offer on the next guided result after two broken attempts at the same bar and of the same kind without a clean one between. Recovered and uncertain attempts stay silent. Prefer bar 9, then starts within a bar. A clean attempt cancels its pending offer. Keep the whole-piece report unchanged. No new cue during play.

| Case | Message | Primary button |
|---|---|---|
| Start 9 | Start bar 9 on D with your left thumb. Keep going. | Practise bars 9–10 |
| Join 9 | Hold the long C. Get your left thumb ready over D for bar 9. | Practise bars 8–10 |
| Start 13 | Hear the tune return. Start bar 13 on middle C. | Practise bars 13–14 |
| Join 13 | Hold the long G. Get your right thumb ready over middle C for bar 13. | Practise bars 12–14 |

**Card.** Reuse `GuidedResult` below the score or falling notes. Keep the 540 pt cap, passage name only in the caption, centered serif message, gold primary button and “More options” ellipsis. On portrait phones and iPad put “Not now”, “Play again”, “Finish for today” below in that order. On landscape phones use the compact subheadline and put “Not now” first in the existing menu. No extra row.

**Decline.** “Not now” clears the offer on the card and Home. Recompute the ordinary suggestion for this same take once, without recording it again. Keep the caption, replace message and primary action, remove “Not now” and focus the new message. No confirmation. If no suggestion remains, use “Play it again when you’re ready.” and “Play again”. Leaving it unanswered keeps the practice button on Home via `PieceJournal` and `PiecePlan`.

**Return.** Use free `.focus` with the listed bars. Save the original range. After a clean exercise show “Try it in the piece.” and “Back to the piece” (`.connect`). Restore that range. Check a start only by starting there, a join only by playing into it. No matching attempt means no judgement.

**Another calendar day.** In Home’s `PieceToday`, keep the phrase title, existing preview where space allows and “Play the whole piece”. Offer “Continue from bar 9” or “Continue from bar 13” for starts, bar 5 or 9 respectively for joins. Consume this shortcut only when practice starts by tap or MIDI. No hint or test label. Clean records success silently. Broken counts as one fresh attempt.

**Access.** Keep adaptive stage, text and accent in light and dark. Use Dynamic Type, multiline labels and 44 × 44 pt minimum targets. Stack rows that don’t fit and scroll the result vertically if needed. VoiceOver follows visual order, focuses the message on arrival and reads “Practise bars 8 through 10” for ranges. Use visible names for other actions.

**Owner choices · recommendations.** Use the action-only copy above to avoid labelling effort. After “Not now”, require two fresh breaks at that same start or join before offering it again, so replaying once respects the decline.
