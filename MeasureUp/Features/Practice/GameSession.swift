import Foundation
import Observation

/// One round of a practice game: the current question, the score, the clock and the answer checks.
@Observable
final class GameSession {
    enum Question: Equatable {
        case chord(Chord, prompt: String)
        case staff(StaffQuestion)
        case ear(EarQuestion)
        case progression(bar: Int)
        case rhythm(Score)
        case touch(Touch.Question)
        case run(TimedRun)
        /// A key to find, as a pitch class.
        case findKey(Int)
        case tune(Tune)
        case transpose(Transpose.Question)
        case improvise(Improvisation)
    }

    enum Feedback: Equatable { case correct(points: Int), wrong }

    let game: PracticeGame
    let level: Int
    let key: Key

    private(set) var question: Question?
    private(set) var score = GameScore()
    /// What went wrong in the round, for its report.
    private(set) var mistakes = RoundMistakes()
    private(set) var questionNumber = 0
    private(set) var secondsLeft: Int
    private(set) var feedback: Feedback?
    /// Changes on every answer, to drive animations.
    private(set) var feedbackCount = 0
    private(set) var message = ""
    /// Wrong answers to the current question. The question stays until it is answered right.
    private(set) var misses = 0
    /// Keys to light up as a hint, from the second miss on.
    private(set) var hintNotes: Set<Int> = []
    /// The keys of the last wrong answer, to flash them red.
    private(set) var wrongNotes: Set<Int> = []
    /// Ear Training choices already tried for this question.
    private(set) var wrongChoices: Set<String> = []
    private(set) var isFinished = false
    /// The question shows something new: its keys are lit, and it does not count yet.
    private(set) var isIntroduction = false
    /// Off once the learner has reached the goal of the level: nothing in it is new then.
    var introducesNew = true
    /// Progression Player and the games in time: beat in the bar, from 0, and how many count-in beats are left.
    private(set) var beat = 0
    private(set) var countIn = Progression.beatsPerBar
    /// Games in time: the bar being played, from 1. 0 before the first one.
    private(set) var bar = 0
    /// Seconds left to look at a new piece. 0 when there is no such time, or it is over.
    private(set) var lookLeft = 0
    /// Play by Ear and Transpose: how many notes of the tune are behind.
    private(set) var tunePosition = 0
    /// Steady Beat: how early (below 0) or late each beat of this try came, in seconds, by its number.
    private(set) var beatOffsets: [Int: TimeInterval] = [:]
    /// Improvise: the notes of the learner in each bar, true where it fitted and was in time.
    private(set) var bandMarks: [Int: [Bool]] = [:]
    /// Touch: how loud the notes of the last answer were.
    private(set) var touchPicture: Touch.Picture?
    /// Rhythm Tap and the other games in time: the try being played or just judged. nil while the rhythm waits for the player.
    private(set) var rhythmFollower: BeatFollower?
    /// Plays the rhythm for Listen, the other hand of a lead sheet and the band.
    let rhythmPlayer = ScorePlayer()

    @ObservationIgnored var sound: PianoSound?
    @ObservationIgnored private var chordAnswer = ChordAnswer()
    @ObservationIgnored private var echoProgress = 0
    /// Intervals: the notes of the two played so far.
    @ObservationIgnored private var intervalNotes: Set<Int> = []
    /// Echo and Play by Ear: keys pressed before this moment, while the melody still plays, do not count.
    @ObservationIgnored private var echoListensFrom = Date.distantPast
    /// Touch: the usual velocity, from the first notes of the round, and the notes and pedal moves of this question.
    @ObservationIgnored private var touchMedian: Double?
    @ObservationIgnored private var touchPlayed: [Touch.Played] = []
    @ObservationIgnored private var pedalMoves: [(down: Bool, time: Date)] = []
    /// Touch pedal: when the second chord went down, after the first.
    @ObservationIgnored private var chordsHeld: [Date] = []
    @ObservationIgnored private var halfPedal = Touch.HalfPedal()
    @ObservationIgnored private var chordHand = ChordHand()
    /// Play by Ear: how far from the written notes the learner plays, in whole octaves.
    @ObservationIgnored private var octaveShift: Int?
    /// Improvise: when the first bar starts.
    @ObservationIgnored private var bandStart: Date?
    /// What the round has shown with its keys lit.
    @ObservationIgnored private var introduced: Set<String> = []
    @ObservationIgnored private lazy var leadSheetRuns = LeadSheet.runs(level: level)
    @ObservationIgnored private var barWasHit = false
    @ObservationIgnored private var clock: Task<Void, Never>?

    /// Without a key, the level starts in the one without signs.
    init(game: PracticeGame, level: Int, key: Key? = nil) {
        self.game = game
        self.level = level
        self.key = key ?? game.defaultKey(level: level)
        secondsLeft = game.roundSeconds ?? 0
    }

    /// A session with its first question ready and no clock or sound, to show on the setup screen what the game asks.
    static func preview(game: PracticeGame, level: Int, key: Key) -> GameSession {
        let session = GameSession(game: game, level: level, key: key)
        session.countIn = 0
        session.nextQuestion()
        return session
    }

    var progression: Progression { Progression.all[level] }

    /// How many questions the round has. Not for a timed round.
    var questionTotal: Int { game == .progression ? progression.bars : game.questions(level: level) }

    var progressText: String {
        if game.roundSeconds != nil { return "\(secondsLeft)s" }
        if case .improvise(let band) = question { return "Bar \(max(bar, 1))/\(band.chords.count)" }
        return (game == .progression ? "Bar " : "") + "\(min(questionNumber + 1, questionTotal))/\(questionTotal)"
    }

