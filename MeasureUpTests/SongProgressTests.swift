import Foundation
import Testing
@testable import MeasureUp

struct SongProgressTests {
    /// Two bars, each with a note in each hand.
    static let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 100, events: [
        ScoreEvent(start: 0, beats: 4, midi: [60], hand: .right, finger: nil),
        ScoreEvent(start: 0, beats: 4, midi: [48], hand: .left, finger: nil),
        ScoreEvent(start: 4, beats: 4, midi: [62], hand: .right, finger: nil),
        ScoreEvent(start: 4, beats: 4, midi: [50], hand: .left, finger: nil),
    ])

    /// One clean result in each of `bars`: at my pace when `tempo` is nil, else in time at `tempo`.
    static func bests(_ results: [(Hands, Double?)], bars: [Int] = [1, 2]) -> [SongBarBest] {
        results.flatMap { hands, tempo in
            bars.map { bar in
                let best = SongBarBest(songID: "s", bar: bar, hands: hands)
                if let tempo { best.bestTempo = tempo } else { best.cleanAtMyPace = true }
                return best
            }
        }
    }

    static func isClose(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.0001 } ?? false }

    @Test(arguments: [
        ([], 0),
        ([(.right, nil)], 0.05),
        ([(.right, 0.5)], 0.15),
        ([(.right, 1)], 0.25),
        ([(.right, nil), (.left, nil)], 0.1),
        ([(.right, 1), (.left, 1)], 0.5),
        ([(.both, nil)], 0.2),
        ([(.right, 1), (.left, 1), (.both, nil)], 0.6),
        ([(.both, 0.5)], 0.6),
        ([(.right, 1), (.left, 1), (.both, 0.5)], 0.8),
        ([(.right, 1), (.left, 1), (.both, 0.7)], 0.88),
        ([(.both, 0.8)], 0.84),
        ([(.both, 1)], 1),
    ] as [([(Hands, Double?)], Double)])
    func totalOfTheWholeSong(results: [(Hands, Double?)], total: Double) {
        #expect(Self.isClose(SongProgress(score: Self.score, bests: Self.bests(results)).total, total))
    }

    @Test func bothHandsInHalfTheBars() {
        #expect(Self.isClose(SongProgress(score: Self.score, bests: Self.bests([(.both, 1)], bars: [1])).total, 0.5))
    }

    @Test func bothHandsCountForEachHand() {
        let progress = SongProgress(score: Self.score, bests: Self.bests([(.right, 1), (.both, nil)]))
        #expect(progress.right == 1)
        #expect(progress.left == 0.2)
        #expect(progress.both == 0.2)
    }

    @Test func tempoAboveTheOriginalCountsAsTheOriginal() {
        #expect(SongProgress(score: Self.score, bests: Self.bests([(.both, 1.2)])).total == 1)
    }

    @Test func songWithOneHandIsThatHand() {
        let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 100,
                          events: Self.score.events.filter { $0.hand == .right })
        let progress = SongProgress(score: score, bests: Self.bests([(.right, 0.5)]))
        #expect(Self.isClose(progress.total, 0.6))
        #expect(Self.isClose(progress.right, 0.6))
        #expect(progress.left == nil)
        #expect(progress.both == nil)
    }

    @Test func barWithoutNotesForAHandIsLeftOut() {
        // Bar 2 has no left hand notes.
        let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 100,
                          events: Array(Self.score.events.dropLast()))
        let progress = SongProgress(score: score, bests: Self.bests([(.left, 1)], bars: [1]))
        #expect(progress.left == 1)
        #expect(progress.right == 0)
    }
}
