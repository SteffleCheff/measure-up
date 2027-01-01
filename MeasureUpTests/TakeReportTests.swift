import Foundation
import Testing
@testable import MeasureUp

/// What the developer inspector says about saved takes. The rules themselves are tested in `PassageTeacherTests`.
struct TakeReportTests {
    private let score = SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter }!

    /// A clean take. `minute` keeps the takes apart in time.
    private func take(_ bars: ClosedRange<Int>, minute: Int = 0) -> Take {
        var take = Take(scoreID: score.id, date: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(minute) * 60),
                        bars: bars, hands: .both, tempo: nil, isExercise: false)
        take.ended = .finished
        take.presses = ScoreMoment.moments(in: score, bars: bars, hands: .both).map {
            .init(note: $0.notes.first!, time: Int(($0.start - score.startBeat(ofBar: bars.lowerBound)) * 600), source: .midi)
        }
        return take
    }

    /// Two wrong keys instead of the first note of `bar`, then a stop.
    private func broken(_ bars: ClosedRange<Int>, at bar: Int, minute: Int) -> Take {
        var take = take(bars, minute: minute)
        let index = ScoreMoment.moments(in: score, bars: bars, hands: .both).firstIndex { score.bar(atBeat: $0.start) == bar }!
        let time = take.presses[index].time
        take.presses = take.presses.prefix(index) + [.init(note: 65, time: time, source: .midi), .init(note: 67, time: time + 600, source: .midi)]
        return take
    }

    private func reports(_ takes: [Take]) -> [TakeReport] {
        TakeReport.reports(for: takes.enumerated().map { index, take in
            (take, PassageTeacher.attempts(in: take, after: index > 0 ? takes[index - 1] : nil, score: score))
        }, score: score)
    }

    /// The decision lines, oldest take first.
    private func decisions(_ takes: [Take]) -> [[String]] {
        reports(takes).reversed().map { $0.passages.map(\.decision) }
    }

    @Test(arguments: [(13...16, 13, "13–14"), (5...16, 9, "8–10"), (9...16, 9, "9–10"), (9...16, 13, "12–14")])
    func secondBreakWouldOffer(bars: ClosedRange<Int>, at bar: Int, range: String) {
        let lines = decisions([broken(bars, at: bar, minute: 0), broken(bars, at: bar, minute: 1)])
        #expect(lines[0].last == "Silent · First break")
        #expect(lines[1].last == "Would offer · Practise bars \(range)")
    }

    @Test func silentLines() {
        var recovered = take(13...16, minute: 1)
        recovered.presses.insert(.init(note: 62, time: 0, source: .midi), at: 0)
        var unsure = take(13...16, minute: 2)
        unsure.presses = [unsure.presses[0]]
        #expect(decisions([take(13...16), recovered, unsure]) == [["Silent · Clean"], ["Silent · Recovered"], ["Silent · Not sure"]])
        let reports = reports([take(13...16), recovered, unsure])
        #expect(reports.map { $0.passages[0].recovered } == [1, 1, 0])
        #expect(reports[1].passages[0].title == "Bar 13 · Start · Recovered")
        #expect(reports[1].passages[0].recoveredLine == "Recovered at bar 13 so far · 1")
        #expect(reports[1].passages[0].attempt.explanation == "A wrong key, then played on.")
        #expect(reports[0].passages[0].attempt.explanation == "Stopped too early to judge.")
    }

    @Test func anotherDueOfferComesFirst() {
        let nine = [broken(9...16, at: 9, minute: 0), broken(9...16, at: 9, minute: 1)]
        let thirteen = [broken(13...16, at: 13, minute: 2), broken(13...16, at: 13, minute: 3)]
        #expect(decisions(nine + thirteen).last == ["Silent · Bar 9 first"])
        let join = [broken(5...16, at: 9, minute: 2), broken(5...16, at: 9, minute: 3)]
        #expect(decisions(nine + join).last == ["Silent · Start first"])
    }

    @Test func aDueOfferShowsInATakeWithoutIt() {
        let nine = [broken(5...16, at: 9, minute: 0), broken(5...16, at: 9, minute: 1)]
        var recovered = take(5...16, minute: 2)
        let bar9 = ScoreMoment.moments(in: score, bars: 5...16, hands: .both).firstIndex { score.bar(atBeat: $0.start) == 9 }!
        recovered.presses.insert(.init(note: 65, time: recovered.presses[bar9].time, source: .midi), at: bar9)
        let thirteen = [broken(13...16, at: 13, minute: 3), broken(13...16, at: 13, minute: 4)]
        // Clean at bar 9, which leaves the start at bar 13 as the one that is due.
        let clean = take(5...10, minute: 5)
        let reports = reports(nine + [recovered] + thirteen + [clean])
        #expect(reports[0].passages.map(\.decision) == ["Silent · Clean"])
        #expect(reports.reversed().map(\.outstanding) == [nil, nil, "Would offer · Practise bars 8–10",
                                                          "Would offer · Practise bars 8–10", "Would offer · Practise bars 8–10",
                                                          "Would offer · Practise bars 13–14"])
    }

    @Test func aDueStartShowsInATakeThatJoins() {
        let start = [broken(9...16, at: 9, minute: 0), broken(9...16, at: 9, minute: 1)]
        let report = reports(start + [take(5...8, minute: 2), take(5...16, minute: 3)])[0]
        #expect(report.passages.map(\.attempt.entry) == [.join, .join])
        #expect(report.passages.map(\.id) == [9, 13].map(score.startBeat(ofBar:)))
        #expect(report.outstanding == "Would offer · Practise bars 9–10")
    }

    @Test func takesTheRulesLeaveOut() {
        func copy(hands: Hands = .both, tempo: Double? = nil, isExercise: Bool = false) -> Take {
            Take(scoreID: score.id, date: take(13...16).date, bars: 13...16, hands: hands, tempo: tempo, isExercise: isExercise)
        }
        let takes = [copy(isExercise: true), copy(tempo: 0.6), copy(hands: .right), copy()]
        #expect(takes.map { reports([$0])[0].notJudged }
                == ["Not judged · Exercise", "Not judged · Practice in time", "Not judged · One hand", nil])
    }

    @Test func headingAndCopy() throws {
        var restarted = broken(13...13, at: 13, minute: 1)
        restarted.ended = .restarted
        let reports = reports([take(5...16), restarted])
        #expect(reports[0].title.hasSuffix(" · MIDI · Bar 13 · Restart"))
        #expect(reports[1].title.hasSuffix(" · MIDI · Bars 5–16 · Finished"))
        let copy = try #require(try JSONSerialization.jsonObject(with: Data(reports[0].copyText.utf8)) as? [String: Any])
        #expect(Set(copy.keys) == ["previousTake", "take", "judgements"])
        let judgement = try #require((copy["judgements"] as? [[String: Any]])?.first)
        #expect(judgement["result"] as? String == "broken")
        #expect(judgement["reason"] as? String == "stopped")
    }
}