    var roundProgress: Double {
        if let seconds = game.roundSeconds { return 1 - Double(secondsLeft) / Double(seconds) }
        if case .improvise(let band) = question { return Double(max(bar - 1, 0)) / Double(band.chords.count) }
        return Double(questionNumber) / Double(questionTotal)
    }

    // MARK: Round

    func start() {
        nextQuestion()
        if let run = currentRun, run.lookSeconds > 0 { return startLooking() }
        clock = Task { [weak self] in
            guard let self else { return }
            if game == .progression { await runBeats() } else if game.roundSeconds != nil { await runTimer() }
        }
    }

    func stop() {
        clock?.cancel()
        rhythmPlayer.stop()
        sound?.stopAll()
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        hintNotes = []
        stop()
    }

    private func runTimer() async {
        while secondsLeft > 0 {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            secondsLeft -= 1
        }
        finish()
    }

    private func runBeats() async {
        let beatSeconds = 60 / Progression.bpm
        while !isFinished {
            playBeat()
            try? await Task.sleep(for: .seconds(beatSeconds))
            guard !Task.isCancelled else { return }
            advanceBeat()
        }
    }

    private func playBeat() {
        sound?.play([beat == 0 ? 96 : 91], duration: 0.08, velocity: beat == 0 ? 70 : 45)
        if countIn == 0, beat == 0, case .progression(let bar) = question {
            sound?.play(progression.chord(atBar: bar, in: key).midiNotes.map { $0 - 12 }, duration: 60 / Progression.bpm * 4, velocity: 50)
        }
    }

    /// Called once per beat. At the end of a bar it scores the bar and moves to the next chord.
    func advanceBeat() {
        if countIn > 0 {
            countIn -= 1
            return
        }
        beat = (beat + 1) % Progression.beatsPerBar
        guard beat == 0 else { return }
        // The beat goes on, so a missed bar is not retried. The first time through a new progression only shows its chords.
        if !barWasHit, !isIntroduction {
            score.miss()
            mistakes.add(asked: currentChord?.name)
            feedback(.wrong, message: "Missed \(currentChord?.name ?? "")")
        }
        questionNumber += 1
        if questionNumber >= questionTotal { finish() } else { nextQuestion() }
    }

    // MARK: Questions

    var currentChord: Chord? {
        switch question {
        case .chord(let chord, _): chord
        case .progression(let bar): progression.chord(atBar: bar, in: key)
        default: nil
        }
    }

    var nextChord: Chord? {
        guard case .progression(let bar) = question else { return nil }
        return progression.chord(atBar: bar + 1, in: key)
    }

    /// The numeral of the chord to play now in a progression, with its key when that is a new one.
    var currentNumeral: String {
        guard case .progression(let bar) = question else { return "" }
        return progression.numeral(atBar: bar, in: key)
    }

    private func nextQuestion() {
        chordAnswer.reset()
        echoProgress = 0
        intervalNotes = []
        tunePosition = 0
        octaveShift = nil
        resetTouch()
        barWasHit = false
        misses = 0
        hintNotes = []
        wrongNotes = []
        wrongChoices = []
        switch game {
        case .chordSprint:
            let chord = ChordSprint.question(level: level, previous: currentChord)
            question = .chord(chord, prompt: chord.name)
        case .chordFamilies:
            let family = ChordFamilies.levels[level]
            let previous = family.degrees.first { family.chord(degree: $0, in: key) == currentChord }
            let degree = ChordFamilies.question(level: level, previous: previous)
            question = .chord(family.chord(degree: degree, in: key), prompt: family.numeral(degree: degree, in: key))
        case .earTraining:
            question = .ear(EarTraining.question(mode: level))
            playQuestion()
        case .noteReading:
            let previous: StaffQuestion? = if case .staff(let staff) = question { staff } else { nil }
            question = .staff(Staff.question(mode: level, previous: previous))
        case .progression:
            question = .progression(bar: questionNumber)
        case .rhythmTap:
            let previous: Score? = if case .rhythm(let rhythm) = question { rhythm } else { nil }
            question = .rhythm(RhythmTap.rhythm(level: level, previous: previous))
            rhythmFollower = nil
        case .touch:
            question = .touch(level == 0 && touchMedian == nil ? Touch.calibration : Touch.question(level: level))
        case .sightReading: ask(SightReading.run(level: level))
        case .pulse: ask(Pulse.run(questionNumber))
        case .twoHandRhythm: ask(TwoHandRhythm.run(level: level, questionNumber))
        case .leadSheet: ask(leadSheetRuns[questionNumber % leadSheetRuns.count])
        case .keyFinder:
            let previous: Int? = if case .findKey(let key) = question { key } else { nil }
            question = .findKey(KeyFinder.question(previous: previous))
        case .playByEar:
            // Every tune of a round is another one.
            let tune = tunes[questionNumber % tunes.count]
            question = .tune(tune)
            tunePosition = tune.heard
            playQuestion(delay: questionNumber == 0 ? 0 : 1.2)
        case .transpose:
            let previous: Transpose.Question? = if case .transpose(let question) = question { question } else { nil }
            question = .transpose(Transpose.question(questionNumber, previous: previous))
        case .improvise:
            question = .improvise(.make(level: level))
        }
        introduce()
    }

    @ObservationIgnored private lazy var tunes = Tune.all.shuffled()

    private func ask(_ run: TimedRun) {
        question = .run(run)
        rhythmFollower = nil
        bar = 0
        countIn = 0
    }

    /// Something new is shown before it is asked: its keys are lit, and playing it does not count yet.
    private func introduce() {
        isIntroduction = false
        guard introducesNew, let new = newThing, !introduced.contains(new.name) else { return }
        isIntroduction = true
        hintNotes = new.keys
        if let hint = new.hint { message = hint }
    }

