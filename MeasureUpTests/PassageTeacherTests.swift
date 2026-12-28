import Foundation
import Testing
@testable import MeasureUp

/// The test takes of docs/teacher-first-milestone.md, section 6, built from the score.
struct PassageTeacherTests {
    private let score = SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter }!
    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// A clean take. `pace` is in milliseconds per beat.
    private func take(_ bars: ClosedRange<Int>, pace: Double = 600, source: NoteInput.Source = .midi,
                      hands: Hands = .both, tempo: Double? = nil, isExercise: Bool = false) -> Take {
        var take = Take(scoreID: score.id, date: date, bars: bars, hands: hands, tempo: tempo, isExercise: isExercise)
        take.ended = .finished
        take.presses = ScoreMoment.moments(in: score, bars: bars, hands: hands).map {
            .init(note: $0.notes.first!, time: Int(($0.start - score.startBeat(ofBar: bars.lowerBound)) * pace), source: source)
        }
        return take
    }

    private func attempts(_ take: Take) -> [Attempt] { PassageTeacher.attempts(in: take, score: score) }

    /// The attempt at `bar`, and the offer that is due after playing the same take twice.
    private func expect(_ take: Take, at bar: Int, _ entry: Attempt.Entry, _ result: Attempt.Result, _ reason: Attempt.Reason,
                        offer: Bool = false, sourceLocation: SourceLocation = #_sourceLocation) {
        let attempts = attempts(take)
        #expect(attempts.first { $0.bar == bar } == Attempt(bar: bar, entry: entry, result: result, reason: reason), sourceLocation: sourceLocation)
        #expect(PassageTeacher.dueOffer(after: attempts) == nil, sourceLocation: sourceLocation)
        let due = PassageTeacher.dueOffer(after: attempts + attempts)
        #expect(due?.bar == (offer ? bar : nil), sourceLocation: sourceLocation)
        #expect(due?.entry == (offer ? entry : nil), sourceLocation: sourceLocation)
    }

    @Test(arguments: [600.0, 1800])
    func cleanAtAnyEvenPace(pace: Double) {
        #expect(attempts(take(1...16, pace: pace)) == [9, 13].map { .init(bar: $0, entry: .join, result: .clean, reason: .firstTry) })
        #expect(attempts(take(9...16, pace: pace)).map(\.entry) == [.start, .join])
        #expect(attempts(take(13...16, pace: pace)) == [.init(bar: 13, entry: .start, result: .clean, reason: .firstTry)])
    }

    @Test func wrongFirstKeyThenPlaysOn() {
        var corrected = take(13...16)
        corrected.insert([62], before: 0)
        expect(corrected, at: 13, .start, .recovered, .wrongKey)
        var uncorrected = take(13...16)
        uncorrected.replace(0, with: 62)
        expect(uncorrected, at: 13, .start, .recovered, .wrongKey)
    }

    @Test func twoWrongKeysThenAStop() {
        for played in 0...2 {
            var start = take(13...16)
            start.insert([62, 64], before: 0)
            start.keep(2 + played)
            expect(start, at: 13, .start, .broken, .stopped, offer: true)
        }
        // Bars 5 to 8 have 11 notes.
        var join = take(5...16)
        join.insert([64, 65], before: 11)
        join.keep(13)
        expect(join, at: 9, .join, .broken, .stopped, offer: true)
        join.keep(12)
        expect(join, at: 9, .join, .notSure, .stopped)
    }

    @Test func moreMistakesThenPlaysOn() {
        var take = take(13...16)
        take.replace(1, with: 65)
        take.insert([62], before: 0)
        expect(take, at: 13, .start, .broken, .moreMistakes, offer: true)
    }

    @Test func aSlipAfterACleanFirstNote() {
        var take = take(13...16)
        take.insert([65, 67], before: 1)
        expect(take, at: 13, .start, .notSure, .laterSlip)
    }

    @Test func gapIntoBar9AtHalfSpeed() {
        // The long C lasts 4.8 s at this pace. A gap is long from 7.3 s and too long to judge from 19.8 s.
        let gaps: [(extra: Int, Attempt.Result, Attempt.Reason)] = [
            (2400, .clean, .firstTry), (2600, .recovered, .longGap), (15_000, .recovered, .longGap), (15_100, .notSure, .gapTooLong)
        ]
        for gap in gaps {
            var take = take(5...16, pace: 1200)
            take.wait(gap.extra, before: 11)
            expect(take, at: 9, .join, gap.1, gap.2)
        }
    }

    @Test func skippedRepeatedNotes() {
        var one = take(5...16)
        one.presses.remove(at: 12)
        expect(one, at: 9, .join, .notSure, .repeatedNoteSkipped)
        var all = take(5...16)
        all.presses.removeSubrange(11..<15)
        expect(all, at: 9, .join, .recovered, .groupSkipped)
    }

    @Test func skippedRepeatedNoteAfterTrouble() {
        var skipped = take(5...16)
        skipped.presses.remove(at: 12)
        var waited = skipped
        waited.wait(8000, before: 11)
        expect(waited, at: 9, .join, .notSure, .repeatedNoteSkipped)
        // A wrong key and three Ds: the wrong key took the place of the first D.
        var wrong = skipped
        wrong.insert([64], before: 11)
        expect(wrong, at: 9, .join, .recovered, .wrongKey)
        // A wrong key and only two Ds.
        wrong.presses.remove(at: 12)
        expect(wrong, at: 9, .join, .notSure, .repeatedNoteSkipped)
        // Another wrong key in the next 3 notes.
        waited.replace(12, with: 65)
        expect(waited, at: 9, .join, .broken, .moreMistakes, offer: true)
    }

    /// Plays the given bars one after the other in one take, without a mistake.
    private func replay(_ bars: ClosedRange<Int>, _ passes: ClosedRange<Int>...) -> Take {
        var take = take(bars)
        take.presses = []
        for pass in passes { take.play(self.take(pass).presses) }
        return take
    }

    @Test func goingBackIsNoMistake() {
        expect(replay(5...16, 5...8, 5...16), at: 9, .join, .clean, .firstTry)
        expect(replay(1...16, 1...8, 5...16), at: 9, .join, .clean, .firstTry)
        expect(replay(1...16, 1...4, 1...16), at: 9, .join, .clean, .firstTry)
        expect(replay(9...16, 9...12, 9...16), at: 13, .join, .clean, .firstTry)
        var leaves = replay(5...16, 5...8, 5...8)
        leaves.keep(14)
        expect(leaves, at: 9, .join, .notSure, .stopped)
        // The take begins at bar 9, but the learner plays from an earlier bar.
        expect(replay(9...16, 1...16), at: 9, .start, .notSure, .unclearApproach)
        expect(replay(9...16, 5...16), at: 9, .start, .notSure, .unclearApproach)
    }

    @Test func mistakesAfterGoingBackStillCount() {
        var stuck = replay(5...16, 5...8, 5...8)
        stuck.play([64, 65])
        expect(stuck, at: 9, .join, .broken, .stopped, offer: true)
        var waits = replay(5...16, 5...8, 5...16)
        waits.wait(8000, before: 22)
        expect(waits, at: 9, .join, .recovered, .longGap)
    }

    @Test func theLastNoteBeforeBar9Bounces() {
        var take = take(5...16)
        take.insert([60], before: 11)
        expect(take, at: 9, .join, .clean, .firstTry)
    }

    @Test func startsTheBarOverAfterAWrongKey() {
        for bars in [9...16, 13...16] {
            for played in 0...3 {
                var over = replay(bars, 13...16)
                over.presses = Array(take(bars).presses.dropLast(11))
                over.play([62] + Array(repeating: 60, count: played))
                over.play(take(13...16).presses)
                let attempt = attempts(over).first { $0.bar == 13 }
                #expect(attempt?.result == .recovered, "\(bars), \(played) notes before starting over")
            }
        }
        // Two wrong keys at bar 9, back to bar 5, then on to the end.
        var back = replay(5...16, 5...8)
        back.play([64, 65])
        back.play(take(5...16).presses)
        expect(back, at: 9, .join, .recovered, .startedOver)
    }

    /// Stops at any note, goes back to the start of any earlier bar and plays on, to the end or until any note.
    @Test(arguments: [1, 5, 9, 13])
    func noCleanReplayIsBroken(from: Int) {
        let whole = take(from...16)
        for stop in 1...whole.presses.count {
            for bar in from...score.bar(atBeat: score.startBeat(ofBar: from) + Double(whole.presses[stop - 1].time) / 600) {
                let again = take(bar...16).presses
                // Every 4th length keeps the test fast.
                for length in Array(stride(from: 1, to: again.count, by: 4)) + [again.count] {
                    var replay = whole
                    replay.keep(stop)
                    replay.play(Array(again.prefix(length)))
                    let results = attempts(replay).map(\.result)
                    #expect(!results.contains(.broken) && !results.contains(.recovered), "\(stop) notes, back to \(bar) for \(length) notes")
                }
            }
        }
    }

    @Test func stopsBeforeThePassage() {
        var take = take(5...16)
        take.keep(11)
        expect(take, at: 9, .join, .notSure, .stopped)
        // Two wrong keys instead of the last note of bar 8: bar 9 was never tried.
        take.keep(10)
        take.insert([64, 65], before: 10)
        #expect(attempts(take).isEmpty)
    }

    @Test func microphoneNeverCausesAnOffer() {
        var take = take(13...16, source: .microphone)
        #expect(attempts(take).map(\.result) == [.clean])
        take.insert([62, 64], before: 0)
        take.keep(2)
        expect(take, at: 13, .start, .notSure, .microphone)
    }

    @Test func judgesOnlyMIDIWhenBothWereHeard() {
        var take = take(13...16)
        take.presses.insert(.init(note: 72, time: 5, source: .microphone), at: 1)
        #expect(attempts(take).map(\.result) == [.clean])
    }

    @Test func aPauseForSomethingElse() {
        var take = take(5...16)
        take.wait(8000, before: 11)
        take.interruptions = [take.presses[10].time + 1000]
        expect(take, at: 9, .join, .notSure, .interrupted)
        #expect(attempts(take).last?.result == .clean)
    }

    @Test func tooFewNotesBeforeAJoinMatch() {
        var take = take(5...16)
        for i in [1, 4, 7] { take.replace(i, with: 71) }
        expect(take, at: 9, .join, .notSure, .unclearApproach)
    }

    @Test func tooFewNotesToKnowThePace() {
        var take = take(12...16)
        take.keep(5)
        expect(take, at: 13, .join, .notSure, .unknownPace)
    }

    @Test func aWrongKeyBeforeTheStartIsNeverTrouble() {
        var take = take(13...16)
        take.presses.insert(.init(note: 62, time: -3000, source: .midi), at: 0)
        expect(take, at: 13, .start, .notSure, .wrongKeyBeforeStart)
    }

    @Test func keysRightAfterTheTakeBeforeAreLeftOut() {
        func result(earlyAfter seconds: Double) -> [Attempt.Result] {
            let previous = take(1...16)
            var next = Take(scoreID: score.id, date: date.addingTimeInterval(Double(previous.presses.last!.time) / 1000 + seconds + 3),
                            bars: 9...16, hands: .both, tempo: nil, isExercise: false)
            next.presses = [.init(note: 60, time: -3000, source: .midi)] + take(9...16).presses
            return PassageTeacher.attempts(in: next, after: previous, score: score).map(\.result)
        }
        // The last C bounces.
        #expect(result(earlyAfter: 0.3) == [.clean, .clean])
        // A wrong first key on the result card.
        #expect(result(earlyAfter: 1.5) == [.notSure, .clean])
    }

    @Test func otherPracticeIsNotJudged() {
        #expect(attempts(take(8...10, isExercise: true)).isEmpty)
        #expect(attempts(take(1...16, tempo: 1)).isEmpty)
        #expect(attempts(take(1...16, hands: .left)).isEmpty)
    }

    @Test func onlyComparableBrokenAttemptsMakeAnOfferDue() {
        func due(_ played: (Int, Attempt.Entry, Attempt.Result)...) -> String? {
            PassageTeacher.dueOffer(after: played.map { .init(bar: $0.0, entry: $0.1, result: $0.2, reason: .wrongKey) })
                .map { "\($0.entry) \($0.bar)" }
        }
        #expect(due((13, .start, .broken), (13, .start, .recovered), (13, .start, .broken)) == "start 13")
        #expect(due((13, .start, .broken), (13, .start, .notSure), (13, .start, .broken)) == "start 13")
        #expect(due((13, .start, .broken), (13, .join, .broken)) == nil)
        #expect(due((13, .start, .broken), (13, .start, .clean), (13, .start, .broken)) == nil)
        #expect(due((13, .start, .broken), (13, .join, .clean), (13, .start, .broken)) == "start 13")
        #expect(due((9, .join, .broken), (9, .join, .broken), (9, .join, .clean)) == nil)
        #expect(due((13, .join, .broken), (13, .join, .broken), (9, .join, .broken), (9, .join, .broken)) == "join 9")
    }
}

