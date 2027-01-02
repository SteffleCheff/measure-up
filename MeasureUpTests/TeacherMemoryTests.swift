import Foundation
import Testing
@testable import MeasureUp

/// The test of the first step of "It knows you": three days with a wide left hand, and the 8-week rule.
struct TeacherMemoryTests {
    private let gymnopedie = SongLibrary.loadBundled().songs.first { $0.id == "gymnopedie-1" }!
    /// Another song with the same wide left hand.
    private var other: Score {
        var score = gymnopedie
        score.id = "other"
        return score
    }

    private func day(_ day: Int, _ second: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: day, hour: 12, second: second))!
    }

    private var third: Score {
        var score = gymnopedie
        score.id = "third"
        return score
    }

    /// Plays from the bar of the phrase start at `beat`. To break: two wrong keys where it begins, then stop.
    private func play(_ score: Score, at beat: Double, breaking: [Int] = [], source: NoteInput.Source = .midi,
                      on date: Date, into memory: inout TeacherMemory) {
        let bar = score.bar(atBeat: beat)
        let bars = bar...bar + 3
        var take = Take(scoreID: score.id, date: date, bars: bars, hands: .both, tempo: nil, isExercise: false)
        var time = 0
        for moment in ScoreMoment.moments(in: score, bars: bars, hands: .both) {
            if moment.start == beat, !breaking.isEmpty { break }
            for note in moment.notes.sorted() { take.presses.append(.init(note: note, time: time, source: source)) }
            time += 600
        }
        for note in breaking {
            take.presses.append(.init(note: note, time: time, source: source))
            time += 600
        }
        memory.add(PassageTeacher.attempts(in: take, score: score), at: date, in: score, hands: .both)
    }

    /// Gymnopédie bar 5 begins on beat 2, bar 22 on beat 1. Both have a left note far below.
    private func breakBar5(_ date: Date, _ memory: inout TeacherMemory) {
        play(gymnopedie, at: 13, breaking: [61, 63], on: date, into: &memory)
    }

    private func breakBar22(_ date: Date, _ memory: inout TeacherMemory) {
        play(gymnopedie, at: 63, breaking: [35, 36], on: date, into: &memory)
    }

    @Test func threeDaysAtThePiano() throws {
        var memory = TeacherMemory()
        // Day 1: twice at one place says nothing about a kind.
        breakBar5(day(1), &memory)
        breakBar5(day(1, 1), &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(1, 2)) == nil)

        breakBar22(day(1, 3), &memory)
        let tricky = try #require(memory.conclusion(of: .wideLeft, at: day(1, 4)))
        #expect(tricky.kind == .mayBeTricky)
        #expect(Set(tricky.reason.map(\.bar)) == [5, 22])

        // The other song warns before the first note, once.
        #expect(memory.warningBar(for: other, bars: 5...39, hands: .both, at: day(1, 5)) == 5)
        #expect(memory.warningBar(for: gymnopedie, bars: 1...39, hands: .both, at: day(1, 5)) == nil)
        #expect(memory.warningBar(for: other, bars: 5...39, hands: .right, at: day(1, 5)) == nil)
        memory.warned(other.id, at: day(1, 6))
        #expect(memory.warningBar(for: other, bars: 5...39, hands: .both, at: day(1, 7)) == nil)

        // Day 2: one clean first try in the other song stops the warnings in all songs.
        #expect(memory.warningBar(for: third, bars: 1...39, hands: .both, at: day(2)) != nil)
        play(other, at: 13, on: day(2), into: &memory)
        #expect(memory.warningBar(for: third, bars: 1...39, hands: .both, at: day(2, 1)) == nil)
        #expect(memory.conclusion(of: .wideLeft, at: day(2, 1))?.kind == .mayBeTricky)

        // Day 3: clean on a second later day ends it.
        play(other, at: 13, on: day(3), into: &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(3, 1)) == nil)

        breakBar5(day(3, 2), &memory)
        breakBar22(day(3, 3), &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(3, 4))?.kind == .mayBeTricky)
        #expect(memory.warningBar(for: third, bars: 1...39, hands: .both, at: day(3, 4)) != nil)

        memory.dismiss(.wideLeft, at: day(3, 5))
        breakBar5(day(3, 6), &memory)
        breakBar22(day(3, 7), &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(3, 8)) == nil)
        #expect(memory.warningBar(for: third, bars: 1...39, hands: .both, at: day(3, 8)) == nil)

        // Tries from later days bring it back.
        breakBar5(day(4), &memory)
        breakBar22(day(4, 1), &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(4, 2))?.kind == .mayBeTricky)
    }

    @Test func notCheckedAfterEightWeeks() throws {
        var memory = TeacherMemory()
        breakBar5(day(1), &memory)
        breakBar22(day(1, 1), &memory)
        let almost = day(1, 1).addingTimeInterval(TeacherMemory.notCheckedAfter)
        #expect(memory.conclusion(of: .wideLeft, at: almost)?.isNotCheckedLately == false)
        let later = almost.addingTimeInterval(1)
        #expect(memory.conclusion(of: .wideLeft, at: later)?.isNotCheckedLately == true)
        #expect(memory.warningBar(for: other, bars: 1...39, hands: .both, at: later) == nil)
        // A try at such a place brings it back into use.
        breakBar5(later, &memory)
        #expect(memory.conclusion(of: .wideLeft, at: later)?.isNotCheckedLately == false)
        #expect(memory.warningBar(for: other, bars: 1...39, hands: .both, at: later) != nil)
    }

    @Test func oneDayAtOnePlaceAndRightHandTroubleSayNothing() {
        var memory = TeacherMemory()
        // Wrong keys next to the melody note of bar 5, then bar 22.
        play(gymnopedie, at: 13, breaking: [77, 79], on: day(1), into: &memory)
        breakBar22(day(1, 1), &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(1, 2)) == nil)
        // The same place on a second day counts.
        breakBar22(day(2), &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(2, 1))?.kind == .mayBeTricky)
    }

    @Test func cleanFirstTriesOnThreeDaysInTwoSongsGoWell() {
        var memory = TeacherMemory()
        play(gymnopedie, at: 13, on: day(1), into: &memory)
        play(gymnopedie, at: 13, on: day(2), into: &memory)
        play(gymnopedie, at: 13, on: day(3), into: &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(3, 1)) == nil)
        play(other, at: 13, on: day(3, 2), into: &memory)
        #expect(memory.conclusion(of: .wideLeft, at: day(3, 3))?.kind == .goesWell)
    }

    @Test(arguments: [
        // Only the left hand is due, and the keys are far above it.
        (0.0, [78, 79]),
        // Between the two hands.
        (13.0, [71, 73]),
        // Next to the melody, without the bass.
        (63.0, [69, 70, 68])
    ])
    func unclearWrongKeysDoNotCountForTheLeftHand(beat: Double, keys: [Int]) {
        var memory = TeacherMemory()
        play(gymnopedie, at: beat, breaking: keys, on: day(1), into: &memory)
        let line = memory.lines.first { $0.bar == gymnopedie.bar(atBeat: beat) }
        #expect(line?.result == .broken)
        #expect(line?.isLeftSlip == false)
    }

    @Test(arguments: [NoteInput.Source.midi, .microphone])
    func aCleanTryAfterOneThatIsNotSureIsNotAFirstTry(source: NoteInput.Source) {
        var memory = TeacherMemory()
        breakBar5(day(1), &memory)
        breakBar22(day(1, 1), &memory)
        // One wrong key and a stop by MIDI, two by microphone.
        play(other, at: 13, breaking: source == .midi ? [61] : [61, 63], source: source, on: day(2), into: &memory)
        #expect(memory.lines.last?.result == .notSure)
        play(other, at: 13, on: day(2, 1), into: &memory)
        #expect(memory.warningBar(for: third, bars: 1...39, hands: .both, at: day(2, 2)) != nil)
    }

    @Test func aCleanFirstTryStopsTheWarningAlsoAfterABreakInTheWarnedSong() {
        var memory = TeacherMemory()
        breakBar5(day(1), &memory)
        breakBar22(day(1, 1), &memory)
        memory.warned(other.id, at: day(1, 2))
        play(other, at: 13, breaking: [61, 63], on: day(1, 3), into: &memory)
        play(other, at: 13, on: day(2), into: &memory)
        #expect(memory.warningBar(for: third, bars: 1...39, hands: .both, at: day(2, 1)) == nil)
    }

    @Test func linesOfOtherRulesAreNotUsedAndAnUnreadableFileStays() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        TeacherMemory.update(url, at: day(1)) {
            breakBar5(day(1), &$0)
            breakBar22(day(1, 1), &$0)
        }
        #expect(TeacherMemory.read(url, at: day(2)).conclusion(of: .wideLeft, at: day(2)) != nil)
        let old = try String(contentsOf: url, encoding: .utf8)
            .replacing("\"rules\":\(PassageTeacher.rules)", with: "\"rules\":0")
        try old.write(to: url, atomically: true, encoding: .utf8)
        #expect(TeacherMemory.read(url, at: day(2)).conclusion(of: .wideLeft, at: day(2)) == nil)

        try "not this format".write(to: url, atomically: true, encoding: .utf8)
        TeacherMemory.update(url, at: day(2)) { breakBar5(day(2), &$0) }
        #expect(try String(contentsOf: url, encoding: .utf8) == "not this format")
    }

    /// The tester-only version marked songs as `warned` without showing anything.
    @Test func oldMarksDoNotHideTheFirstWarning() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        TeacherMemory.update(url, at: day(1)) {
            breakBar5(day(1), &$0)
            breakBar22(day(1, 1), &$0)
        }
        let old = try String(contentsOf: url, encoding: .utf8).dropLast()
            + ",\"warned\":{\"other\":\(day(1, 2).timeIntervalSinceReferenceDate)}}"
        try old.write(to: url, atomically: true, encoding: .utf8)
        #expect(TeacherMemory.read(url, at: day(2)).warningBar(for: other, bars: 1...39, hands: .both, at: day(2)) == 1)
    }

    @Test func aSeenWarningDoesNotComeBack() {
        var recorder = TakeRecorder(score: other)
        recorder.file = .temporaryDirectory.appending(path: "\(UUID().uuidString)/takes.json")
        TeacherMemory.update(recorder.memoryFile) {
            breakBar5(.now.addingTimeInterval(-60), &$0)
            breakBar22(.now.addingTimeInterval(-30), &$0)
        }
        #expect(TeacherMemory.read(recorder.memoryFile).warningBar(for: other, bars: 1...39, hands: .both) == 1)
        recorder.warningShown()
        #expect(TeacherMemory.read(recorder.memoryFile).warningBar(for: other, bars: 1...39, hands: .both) == nil)
    }

    @Test func keepsOneYearAndForgets() {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        TeacherMemory.update(url, at: day(1)) {
            breakBar5(day(1), &$0)
            play(other, at: 13, on: day(1, 1), into: &$0)
        }
        #expect(Set(TeacherMemory.read(url, at: day(2)).lines.map(\.songID)) == [gymnopedie.id, other.id])
        TeacherMemory.update(url, at: day(2)) { $0.forget(songID: other.id) }
        #expect(Set(TeacherMemory.read(url, at: day(2)).lines.map(\.songID)) == [gymnopedie.id])
        #expect(TeacherMemory.read(url, at: day(2).addingTimeInterval(366 * 86_400)).lines.isEmpty)
    }

    @Test func aRecordedTakeAddsLinesAndDeletingTheSongRemovesThem() async {
        var recorder = TakeRecorder(score: gymnopedie)
        recorder.file = .temporaryDirectory.appending(path: "\(UUID().uuidString)/takes.json")
        let input = NoteInput()
        var time = Date.now
        for note in ScoreMoment.moments(in: gymnopedie, bars: 5...8, hands: .both).flatMap({ $0.notes.sorted() }) {
            input.noteOn(note, source: .midi, at: time)
            recorder.record(input.lastNoteOn!, from: input, opening: Take(
                scoreID: gymnopedie.id, date: time, bars: 5...8, hands: .both, tempo: nil, isExercise: false))
            time += 0.6
        }
        recorder.end(.left, usedHints: false)
        await recorder.settled()
        #expect(TeacherMemory.read(recorder.memoryFile).lines.map(\.bar) == [5])
        recorder.deleteAll()
        await recorder.settled()
        #expect(TeacherMemory.read(recorder.memoryFile).lines.isEmpty)
    }

    private let songs = SongLibrary.loadBundled().songs
    private func song(_ id: String) -> Score { songs.first { $0.id == id }! }

    private func bars(_ kind: PlaceKind, in score: Score) -> [Int] { (1...score.barCount).filter { score.has(kind, inBar: $0) } }

    /// Invented: a tune over one held bass note, then from bar 2 over eighth notes.
    private func movement(_ id: String) -> Score {
        let tune = (0..<16).map { ScoreEvent(start: Double($0), beats: 1, midi: [72 + $0 % 3], hand: .right, finger: nil) }
        let held = ScoreEvent(start: 0, beats: 4, midi: [48], hand: .left, finger: nil)
        let moving = (8..<32).map { ScoreEvent(start: Double($0) / 2, beats: 0.5, midi: [48 + 7 * ($0 % 2)], hand: .left, finger: nil) }
        var score = Score(id: id, title: id, composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: 100,
                          events: tune + [held] + moving)
        score.phrases = [PhraseStart(beat: 0, isSure: true), PhraseStart(beat: 4, isSure: true)]
        return score
    }

    @Test func findsTheExamplesOfThePlan() {
        #expect(bars(.handChange, in: song("au-clair-de-la-lune")) == [9, 13])
        #expect(bars(.newLeft, in: song("au-clair-de-la-lune")) == [])
        // Bars 13 to 16: the hands take turns in 14 and 15, and a phrase begins at 15.
        #expect(bars(.handChange, in: song("fur-elise")).filter((13...16).contains) == [14, 15])
        // The held note gives way to eighth notes, which then go on.
        #expect(bars(.newLeft, in: movement("a")) == [2])
        #expect(bars(.handChange, in: movement("a")) == [])
    }

    /// The left hand has the tune, or both hands play it together.
    @Test(arguments: [
        ("chopin-raindrop-prelude", 36), ("chopin-raindrop-prelude", 44), ("chopin-raindrop-prelude", 52),
        ("burgmuller-ballade", 87), ("joplin-easy-winners", 53), ("burgmuller-arabesque", 11)
    ])
    func aLeftHandTuneIsNotANewMovementUnderOne(id: String, bar: Int) {
        #expect(!song(id).has(.newLeft, inBar: bar))
    }

    @Test func aNewMovementWarnsInAnotherSongAfterLeftHandTrouble() {
        var memory = TeacherMemory()
        // Wrong keys next to the tune say nothing.
        play(movement("a"), at: 4, breaking: [73, 74], on: day(1), into: &memory)
        play(movement("a"), at: 4, breaking: [73, 74], on: day(2), into: &memory)
        #expect(memory.conclusion(of: .newLeft, at: day(2, 1)) == nil)
        play(movement("a"), at: 4, breaking: [49, 50], on: day(3), into: &memory)
        play(movement("a"), at: 4, breaking: [49, 50], on: day(4), into: &memory)
        #expect(memory.warning(for: movement("b"), bars: 1...4, hands: .both, at: day(4, 1))
            == TeacherMemory.Warning(bar: 2, kind: .newLeft, songIDs: ["a"]))
        #expect(memory.conclusion(of: .wideLeft, at: day(4, 1)) == nil)
    }

    @Test func eachKindHasItsOwnEndAndASongWarnsOnce() {
        var memory = TeacherMemory()
        let auClair = song("au-clair-de-la-lune"), elise = song("fur-elise")
        // Any trouble counts where the tune changes hands.
        play(auClair, at: 32, breaking: [84, 85], on: day(1), into: &memory)
        play(auClair, at: 48, breaking: [30, 31], on: day(1, 1), into: &memory)
        breakBar5(day(1, 2), &memory)
        breakBar22(day(1, 3), &memory)
        #expect(memory.warning(for: elise, bars: 13...30, hands: .both, at: day(1, 4))
            == TeacherMemory.Warning(bar: 15, kind: .handChange, songIDs: [auClair.id]))
        #expect(memory.warning(for: elise, bars: 13...30, hands: .left, at: day(1, 4))?.kind != .handChange)

        var both = memory
        both.warned(elise.id, at: day(1, 5))
        #expect(both.warning(for: elise, bars: 1...elise.barCount, hands: .both, at: day(1, 6)) == nil)

        memory.dismiss(.handChange, at: day(1, 5))
        #expect(memory.conclusion(of: .handChange, at: day(1, 6)) == nil)
        #expect(memory.conclusion(of: .wideLeft, at: day(1, 6)) != nil)

        both.delete(.wideLeft)
        #expect(both.conclusion(of: .wideLeft, at: day(1, 6)) == nil)
        #expect(both.conclusion(of: .handChange, at: day(1, 6)) != nil)
    }

    @Test func aTryWithOneHandDoesNotCountForTheOther() {
        var memory = TeacherMemory()
        let attempt = Attempt(bar: 5, entry: .start, result: .clean, reason: .firstTry)
        memory.add([attempt], at: day(1), in: gymnopedie, hands: .right)
        #expect(memory.lines.last?.isWideLeft == false)
        memory.add([attempt], at: day(2), in: gymnopedie, hands: .left)
        #expect(memory.lines.last?.isWideLeft == true)
    }

    /// A file from when a wide left hand was the only kind.
    @Test func readsLinesSavedBeforeTheOtherKinds() throws {
        let line = """
            {"rules":\(PassageTeacher.rules),"songID":"a","date":0,"bar":5,"placeBar":5,"entry":"start","result":"clean",\
            "isWideLeft":true,"isLeftSlip":false}
            """
        let memory = try JSONDecoder().decode(TeacherMemory.self, from: Data("{\"lines\":[\(line)],\"dismissed\":0}".utf8))
        #expect(memory.lines.map { $0.isAbout(.wideLeft) } == [true])
        #expect(memory.lines.map { $0.isAbout(.newLeft) || $0.isAbout(.handChange) } == [false])
    }
}

private extension TeacherMemory {
    func warningBar(for score: Score, bars: ClosedRange<Int>, hands: Hands, at now: Date = .now) -> Int? {
        warning(for: score, bars: bars, hands: hands, at: now)?.bar
    }
}