    /// What the question may show for the first time in this round. The levels that were there before the learning map only ask.
    private var newThing: (name: String, keys: Set<Int>, hint: String?)? {
        switch question {
        case .chord(let chord, _) where game == .chordSprint && level >= 4:
            // Three chords are learned one by one, the others by the way they are built.
            (level == 4 ? chord.name : chord.quality.rawValue, Set(chord.practiceNotes), nil)
        case .chord(let chord, let prompt) where game == .chordFamilies && level >= 3:
            (prompt, Set(chord.practiceNotes), nil)
        case .progression(let bar) where level >= Progression.common.count && bar < progression.steps.count:
            ("bar \(bar)", Set(progression.chord(atBar: bar, in: key).practiceNotes), nil)
        case .staff(let staff) where level == 6:
            ("\(staff.clef) \(staff.midi)", Set(staff.notes), Staff.landmarkHint(for: staff.midi))
        case .run(let run) where run.appPlaysOtherHand:
            // The chords of a song are learned on lit keys before both hands play it.
            (run.title, Set(leadSheetChord(at: 0)?.midi ?? []), nil)
        case .findKey(let key):
            ("\(key)", Set((48...84).filter { Note.pitchClass($0) == key }), KeyFinder.hint(for: key))
        default: nil
        }
    }

    func playQuestion(delay: Double = 0) {
        switch question {
        case .ear(let ear):
            sound?.play(chords: ear.sound, secondsPerChord: ear.seconds, delay: delay)
            echoProgress = 0
            echoListensFrom = .now + delay + Double(ear.sound.count) * ear.seconds
        case .tune(let tune):
            // Up to where the learner is now, so a second listen helps with the next note.
            let secondsPerBeat = 60 / Double(tune.phrase.tempo), notes = tune.events.prefix(tunePosition)
            for note in notes { sound?.play(chords: [note.midi], secondsPerChord: note.beats * secondsPerBeat, delay: delay + note.start * secondsPerBeat) }
            echoListensFrom = .now + delay + (notes.last?.end ?? 0) * secondsPerBeat
        case .transpose(let question):
            for note in question.score.events {
                let secondsPerBeat = 60 / Double(question.score.tempo)
                sound?.play(chords: [note.midi], secondsPerChord: note.beats * secondsPerBeat, delay: delay + note.start * secondsPerBeat)
            }
        default: break
        }
    }

    // MARK: Answers

    func noteOn(_ note: Int, velocity: Int = 90, source: NoteInput.Source, pressed: Set<Int>, at time: Date = .now) {
        guard !isFinished, let question else { return }
        switch question {
        case .chord(let chord, let prompt):
            let played = source != .midi ? chordAnswer.tappedNotes.union([note]) : pressed
            switch chordAnswer.noteOn(note, source: source, pressed: pressed, target: chord) {
            case .correct: answered(correct: true, message: game == .chordFamilies ? "\(prompt) in \(key.name) is \(chord.name)" : "\(chord.name)!")
            case .wrong:
                let isUpsideDown = chord.quality.isNinth && chord.matches(played)
                answered(correct: false, message: isUpsideDown ? "Right notes. Now play \(chord.noteNames[0]) lowest, in the left hand" : "\(chord.name) is \(chord.noteNames.joined(separator: " – "))",
                         hintNotes: Set(chord.practiceNotes), wrongNotes: played.filter { !chord.pitchClasses.contains(Note.pitchClass($0)) }, asked: prompt)
            case .pending: break
            }
        case .staff(let staff) where staff.second != nil:
            let names = staff.notes.map { Note.name($0) }.joined(separator: " and ")
            guard staff.notes.contains(note) else {
                intervalNotes = []
                answered(correct: false, message: "It is \(names)", hintNotes: Set(staff.notes), wrongNotes: [note])
                return
            }
            intervalNotes.insert(note)
            if intervalNotes.union(pressed).isSuperset(of: staff.notes) { answered(correct: true, message: "\(names)!") }
        case .staff(let staff):
            let name = Note.name(staff.midi, flats: staff.isFlat)
            if note == staff.midi { answered(correct: true, message: "\(name)!") } else {
                answered(correct: false, message: "It is \(name)", hintNotes: [staff.midi], wrongNotes: [note],
                         asked: Note.name(pitchClass: staff.midi, flats: staff.isFlat), played: Note.name(pitchClass: note, flats: staff.isFlat))
            }
        case .ear(let ear) where !ear.melody.isEmpty:
            guard time >= echoListensFrom else { return }
            if Note.pitchClass(note) == Note.pitchClass(ear.melody[echoProgress]) {
                echoProgress += 1
                if echoProgress == ear.melody.count { answered(correct: true, message: "Same melody!") }
            } else {
                answered(correct: false, message: "Listen again: \(ear.melody.map { Note.name(pitchClass: $0) }.joined(separator: " "))",
                         hintNotes: Set(ear.melody), wrongNotes: [note])
                // Wait until the learner has let go of the wrong key, so the first note is heard.
                playQuestion(delay: 1)
            }
        case .progression:
            guard countIn == 0, !barWasHit, let chord = currentChord,
                  chordAnswer.noteOn(note, source: source, pressed: pressed, target: chord) == .correct else { return }
            barWasHit = true
            let earned = isIntroduction ? 0 : score.hit()
            feedback(.correct(points: earned), message: "\(chord.name)!")
        case .rhythm, .run:
            runNoteOn(note, at: time)
        case .findKey(let key):
            let name = Note.name(pitchClass: key), isRight = Note.pitchClass(note) == key
            answered(correct: isRight, message: isRight ? "\(name)!" : KeyFinder.hint(for: key), hint: KeyFinder.hint(for: key),
                     hintNotes: Set((48...84).filter { Note.pitchClass($0) == key }), wrongNotes: isRight ? [] : [note], asked: name, played: Note.name(pitchClass: note))
        case .tune(let tune):
            guard time >= echoListensFrom else { return }
            tuneNoteOn(note, tune: tune)
        case .transpose(let transpose):
            guard Note.pitchClass(note) == Note.pitchClass(transpose.notes[tunePosition]) else {
                let number = transpose.numbers[tunePosition], name = Note.name(pitchClass: transpose.notes[tunePosition], flats: transpose.key.usesFlats)
                answered(correct: false, message: "Number \(number) in \(transpose.key.name) is \(name)", hint: "Count up from \(transpose.key.name): you need number \(number)",
                         hintNotes: [transpose.notes[tunePosition]], wrongNotes: [note], asked: transpose.key.name)
                return
            }
            tunePosition += 1
            hintNotes = []
            if tunePosition == transpose.notes.count { answered(correct: true, message: "\(transpose.title) in \(transpose.key.name)!") }
        case .improvise(let band):
            improviseNoteOn(note, band: band, at: time)
        case .ear:
            break
        case .touch(let touch):
            touchNoteOn(Touch.Played(note: note, velocity: velocity, on: time), touch: touch, pressed: pressed)
        }
    }

