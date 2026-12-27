import Foundation
import Testing
@testable import MeasureUp

/// The games made for the learning map: sight reading, key finder, steady beat, play by ear, lead sheets, two hands, transpose, improvise.
@MainActor
struct NewGameTests {
    // MARK: A round

    /// Plays a whole round without a mistake, as a digital piano would send it. Every game and level that is not about
    /// touch or a running clock must then report a full, perfect round.
    @Test(arguments: PracticeGame.allCases)
    func aRoundWithoutMistakesPasses(game: PracticeGame) throws {
        guard ![.touch, .progression].contains(game), game.roundSeconds == nil else { return }
        for level in game.levels.indices {
            let session = GameSession(game: game, level: level)
            session.start()
            defer { session.stop() }
            var steps = 0
            while !session.isFinished, steps < 400 {
                steps += 1
                try answer(session)
            }
            #expect(session.isFinished, "\(game) \(level)")
            #expect(session.score.wrong == 0, "\(game) \(level): \(session.mistakes.sentence ?? "")")
            #expect(session.score.correct >= PathTuning.minimumAnswers, "\(game) \(level)")
        }
    }

    private func answer(_ session: GameSession) throws {
        let later = Date.now + 60
        switch try #require(session.question) {
        case .chord(let chord, _):
            let notes = chord.quality.isNinth ? chord.practiceNotes.sorted() : chord.midiNotes
            for count in 1...notes.count { session.noteOn(notes[count - 1], source: .midi, pressed: Set(notes.prefix(count))) }
        case .staff(let staff): for note in staff.notes { session.noteOn(note, source: .midi, pressed: [note]) }
        case .ear(let ear):
            if ear.melody.isEmpty { session.choose(ear.answer) } else { for note in ear.melody { session.noteOn(note, source: .midi, pressed: [note], at: later) } }
        case .findKey(let key): session.noteOn(60 + key, source: .midi, pressed: [])
        case .tune(let tune): for note in tune.notes.dropFirst(tune.heard) { session.noteOn(note, source: .midi, pressed: [], at: later) }
        case .transpose(let question): for note in question.notes { session.noteOn(note, source: .midi, pressed: []) }
        case .rhythm, .run: play(session)
        case .improvise(let band):
            session.startBand(at: later)
            let spb = 60 / Double(band.tempo)
            for bar in 1...band.chords.count {
                session.updateBand(at: later + (Double(bar - 1) * 4 + 0.01) * spb)
                #expect(session.bar == bar && session.isLearnersTurn == !session.hintNotes.isEmpty)
                guard session.isLearnersTurn else { continue }
                for beat in 0..<4 {
                    let note = try #require(session.hintNotes.randomElement())
                    session.noteOn(note, source: .midi, pressed: [], at: later + Double((bar - 1) * 4 + beat) * spb)
                }
            }
            session.updateBand(at: later + 1000)
        case .touch, .progression: Issue.record("not played here")
        }
    }

    /// Plays the current run as written, each moment `offset` seconds off, and goes on.
    private func play(_ session: GameSession, offset: (Int) -> TimeInterval = { _ in 0 }, skipping: Set<Int> = [], goesOn: Bool = true) {
        guard let run = session.currentRun else { return }
        let start = Date(timeIntervalSince1970: 0), spb = 60 / Double(run.score.tempo)
        session.startRhythm(at: start)
        let beatsPerBar = run.score.beatsPerBar(ofBar: 1)
        let moments = ScoreMoment.moments(in: run.score, bars: run.bars, hands: run.hands)
        for (index, moment) in moments.enumerated() where !skipping.contains(index) {
            for note in moment.notes.sorted() { session.noteOn(note, source: .midi, pressed: [note], at: start + (beatsPerBar + moment.start) * spb + offset(index)) }
        }
        session.updateRhythm(at: start + 3600)
        if goesOn { session.goOnAfterRun() }
    }

    // MARK: Sight Reading

    @Test(arguments: 0...4)
    func everyNewPieceIsWellMade(level: Int) {
        var seen: Set<[Int]> = []
        for _ in 0..<150 {
            var random = SystemRandomNumberGenerator()
            let score = SightReading.piece(level: level, using: &random), key = Key(name: score.key)!
            let beatsPerBar = score.beatsPerBar(ofBar: 1), tune = score.events.filter { $0.midi.count == 1 && ($0.hand == .right || level == 0) }
            seen.insert(tune.map { $0.midi[0] })
            for hand in Set(score.events.map(\.hand)) {
                // Each hand fills every bar, without gaps, overlaps or a note over a bar line.
                var beat = 0.0
                for event in score.events.filter({ $0.hand == hand }) {
                    #expect(event.start == beat)
                    #expect(score.bar(atBeat: event.start) == score.bar(atBeat: event.start + event.beats - 0.01))
                    beat = event.start + event.beats
                }
                #expect(beat == Double(score.barCount) * beatsPerBar)
            }
            #expect(tune.last.map { Note.pitchClass($0.midi[0]) } == key.tonic, "ends at home")
            // In minor the raised seventh is the only note outside the key.
            let allowed = Set(key.scale).union(key.mode == .minor ? [Note.pitchClass(key.tonic + 11)] : [])
            #expect(score.events.flatMap(\.midi).allSatisfy { allowed.contains(Note.pitchClass($0)) })
            let low = score.events.filter { $0.hand == .left }.flatMap(\.midi), high = score.events.filter { $0.hand == .right }.flatMap(\.midi)
            #expect(low.allSatisfy { (level == 0 ? 43...60 : 41...59).contains($0) }, "\(score.key) \(low.min() ?? 0) \(low.max() ?? 0)")
            #expect(high.allSatisfy { (55...84).contains($0) }, "\(score.key) \(high.min() ?? 0) \(high.max() ?? 0)")
            for bar in 1...score.barCount where !low.isEmpty && !high.isEmpty {
                let notes = score.events.filter { score.bar(atBeat: $0.start) == bar }
                #expect(notes.filter { $0.hand == .left }.flatMap(\.midi).max()! < notes.filter { $0.hand == .right }.flatMap(\.midi).min()!, "the hands do not meet")
            }
            #expect(zip(tune, tune.dropFirst()).allSatisfy { abs($0.midi[0] - $1.midi[0]) <= 12 })
            #expect(score.barCount == [4, 8, 8, 16, 32][level] || (level == 2 && score.barCount == 4) || (level == 3 && score.barCount == 8))
        }
        #expect(seen.count > 120, "every piece is new, so it cannot be learned by heart")
    }

    @Test func theFirstPiecesStayInOnePosition() {
        for _ in 0..<100 {
            var random = SystemRandomNumberGenerator()
            let notes = SightReading.piece(level: 0, using: &random).events.flatMap(\.midi)
            #expect(notes.max()! - notes.min()! <= 7)
        }
    }

    @Test func lookFirstNamesTheKeyAndTheFirstNotes() {
        for level in 0...4 {
            let score = SightReading.run(level: level).score, looks = SightReading.lookAt(score)
            #expect(looks.count == 4)
            #expect(looks[0].text.contains("sharp") || looks[0].text.contains("flat"))
            #expect(looks[2].text.contains("hand"))
            #expect(level != 1 || looks[3].text == "The hand moves in bar 5.")
        }
    }

    @Test func aPieceIsReadOnceAndNearlyInTimeIsRight() {
        let session = GameSession(game: .sightReading, level: 2)
        session.start()
        defer { session.stop() }
        #expect(session.lookLeft == SightReading.lookSeconds(level: 2))
        let first = session.currentRun
        play(session, offset: { $0.isMultiple(of: 2) ? 0.17 : -0.17 }, skipping: [0], goesOn: false)
        #expect(session.score.wrong == 1 && session.score.correct > 5, "only the note not played")
        #expect(!session.canStartRhythm, "it was read, so it does not come back")
        session.goOnAfterRun()
        #expect(session.currentRun != first)
    }

    @Test func aPieceNobodyPlayedWaits() {
        let session = GameSession(game: .sightReading, level: 0)
        session.start()
        defer { session.stop() }
        let piece = session.currentRun
        play(session, skipping: Set(0..<100), goesOn: false)
        #expect(session.score == GameScore() && session.currentRun == piece && session.canStartRhythm)
    }

    @Test func aWrongKeyInAPieceIsNotRight() {
        let session = GameSession(game: .sightReading, level: 0)
        session.start()
        defer { session.stop() }
        guard let run = session.currentRun else { Issue.record("no piece"); return }
        let start = Date(timeIntervalSince1970: 0)
        session.startRhythm(at: start)
        let due = start + 4 * 60 / Double(run.score.tempo)
        session.noteOn(run.score.events[0].midi[0] + 1, source: .midi, pressed: [], at: due)
        session.noteOn(run.score.events[0].midi[0], source: .midi, pressed: [], at: due + 0.1)
        session.updateRhythm(at: start + 3600)
        #expect(session.score.correct == 0)
    }

    // MARK: Key Finder

    @Test func theKeyFinderSaysWhereTheKeyLies() {
        let session = GameSession(game: .keyFinder, level: 0)
        session.introducesNew = false
        session.start()
        guard case .findKey(let key) = session.question else { Issue.record("no key"); return }
        session.noteOn(61 + key, source: .midi, pressed: [])
        #expect(session.message == KeyFinder.hint(for: key) && session.hintNotes.isEmpty)
        session.noteOn(61 + key, source: .midi, pressed: [])
        #expect(session.hintNotes.contains(60 + key))
        session.noteOn(36 + key, source: .midi, pressed: [])
        #expect(session.questionNumber == 1 && session.score.correct == 0, "found, in any octave, but not right first time")
        #expect(Set(KeyFinder.letters.map(KeyFinder.hint)).count == 7)
    }

    // MARK: Steady Beat

    @Test func theClickGoesSilentAndTheVerdictSaysHowItWent() {
        for index in Pulse.runs.indices {
            let run = Pulse.run(index)
            #expect(!run.silentBars.isEmpty && !run.silentBars.contains(1) && !run.silentBars.contains(run.score.barCount), "the click comes back to check")
        }
        #expect(Pulse.verdict(offsets: [0.02, -0.03]).hasPrefix("Steady"))
        #expect(Pulse.verdict(offsets: [-0.1, -0.12]).contains("faster"))
        #expect(Pulse.verdict(offsets: [0.1, 0.12]).contains("slower"))
        #expect(Pulse.verdict(offsets: []).hasPrefix("Keep playing"))
    }

    @Test func rushingInTheSilenceIsNoticed() {
        let session = GameSession(game: .pulse, level: 0)
        session.start()
        defer { session.stop() }
        // Bars 3 and 4 are silent: 8 beats in, each a little earlier.
        play(session, offset: { (8..<16).contains($0) ? -0.015 * Double($0 - 7) : 0 }, goesOn: false)
        #expect(abs((session.beatOffsets[15] ?? 0) + 0.12) < 0.001 && session.beatOffsets.count == 24)
        #expect(session.message == "In the silence you got faster")
        #expect(session.score.wrong == 0, "still near the beat")
    }

    @Test func theDriftIsSaidWhileTheClickIsSilent() throws {
        let session = GameSession(game: .pulse, level: 0)
        session.start()
        defer { session.stop() }
        let run = try #require(session.currentRun), start = Date(timeIntervalSince1970: 0), spb = 60 / Double(run.score.tempo)
        session.startRhythm(at: start)
        for beat in 0..<11 {
            session.noteOn(60, source: .midi, pressed: [], at: start + Double(4 + beat) * spb + (beat < 8 ? 0 : 0.08))
            session.updateRhythm(at: start + Double(4 + beat) * spb + 0.1)
            #expect(session.drift == (beat < 10 ? nil : "You are getting slower"), "\(beat)")
        }
    }

    // MARK: Play by Ear

    @Test func everyTuneIsKnownInCAndLeavesNotesToFind() {
        #expect(Set(Tune.all.map(\.title)).count == Tune.all.count)
        for tune in Tune.all {
            #expect(tune.heard >= 3 && tune.notes.count - tune.heard >= 4, "\(tune.title)")
            #expect(tune.notes.allSatisfy { (57...84).contains($0) }, "\(tune.title)")
        }
    }

    @Test func eachNoteByEarCountsAndSaysWhichWay() {
        let session = GameSession(game: .playByEar, level: 0)
        session.start()
        defer { session.stop() }
        guard case .tune(let tune) = session.question else { Issue.record("no tune"); return }
        let later = Date.now + 60, next = tune.notes[tune.heard]
        session.noteOn(next, source: .midi, pressed: [])
        #expect(session.tunePosition == tune.heard, "the app still plays")
        // An octave lower than written is as good.
        session.noteOn(next - 12, source: .midi, pressed: [], at: later)
        #expect(session.score.correct == 1)
        let second = tune.notes[tune.heard + 1] - 12
        session.noteOn(second + 1, source: .midi, pressed: [], at: later)
        #expect(session.message == "Lower" && session.hintNotes.isEmpty)
        session.noteOn(second - 1, source: .midi, pressed: [], at: later)
        #expect(session.message == "Higher" && session.hintNotes == [second])
        session.noteOn(second, source: .midi, pressed: [], at: later)
        #expect(session.score.correct == 1 && session.score.wrong == 1 && session.tunePosition == tune.heard + 2)
    }

    // MARK: Transpose

    @Test func transposedPhrasesKeepTheirNumbers() {
        var keys: [Int] = []
        for index in 0..<10 {
            for _ in 0..<30 {
                let question = Transpose.question(index)
                keys.append(question.key.tonic)
                #expect(question.numbers == question.notes.map { question.key.scale.firstIndex(of: Note.pitchClass($0))! + 1 })
                let inC = question.score.events.map { $0.midi[0] }
                #expect(Set(zip(question.notes, inC).map { $0 - $1 }).count == 1)
                #expect(question.key.tonic != 0)
            }
        }
        #expect(Set(keys.prefix(30)) == [7, 5], "the easy keys first")
        #expect(Set(keys) == Set(Transpose.keys))
    }

    @Test func aWrongTransposedNoteNamesItsNumber() {
        let session = GameSession(game: .transpose, level: 0)
        session.start()
        guard case .transpose(let question) = session.question else { Issue.record("no phrase"); return }
        session.noteOn(question.notes[0] + 1, source: .midi, pressed: [])
        #expect(session.message == "Count up from \(question.key.name): you need number \(question.numbers[0])")
        session.noteOn(question.notes[0] + 1, source: .midi, pressed: [])
        #expect(session.hintNotes == [question.notes[0]])
    }

    // MARK: Two Hands

    @Test func twoRhythmsMeetOnlyOnTheFirstBeat() {
        for level in TwoHandRhythm.levels.indices {
            for index in 0..<TwoHandRhythm.runCount(level: level) {
                let run = TwoHandRhythm.run(level: level, index), moments = ScoreMoment.moments(in: run.score, bars: 1...1, hands: run.hands)
                let together = moments.filter { $0.events.count == 2 }
                #expect(run.hands == .both ? together.map(\.start) == [0] : together.isEmpty)
                guard run.hands == .both else { continue }
                let isSwapped = run.score.events.filter { $0.hand == .left }.count > run.score.events.filter { $0.hand == .right }.count
                let said = TwoHandRhythm.saying(level: level, isSwapped: isSwapped).components(separatedBy: ", ")
                #expect(said == moments.map { $0.events.count == 2 ? "both" : $0.events[0].hand == .left ? "left" : "right" })
            }
        }
    }

    @Test func eachHandMayUseAnyKeyOnItsSide() {
        let session = GameSession(game: .twoHandRhythm, level: 0)
        session.start()
        defer { session.stop() }
        while session.currentRun?.hands != .both { play(session) }
        guard let run = session.currentRun else { return }
        let before = session.score.correct, start = Date(timeIntervalSince1970: 0), spb = 60 / Double(run.score.tempo)
        session.startRhythm(at: start)
        for event in run.score.events { session.noteOn(event.hand == .left ? 40 : 72, source: .midi, pressed: [], at: start + (3 + event.start) * spb) }
        session.updateRhythm(at: start + 3600)
        #expect(session.score.wrong == 0 && session.score.correct == before + ScoreMoment.moments(in: run.score, bars: run.bars, hands: .both).count)
    }

    // MARK: Lead Sheets

    @Test func leadSheetsFillTheirBarsAndTheChordsFitTheTune() {
        for song in LeadSheet.easy + LeadSheet.whole {
            let score = song.score, tune = score.events.filter { $0.hand == .right }, left = score.events.filter { $0.hand == .left }
            let length = Double(score.barCount) * score.beatsPerBar(ofBar: 1)
            #expect(tune.last!.end == length && left.last!.end == length, "\(song.title)")
            #expect(zip(left, left.dropFirst()).allSatisfy { $0.end == $1.start && $0.start < $1.start })
            #expect(left.flatMap(\.midi).allSatisfy { (47..<60).contains($0) })
            for event in tune { #expect(score.bar(atBeat: event.start) == score.bar(atBeat: event.end - 0.01), "\(song.title) \(event.start)") }
            // At least half of the notes on a chord change belong to the chord.
            let changes = left.map { chord in (chord, tune.last { $0.start <= chord.start }!) }
            let fitting = changes.filter { chord, note in chord.midi.map(Note.pitchClass).contains(Note.pitchClass(note.midi[0])) }.count
            #expect(Double(fitting) >= Double(changes.count) * 0.75, "\(song.title): \(fitting) of \(changes.count)")
        }
        #expect(LeadSheet.easy.allSatisfy { $0.chords.count == $0.score.barCount })
    }

    @Test func aChordCountsInAnyInversionAndALittleRolled() {
        let c = Chord(name: "C")!, event = ScoreEvent(start: 0, beats: 4, midi: LeadSheet.closeNotes(of: c), hand: .left, finger: nil)
        let due = Date(timeIntervalSince1970: 100)
        func result(_ notes: [(Int, Double)]) -> [ChordHand.Result] {
            var hand = ChordHand()
            return notes.map { hand.noteOn($0.0, at: due + $0.1, chords: [(event, due)]) }
        }
        #expect(result([(40, 0), (43, 0.05), (48, 0.1)]).last == .complete(event: event, at: due))
        #expect(result([(48, 0), (52, 0), (55, 0), (36, 0.1)]).last == .pending, "a doubled root")
        #expect(result([(48, 0), (53, 0)]).last == .wrong)
        #expect(result([(48, -0.3), (52, 0.05), (55, 0.1)]).last == .pending, "too far apart")
        #expect(result([(48, 1)]) == [.wrong])
    }

    @Test func theChordsOfALeadSheetAreShownFirstAndDoNotCount() {
        let session = GameSession(game: .leadSheet, level: 0)
        session.start()
        defer { session.stop() }
        #expect(session.isIntroduction && !session.hintNotes.isEmpty)
        play(session)
        #expect(session.score == GameScore() && !session.isIntroduction && session.hintNotes.isEmpty)
        play(session, goesOn: false)
        #expect(session.score.correct > 10)
    }

    @Test func theLitChordFollowsTheMusic() throws {
        let session = GameSession(game: .leadSheet, level: 1)
        session.start()
        defer { session.stop() }
        let run = try #require(session.currentRun), start = Date(timeIntervalSince1970: 0), spb = 60 / Double(run.score.tempo)
        session.startRhythm(at: start)
        for chord in run.score.events.filter({ $0.hand == .left }) {
            session.updateRhythm(at: start + (4 + chord.start + 0.5) * spb)
            #expect(session.hintNotes == Set(chord.midi))
            #expect(session.leadSheetChord.map { $0.pitchClasses } == Set(chord.midi.map(Note.pitchClass)))
        }
    }

    @Test func aWrongKeyShowsInThePiece() throws {
        let session = GameSession(game: .sightReading, level: 0)
        session.start()
        defer { session.stop() }
        let run = try #require(session.currentRun), note = run.score.events[0].midi[0], start = Date(timeIntervalSince1970: 0)
        let due = start + 4 * 60 / Double(run.score.tempo)
        session.startRhythm(at: start)
        session.noteOn(note, source: .midi, pressed: [], at: due)
        #expect(session.rhythmMarks[0] == .onTime)
        session.noteOn(note + 1, source: .midi, pressed: [], at: due + 0.1)
        #expect(session.rhythmMarks[0] == .late)
    }

    @Test func aRoundOfLeadSheetsStartsWithTheChordsAlone() {
        for level in LeadSheet.levels.indices {
            let runs = LeadSheet.runs(level: level)
            #expect(runs.count == 2 * LeadSheet.songs(level: level))
            #expect(runs.enumerated().allSatisfy { $1.hands == ($0.isMultiple(of: 2) ? .left : .both) && $1.appPlaysOtherHand == $0.isMultiple(of: 2) })
        }
    }

    // MARK: Improvise

    @Test func onlyNotesAndTimeAreJudged() {
        let blues = Improvisation.make(level: 0), pop = Improvisation.make(level: 1)
        #expect(blues.chords.count == 12 && pop.chords.count == 16)
        #expect(blues.slip(note: 75, beat: 8) == nil && blues.slip(note: 76, beat: 8) == .note)
        #expect(blues.slip(note: 72, beat: 8.25) == .time)
        // Bar 3 is Am: D rubs on beat 1, but passes on beat 2.
        #expect(pop.slip(note: 74, beat: 8) == .strongBeat && pop.slip(note: 74, beat: 9) == nil && pop.slip(note: 76, beat: 8) == nil)
        for band in [blues, pop] {
            for bar in 1...band.chords.count { #expect(band.lit(atBar: bar).isSubset(of: band.fitting()), "lit keys always fit") }
        }
    }

    @Test func theBandLeavesTheLearnersBarsFree() {
        for level in Improvisation.levels.indices {
            let band = Improvisation.make(level: level), backing = band.backing()
            #expect(backing.barCount == band.chords.count)
            let ideas = backing.events.filter { $0.hand == .right }
            #expect(ideas.allSatisfy { !Improvisation.isLearnersTurn(bar: backing.bar(atBeat: $0.start)) })
            #expect(ideas.flatMap(\.midi).allSatisfy { band.fitting().contains(Note.pitchClass($0)) })
            #expect(backing.events.filter { $0.hand == .left }.flatMap(\.midi).allSatisfy { $0 < 60 })
        }
    }

    @Test func notesInTheBandsBarsDoNotCount() {
        let session = GameSession(game: .improvise, level: 0)
        session.start()
        defer { session.stop() }
        let start = Date(timeIntervalSince1970: 0), spb = 60 / 96.0
        session.startBand(at: start)
        session.noteOn(61, source: .midi, pressed: [], at: start + spb)
        #expect(session.score == GameScore())
        session.noteOn(61, source: .midi, pressed: [], at: start + 8 * spb)
        #expect(session.score.wrong == 1 && session.mistakes.sentence?.contains("the notes that fit") == true)
        #expect(session.bandMarks == [3: [false]])
        session.updateBand(at: start + 1000)
        #expect(session.isFinished)
    }

    // MARK: Touch

    private func played(_ notes: [(note: Int, velocity: Int, on: Double, off: Double)]) -> [Touch.Played] {
        let start = Date(timeIntervalSince1970: 0)
        return notes.map { Touch.Played(note: $0.note, velocity: $0.velocity, on: start + $0.on, off: start + $0.off) }
    }

    @Test func twoPhrasesJoinBreatheAndEndSofter() {
        let good = [(60, 70, 0.0, 0.52), (62, 74, 0.5, 1.02), (64, 60, 1.0, 1.4), (65, 70, 1.6, 2.12), (64, 72, 2.1, 2.62), (62, 58, 2.6, 3.0)]
        #expect(Touch.phraseSlip(played(good), firstPhrase: 3) == nil)
        var notes = good
        notes[0].3 = 0.4
        #expect(Touch.phraseSlip(played(notes), firstPhrase: 3) == .join)
        notes = good
        notes[2].3 = 1.65
        #expect(Touch.phraseSlip(played(notes), firstPhrase: 3) == .breath)
        notes = good
        notes[5].1 = 75
        #expect(Touch.phraseSlip(played(notes), firstPhrase: 3) == .ending)
    }

    @Test func aShapedPhraseGrowsToItsTop() {
        func shaped(_ velocities: [Int]) -> Bool { Touch.isShaped(played(zip([60, 64, 67, 64, 60], velocities).map { ($0, $1, 0, 1) })) }
        #expect(shaped([50, 60, 72, 62, 48]) && shaped([50, 48, 72, 74, 48]))
        #expect(!shaped([60, 62, 64, 62, 60]), "flat")
        #expect(!shaped([72, 60, 72, 60, 50]) && !shaped([50, 60, 72, 80, 60]))
    }

    @Test func theAskedVoiceIsTheLoudest() {
        let chord = played([(60, 50, 0, 1), (64, 70, 0, 1), (67, 60, 0, 1)])
        #expect(Touch.bringsOut(voice: 1, of: chord) && !Touch.bringsOut(voice: 2, of: chord) && !Touch.bringsOut(voice: 0, of: chord))
    }

    @Test func thePictureShowsHowLoudEachNoteHasToBe() {
        let picture = Touch.Picture(played([(60, 50, 0, 1), (64, 55, 0, 1), (67, 70, 0, 1)]), sings: 2, margin: 10)
        #expect(picture.bars.map(\.name) == ["C", "E", "G"] && picture.line == 65)
    }

    @Test func everyGameIsInOneGroup() {
        let games = PracticeGame.Group.allCases.flatMap(\.games)
        #expect(games.count == PracticeGame.allCases.count && Set(games) == Set(PracticeGame.allCases))
    }

    @Test func halfPedalNeedsAPedalWithPositions() {
        func results(_ positions: [Int]) -> [Touch.HalfPedal.Result] {
            var pedal = Touch.HalfPedal()
            return positions.map { pedal.move(to: $0) }
        }
        #expect(results([127, 90, 60, 90, 120]).last == .half)
        #expect(results([127, 60, 5, 60, 127]).last == .tooFar)
        #expect(results([127, 0, 127]).last == .tooFar)
        #expect(results([127, 100, 127]).allSatisfy { $0 == .pending }, "it hardly moved")
        #expect(results([60, 30, 60]).allSatisfy { $0 == .pending }, "it has to be down first")
    }

    @Test func thePedalKeepsAChordThatIsLetGo() {
        let session = GameSession(game: .touch, level: 6), start = Date(timeIntervalSince1970: 0)
        session.start()
        func playChord(pedalAt pedal: Double?) {
            guard case .touch(let touch) = session.question else { return }
            let notes = touch.chords[0].midiNotes
            for count in 1...notes.count { session.noteOn(notes[count - 1], source: .midi, pressed: Set(notes.prefix(count)), at: start) }
            if let pedal, pedal < 1 { session.release(.pedal(down: true), at: start + pedal) }
            for note in notes { session.release(.noteOff(note), at: start + 1) }
            session.release(.pedal(down: false), at: start + 2)
        }
        playChord(pedalAt: 0.5)
        #expect(session.score.correct == 1)
        playChord(pedalAt: nil)
        #expect(session.score.wrong == 1 && session.message == "Press the pedal while you still hold the keys")
    }
}