private extension Take {
    /// Adds keys before the press at `index`, 300 ms apart, and moves the rest back.
    mutating func insert(_ notes: [Int], before index: Int) {
        let time = index < presses.count ? presses[index].time : (presses.last?.time ?? 0) + 600
        wait(notes.count * 300, before: index)
        presses.insert(contentsOf: notes.enumerated().map { .init(note: $1, time: time + $0 * 300, source: presses[0].source) }, at: index)
    }

    mutating func wait(_ milliseconds: Int, before index: Int) {
        for i in presses.indices.dropFirst(index) {
            presses[i] = .init(note: presses[i].note, time: presses[i].time + milliseconds, source: presses[i].source)
        }
    }

    /// Plays on after the last press, one beat later.
    mutating func play(_ more: [Press]) {
        let start = presses.last.map { $0.time + 600 } ?? 0
        presses += more.map { .init(note: $0.note, time: $0.time - more[0].time + start, source: $0.source) }
    }

    mutating func play(_ notes: [Int]) {
        play(notes.enumerated().map { .init(note: $1, time: $0 * 300, source: .midi) })
    }

    mutating func replace(_ index: Int, with note: Int) {
        presses[index] = .init(note: note, time: presses[index].time, source: presses[index].source)
    }

    /// Stops after `count` presses.
    mutating func keep(_ count: Int) {
        presses.removeSubrange(count...)
        ended = .restarted
    }
}