    func choose(_ choice: String) {
        guard !isFinished, case .ear(let ear) = question else { return }
        if choice == ear.answer {
            answered(correct: true, message: "\(ear.answer)!")
        } else {
            wrongChoices.insert(choice)
            // With two choices the wrong one says nothing more than the right one.
            answered(correct: false, message: "It is \(ear.answer)", hint: ear.hint, asked: ear.reportName(of: ear.answer),
                     played: ear.choices.count > 2 ? ear.reportName(of: choice) : nil)
            // To hear it again with the hint in mind.
            if ear.hint != nil { playQuestion(delay: 0.8) }
        }
    }

    /// Only a first-try answer earns points. A miss breaks the combo once and keeps the question.
    /// For a wrong answer, `message` is the solution, shown from the second miss on together with `hintNotes`, and `hint` a way
    /// to find it, shown on the first miss.
    /// `asked` and `played` name the question and the wrong answer in the report of the round, where they have a short name.
    private func answered(correct: Bool, message: String, hint: String? = nil, hintNotes: Set<Int> = [], wrongNotes: Set<Int> = [],
                          asked: String? = nil, played: String? = nil) {
        self.wrongNotes = wrongNotes
        if isIntroduction {
            // The keys stay lit until they are played.
            guard correct else { return feedback(.wrong, message: message) }
            if let newThing { introduced.insert(newThing.name) }
            feedback(.correct(points: 0), message: message)
            nextQuestion()
            return
        }
        guard correct else {
            if misses == 0 {
                score.miss()
                mistakes.add(asked: asked, played: played)
            }
            misses += 1
            if misses >= 2 { self.hintNotes = hintNotes }
            feedback(.wrong, message: misses >= 2 ? message : hint ?? "Not quite. Try again!")
            return
        }
        feedback(.correct(points: misses == 0 ? score.hit() : 0), message: message)
        sound?.play([84, 88, 91], duration: 0.25, spacing: 0.06, velocity: 60)
        questionNumber += 1
        if game.roundSeconds == nil && questionNumber >= questionTotal { finish() } else { nextQuestion() }
    }

    // MARK: Touch

    private func touchNoteOn(_ played: Touch.Played, touch: Touch.Question, pressed: Set<Int>) {
        // The picture of the last answer stays until the next one starts.
        if touchPlayed.isEmpty { touchPicture = nil }
        switch level {
        case 0:
            guard let touchMedian else {
                touchPlayed.append(played)
                if touchPlayed.count == PathTuning.touchCalibrationNotes {
                    self.touchMedian = Touch.median(touchPlayed.map(\.velocity))
                    nextQuestion()
                }
                return
            }
            let correct = Touch.isDynamic(played.velocity, loud: touch.isLoud, median: touchMedian)
            answered(correct: correct, message: correct ? (touch.isLoud ? "Loud!" : "Soft!") : touch.isLoud ? "Louder than your usual touch" : "Softer than your usual touch",
                     asked: touch.isLoud ? "the loud notes" : "the soft notes")
        case 1, 2, 5, 9:
            // Keys pressed after the last note, before all are let go, are not part of it.
            guard touchPlayed.count < touch.notes.count else { return }
            guard Note.pitchClass(played.note) == touch.notes[touchPlayed.count] else {
                touchWrong("Play \(touch.noteNames)", wrongNotes: [played.note])
                return
            }
            touchPlayed.append(played)
            guard touchPlayed.count == touch.notes.count else { return }
            if level != 1 { touchPicture = Touch.Picture(touchPlayed) }
            if level == 9 {
                if Touch.isShaped(touchPlayed) { answered(correct: true, message: "It grows and relaxes!") } else {
                    touchWrong("Grow a little with each note to the top, then get softer")
                }
            } else if level == 2 {
                let correct = Touch.isCrescendo(touchPlayed)
                if correct { answered(correct: true, message: "Crescendo!") } else { touchWrong("Make each note louder than the one before") }
            }
        case 3:
            guard chordsHeld.count < 2, touch.chords[chordsHeld.count].matches(pressed) else { return }
            chordsHeld.append(played.on)
        case 6, 7:
            touchPlayed.append(played)
            guard chordsHeld.isEmpty, touch.chords[0].matches(pressed) else { return }
            // Still down from the chord before: that is no mistake, only not the start yet.
            guard level == 7 || pedalMoves.last?.down != true else {
                touchPlayed = []
                message = "Let the pedal up, then play the chord first"
                return
            }
            chordsHeld.append(played.on)
        case 8:
            touchPlayed.append(played)
            let chord = touchPlayed.filter { $0.off == nil }
            guard touch.chords[0].matches(pressed), chord.count == 3, pressed.count == 3 else { return }
            touchPicture = Touch.Picture(chord.sorted { $0.note < $1.note }, sings: touch.voice, margin: PathTuning.touchVoiceMargin)
            let name = Touch.voiceNames[touch.voice]
            if Touch.bringsOut(voice: touch.voice, of: chord) { answered(correct: true, message: "The \(name) note sings!") } else {
                touchWrong("Lean into the \(name) note and let the others only touch their keys")
            }
        default:
            guard played.note >= 60 else { return }
            let chord = touchPlayed.filter { $0.note < 60 && pressed.contains($0.note) }, accompaniment = chord.map(\.velocity)
            touchPlayed.append(played)
            guard accompaniment.count >= 2 else { return }
            touchPicture = Touch.Picture(chord.sorted { $0.note < $1.note } + [played], sings: chord.count)
            if Touch.isBalanced(melody: played.velocity, accompaniment: accompaniment) {
                answered(correct: true, message: "The melody sings!")
            } else {
                // The chord may stay down for the next try.
                answered(correct: false, message: "Play the melody louder, the chord softer")
            }
        }
    }

