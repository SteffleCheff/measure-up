import Foundation
import Testing
@testable import MeasureUp

/// Takes with the beat, as the developer inspector shows them.
struct BeatTeacherTests {
    private let score = SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter }!

    /// Every note of the piece `late` seconds after its beat. The count-in lasted 3 seconds from the first key.
    private func take(tempo: Double = 0.8, late: Double = 0, without missed: Range<Double> = 0..<0, minute: Int = 0) -> Take {
        var take = Take(scoreID: score.id, date: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(minute) * 60),
                        bars: 1...16, hands: .both, tempo: tempo, downbeat: 3000, isExercise: false)
        take.ended = .finished
        let map = score.tempoMap(share: tempo)
        take.presses = ScoreMoment.moments(in: score, bars: 1...16, hands: .both).filter { !missed.contains($0.start) }.map {
            .init(note: $0.notes.first!, time: 3000 + Int((map.seconds(from: 0, to: $0.start) + late) * 1000), source: .midi)
        }
        return take
    }

    /// Lost at bar 9, back at the end of bar 10.
    private func lost(tempo: Double = 0.8, minute: Int) -> Take { take(tempo: tempo, without: 32..<39, minute: minute) }

    /// What each take says, oldest first.
    private func lines(_ takes: [Take]) -> [[String]] {
        TakeReport.reports(for: takes.map { ($0, []) }, score: score).reversed().map { $0.beat ?? [] }
    }

    @Test func secondStuckAtTheSamePlaceOffersTheSection() {
        let said = lines([lost(minute: 0), take(without: 32..<33, minute: 1), lost(minute: 2)])
        #expect(said[0] == ["With the beat at 80%", "Bar 9 · Join · Stuck", "Bar 13 · Join · Clean", "Bar 9 got away. Play it once more."])
        #expect(said[1][1] == "Bar 9 · Join · Recovered")
        #expect(said[2].last == "Would offer · Practise bars 8–10: at my pace, then with the beat at 70%, then the whole piece at 80%")
    }

    @Test(arguments: [0.8, 0.7])
    func aCleanPassOrAnotherTempoStartsAgain(tempo: Double) {
        let between = tempo == 0.8 ? [take(minute: 1)] : []
        #expect(lines([lost(minute: 0)] + between + [lost(tempo: tempo, minute: 2)]).last?.last == "Bar 9 got away. Play it once more.")
    }

    @Test func smallSlipsAreAGoodTake() {
        var slip = take()
        slip.presses.insert(contentsOf: (0..<4).map { .init(note: 65, time: $0 * 500, source: .midi) }, at: 0)
        slip.presses.insert(.init(note: 65, time: slip.presses[20].time, source: .midi), at: 20)
        #expect(lines([slip])[0].last == "Try 90%")
        #expect(lines([take(late: 0.2)])[0].last == "Try 90%")
        #expect(lines([take(tempo: 1)])[0].last == "Done for today, or choose another song.")
    }

    @Test func aPhraseInTheLastBarNamesNoBarPastTheEnd() throws {
        var short = score
        // The phrase at bar 13 is then in the last bar.
        short.events.removeAll { $0.start >= score.startBeat(ofBar: 14) }
        try #require(short.barCount == 13)
        var played = take()
        played.presses = played.presses.filter { $0.time < 3000 + Int(score.tempoMap(share: 0.8).seconds(from: 0, to: 56) * 1000) }
        let bars = try #require(BeatTeacher.judge(Take(scoreID: played.scoreID, date: played.date, bars: 1...13, hands: .both,
                                                       tempo: 0.8, downbeat: 3000, isExercise: false, ended: .finished,
                                                       presses: played.presses), score: short)).places.map(\.place.bars)
        #expect(bars.last == 12...13)
    }

    @Test func stoppingAtBar13IsStuckThere() {
        let said = lines([take(without: 48..<100)])[0]
        #expect(Array(said[1...]) == ["Bar 9 · Join · Clean", "Bar 13 · Join · Stuck", "Bar 13 got away. Play it once more."])
    }

    @Test func theMicrophoneNeverCausesAnOffer() {
        var heard = lost(minute: 0)
        heard.presses = heard.presses.map { .init(note: $0.note, time: $0.time, source: .microphone) }
        #expect(lines([heard])[0][1] == "Bar 9 · Join · Not sure")
    }

    @Test func takesWithoutASavedBeatStaySilent() {
        var old = take()
        old.downbeat = nil
        let report = TakeReport.reports(for: [(old, [])], score: score)[0]
        #expect(report.beat == nil && report.notJudged == "Not judged · Practice in time")
    }
}
