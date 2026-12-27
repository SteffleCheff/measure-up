# What the redesigned teacher knows

**Baseline** · [PR 27](https://github.com/SteffleCheff/measure-up/pull/27), feat/open-score → feat/new-path, open at both checks. The worktree at build/worktrees/open-score started on 7039d6f with an existing LearningMapTests edit. During review it advanced to 2d6e418, changing CI and that test only. Production source was identical. References below are relative to MeasureUp/ in that worktree. No app, project, branch, device or progress migration changes were made by the study.

Read README, CLAUDE, docs/CONTENT and docs/TEACHER-TESTING alongside source. The last document’s later Today / Your playing instructions predate Home / My progress. The neighbouring measure-up-swamp project has install, screens, motion, test and distribution workflows. Its normal screen run targets the main checkout. We used the redesign project directly with dedicated simulators and derived data. No installation on a personal device.

## What I would protect

The first screen offers three white keys and a real tune. No proficiency questionnaire. Once established, Home can start a free guided take on its first MIDI note. In a guided free result, that opening note can also restart the take. Optional shortcut keys can accept, listen or retry under guarded conditions. The score already permits continuous travel through phrases. There is real teaching value in these details. Preserve the typography, navigation, explicit Favourites and easy access to the whole score.

The strongest existing idea is to include the approach and exit of a troublesome arrival and restore the old passage afterwards. We observed it on both devices. A developer can already see restraint as a decision. A new recommendation engine that lost either behaviour would be a regression.

## Findings in learning-impact order

### 1 · The follower changes what is being measured

Core/Score/ScoreFollower.swift:32–99 requires the current pitches before advancing. A wrong key clears hits and locks out correct notes for 200 ms. Chord tones may arrive within a second or remain held. A quick correction can be ignored, a built-up chord accepted, and a player who skips the missed note and resumes downstream can appear increasingly wrong. Free TeacherRun counts every reached moment as matched. The inspector can truthfully show 44/44 matched and still flag a wrong pitch. This is completion after correction. It says little about maintaining pulse.

Features/Songs/PlayThrough.swift:4–10 opens a whole, untimed, unguided passage. That protects the guided bookmark, but still uses this follower. The alternative BeatFollower.swift:11–27,129–182 keeps a clock. It uses ±100 ms on-time and ±250 ms close windows and 150 ms chord spread. A short release of a long note can become a miss. Early and late can still count as clean bars. A fixed lag, rolled chord and intentional rubato need different interpretations.

**Decision** · Keep waiting available when finding keys. Treat rolling through a slip as a different musical task. For now use the timed follower to test actual downstream recovery under a chosen pulse. In free playing, say “I lost my place” internally when alignment breaks. Avoid a chain of accusations. Test downstream realignment offline before it can move a live score.

### 2 · The curriculum can award the wrong evidence

Core/Progress/ProgressStore.swift:184–201 retains positive-result plays with scope, selected hands, clean share and tempo. Core/Path/MapProgress.swift:120–169 checks ≥80% clean overall, ≥75% tempo and overlap with at least four demand bars or all if fewer. The predicate does not check the selected hands or which bars were clean. A clean right-only Mary Had a Little Lamb can receive **use** credit for left-hand chords and both staves. A separate Swift probe returned true for each hand setting on the both-staves demand. This is one source of later learning credit, not an instant mastery award. A run with ten bars and two failures exactly on a two-bar demand can also qualify by construction.

Features/Songs/SongPracticeView.swift:417–431 logs before excluding focused passages from an older skill-pass path. The current map consumes that log. The comment that a drill is not a test therefore does not secure all paths. Zero-result attempts disappear from this log. A song with no recorded best can still count as unseen despite previous exposure. Neither clean-bar unions across days nor one best tempo show current ability across a connected performance.

**Decision** · Keep earned history. Future credit needs the relevant events, part, conditions and opportunity. Mark older aggregate evidence as historical and unspecific. Track “seen”, “heard”, “attempted”, “finished” and “demonstrated after delay” separately. Count a drill as practice even when it cannot support a broader claim.

### 3 · One difficult change can have two different histories

Core/Path/PracticeTeacher.swift:5–52,65–142 compares one prior non-focus take per piece. It requires sufficient matches, equal configured hands, equal rounded tempo or both free, and the same issue at the same beat. Earliest common issue wins. The stored comparison lacks passage boundaries, approach, aid matching, date, exact wrong key and input provenance beyond uncertainty. A pitch flag overwrites a timing issue. Uncertain microphone runs cannot establish recurrence, yet can replace the prior comparison via SongPracticeView.swift:318–350. A valid comparison can disappear, or two dissimilar contexts can match.

Separately, SongPracticeView.swift:1016–1046 and Core/Path/PilotPiece.swift:304–333 maintain PhraseMemory. Incomplete free attempts can move a bookmark. A probe with two partial attempts through bar 9, next bar 9 and a flag at beat 32 produced start 8 and revisit 9. This route intersects positions without issue type. A bookmark is useful, but a suggestion to repair must be distinguishable from resuming. PiecePlan.swift:75–105 can prefer returning-day recall to a saved pulse challenge. Its recall keeps notation visible. PieceJournal.recalled therefore means a clean full marked recall attempt under its conditions. It cannot certify playing from memory.

**Decision** · Separate navigation from diagnosis. Keep a small history of comparable opportunities including successes, failures and ambiguous observations. Invalidate an active suggestion when contrary evidence arrives. Never let a bookmark alone assert a repeated fault.

### 4 · The distance to the whole score is a poor first lesson

[Catalogue output](catalogue.txt) comes from decoding all bundled files and running the Swift SongDemands logic. The diagnostic section lines in that file run the automatic analyser even on the five featured works for comparison. Their authored guides take priority in the app. Stage totals and hypothetical states below exclude imports. “Known through stage” supplies every non-side-road item through that stage. “Near” means one to three missing demands. This is a stress test of SongDistance, not a claim that Home locks music or presents only those results.

| Stage | Pieces assigned | Skills assigned | Ready / near / later across all 62 after that stage |
|---|---:|---:|---|
| Before study | 0 | 0 | 0 / 0 / 62 |
| 1 | 3 | 16 | 0 / 1 / 61 |
| 2 | 4 | 19 | 0 / 5 / 57 |
| 3 | 6 | 21 | 7 / 9 / 46 |
| 4 | 9 | 25 | 12 / 24 / 26 |
| 5 | 17 | 21 | 39 / 23 / 0 |
| 6 | 19 | 18 | 58 / 4 / 0 |
| 7–8 | 4 / 0 | Goals | No additional skill rows |

Of 120 skills, 69 have detection rules and 66 appear in the library. Both-hand arpeggios, scales in thirds/sixths and fugue voice had no match. 23 scores include a later-stage item, including all seven stage 1–2 pieces. A stage-one learner can play Au clair while the detector still asks for stage-three ledger lines at bars 9 and 11. That can be a legitimate reading demand and irrelevant to someone learning the tune by ear. A detector hit says something is present, not that it must be studied first.

The 57 automatic guides are still a bundled-only feature. PilotPiece.swift:47–49 rejects imports, while SongDemands.swift accepts them. Applying the same teacher to imported material would require checking voice assignments, score revisions and start boundaries before lifting that guard.

Core/Path/MapProgress.swift:195–288 prioritises started work, then missing items in map order, then balances areas. The daily piece can be the last unfinished song or a weighted stage/demand choice. Features/Map/PathModel.swift:39–48 derives upNext from that daily piece. Home can directly pursue a chosen goal and ThingGuide.swift:38–54 can use a goal example. The two routes need not point at the same bottleneck. Für Elise has 39 demands over 104 bars. Once stage one is known, the first missing item in map order is a scale detected at bar 26. The left part enters at 3. Its automatically suggested opening is 1–5, yet a new default lesson allows both parts through 104. Keep that freedom and make the near-term objective smaller.

### 5 · Some learning paths depend on hardware or a proxy

The map has a useful five-step vocabulary and separates practised from learned. A first pass can make a skill known for sequencing. Showing it after three calendar days can make it learned. Earlier passes can carry over. A later qualifying game or show can satisfy the delay without a separate use in a piece. The code then fills all steps. Reviews use 7, 21, 60 and 120 days. Due stays learned. These are scheduling and display choices, not estimates of forgetting. See MapProgress.swift:56–100,140–190 and PathTuning.swift.

All 11 touch-linked learning rows rely on MIDI exercises. Stage-one Loud and soft is a core example. Touch.swift:3–4,110–213 measures velocity, releases and controller data. ThingView.swift:80 warns about connection. MapProgress requires the assigned pass when a valid practice exists. Thus a fresh non-MIDI learner risks being stuck at stage one in automatic sequencing despite musical progress. This is a source-level risk, not a completed hardware test. Existing passes and manual access matter. Fifteen rows have neither a demo nor a populated practice list in the data. Some appropriately invite reflection. Planned keys can also be dropped via compactMap. Audit unavailable activities explicitly.

**Decision** · Let a listening comparison or self-attested attempt keep the route open. Preserve its evidence type. A learner with an acoustic piano should not need a velocity sensor to discover the next lesson.

### 6 · Feedback and assistance need a more exact vocabulary

Guided untimed non-mic practice waits until two wrong inputs to offer a targeted hint. It can still flash and vibrate on the first error (SongPracticeView.swift:1119–1126). PhraseFlow.swift:9–30 uses at least four recent intervals, up to nine, scaled by the written spacing. It flags a gap longer than both three times expectation and expectation plus 2.5 seconds, ignoring intervals ≥15 seconds. Only clean free MIDI matches feed it. This is conservative and explainable. It misses subtler recurring waits and cannot infer fear, fatigue or intent.

A special case hides hints on Au clair bars 5–8 after a clean opening. Two distinct qualifying score-only successes can establish a starting preference. Visible help does not tell us where someone looked. On-screen falling notes can remain after “Try it with just the score” (SongPracticeView.swift:397–399). The [iPad result](screens/tablet-teacher-result.png) shows this context. On the [phone journal](screens/phone-studio-journal.png) “4 of 16 bars played” and “100%” refer to different scopes. Use “Last take · bars 13–16 · 4 clean” and “Whole piece · 4 of 16 visited”. State the actual support removed.

## Verification record

- Content check on the redesign with python3 -I tools/check-content.py MeasureUp/Resources/Content returned 62 songs, zero errors and warnings.
- Six selected native XCUITest executions passed on fresh iOS 26.5 simulators. iPhone 17 Pro and iPad Pro 11-inch M4 both ran testLandscapeGoalAndPractice and testRepeatedChangeAndReconnect. Phone also ran testProgressSheetAndSavedNextStep and iPad ran testFinishAndRemoveHints. Used xcodebuild build-for-testing and test-without-building with the MeasureUp scheme. Logs and result bundles remain under build/teacher-study. These were scripted taps with test state, not acoustic, MIDI, across-launch or physical reach tests.
- Compare [first visit](screens/phone-start.png), [established Home](screens/phone-live.png), [phone score](screens/phone-play.png), [iPad hint](screens/tablet-teacher-hint.png), [withdrawal and continuous play](screens/tablet-live.png), [phone focus](screens/phone-teacher-focus.png) and [iPad focus](screens/tablet-teacher-focus.png). After two slips at the first event of bar 13, both devices offered 12–14 and restored 13–16. That restored range starts **at** the problem. It cannot test the approach from 12. This is the most useful real case to improve.
- An isolated macOS Swift package ran 49 existing tests from PracticeTeacher, PiecePlan, PilotPiece, PracticeSettings and BeatFollower plus two probes. All passed. Extracted settings and redirected resources mean this is narrower than the native unit suite. The separate hand-credit predicate probe used a simulated record. No full regression-suite claim.
- The standalone rehearsal was exercised in Chromium at 390 and 1100 px across all 28 moments, including intent, input, recurrence, playing and decline controls. Its simulated observations are authored, not recorded learner data.