    /// A key let go or the pedal moved: judges how long rhythm notes are held, legato and staccato, and the pedal change.
    func release(_ kind: NoteInput.Release.Kind, at time: Date) {
        if case .rhythm = question, case .noteOff = kind { rhythmFollower?.noteOff(RhythmTap.pitch, at: time) }
        if case .pedal(let down) = kind, pedalMoves.last?.down != down { pedalMoves.append((down, time)) }
        guard !isFinished, case .touch(let touch) = question else { return }
        switch kind {
        case .noteOff(let note):
            guard let index = touchPlayed.lastIndex(where: { $0.note == note && $0.off == nil }) else { return }
            touchPlayed[index].off = time
            let isAllLetGo = touchPlayed.allSatisfy { $0.off != nil }
            if level == 6, let chord = chordsHeld.first {
                guard let pedal = pedalMoves.last, pedal.down, pedal.time >= chord else { return touchWrong("Press the pedal while you still hold the keys") }
                if isAllLetGo { answered(correct: true, message: "The sound stays!") }
                return
            }
            if level == 5, isAllLetGo, touchPlayed.count == touch.notes.count {
                guard let slip = Touch.phraseSlip(touchPlayed, firstPhrase: touch.firstPhrase) else { return answered(correct: true, message: "Two phrases, with a breath!") }
                return touchWrong(slip.advice, asked: slip.reportName)
            }
            guard level == 1, touchPlayed.count == touch.notes.count, isAllLetGo else { return }
            if touch.isLegato ? Touch.isLegato(touchPlayed) : Touch.isStaccato(touchPlayed) {
                answered(correct: true, message: touch.isLegato ? "Smooth!" : "Short and crisp!")
            } else {
                touchWrong(touch.isLegato ? "Let go of each key as the next one goes down" : "Let go of each key right away")
            }
        case .pedalPosition(let position):
            guard level == 7 else { return }
            switch halfPedal.move(to: position) {
            case .half where !chordsHeld.isEmpty: answered(correct: true, message: "Half the sound is gone, the rest stays!")
            case .tooFar where !chordsHeld.isEmpty:
                touchWrong(halfPedal.sendsPositions ? "That was too far up. Let the pedal up only a little" : "This piano sends only pedal up and down, so it cannot play this level")
            default: break
            }
        case .pedal(let down):
            guard level == 3, down, chordsHeld.count == 2 else { return }
            if Touch.isPedalChange(after: chordsHeld[1], pedal: pedalMoves) {
                answered(correct: true, message: "Clean change!")
            } else {
                touchWrong("Lift the pedal right after \(touch.chords[1].name), then press it again")
            }
        }
    }

    private func touchWrong(_ message: String, wrongNotes: Set<Int> = [], asked name: String? = nil) {
        let asked: String? = if let name { name } else if level == 1, case .touch(let touch) = question { touch.prompt.lowercased() } else { nil }
        resetTouch()
        // Touch cannot be shown on the keys, so the advice comes with the first miss.
        answered(correct: false, message: message, hint: level >= 5 ? message : nil, wrongNotes: wrongNotes, asked: asked)
    }

    private func resetTouch() {
        touchPlayed = []
        chordsHeld = []
    }

    // MARK: Play by Ear

    /// Each note counts on its own: right first time, or not.
    private func tuneNoteOn(_ note: Int, tune: Tune) {
        let expected = tune.notes[tunePosition]
        guard Note.pitchClass(note) == Note.pitchClass(expected) else {
            if misses == 0 {
                score.miss()
                mistakes.add(asked: nil)
            }
            misses += 1
            // In the octave the learner plays in. Before the first right note, the nearest one.
            let target = expected + (octaveShift ?? Int((Double(note - expected) / 12).rounded()) * 12)
            wrongNotes = [note]
            if misses >= 2 { hintNotes = [target] }
            feedback(.wrong, message: note < target ? "Higher" : "Lower")
            return
        }
        octaveShift = note - expected
        wrongNotes = []
        hintNotes = []
        let points = misses == 0 ? score.hit() : 0
        misses = 0
        tunePosition += 1
        guard tunePosition == tune.notes.count else { return feedback(.correct(points: points), message: "") }
        feedback(.correct(points: points), message: "You found \(tune.title) by ear!")
        questionNumber += 1
        if questionNumber >= questionTotal { finish() } else { nextQuestion() }
    }

