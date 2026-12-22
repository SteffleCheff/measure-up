import Foundation
import Testing
@testable import MeasureUp

struct RoundReportTests {
    private func makeReport(correct: Int, wrong: Int, game: PracticeGame = .noteReading, mistakes: RoundMistakes = RoundMistakes(),
                        previousBest: Int = 0) -> RoundReport {
        var score = GameScore()
        for _ in 0..<wrong { score.miss() }
        for _ in 0..<correct { score.hit() }
        return RoundReport(game: game, score: score, mistakes: mistakes, previousBest: previousBest)
    }

    @Test func aWeakRoundGetsNoStarEvenWithNewBestPoints() {
        let report = makeReport(correct: 1, wrong: 9)
        #expect(report.percent == 10)
        #expect(!report.reachesGoal)
        #expect(report.goalText == "The goal is 90%")
        #expect(report.pointsText == "10 points, your best so far")
    }

    @Test func ninetyPercentOfTenReachesTheGoal() {
        let report = makeReport(correct: 9, wrong: 1)
        #expect(report.reachesGoal)
        #expect(report.goalText == "Goal reached")
    }

    @Test func aShortRoundDoesNotCount() {
        let report = makeReport(correct: 9, wrong: 0)
        #expect(report.percent == 100)
        #expect(!report.reachesGoal)
        #expect(report.goalText == "Too short to count. The goal needs 10 answers.")
    }

    @Test func justUnderTheGoalNeverReadsAsTheGoal() {
        // 43 of 48 is 89.58%.
        let report = makeReport(correct: 43, wrong: 5)
        #expect(report.percent == 89)
        #expect(!report.reachesGoal)
    }

    @Test func lowerPointsNameTheBest() {
        #expect(makeReport(correct: 1, wrong: 0, previousBest: 120).pointsText == "10 points, your best is 120")
    }

    @Test func aRoundWithoutMistakesSaysSo() {
        #expect(makeReport(correct: 10, wrong: 0).mistakesText == "Everything was right first time.")
        #expect(makeReport(correct: 10, wrong: 0, game: .rhythmTap).mistakesText == "Every note was on time.")
    }
}

struct RoundMistakesTests {
    private func sentence(_ slips: [(String?, String?)]) -> String? {
        var mistakes = RoundMistakes()
        for (asked, played) in slips { mistakes.add(asked: asked, played: played) }
        return mistakes.sentence
    }

    @Test func namesTheTwoTakenForEachOtherMost() {
        #expect(sentence([("C", "A"), ("G", "F"), ("A", "C")]) == "You mixed up A and C.")
        #expect(sentence([("C", "C"), ("C", "C")]) == "You played C in the wrong octave.")
    }

    @Test func namesTheHardest() {
        #expect(sentence([("F", nil), ("Bb", nil), ("F", nil)]) == "You missed F twice.")
        #expect(sentence([("C", "A"), ("C", "B")]) == "You missed C twice.", "no pair came twice")
    }

    @Test func countsMoreThanTwo() {
        #expect(sentence([("F", nil), ("F", nil), ("F", nil)]) == "You missed F 3 times.")
    }

    @Test func listsWhatWasMissedOnce() {
        #expect(sentence([]) == nil)
        #expect(sentence([("F", nil)]) == "You missed F.")
        #expect(sentence([("F", nil), ("G", nil), ("C", nil)]) == "You missed F, G and C.")
        #expect(sentence([("F", nil), ("G", nil), ("C", nil), ("D", nil)]) == "You missed 4 different ones, no one more than once.")
    }

    @Test func countsQuestionsWithoutAName() {
        #expect(sentence([(nil, nil)]) == "One needed a second try.")
        #expect(sentence([(nil, nil), (nil, nil)]) == "2 needed a second try.")
    }

    @Test func rhythmSaysEarlyFromLate() {
        var mistakes = RoundMistakes()
        mistakes.add(rhythm: BeatFollower.Summary(onTime: 4, early: 3, late: 1, missed: 1, wrongNotes: 1))
        #expect(mistakes.sentence == "3 early, 1 late, 1 missed and 1 extra tap. You tend to rush.")
        var perfect = RoundMistakes()
        perfect.add(rhythm: BeatFollower.Summary(onTime: 4))
        #expect(perfect.sentence == nil)
    }
}

@MainActor
struct GameSessionMistakesTests {
    @Test func onlyTheFirstWrongAnswerIsReported() {
        let session = GameSession(game: .noteReading, level: 0)
        session.start()
        defer { session.stop() }
        guard case .staff(let staff) = session.question else { Issue.record("no staff question"); return }
        for wrong in [staff.midi + 1, staff.midi + 2] { session.noteOn(wrong, source: .screen, pressed: [wrong]) }
        #expect(session.mistakes.sentence == "You missed \(Note.name(pitchClass: staff.midi)).")
    }
}
