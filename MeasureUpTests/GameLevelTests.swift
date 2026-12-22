import Foundation
import Testing
@testable import MeasureUp

/// The levels that the learning map added to the games.
struct GameLevelTests {
    @Test(arguments: PracticeGame.allCases)
    func everyLevelIsOfferedOnceAndHasAQuestion(game: PracticeGame) {
        #expect(game.levelOrder.sorted() == Array(game.levels.indices))
        #expect(Set(game.levels).count == game.levels.count)
        for level in game.levels.indices {
            #expect(GameSession.preview(game: game, level: level, key: game.defaultKey(level: level)).question != nil, "\(game) \(level)")
            #expect(!game.roundLength(level: level).isEmpty)
        }
    }

    @Test func theTestsBelowCoverEveryLevel() {
        #expect(EarTraining.modes.indices == 0..<17)
        #expect(RhythmTap.levels.indices == 0..<12)
    }

    // MARK: Chords

    @Test func newChordsAreNamedOnTheirLetters() {
        #expect(Chord(name: "C7")?.noteNames == ["C", "E", "G", "Bb"])
        #expect(Chord(name: "Bdim")?.noteNames == ["B", "D", "F"])
        #expect(Chord(name: "Caug")?.noteNames == ["C", "E", "G#"])
        #expect(Chord(name: "D9")?.noteNames == ["D", "F#", "A", "C", "E"])
        #expect(Chord(name: "Cdim7")?.noteNames == ["C", "Eb", "Gb", "A"], "a double flat gets its plain name")
        #expect(Chord(name: "Fmaj9")?.noteNames == ["F", "A", "C", "E", "G"])
    }

    @Test func aNinthNeedsItsRootLowestAndMayLeaveOutTheFifth() throws {
        let chord = try #require(Chord(name: "C9"))
        func result(_ notes: [Int]) -> ChordAnswer.Result {
            var answer = ChordAnswer(), last = ChordAnswer.Result.pending
            for count in 1...notes.count {
                last = answer.noteOn(notes[count - 1], source: .midi, pressed: Set(notes.prefix(count)), target: chord)
                if last != .pending { return last }
            }
            return last
        }
        #expect(result([48, 64, 70, 74]) == .correct)
        #expect(result([48, 55, 64, 70, 74]) == .correct)
        #expect(result([48, 64, 70]) == .pending)
        #expect(result([52, 60, 70, 74]) == .wrong, "the third is lowest")
        #expect(result([48, 65]) == .wrong, "a note that does not belong")
        #expect(chord.practiceNotes == [48, 62, 64, 70])
    }

    @Test func practiceNotesFitTheKeysOnThePhone() {
        for root in 0..<12 {
            for quality in ChordQuality.allCases where !quality.isNinth && quality != .add9 {
                #expect(Chord(root: root, quality: quality).practiceNotes.allSatisfy { (53...76).contains($0) }, "\(root) \(quality)")
            }
        }
    }

    @Test func familiesInMinorHaveAMajorFive() {
        let minor = ChordFamilies.levels[4], a = PracticeGame.chordFamilies.defaultKey(level: 4)
        #expect(a.name == "Am")
        #expect(minor.degrees.map { minor.chord(degree: $0, in: a).name } == ["Am", "Dm", "E"])
        #expect(ChordFamilies.levels.map(\.name) == ["I IV V", "I IV V vi", "I ii iii IV V vi", "I IV V7", "i iv V"])
        let seventh = ChordFamilies.levels[3]
        #expect(seventh.chord(degree: 5, in: Key(name: "F")!).name == "C7")
    }

    @Test func aNewChordIsShownFirstAndDoesNotCount() throws {
        let session = GameSession(game: .chordFamilies, level: 3)
        session.start()
        defer { session.stop() }
        #expect(session.isIntroduction)
        func play(_ chord: Chord) {
            let notes = chord.midiNotes
            for count in 1...notes.count { session.noteOn(notes[count - 1], source: .midi, pressed: Set(notes.prefix(count))) }
        }
        var shown: Set<Chord> = []
        while !session.isFinished {
            let chord = try #require(session.currentChord), before = session.score.correct
            let isNew = !shown.contains(chord)
            #expect(session.isIntroduction == isNew)
            #expect(session.hintNotes == (isNew ? Set(chord.practiceNotes) : []))
            play(chord)
            #expect(session.score.correct == before + (isNew ? 0 : 1))
            shown.insert(chord)
        }
        #expect(session.score.correct == 10)
    }