    // MARK: Games in time

    /// The rhythm, piece or lead sheet to play in time.
    var currentRun: TimedRun? {
        switch question {
        case .rhythm(let score): TimedRun(score: score)
        case .run(let run): run
        default: nil
        }
    }

    /// Where the music is now, in beats from the start of the score. nil before the first bar and while a listen plays.
    var runBeat: Double? {
        guard let run = currentRun, bar > 0, rhythmFollower?.isFinished == false else { return nil }
        return run.score.startBeat(ofBar: bar) + Double(beat) * clickLength(of: run)
    }

    /// The click is silent in this bar.
    var isClickSilent: Bool { currentRun?.silentBars.contains(bar) == true }

    /// Listen and Play work before the first try, and after a try that did not pass.
    var canStartRhythm: Bool {
        guard let rhythmFollower else { return true }
        return rhythmFollower.isFinished && !rhythmFollower.summary.passed && currentRun?.staysUntilPassed != false
    }

    var rhythmMarks: [Double: BeatFollower.Mark] {
        guard let rhythmFollower, let run = currentRun else { return [:] }
        return Dictionary(uniqueKeysWithValues: rhythmFollower.moments.indices.compactMap { index in
            guard let mark = rhythmFollower.marks[index] else { return nil }
            let start = rhythmFollower.moments[index].start
            let readsKeys = run.keys == .asWritten || run.keys == .tuneAndChords
            if readsKeys, mark != .missed, rhythmFollower.wrongNotesByMoment[index] > 0 { return (start, .late) }
            // Where the notes are the task, right is green, also a little early or late.
            return (start, run.keys != .any && run.isRight(mark, bar: run.score.bar(atBeat: start)) ? .onTime : mark)
        })
    }

    private func runNoteOn(_ note: Int, at time: Date) {
        guard let run = currentRun, let rhythmFollower else { return }
        switch run.keys {
        case .any:
            // Any key counts, only the timing is judged.
            rhythmFollower.noteOn(RhythmTap.pitch, at: time)
            noteOffset(at: time, in: run, follower: rhythmFollower)
        case .anyInEachHand:
            let hand = run.hands == .both ? TimedRun.hand(of: note) : run.hands == .left ? .left : .right
            if let written = run.score.events.first(where: { $0.hand == hand })?.midi.first { rhythmFollower.noteOn(written, at: time) }
        case .asWritten:
            rhythmFollower.noteOn(note, at: time)
        case .tuneAndChords:
            guard TimedRun.hand(of: note) == .left else {
                // While the app plays the tune, a microphone hears it too.
                if run.hands == .both { rhythmFollower.noteOn(note, at: time) }
                return
            }
            let chords = rhythmFollower.moments.indices.flatMap { index in
                rhythmFollower.moments[index].events.filter { $0.hand == .left }.compactMap { event in rhythmFollower.dueDate(of: index).map { (event, $0) } }
            }
            switch chordHand.noteOn(note, at: time, chords: chords) {
            case .pending: break
            case .complete(let event, let first): event.midi.forEach { rhythmFollower.noteOn($0, at: first) }
            case .wrong: rhythmFollower.noteOn(note, at: time)
            }
        }
    }

    /// Remembers how far a tap was from its beat. The first tap of a beat counts.
    private func noteOffset(at time: Date, in run: TimedRun, follower: BeatFollower) {
        guard !run.silentBars.isEmpty else { return }
        let offsets = follower.moments.indices.compactMap { index in follower.dueDate(of: index).map { (index: index, offset: time.timeIntervalSince($0)) } }
        guard let nearest = offsets.min(by: { abs($0.offset) < abs($1.offset) }), abs(nearest.offset) <= BeatFollower.closeBand,
              beatOffsets[nearest.index] == nil else { return }
        beatOffsets[nearest.index] = nearest.offset
    }

    private func offsets(inBar bar: Int, of run: TimedRun) -> [TimeInterval] {
        run.score.events.indices.filter { run.score.bar(atBeat: run.score.events[$0].start) == bar }.compactMap { beatOffsets[$0] }
    }

    /// Steady Beat: what the last beats without a click show, said while there is still time to listen inside.
    var drift: String? {
        guard isClickSilent, beatOffsets.count >= 3 else { return nil }
        let last = beatOffsets.sorted { $0.key > $1.key }.prefix(3).map(\.value), mean = last.reduce(0, +) / 3
        return abs(mean) <= Pulse.steadyBand ? nil : mean < 0 ? "You are getting faster" : "You are getting slower"
    }

    /// Lead Sheet: the chord of the left hand at a beat.
    private func leadSheetChord(at beat: Double) -> ScoreEvent? {
        guard case .run(let run) = question, run.keys == .tuneAndChords else { return nil }
        return run.score.events.last { $0.hand == .left && $0.start <= beat + 0.001 }
    }

    /// Lead Sheet: the chord to play now, or the first one before the music starts.
    var leadSheetChord: Chord? {
        guard case .run(let run) = question, run.keys == .tuneAndChords else { return nil }
        return run.score.chords?.last { $0.start <= (runBeat ?? 0) + 0.001 }.flatMap { Chord(name: $0.name) }
    }

