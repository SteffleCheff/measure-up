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
    /// Progression Player: beat in the bar, 0-3, and how many count-in beats are left. Rhythm Tap uses `countIn` too.
    private(set) var beat = 0
    private(set) var countIn = Progression.beatsPerBar
    /// Rhythm Tap: the try being played or just judged. nil while the rhythm waits for the player.
    private(set) var rhythmFollower: BeatFollower?
    /// Rhythm Tap: plays the rhythm for Listen.
    let rhythmPlayer = ScorePlayer()

    @ObservationIgnored var sound: PianoSound?
    @ObservationIgnored private var chordAnswer = ChordAnswer()
    @ObservationIgnored private var echoProgress = 0
    /// Intervals: the notes of the two played so far.
    @ObservationIgnored private var intervalNotes: Set<Int> = []
    /// Echo melody: keys pressed before this moment, while the melody still plays, do not count.
    @ObservationIgnored private var echoListensFrom = Date.distantPast
    /// Touch: the usual velocity, from the first notes of the round, and the notes and pedal moves of this question.
    @ObservationIgnored private var touchMedian: Double?
    @ObservationIgnored private var touchPlayed: [Touch.Played] = []
    @ObservationIgnored private var pedalMoves: [(down: Bool, time: Date)] = []
    /// Touch pedal: when the second chord went down, after the first.
    @ObservationIgnored private var chordsHeld: [Date] = []
    @ObservationIgnored private var barWasHit = false
    @ObservationIgnored private var clock: Task<Void, Never>?

    init(game: PracticeGame, level: Int, key: Key = Key(tonic: 0, mode: .major)) {
        self.game = game
        self.level = level
        self.key = key
        secondsLeft = game.roundSeconds ?? 0
    }

    /// A session with its first question ready and no clock or sound, to show on the setup screen what the game asks.
    static func preview(game: PracticeGame, level: Int, key: Key) -> GameSession {
        let session = GameSession(game: game, level: level, key: key)
        session.countIn = 0
        session.nextQuestion()
        return session
    }

    var progression: Progression { Progression.common[level] }

    var progressText: String {
        if game.roundSeconds != nil { return "\(secondsLeft)s" }
        if game == .progression { return "Bar \(min(questionNumber + 1, Progression.bars))/\(Progression.bars)" }
        return "\(min(questionNumber + 1, PracticeGame.questionCount))/\(PracticeGame.questionCount)"
    }

    var roundProgress: Double {
        if let seconds = game.roundSeconds { return 1 - Double(secondsLeft) / Double(seconds) }
        let total = game == .progression ? Progression.bars : PracticeGame.questionCount
        return Double(questionNumber) / Double(total)
    }

    // MARK: Round

    func start() {
        nextQuestion()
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
        // The beat goes on, so a missed bar is not retried.
        if !barWasHit {
            score.miss()
            mistakes.add(asked: currentChord?.name)
            feedback(.wrong, message: "Missed \(currentChord?.name ?? "")")
        }
        questionNumber += 1
        if questionNumber >= Progression.bars { finish() } else { nextQuestion() }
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

    private func nextQuestion() {
        chordAnswer.reset()
        echoProgress = 0
        intervalNotes = []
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
            let previous = currentChord.flatMap { chord in key.diatonicChords.firstIndex(of: chord).map { $0 + 1 } }
            let degree = ChordFamilies.question(level: level, previous: previous)
            question = .chord(key.chord(degree: degree), prompt: key.numerals[degree - 1])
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
        }
    }

    func playQuestion(delay: Double = 0) {
        guard case .ear(let ear) = question else { return }
        let secondsPerChord = ear.melody.isEmpty ? 0.9 : 0.6
        sound?.play(chords: ear.sound, secondsPerChord: secondsPerChord, delay: delay)
        echoProgress = 0
        echoListensFrom = .now + delay + Double(ear.sound.count) * secondsPerChord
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
                answered(correct: false, message: "\(chord.name) is \(chord.midiNotes.map { Note.name(pitchClass: $0, flats: chord.flats) }.joined(separator: " – "))",
                         hintNotes: Set(chord.midiNotes), wrongNotes: played.filter { !chord.pitchClasses.contains(Note.pitchClass($0)) }, asked: prompt)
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
            let earned = score.hit()
            feedback(.correct(points: earned), message: "\(chord.name)!")
        case .rhythm:
            // Any key counts, only the timing is judged.
            rhythmFollower?.noteOn(RhythmTap.pitch, at: time)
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
            answered(correct: false, message: "It is \(ear.answer)", asked: ear.answer, played: ear.choices.count > 2 ? choice : nil)
        }
    }

    /// Only a first-try answer earns points. A miss breaks the combo once and keeps the question.
    /// For a wrong answer, `message` is the hint, shown from the second miss on together with `hintNotes`.
    /// `asked` and `played` name the question and the wrong answer in the report of the round, where they have a short name.
    private func answered(correct: Bool, message: String, hintNotes hint: Set<Int> = [], wrongNotes: Set<Int> = [],
                          asked: String? = nil, played: String? = nil) {
        self.wrongNotes = wrongNotes
        guard correct else {
            if misses == 0 {
                score.miss()
                mistakes.add(asked: asked, played: played)
            }
            misses += 1
            if misses >= 2 { hintNotes = hint }
            feedback(.wrong, message: misses >= 2 ? message : "Not quite. Try again!")
            return
        }
        feedback(.correct(points: misses == 0 ? score.hit() : 0), message: message)
        sound?.play([84, 88, 91], duration: 0.25, spacing: 0.06, velocity: 60)
        questionNumber += 1
        if game.roundSeconds == nil && questionNumber >= PracticeGame.questionCount { finish() } else { nextQuestion() }
    }

    // MARK: Touch

    private func touchNoteOn(_ played: Touch.Played, touch: Touch.Question, pressed: Set<Int>) {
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
        case 1, 2:
            guard Note.pitchClass(played.note) == Touch.fiveNotes[touchPlayed.count] else {
                touchWrong("Play C D E F G", wrongNotes: [played.note])
                return
            }
            touchPlayed.append(played)
            if level == 2, touchPlayed.count == Touch.fiveNotes.count {
                let correct = Touch.isCrescendo(touchPlayed)
                if correct { answered(correct: true, message: "Crescendo!") } else { touchWrong("Make each note louder than the one before") }
            }
        case 3:
            guard chordsHeld.count < 2, touch.chords[chordsHeld.count].matches(pressed) else { return }
            chordsHeld.append(played.on)
        default:
            guard played.note >= 60 else { return }
            let accompaniment = touchPlayed.filter { $0.note < 60 && pressed.contains($0.note) }.map(\.velocity)
            touchPlayed.append(played)
            guard accompaniment.count >= 2 else { return }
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
        guard !isFinished, case .touch(let touch) = question else { return }
        switch kind {
        case .noteOff(let note):
            guard let index = touchPlayed.lastIndex(where: { $0.note == note && $0.off == nil }) else { return }
            touchPlayed[index].off = time
            guard level == 1, touchPlayed.count == Touch.fiveNotes.count, touchPlayed.allSatisfy({ $0.off != nil }) else { return }
            if touch.isLegato ? Touch.isLegato(touchPlayed) : Touch.isStaccato(touchPlayed) {
                answered(correct: true, message: touch.isLegato ? "Smooth!" : "Short and crisp!")
            } else {
                touchWrong(touch.isLegato ? "Let go of each key as the next one goes down" : "Let go of each key right away")
            }
        case .pedal(let down):
            pedalMoves.append((down, time))
            guard level == 3, down, chordsHeld.count == 2 else { return }
            if Touch.isPedalChange(after: chordsHeld[1], pedal: pedalMoves) {
                answered(correct: true, message: "Clean change!")
            } else {
                touchWrong("Lift the pedal right after \(touch.chords[1].name), then press it again")
            }
        }
    }

    private func touchWrong(_ message: String, wrongNotes: Set<Int> = []) {
        let asked: String? = if level == 1, case .touch(let touch) = question { touch.prompt.lowercased() } else { nil }
        resetTouch()
        answered(correct: false, message: message, wrongNotes: wrongNotes, asked: asked)
    }

    private func resetTouch() {
        touchPlayed = []
        chordsHeld = []
    }

    // MARK: Rhythm Tap

    /// Listen and Play work before the first try, and after a try that did not pass.
    var canStartRhythm: Bool {
        guard let rhythmFollower else { return true }
        return rhythmFollower.isFinished && !rhythmFollower.summary.passed
    }

    var rhythmMarks: [Double: BeatFollower.Mark] {
        guard let rhythmFollower else { return [:] }
        return Dictionary(uniqueKeysWithValues: zip(rhythmFollower.moments, rhythmFollower.marks).compactMap { moment, mark in mark.map { (moment.start, $0) } })
    }

    /// Plays the rhythm after a count-in bar, with the clicks.
    func listenToRhythm() {
        guard canStartRhythm, case .rhythm(let rhythm) = question, let sound else { return }
        // Stops the next try from starting by itself while the learner listens.
        clock?.cancel()
        sound.stopAll()
        rhythmFollower = nil
        let clicks = follower(for: rhythm, startingAt: .now + 0.3)
        sound.playClicks(clicks.clicks)
        rhythmPlayer.play(rhythm, bars: 1...rhythm.barCount, hands: .right, delay: 0.3 + rhythm.beatsPerBar * clicks.secondsPerBeat, sound: sound)
    }

    /// Starts a try: a count-in bar of clicks, then the player taps the rhythm.
    func playRhythm() {
        guard canStartRhythm else { return }
        rhythmPlayer.stop()
        sound?.stopAll()
        // A short lead lets the audio engine start before the first click is due.
        startRhythm(at: .now + 0.3)
        if let rhythmFollower { sound?.playClicks(rhythmFollower.clicks) }
        clock?.cancel()
        clock = Task { [weak self] in await self?.followRhythm() }
    }

    func startRhythm(at time: Date) {
        guard case .rhythm(let rhythm) = question else { return }
        rhythmFollower = follower(for: rhythm, startingAt: time)
        countIn = Int(rhythm.beatsPerBar)
    }

    private func follower(for rhythm: Score, startingAt time: Date) -> BeatFollower {
        let follower = BeatFollower(moments: ScoreMoment.moments(in: rhythm, bars: 1...rhythm.barCount, hands: .right),
                                    secondsPerBeat: 60 / Double(rhythm.tempo), barLengths: (1...rhythm.barCount).map(rhythm.beatsPerBar(ofBar:)), firstBeat: 0)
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
        guard let summary = rhythmFollower?.summary,
              summary.passed || summary.onTime + summary.early + summary.late + summary.wrongNotes > 0 else { return }
        // Time to see the colours on the notes before the next try.
        try? await Task.sleep(for: .seconds(summary.passed ? 1.5 : 3))
        guard !Task.isCancelled else { return }
        if summary.passed {
            guard questionNumber < PracticeGame.questionCount else { return finish() }
            nextQuestion()
        }
        playRhythm()
    }

    /// Marks notes whose time has passed, counts the count-in down and judges the try at its end.
    func updateRhythm(at time: Date) {
        guard let rhythmFollower, !rhythmFollower.isFinished else { return }
        rhythmFollower.update(at: time)
        if let beat = rhythmFollower.beat(at: time) {
            let beatsLeft = min(Int(rhythmFollower.beatsPerBar), max(0, Int((-beat).rounded(.up))))
            if beatsLeft != countIn { countIn = beatsLeft }
        }
        if rhythmFollower.isFinished { judge(rhythmFollower) }
    }

    /// Each note of a first try scores on its own: on time is a hit, anything else and every extra tap a miss.
    /// The rhythm passes like a metronome run of a song, and stays until it does.
    private func judge(_ follower: BeatFollower) {
        let summary = follower.summary
        var earned = 0
        if misses == 0 {
            for mark in follower.marks { if mark == .onTime { earned += score.hit() } else { score.miss() } }
            for _ in 0..<summary.wrongNotes { score.miss() }
            mistakes.add(rhythm: summary)
        }
        let total = follower.moments.count
        if summary.passed {
            feedback(.correct(points: earned), message: "\(summary.onTime) of \(total) on time")
            questionNumber += 1
        } else {
            misses += 1
            feedback(.wrong, message: summary.closeFraction >= 0.8 ? "Too many extra taps. Try again!" : "\(summary.missed) of \(total) missed. Listen, then try again!")
        }
    }

    private func feedback(_ value: Feedback, message: String) {
        feedback = value
        feedbackCount += 1
        self.message = message
    }
}