    @Test func nothingIsShownToALearnerWhoKnowsTheLevel() {
        let session = GameSession(game: .keyFinder, level: 0)
        session.introducesNew = false
        session.start()
        #expect(!session.isIntroduction && session.hintNotes.isEmpty)
    }

    // MARK: Progressions

    @Test func progressionsThatLeaveTheKey() {
        let c = Key(name: "C")!
        #expect(Progression.toANewKey.chords(in: c).map(\.name) == ["C", "F", "G7", "C", "Am", "D7", "G", "G7"])
        #expect(Progression.toANewKey.numeral(atBar: 5, in: c) == "V7 in G")
        #expect(Progression.toANewKey.numeral(atBar: 7, in: c) == "V7")
        #expect(Progression.borrowed.chords(in: c).map(\.name) == ["C", "E7", "Am", "C7", "F", "Fm", "C", "G7"])
        #expect(Progression.borrowed.chords(in: Key(name: "Eb")!).map(\.name).contains("Abm"))
        for progression in Progression.all { #expect(progression.bars.isMultiple(of: progression.steps.count)) }
    }

    @Test func theFirstTimeThroughANewProgressionOnlyShowsIt() {
        let session = GameSession(game: .progression, level: 4)
        session.start()
        session.stop()
        for _ in 0..<Progression.beatsPerBar * 9 { session.advanceBeat() }
        #expect(session.score.wrong == 0, "eight bars missed while the keys were lit")
        #expect(!session.isIntroduction)
        for _ in 0..<Progression.beatsPerBar { session.advanceBeat() }
        #expect(session.score.wrong == 1)
        while !session.isFinished { session.advanceBeat() }
        #expect(session.score.wrong == 16)
    }

    // MARK: Notes

    @Test func landmarksAreTheFiveNotesToKnowByHeart() {
        #expect(Set(Staff.landmarks.map(\.midi)) == [48, 53, 60, 67, 72])
        #expect(Set(Staff.landmarks.map(\.midi).map(Staff.landmarkHint)).count == 5)
        #expect(Staff.landmarks.allSatisfy { Staff.keyboardRange(mode: 6, clef: $0.clef).contains($0.midi) })
        // The hints name the place on the staff: space 2 of the bass is step 3, the G line step 2, the third space step 5.
        #expect(Staff.step(of: 48, clef: .bass) == 3 && Staff.step(of: 53, clef: .bass) == 6)
        #expect(Staff.step(of: 67, clef: .treble) == 2 && Staff.step(of: 72, clef: .treble) == 5)
    }

    // MARK: Ear

    @Test(arguments: 0...16)
    func everyEarQuestionCanBeAnswered(mode: Int) {
        for _ in 0..<60 {
            let question = EarTraining.question(mode: mode)
            #expect(question.sound.joined().allSatisfy { (36...88).contains($0) }, "\(question)")
            if question.melody.isEmpty {
                #expect(question.choices.contains(question.answer) && Set(question.choices).count == question.choices.count)
            } else {
                #expect(question.choices.isEmpty)
                #expect(question.sound.map { $0.min()! } == question.melody, "the melody is the lowest part")
            }
        }
    }

    @Test func melodiesHaveTheirLengthAndSing() {
        for (length, highest, leap) in [(4, 4, 2), (5, 7, 3), (8, 7, 3)] {
            for _ in 0..<100 {
                let melody = EarTraining.melody(length: length, highest: highest, leap: leap)
                #expect(melody.count == length)
                #expect(melody.allSatisfy { Key(tonic: 0, mode: .major).scale.contains(Note.pitchClass($0)) })
                #expect(zip(melody, melody.dropFirst()).allSatisfy { $0 != $1 && abs($0 - $1) <= 6 })
                #expect([0, 4, 7].contains(Note.pitchClass(melody.last!)), "ends on the home chord")
            }
        }
    }

    @Test func intervalsMatchTheirNames() {
        for mode in [7, 9, 10] {
            for _ in 0..<60 {
                let question = EarTraining.question(mode: mode)
                let size = abs(question.sound[0][0] - question.sound[1][0])
                #expect(EarTraining.Distance(rawValue: question.answer)?.semitones.contains(size) == true)
            }
        }
    }

    @Test func aFinishedCadenceEndsAtHome() {
        for _ in 0..<60 {
            let question = EarTraining.question(mode: 11)
            let first = question.sound.first!, last = question.sound.last!
            #expect((first == last) == (question.answer == "Finished"))
        }
    }

    @Test func aNewKeyEndsOnAnotherHome() {
        for _ in 0..<60 {
            let question = EarTraining.question(mode: 13)
            #expect((question.sound.first == question.sound.last) == (question.answer == "Same key"))
        }
    }

    @Test func aWrongChoiceSaysWhatToListenFor() throws {
        let session = GameSession(game: .earTraining, level: 9)
        session.start()
        defer { session.stop() }
        guard case .ear(let ear) = session.question else { Issue.record("no question"); return }
        let wrong = ear.choices.filter { $0 != ear.answer }
        session.choose(wrong[0])
        #expect(session.message == ear.hint, "a way to find it, not the answer")
        session.choose(wrong[1])
        #expect(session.message == "It is \(ear.answer)")
        #expect(session.mistakes.sentence?.hasPrefix("You missed the ") == true)
    }

    // MARK: Rhythm

    @Test func newRhythmsHaveWhatTheirLevelIsAbout() {
        func values(_ level: Int) -> [[RhythmTap.Value]] { (0..<50).map { _ in RhythmTap.values(for: RhythmTap.patterns(level: level).randomElement()!) } }
        #expect(values(5).allSatisfy { $0.contains(where: \.isTied) && $0.contains(where: \.isRest) })
        #expect(values(6).allSatisfy { $0.first?.isRest == true && $0.filter(\.isRest).count == 1 })
        #expect(values(7).allSatisfy { $0.contains(.note(0.25)) })
        #expect(values(8).allSatisfy { $0.contains(.note(0.75)) })
        #expect(values(9).allSatisfy { $0.contains(.note(1.0 / 3)) })
        #expect(Set((0..<60).map { _ in RhythmTap.rhythm(level: 10).timeSignature }) == [[6, 8], [9, 8]])
        #expect(Set((0..<60).map { _ in RhythmTap.rhythm(level: 11).timeSignature }) == [[5, 4], [7, 8]])
    }

    @Test(arguments: 0...11)
    func everyRhythmCanBeTappedInTime(level: Int) throws {
        for _ in 0..<10 {
            let session = GameSession(game: .rhythmTap, level: level)
            session.start()
            guard case .rhythm(let rhythm) = session.question else { Issue.record("no rhythm"); return }
            let start = Date(timeIntervalSince1970: 0), spb = 60 / Double(rhythm.tempo)
            session.startRhythm(at: start)
            let taps = rhythm.events.filter { !$0.isTied }
            for event in taps { session.noteOn(60, source: .midi, pressed: [60], at: start + (rhythm.beatsPerBar + event.start) * spb) }
            session.updateRhythm(at: start + 60)
            #expect(session.score.correct == taps.count && session.score.wrong == 0, "\(rhythm.events)")
        }
    }

    @Test func theCountInCountsTheClicks() {
        let session = GameSession(game: .rhythmTap, level: 10)
        session.start()
        guard case .rhythm(let rhythm) = session.question else { Issue.record("no rhythm"); return }
        session.startRhythm(at: .now)
        #expect(session.countIn == (rhythm.timeSignature == [6, 8] ? 2 : 3), "dotted quarters")
    }
}
