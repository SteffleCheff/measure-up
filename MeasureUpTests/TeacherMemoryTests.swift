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
        memory.add(PassageTeacher.attempts(in: take, score: score), at: date, in: score)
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
        #expect(memory.conclusion(at: day(1, 2)) == nil)

        breakBar22(day(1, 3), &memory)
        let tricky = try #require(memory.conclusion(at: day(1, 4)))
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
        #expect(memory.conclusion(at: day(2, 1))?.kind == .mayBeTricky)

        // Day 3: clean on a second later day ends it.
        play(other, at: 13, on: day(3), into: &memory)
        #expect(memory.conclusion(at: day(3, 1)) == nil)

        breakBar5(day(3, 2), &memory)
        breakBar22(day(3, 3), &memory)
        #expect(memory.conclusion(at: day(3, 4))?.kind == .mayBeTricky)
        #expect(memory.warningBar(for: third, bars: 1...39, hands: .both, at: day(3, 4)) != nil)

        memory.dismiss(at: day(3, 5))
        breakBar5(day(3, 6), &memory)
        breakBar22(day(3, 7), &memory)
        #expect(memory.conclusion(at: day(3, 8)) == nil)
        #expect(memory.warningBar(for: third, bars: 1...39, hands: .both, at: day(3, 8)) == nil)

        // Tries from later days bring it back.
        breakBar5(day(4), &memory)
        breakBar22(day(4, 1), &memory)
        #expect(memory.conclusion(at: day(4, 2))?.kind == .mayBeTricky)
    }

    @Test func notCheckedAfterEightWeeks() throws {
        var memory = TeacherMemory()
        breakBar5(day(1), &memory)
        breakBar22(day(1, 1), &memory)
        let almost = day(1, 1).addingTimeInterval(TeacherMemory.notCheckedAfter)
        #expect(memory.conclusion(at: almost)?.isNotCheckedLately == false)
        let later = almost.addingTimeInterval(1)
        #expect(memory.conclusion(at: later)?.isNotCheckedLately == true)
        #expect(memory.warningBar(for: other, bars: 1...39, hands: .both, at: later) == nil)
        // A try at such a place brings it back into use.
        breakBar5(later, &memory)
        #expect(memory.conclusion(at: later)?.isNotCheckedLately == false)
        #expect(memory.warningBar(for: other, bars: 1...39, hands: .both, at: later) != nil)
    }

    @Test func oneDayAtOnePlaceAndRightHandTroubleSayNothing() {
        var memory = TeacherMemory()
        // Wrong keys next to the melody note of bar 5, then bar 22.
        play(gymnopedie, at: 13, breaking: [77, 79], on: day(1), into: &memory)
        breakBar22(day(1, 1), &memory)
        #expect(memory.conclusion(at: day(1, 2)) == nil)
        // The same place on a second day counts.
        breakBar22(day(2), &memory)
        #expect(memory.conclusion(at: day(2, 1))?.kind == .mayBeTricky)
    }

    @Test func cleanFirstTriesOnThreeDaysInTwoSongsGoWell() {
        var memory = TeacherMemory()
        play(gymnopedie, at: 13, on: day(1), into: &memory)
        play(gymnopedie, at: 13, on: day(2), into: &memory)
        play(gymnopedie, at: 13, on: day(3), into: &memory)
        #expect(memory.conclusion(at: day(3, 1)) == nil)
        play(other, at: 13, on: day(3, 2), into: &memory)
        #expect(memory.conclusion(at: day(3, 3))?.kind == .goesWell)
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
        #expect(TeacherMemory.read(url, at: day(2)).conclusion(at: day(2)) != nil)
        let old = try String(contentsOf: url, encoding: .utf8)
            .replacing("\"rules\":\(PassageTeacher.rules)", with: "\"rules\":0")
        try old.write(to: url, atomically: true, encoding: .utf8)
        #expect(TeacherMemory.read(url, at: day(2)).conclusion(at: day(2)) == nil)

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
}
