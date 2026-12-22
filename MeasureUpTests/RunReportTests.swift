import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct RunReportTests {
    /// Bars 1 to 16, clean but for the given mistakes.
    private func report(_ mistakes: [Int: Int], bars: ClosedRange<Int> = 1...16, timing: BeatFollower.Summary? = nil) -> RunReport {
        RunReport(bars: bars, mistakes: Dictionary(uniqueKeysWithValues: bars.map { ($0, mistakes[$0] ?? 0) }), timing: timing)
    }

    @Test func aCleanRunReachesTheGoal() {
        let report = report([:])
        #expect(report.title == "16 of 16 bars clean")
        #expect(report.reachesGoal)
        #expect(report.goalText == "Well played")
        #expect(report.sentence == "No mistakes in any bar.")
        #expect(report.weakBars.isEmpty)
        #expect(report.practiceBars == nil)
    }

    @Test func theGoalIsTheShareThatPassesASkill() {
        #expect(report([1: 1, 2: 1, 3: 1]).reachesGoal, "13 of 16 is 81%")
        let missed = report([1: 1, 2: 1, 3: 1, 4: 1])
        #expect(!missed.reachesGoal, "12 of 16 is 75%")
        #expect(missed.goalText == "The goal is 80%")
    }

    @Test func oneMistakeInABarDoesNotMakeItWeak() {
        let report = report([5: 1])
        #expect(report.weakBars.isEmpty)
        #expect(report.practiceBars == nil)
        #expect(report.sentence == "There was a mistake in bar 5.")
    }

    @Test func theWeakestBarIsPractisedWithTheNextOne() {
        let report = report([7: 3, 10: 1])
        #expect(report.weakBars == [7])
        #expect(report.practiceBars == 7...8)
        #expect(report.sentence == "Bar 7 went wrong most.")
    }

    @Test func theLastBarIsPractisedWithTheOneBefore() {
        #expect(report([16: 2]).practiceBars == 15...16)
    }

    @Test func twoWeakBarsCloseTogetherArePractisedTogether() {
        let report = report([9: 2, 7: 3, 12: 2])
        #expect(report.weakBars == [7, 9], "the first bar wins the tie of 9 and 12")
        #expect(report.practiceBars == 7...9)
        #expect(report.sentence == "Bars 7 and 9 went wrong most.")
    }

    @Test func ofTwoWeakBarsFarApartTheWeakestIsPractised() {
        let report = report([3: 2, 12: 4])
        #expect(report.weakBars == [3, 12])
        #expect(report.practiceBars == 12...13)
    }

    @Test func aShortPassageHasNoPartToPractise() {
        #expect(report([1: 3], bars: 1...1).weakBars.isEmpty)
        let two = report([1: 3], bars: 1...2)
        #expect(two.weakBars == [1])
        #expect(two.practiceBars == nil, "bars 1 to 2 are the whole passage")
        #expect(report([1: 1], bars: 1...1).title == "0 of 1 bar clean")
    }

    @Test func barsWithoutNotesDoNotCount() {
        let report = RunReport(bars: 1...8, mistakes: [5: 0, 6: 2, 7: 0])
        #expect(report.title == "2 of 3 bars clean")
    }

    /// Too fast for the learner: no bar stands out, so nothing is circled.
    @Test func inTimeAPassageThatWentWrongAllThroughHasNoWeakBar() {
        let timing = BeatFollower.Summary(onTime: 4, early: 0, late: 0, missed: 12, wrongNotes: 2)
        let report = report([1: 4, 2: 4, 3: 4], bars: 1...4, timing: timing)
        #expect(report.weakBars.isEmpty)
        #expect(report.practiceBars == nil)
        #expect(report.sentence == "There were mistakes in 3 bars.")
    }

    @Test func aSilentRunSaysSo() {
        let timing = BeatFollower.Summary(missed: 16)
        #expect(report([1: 4, 2: 4, 3: 4, 4: 4], bars: 1...4, timing: timing).sentence == "No notes were heard.")
    }

    @Test func inTimeItSaysRushingAndDragging() {
        #expect(report([:], timing: .init(onTime: 10, early: 6, late: 1)).sentence == "No mistakes in any bar. You tend to rush.")
        #expect(report([:], timing: .init(onTime: 10, early: 1, late: 3)).sentence == "No mistakes in any bar. You tend to drag.")
        #expect(report([:], timing: .init(onTime: 10, early: 3, late: 3)).sentence == "No mistakes in any bar.")
        #expect(report([:], timing: .init(onTime: 10, early: 2)).sentence == "No mistakes in any bar.")
    }

    // MARK: Mistakes of a run

    /// Two bars of 4/4, one note on each beat: C D E F, then C D E F.
    private let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "src", key: "C", timeSignature: [4, 4], tempo: 120,
                              events: (0..<8).map { ScoreEvent(start: Double($0), beats: 1, midi: [[60, 62, 64, 65][$0 % 4]], hand: .right, finger: 1) })

    @Test func atMyPaceEveryWrongNoteCountsInItsBar() {
        let follower = ScoreFollower(score: score, bars: 1...2, hands: .right)
        let start = Date(timeIntervalSince1970: 0)
        for (index, note) in [60, 62, 64, 65, 60, 61, 61, 62, 64, 65].enumerated() { follower.noteOn(note, at: start + Double(index)) }
        #expect(follower.isFinished)
        #expect(follower.mistakes(in: score) == [1: 0, 2: 2])
    }

    @Test func inTimeAWrongKeyForTheRightOneIsOneMistake() {
        let follower = BeatFollower(moments: ScoreMoment.moments(in: score, bars: 1...2, hands: .right), secondsPerBeat: 0.5, barLengths: [4, 4], firstBeat: 0)
        let start = Date(timeIntervalSince1970: 0)
        follower.start(at: start)
        // The passage starts after the count-in, at 2 seconds. The second note is wrong, and the last one is not played.
        for (index, note) in [60, 61, 64, 65, 60, 62, 64].enumerated() {
            let time = start + 2 + Double(index) * 0.5
            follower.update(at: time)
            follower.noteOn(note, at: time)
        }
        follower.update(at: start + 10)
        #expect(follower.mistakes(in: score) == [1: 1, 2: 1])
        #expect(follower.cleanBars(in: score).isEmpty, "the same bars are clean for the report and for the progress")
    }
}