    /// Plays the rhythm after a count-in bar, with the clicks.
    func listenToRhythm() {
        guard canStartRhythm, let run = currentRun, let sound else { return }
        // Stops the next try from starting by itself while the learner listens.
        clock?.cancel()
        lookLeft = 0
        sound.stopAll()
        rhythmFollower = nil
        let clicks = follower(for: run, startingAt: .now + 0.3)
        sound.playClicks(clicks.clicks)
        rhythmPlayer.play(run.score, bars: run.bars, hands: run.hands, delay: 0.3 + clicks.beatsPerBar * clicks.secondsPerBeat, sound: sound)
    }

    /// Counts the time to look at a new piece down, then starts it.
    private func startLooking() {
        lookLeft = currentRun?.lookSeconds ?? 0
        clock?.cancel()
        clock = Task { [weak self] in
            while let self, self.lookLeft > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self.lookLeft -= 1
            }
            self?.playRhythm()
        }
    }

    /// Starts a try: a count-in bar of clicks, then the player taps the rhythm.
    func playRhythm() {
        guard canStartRhythm, let run = currentRun else { return }
        rhythmPlayer.stop()
        sound?.stopAll()
        // A short lead lets the audio engine start before the first click is due.
        startRhythm(at: .now + 0.3)
        if let rhythmFollower {
            sound?.playClicks(rhythmFollower.clicks.filter { click in
                guard let beat = rhythmFollower.beat(at: click.at), beat > -0.01 else { return true }
                return !run.silentBars.contains(run.score.bar(atBeat: beat + 0.01))
            })
            if run.appPlaysOtherHand, let sound {
                rhythmPlayer.play(run.score, bars: run.bars, hands: run.hands == .left ? .right : .left,
                                  delay: 0.3 + rhythmFollower.beatsPerBar * rhythmFollower.secondsPerBeat, sound: sound)
            }
        }
        clock?.cancel()
        clock = Task { [weak self] in await self?.followRhythm() }
    }

    func startRhythm(at time: Date) {
        guard let run = currentRun else { return }
        let follower = follower(for: run, startingAt: time)
        rhythmFollower = follower
        chordHand = ChordHand()
        beatOffsets = [:]
        lookLeft = 0
        bar = 0
        countIn = Int((follower.beatsPerBar / clickLength(of: run)).rounded())
    }

    /// Of the first bar, in beats: the count-in counts the clicks.
    private func clickLength(of run: TimedRun) -> Double { run.score.clickLength(ofBar: 1, tempo: run.score.tempoMap()) }

    private func follower(for run: TimedRun, startingAt time: Date) -> BeatFollower {
        let score = run.score, tempo = score.tempoMap()
        let follower = BeatFollower(moments: ScoreMoment.moments(in: score, bars: run.bars, hands: run.hands), tempo: tempo,
                                    barLengths: run.bars.map(score.beatsPerBar(ofBar:)), clickLengths: run.bars.map { score.clickLength(ofBar: $0, tempo: tempo) },
                                    firstBeat: 0)
        follower.start(at: time)
        return follower
    }

    private func followRhythm() async {
        while let rhythmFollower, !rhythmFollower.isFinished {
            updateRhythm(at: .now)
            try? await Task.sleep(for: .milliseconds(20))
            guard !Task.isCancelled else { return }
        }
        // The learner is at the piano and should not have to tap Play. A try with no key played waits, as the learner may have left.
        guard let run = currentRun, let summary = rhythmFollower?.summary, summary.passed || Self.hasPlayed(summary) else { return }
        let isDone = summary.passed || !run.staysUntilPassed
        // Time to see the colours on the notes before the next try, and longer for a piece that does not come back.
        try? await Task.sleep(for: .seconds(!run.staysUntilPassed ? 4 : isDone ? 1.5 : 3))
        guard !Task.isCancelled else { return }
        if isDone {
            goOnAfterRun()
            guard !isFinished else { return }
            if currentRun?.lookSeconds ?? 0 > 0 { return startLooking() }
        }
        playRhythm()
    }

    /// The next rhythm or piece after one that is done, or the end of the round.
    func goOnAfterRun() {
        if questionNumber < questionTotal { nextQuestion() } else { finish() }
    }

    private static func hasPlayed(_ summary: BeatFollower.Summary) -> Bool { summary.onTime + summary.early + summary.late + summary.wrongNotes > 0 }

    /// Marks notes whose time has passed, counts the count-in down and judges the try at its end.
    func updateRhythm(at time: Date) {
        guard let run = currentRun, let rhythmFollower, !rhythmFollower.isFinished else { return }
        rhythmFollower.update(at: time)
        if let beat = rhythmFollower.beat(at: time) {
            let length = clickLength(of: run)
            let beatsLeft = min(Int((rhythmFollower.beatsPerBar / length).rounded()), max(0, Int((-beat / length).rounded(.up))))
            if beatsLeft != countIn { countIn = beatsLeft }
            // Set only on a change: every set redraws the views that read it.
            let bar = beat < 0 ? 0 : min(run.score.bar(atBeat: beat), run.score.barCount)
            if bar != self.bar { self.bar = bar }
            let beatInBar = beat < 0 ? 0 : Int(((beat - run.score.startBeat(ofBar: bar)) / length).rounded(.down))
            if beatInBar != self.beat { self.beat = beatInBar }
        }
        if isIntroduction, let chord = leadSheetChord(at: runBeat ?? 0), hintNotes != Set(chord.midi) { hintNotes = Set(chord.midi) }
        if rhythmFollower.isFinished { judge(rhythmFollower, of: run) }
    }

    /// Each note of a first try scores on its own: right is a hit, anything else a miss. Where any key counts, an extra tap is
    /// a miss too; where the notes are written, a wrong key spoils the moment it was played at.
    /// The rhythm passes like a metronome run of a song, and stays until it does. A piece to read at sight comes only once.
    private func judge(_ follower: BeatFollower, of run: TimedRun) {
        let summary = follower.summary
        guard run.staysUntilPassed || Self.hasPlayed(summary) else {
            // Nobody played: the piece was not read yet, so it may still be played.
            rhythmFollower = nil
            message = "Press Play when you are ready"
            return
        }
        let countsKeys = run.keys == .any || run.keys == .anyInEachHand
        var slips = BeatFollower.Summary(wrongNotes: summary.wrongNotes)
        let right = follower.moments.indices.filter { index in
            let mark = follower.marks[index], isRight = run.isRight(mark, bar: run.score.bar(atBeat: follower.moments[index].start))
            if !isRight {
                switch mark {
                case .early: slips.early += 1
                case .late: slips.late += 1
                default: slips.missed += 1
                }
            }
            return isRight && (countsKeys || follower.wrongNotesByMoment[index] == 0)
        }
        var earned = 0
        if misses == 0, !isIntroduction {
            for index in follower.moments.indices { if right.contains(index) { earned += score.hit() } else { score.miss() } }
            if countsKeys { for _ in 0..<summary.wrongNotes { score.miss() } }
            mistakes.add(rhythm: slips, extra: countsKeys ? "extra tap" : "wrong note")
        }
        let total = follower.moments.count
        if summary.passed || !run.staysUntilPassed {
            let result = run.silentBars.isEmpty ? "\(right.count) of \(total) \(run.forgivingBars.isEmpty ? "on time" : "right")" : Pulse.verdict(offsets: offsets(inBar: run.silentBars.max() ?? 0, of: run))
            feedback(.correct(points: earned), message: result)
            questionNumber += 1
        } else {
            misses += 1
            feedback(.wrong, message: summary.closeFraction >= 0.8 ? "Too many extra taps. Try again!" : "\(summary.missed) of \(total) missed. Listen, then try again!")
        }
    }

    // MARK: Improvise

    var isBandPlaying: Bool { bandStart != nil }

    /// The chord of the bar, or of the first bar before the band starts.
    var bandChord: Chord? {
        guard case .improvise(let band) = question else { return nil }
        return band.chord(atBar: max(bar, 1))
    }

    var isLearnersTurn: Bool { bar > 0 && Improvisation.isLearnersTurn(bar: bar) }

    /// A count-in bar, then the band plays its bars once.
    func playBand() {
        guard case .improvise(let band) = question, !isBandPlaying else { return }
        let secondsPerBeat = 60 / Double(band.tempo), start = Date.now + 0.3
        startBand(at: start + 4 * secondsPerBeat)
        if let sound {
            sound.playClicks((0..<4).map { (at: start + Double($0) * secondsPerBeat, isBarStart: $0 == 0) })
            let backing = band.backing()
            rhythmPlayer.play(backing, bars: 1...band.chords.count, hands: .both, delay: 0.3 + 4 * secondsPerBeat, sound: sound)
        }
        clock?.cancel()
        clock = Task { [weak self] in
            while let self, !self.isFinished {
                self.updateBand(at: .now)
                try? await Task.sleep(for: .milliseconds(20))
                guard !Task.isCancelled else { return }
            }
        }
    }

    func startBand(at time: Date) {
        bandStart = time
        bandMarks = [:]
        countIn = 4
    }

    func updateBand(at time: Date) {
        guard case .improvise(let band) = question, let bandStart, !isFinished else { return }
        let position = time.timeIntervalSince(bandStart) * Double(band.tempo) / 60
        let left = min(4, max(0, Int((-position).rounded(.up)))), bar = position < 0 ? 0 : Int(position / 4) + 1
        if left != countIn { countIn = left }
        if bar > band.chords.count { return finish() }
        let beat = position < 0 ? 0 : Int(position) % 4
        if beat != self.beat { self.beat = beat }
        guard bar != self.bar else { return }
        self.bar = bar
        // The keys that fit are lit while it is the learner's turn.
        hintNotes = isLearnersTurn ? Set((60...84).filter { band.lit(atBar: bar).contains(Note.pitchClass($0)) }) : []
        message = ""
    }

    private func improviseNoteOn(_ note: Int, band: Improvisation, at time: Date) {
        guard let bandStart else { return }
        let position = time.timeIntervalSince(bandStart) * Double(band.tempo) / 60
        // A note just before the bar line belongs to the next bar. Below middle C plays the band, which a microphone hears too.
        let bar = Int(((position * 2).rounded() / 2 / 4).rounded(.down)) + 1
        guard note >= Note.middleC, (1...band.chords.count).contains(bar), Improvisation.isLearnersTurn(bar: bar) else { return }
        let slip = band.slip(note: note, beat: position)
        bandMarks[bar, default: []].append(slip == nil)
        guard let slip else {
            wrongNotes = []
            return feedback(.correct(points: score.hit()), message: "")
        }
        score.miss()
        wrongNotes = slip == .time ? [] : [note]
        switch slip {
        case .note:
            mistakes.add(asked: "the notes that fit")
            feedback(.wrong, message: "\(Note.name(pitchClass: note, flats: true)) rubs. Try a lit key")
        case .strongBeat:
            mistakes.add(asked: "the chord notes on the strong beats")
            feedback(.wrong, message: "On 1 and 3, land on a note of \(band.chord(atBar: bar).name)")
        case .time:
            mistakes.add(asked: "the beat")
            feedback(.wrong, message: "Right note. Wait for the beat")
        }
    }

    private func feedback(_ value: Feedback, message: String) {
        feedback = value
        feedbackCount += 1
        self.message = message
    }
}
