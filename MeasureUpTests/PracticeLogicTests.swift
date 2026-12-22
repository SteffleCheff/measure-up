import Foundation
import Testing
@testable import MeasureUp

struct StaffPositionTests {
    @Test(arguments: [(64, 0), (67, 2), (71, 4), (74, 6), (77, 8), (60, -2), (62, -1), (81, 10)])
    func treble(midi: Int, step: Int) {
        #expect(Staff.step(of: midi, clef: .treble) == step)
    }

    @Test(arguments: [(43, 0), (47, 2), (50, 4), (53, 6), (57, 8), (60, 10), (40, -2), (41, -1)])
    func bass(midi: Int, step: Int) {
        #expect(Staff.step(of: midi, clef: .bass) == step)
    }

    @Test func ledgerLines() {
        #expect(Staff.ledgerSteps(for: -2) == [-2])
        #expect(Staff.ledgerSteps(for: -1) == [])
        #expect(Staff.ledgerSteps(for: 4) == [])
        #expect(Staff.ledgerSteps(for: 10) == [10])
        #expect(Staff.ledgerSteps(for: 11) == [10])
        #expect(Staff.ledgerSteps(for: 12) == [10, 12])
    }

    @Test func questionsStayWithinOneLedgerLineAndChange() {
        var previous: StaffQuestion?
        for mode in 0...2 {
            for _ in 0..<50 {
                let question = Staff.question(mode: mode, previous: previous)
                #expect(question != previous)
                #expect(!Note.isBlack(question.midi))
                #expect((-2...10).contains(Staff.step(of: question.midi, clef: question.clef)))
                if mode == 0 { #expect(question.clef == .treble) }
                if mode == 1 { #expect(question.clef == .bass) }
                previous = question
            }
        }
    }

    @Test func ledgerLineQuestionsNeedOneToThreeLedgerLines() {
        for _ in 0..<50 {
            let question = Staff.question(mode: 3)
            #expect(!Note.isBlack(question.midi))
            #expect((1...3).contains(Staff.ledgerSteps(for: question.step).count), "\(question)")
            #expect(Staff.keyboardRange(mode: 3, clef: question.clef).contains(question.midi))
        }
    }

    @Test func accidentalQuestionsAreBlackKeysSpelledAsSharpOrFlat() {
        for _ in 0..<50 {
            let question = Staff.question(mode: 4)
            #expect(Note.isBlack(question.midi))
            let natural = Staff.step(of: question.midi, clef: question.clef)
            #expect(question.step == natural + (question.isFlat ? 1 : 0), "a flat sits on the letter above")
        }
        #expect(StaffQuestion(clef: .treble, midi: 70, isFlat: true).step == Staff.step(of: 71, clef: .treble), "B flat sits on B")
    }

    @Test func intervalQuestionsAreAThirdToAnOctave() throws {
        for _ in 0..<50 {
            let question = Staff.question(mode: 5)
            let second = try #require(question.second)
            #expect((2...7).contains(Staff.step(of: second, clef: question.clef) - question.step), "\(question)")
        }
    }

    @Test func anIntervalNeedsBothNotesOneAfterTheOtherOrTogether() {
        let session = GameSession(game: .noteReading, level: 5)
        session.start()
        defer { session.stop() }
        guard case .staff(let staff) = session.question, let second = staff.second else { Issue.record("no interval"); return }
        session.noteOn(staff.midi, source: .screen, pressed: [staff.midi])
        #expect(session.feedback == nil, "one note of two is not an answer yet")
        session.noteOn(second, source: .screen, pressed: [second])
        #expect(session.feedback == .correct(points: 10))

        guard case .staff(let next) = session.question, let nextSecond = next.second else { Issue.record("no interval"); return }
        session.noteOn(nextSecond, source: .midi, pressed: [next.midi, nextSecond])
        #expect(session.score.correct == 2, "held together on a MIDI keyboard")
    }
}

struct ScoreTests {
    @Test func comboRaisesMultiplierAndMissResetsIt() {
        var score = GameScore()
        let earned = (0..<7).map { _ in score.hit() }
        #expect(earned == [10, 10, 10, 20, 20, 20, 30])
        score.miss()
        #expect(score.combo == 0)
        #expect(score.multiplier == 1)
        #expect(score.bestCombo == 7)
        #expect(score.points == 120)
        #expect(score.accuracy == 7.0 / 8.0)
    }

    @Test func multiplierStopsAtFour() {
        var score = GameScore()
        (0..<20).forEach { _ in score.hit() }
        #expect(score.multiplier == 4)
    }
}

struct QuestionGenerationTests {
    @Test func chordSprintLevels() {
        for level in 0...3 {
            var previous: Chord?
            for _ in 0..<50 {
                let chord = ChordSprint.question(level: level, previous: previous)
                #expect(ChordSprint.qualities(level: level).contains(chord.quality))
                #expect(chord != previous)
                #expect(Chord(name: chord.name) != nil)
                previous = chord
            }
        }
        #expect(ChordSprint.qualities(level: 0) == [.major])
        #expect(ChordSprint.qualities(level: 1) == [.minor])
    }

    @Test func chordFamiliesAskOnlyTheLevelDegrees() {
        for (level, degrees) in ChordFamilies.levels.map(\.degrees).enumerated() {
            for _ in 0..<30 {
                let degree = ChordFamilies.question(level: level, previous: 1)
                #expect(degrees.contains(degree))
                #expect(degree != 1)
            }
        }
    }

    @Test func earTrainingQuestionsHaveTheirAnswer() {
        for mode in 0..<3 {
            for _ in 0..<30 {
                let question = EarTraining.question(mode: mode)
                #expect(question.choices.contains(question.answer))
                #expect(Set(question.choices).count == question.choices.count)
            }
        }
    }

    @Test func majorOrMinorSoundsMatchTheAnswer() {
        for _ in 0..<30 {
            let question = EarTraining.question(mode: 1)
            let chord = try! #require(Chord.recognize(Set(question.sound[0])))
            #expect(chord.quality == (question.answer == "Major" ? .major : .minor))
        }
    }

    @Test func echoMelodyIsThreeScaleNotes() {
        for _ in 0..<30 {
            let melody = EarTraining.echoMelody()
            #expect(melody.count == 3)
            #expect(melody.allSatisfy { Key(tonic: 0, mode: .major).scale.contains(Note.pitchClass($0)) })
            #expect(zip(melody, melody.dropFirst()).allSatisfy { $0 != $1 })
        }
    }

    @Test func progressionsInAKey() {
        let g = Key(tonic: 7, mode: .major)
        #expect(Progression.common[0].chords(in: g).map(\.name) == ["G", "D", "Em", "C"])
        #expect(Progression.common.map(\.name) == ["I–V–vi–IV", "vi–IV–I–V", "ii–V–I", "I–vi–IV–V"])
        #expect(Progression.common[0].chord(atBar: 5, in: g).name == "D")
    }

    @Test(arguments: 0...11)
    func rhythmsFillTheirBarsExactly(level: Int) {
        for pattern in RhythmTap.patterns(level: level) {
            for _ in 0..<100 {
                let values = RhythmTap.values(for: pattern)
                #expect(BeatGrid.snap(values.map(\.beats).reduce(0, +)) == Double(pattern.bars) * pattern.beatsPerBar)
                var beat = 0.0
                for value in values {
                    let end = BeatGrid.snap(beat + value.beats)
                    let bars = (beat, end - 0.001)
                    #expect((bars.0 / pattern.beatsPerBar).rounded(.down) == (bars.1 / pattern.beatsPerBar).rounded(.down), "no note or rest crosses a bar line")
                    beat = end
                }
                #expect(zip(values, values.dropFirst()).allSatisfy { !($0.isRest && $1.isRest) })
                #expect(values.contains { !$0.isRest })
                #expect(values.first?.isTied == false)
            }
        }
    }

    @Test func rhythmLevelsAddTheirNoteValues() {
        let lengths = RhythmTap.levels.indices.map { level in
            Set((0..<200).flatMap { _ in RhythmTap.values(for: RhythmTap.patterns(level: level)[0]).filter { !$0.isRest }.map(\.beats) })
        }
        #expect(lengths[0] == [1, 2])
        #expect(lengths[1] == [0.5, 1, 2])
        #expect(lengths[2] == [0.5, 1, 1.5, 2, 3])
        #expect(lengths[3] == [0.5, 1])
    }

    @Test func rhythmScoreHasOneEventPerNoteAndChanges() {
        var previous: Score?
        for _ in 0..<30 {
            let rhythm = RhythmTap.rhythm(level: 2, previous: previous)
            #expect(rhythm.events != previous?.events)
            #expect(rhythm.barCount == 2)
            #expect(rhythm.events.allSatisfy { $0.midi == [RhythmTap.pitch] })
            previous = rhythm
        }
    }
}

struct ChordAnswerTests {
    let c = Chord(name: "C")!

    @Test func heldInversionCounts() {
        var answer = ChordAnswer()
        #expect(answer.noteOn(64, source: .midi, pressed: [64], target: c) == .pending)
        #expect(answer.noteOn(67, source: .midi, pressed: [64, 67], target: c) == .pending)
        #expect(answer.noteOn(72, source: .midi, pressed: [64, 67, 72], target: c) == .correct)
    }

    @Test func tappedNotesCountOnScreen() {
        var answer = ChordAnswer()
        #expect(answer.noteOn(67, source: .screen, pressed: [67], target: c) == .pending)
        #expect(answer.noteOn(60, source: .screen, pressed: [60], target: c) == .pending)
        #expect(answer.noteOn(76, source: .screen, pressed: [76], target: c) == .correct)
    }

    @Test func notesHeardOneByOneCountFromTheMicrophone() {
        var answer = ChordAnswer()
        #expect(answer.noteOn(60, source: .microphone, pressed: [60], target: c) == .pending)
        #expect(answer.noteOn(64, source: .microphone, pressed: [64], target: c) == .pending)
        #expect(answer.noteOn(67, source: .microphone, pressed: [67], target: c) == .correct)
    }

    @Test func wrongChordIsWrong() {
        var answer = ChordAnswer()
        _ = answer.noteOn(60, source: .screen, pressed: [60], target: c)
        _ = answer.noteOn(63, source: .screen, pressed: [63], target: c)
        #expect(answer.noteOn(67, source: .screen, pressed: [67], target: c) == .wrong)
        #expect(answer.tappedNotes.isEmpty)
    }
}

@MainActor
struct GameSessionTests {
    @Test func tenQuestionsEndTheRound() {
        let session = GameSession(game: .chordFamilies, level: 0, key: Key(tonic: 7, mode: .major))
        session.start()
        for _ in 0..<PracticeGame.questionCount {
            let chord = try! #require(session.currentChord)
            #expect(Key(tonic: 7, mode: .major).diatonicChords.contains(chord))
            for (index, note) in chord.midiNotes.enumerated() {
                session.noteOn(note, source: .midi, pressed: Set(chord.midiNotes.prefix(index + 1)))
            }
        }
        #expect(session.isFinished)
        #expect(session.score.correct == 10)
        #expect(session.score.points == 10 + 10 + 10 + 20 + 20 + 20 + 30 + 30 + 30 + 40)
    }

    @Test func wrongNoteKeepsTheQuestionAndHintsAfterTheSecondMiss() throws {
        let session = GameSession(game: .noteReading, level: 1)
        session.start()
        defer { session.stop() }
        guard case .staff(let staff) = session.question else { Issue.record("no staff question"); return }
        let wrong = staff.midi + 1
        session.noteOn(wrong, source: .screen, pressed: [wrong])
        #expect(session.feedback == .wrong)
        #expect(session.wrongNotes == [wrong])
        #expect(session.hintNotes.isEmpty)
        #expect(session.question == .staff(staff))

        session.noteOn(wrong, source: .screen, pressed: [wrong])
        #expect(session.hintNotes == [staff.midi])
        #expect(session.score.wrong == 1, "one question counts one miss")

        session.noteOn(staff.midi, source: .screen, pressed: [staff.midi])
        #expect(session.feedback == .correct(points: 0), "a retry earns no points")
        #expect(session.score.points == 0)
        #expect(session.question != .staff(staff))
        #expect(session.hintNotes.isEmpty)
    }

    @Test func wrongChoiceInEarTrainingKeepsTheQuestionAndBreaksTheCombo() throws {
        let session = GameSession(game: .earTraining, level: 1)
        session.start()
        defer { session.stop() }
        for _ in 0..<2 {
            guard case .ear(let ear) = session.question else { Issue.record("no ear question"); return }
            session.choose(ear.answer)
        }
        #expect(session.score.combo == 2)
        guard case .ear(let ear) = session.question else { Issue.record("no ear question"); return }
        let wrong = try #require(ear.choices.first { $0 != ear.answer })
        session.choose(wrong)
        #expect(session.score.combo == 0)
        #expect(session.wrongChoices == [wrong])
        #expect(session.questionNumber == 2)
        session.choose(ear.answer)
        #expect(session.questionNumber == 3)
        #expect(session.score.points == 20)
        #expect(session.score.correct == 2, "accuracy counts first-try answers")
        #expect(session.score.wrong == 1)
    }

    @Test func echoMelodyIgnoresKeysWhileTheMelodyPlays() throws {
        let session = GameSession(game: .earTraining, level: 3)
        session.start()
        defer { session.stop() }
        guard case .ear(let ear) = session.question else { Issue.record("no ear question"); return }
        let melody = ear.melody
        let wrong = try #require((60..<72).first { !melody.map(Note.pitchClass).contains(Note.pitchClass($0)) })
        // While the melody plays, keys count neither as an answer nor as a miss.
        session.noteOn(wrong, source: .midi, pressed: [wrong])
        session.noteOn(melody[0], source: .midi, pressed: [melody[0]])
        #expect(session.feedback == nil)

        let afterQuestion = Date.now + 2
        session.noteOn(melody[0], source: .midi, pressed: [melody[0]], at: afterQuestion)
        session.noteOn(wrong, source: .midi, pressed: [wrong], at: afterQuestion)
        #expect(session.feedback == .wrong)
        // The replay starts over, so the first right note played along with it is not kept.
        session.noteOn(melody[0], source: .midi, pressed: [melody[0]], at: afterQuestion)
        session.noteOn(melody[1], source: .midi, pressed: [melody[1]], at: afterQuestion)
        let afterReplay = Date.now + 4
        melody.dropLast().forEach { session.noteOn($0, source: .midi, pressed: [$0], at: afterReplay) }
        #expect(session.questionNumber == 0)
        session.noteOn(melody[2], source: .midi, pressed: [melody[2]], at: afterReplay)
        #expect(session.questionNumber == 1)
    }

    @Test func progressionScoresOncePerBarAndCountsMisses() {
        let session = GameSession(game: .progression, level: 0, key: Key(tonic: 0, mode: .major))
        session.start()
        session.stop()
        (0..<Progression.beatsPerBar).forEach { _ in session.advanceBeat() }
        #expect(session.countIn == 0)
        let notes = Set([60, 64, 67])
        notes.forEach { session.noteOn($0, source: .midi, pressed: notes) }
        session.noteOn(72, source: .midi, pressed: notes.union([72]))
        #expect(session.score.correct == 1)
        (0..<Progression.beatsPerBar * 2).forEach { _ in session.advanceBeat() }
        #expect(session.score.wrong == 1)
        #expect(session.questionNumber == 2)
    }

    /// Taps one rhythm try: each note at its time plus its offset, any key, then lets the time run out.
    private func tapRhythm(_ session: GameSession, offsets: (Int) -> Double?) throws -> Score {
        guard case .rhythm(let rhythm) = session.question else { throw RhythmError.noRhythm }
        let time = Date(timeIntervalSince1970: 0)
        let secondsPerBeat = 60.0 / Double(RhythmTap.patterns(level: 0)[0].tempo)
        session.startRhythm(at: time)
        for (index, event) in rhythm.events.enumerated() {
            guard let offset = offsets(index) else { continue }
            let note = 48 + index
            session.noteOn(note, source: .screen, pressed: [note], at: time + (4 + event.start) * secondsPerBeat + offset)
        }
        session.updateRhythm(at: time + 20)
        return rhythm
    }

    private enum RhythmError: Error { case noRhythm }

    @Test func rhythmOnTimeOnAnyKeyScoresEveryNote() throws {
        let session = GameSession(game: .rhythmTap, level: 1)
        session.start()
        let rhythm = try tapRhythm(session) { $0 == 0 ? 0.15 : 0.02 }
        let count = rhythm.events.count
        #expect(session.rhythmMarks[0] == .late)
        #expect(session.rhythmMarks.values.filter { $0 == .onTime }.count == count - 1)
        #expect(session.score.correct == count - 1, "only notes on time score")
        #expect(session.score.wrong == 1)
        #expect(session.feedback == .correct(points: session.score.points))
        #expect(session.message == "\(count - 1) of \(count) on time")
        #expect(session.questionNumber == 1)
        #expect(!session.canStartRhythm, "the colours stay until the next rhythm")
    }

    @Test func missedRhythmStaysAndARetryEarnsNoPoints() throws {
        let session = GameSession(game: .rhythmTap, level: 0)
        session.start()
        let rhythm = try tapRhythm(session) { _ in nil }
        #expect(session.rhythmMarks.values.allSatisfy { $0 == .missed })
        #expect(session.feedback == .wrong)
        #expect(session.score.wrong == rhythm.events.count)
        #expect(session.questionNumber == 0)
        #expect(session.canStartRhythm)

        #expect(try tapRhythm(session) { _ in 0 } == rhythm)
        #expect(session.feedback == .correct(points: 0))
        #expect(session.score.points == 0)
        #expect(session.score.wrong == rhythm.events.count, "a retry counts no misses")
        #expect(session.questionNumber == 1)
    }

    @Test func rhythmMarksAHalfNoteLetGoTooEarly() throws {
        let session = GameSession(game: .rhythmTap, level: 0)
        session.start()
        let time = Date(timeIntervalSince1970: 0)
        let secondsPerBeat = 60.0 / Double(RhythmTap.patterns(level: 0)[0].tempo)
        var halfNote: ScoreEvent?
        while halfNote == nil {
            guard case .rhythm(let rhythm) = session.question else { throw RhythmError.noRhythm }
            halfNote = rhythm.events.first { $0.beats == 2 }
            if halfNote == nil { session.start() }
        }
        session.startRhythm(at: time)
        let down = time + (4 + halfNote!.start) * secondsPerBeat
        session.noteOn(60, source: .midi, pressed: [60], at: down)
        session.release(.noteOff(60), at: down + secondsPerBeat)
        #expect(session.rhythmMarks[halfNote!.start] == .missed)
    }

    @Test func extraTapsFailTheRhythm() throws {
        let session = GameSession(game: .rhythmTap, level: 0)
        session.start()
        guard case .rhythm(let rhythm) = session.question else { Issue.record("no rhythm"); return }
        let time = Date(timeIntervalSince1970: 0)
        let secondsPerBeat = 60.0 / Double(RhythmTap.patterns(level: 0)[0].tempo)
        session.startRhythm(at: time)
        // Four taps in the count-in bar match no note.
        for beat in 0..<4 { session.noteOn(60, source: .midi, pressed: [60], at: time + Double(beat) * secondsPerBeat) }
        for event in rhythm.events { session.noteOn(60, source: .midi, pressed: [60], at: time + (4 + event.start) * secondsPerBeat) }
        session.updateRhythm(at: time + 20)
        #expect(session.feedback == .wrong)
        #expect(session.message == "Too many extra taps. Try again!")
        #expect(session.score.correct == rhythm.events.count)
        #expect(session.score.wrong == 4)
    }
}
