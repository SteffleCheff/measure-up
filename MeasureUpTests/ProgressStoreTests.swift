import Foundation
import SwiftData
import Testing
@testable import MeasureUp

@MainActor
struct ProgressStoreTests {
    // The store only keeps the context, so the test keeps the container alive.
    let container: ModelContainer
    let store: ProgressStore

    init() throws {
        container = try ProgressSchema.makeContainer(inMemory: true)
        store = ProgressStore(context: container.mainContext)
    }

    /// A round with `correct` right answers first, then `wrong` misses.
    static func round(correct: Int, wrong: Int = 0) -> GameScore {
        var score = GameScore()
        for _ in 0..<correct { score.hit() }
        for _ in 0..<wrong { score.miss() }
        return score
    }

    @Test func aPlayWithoutOneRightAnswerIsNotLogged() {
        store.logPlay("game:noteReading:0", result: 0)
        #expect(store.plays.isEmpty)
        store.logPlay("game:noteReading:0", result: 0.1)
        #expect(store.plays.map(\.result) == [0.1])
    }

    /// The onboarding is only for a learner who has none of it.
    @Test func anyPractiseCountsAsPractised() {
        #expect(!store.hasPractised)
        store.recordSongRun(songID: "ode-to-joy", cleanBars: [1], hands: .right, tempo: nil)
        #expect(store.hasPractised)
    }

    @Test func aRunsResultCountsOnlyBarsWithNotesForItsHands() {
        // Four bars for the right hand, the left hand plays only in the last one.
        let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 90,
                          events: (0..<4).map { ScoreEvent(start: Double($0) * 4, beats: 4, midi: [60], hand: .right, finger: nil) }
                              + [ScoreEvent(start: 12, beats: 4, midi: [48], hand: .left, finger: nil)])
        store.logRun(of: score, bars: 1...4, hands: .left, cleanBars: [4], tempo: nil)
        #expect(store.plays.last?.result == 1, "a perfect left hand")
        store.logRun(of: score, bars: 1...4, hands: .right, cleanBars: [1, 2, 3], tempo: nil)
        #expect(store.plays.last?.result == 0.75, "a missed bar with notes still counts")
        store.logRun(of: score, bars: 1...3, hands: .left, cleanBars: [], tempo: nil)
        #expect(store.plays.count == 2, "a passage without notes logs nothing")
    }

    @Test func gameBestKeepsTheHighestScorePerKey() {
        store.recordGameScore(Self.round(correct: 6), game: .chordFamilies, level: 1, key: "G")
        store.recordGameScore(Self.round(correct: 4), game: .chordFamilies, level: 1, key: "G")
        store.recordGameScore(Self.round(correct: 8), game: .chordFamilies, level: 1, key: "F")
        #expect(store.bestGameScore(game: .chordFamilies, level: 1, key: "G") == Self.round(correct: 6).points)
        #expect(store.bestGameScore(game: .chordFamilies, level: 1, key: nil) == Self.round(correct: 8).points, "without a key the best over all keys")
        #expect(store.bestGameScore(game: .chordFamilies, level: 0, key: "G") == 0)
    }

    @Test func gameBestKeepsTheBestAccuracyOfARoundWithEnoughAnswers() throws {
        store.recordGameScore(Self.round(correct: 3), game: .noteReading, level: 1, key: nil)
        #expect(store.bestAccuracy(game: .noteReading, level: 1, key: nil) == 0, "3 answers are too few")
        store.recordGameScore(Self.round(correct: 16, wrong: 4), game: .noteReading, level: 1, key: nil)
        store.recordGameScore(Self.round(correct: 9, wrong: 1), game: .noteReading, level: 1, key: nil)
        #expect(store.bestAccuracy(game: .noteReading, level: 1, key: nil) == 0.9, "a better accuracy counts with fewer points")
        #expect(store.bestGameScore(game: .noteReading, level: 1, key: nil) == Self.round(correct: 16).points)
        let row = try #require(try container.mainContext.fetch(FetchDescriptor<GameBest>()).first)
        #expect(row.bestAnswers == 10)
    }

    /// A store saved by the version before game accuracy: the new fields start at 0, nothing saved is lost.
    @Test func opensAStoreOfTheVersionBeforeAccuracy() throws {
        // The fixture is in the test bundle, which has no class of its own to find it by.
        let fixture = try #require(Bundle.allBundles.compactMap { $0.url(forResource: "progress-2026-12", withExtension: "store") }.first)
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        try FileManager.default.copyItem(at: fixture, to: url)
        let container = try ProgressSchema.makeContainer(url: url)
        let store = ProgressStore(context: container.mainContext)
        #expect(store.bestGameScore(game: .noteReading, level: 1, key: nil) == 150)
        #expect(store.bestGameScore(game: .chordFamilies, level: 0, key: "G") == 90)
        #expect(store.bestAccuracy(game: .noteReading, level: 1, key: nil) == 0)
        #expect(store.songProgress(for: SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self)).songs.first { $0.id == "ode-to-joy" }!).total > 0)
        #expect(store.practiceDays.count == 1)
    }

    /// The play record as it was before it kept the bars, hands and tempo of a run.
    enum EarlierSchema {
        @Model
        final class PlayRecord {
            var date: Date
            var item: String
            var result: Double

            init(date: Date, item: String, result: Double) {
                self.date = date
                self.item = item
                self.result = result
            }
        }
    }

    @Test func opensAStoreWithRunsSavedWithoutTheirBars() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        do {
            let earlier = try ModelContainer(for: Schema([EarlierSchema.PlayRecord.self]), configurations: ModelConfiguration(url: url))
            earlier.mainContext.insert(EarlierSchema.PlayRecord(date: wednesday, item: "song:s", result: 0.9))
            try earlier.mainContext.save()
        }
        let container = try ProgressSchema.makeContainer(url: url)
        let play = try #require(ProgressStore(context: container.mainContext).plays.first)
        #expect(play.date == wednesday && play.item == "song:s" && play.result == 0.9)
        #expect(play.firstBar == nil && play.lastBar == nil && play.hands == nil && play.tempo == nil)
    }

    @Test func aRunKeepsItsBarsHandsAndTempo() throws {
        store.logRun(of: PathProgressTests.duet, bars: 2...5, hands: .both, cleanBars: [2, 3, 4, 5], tempo: 0.8)
        let play = try #require(ProgressStore(context: container.mainContext).plays.first)
        #expect(play.firstBar == 2 && play.lastBar == 5 && play.hands == Hands.both.rawValue && play.tempo == 0.8)
    }

    @Test func songRunKeepsTheBestPerBarAndPart() throws {
        store.recordSongRun(songID: "s", cleanBars: [1, 2], hands: .both, tempo: 0.8)
        store.recordSongRun(songID: "s", cleanBars: [1], hands: .both, tempo: 0.5)
        store.recordSongRun(songID: "s", cleanBars: [1], hands: .both, tempo: nil)
        store.recordSongRun(songID: "other", cleanBars: [1, 2], hands: .both, tempo: 1)
        #expect(SongProgressTests.isClose(store.songProgress(for: SongProgressTests.score).total, 0.84),
                "worse runs do not lower it, other songs do not count")

        let reopened = ProgressStore(context: container.mainContext)
        #expect(SongProgressTests.isClose(reopened.songProgress(for: SongProgressTests.score).both, 0.84))
        let rows = try container.mainContext.fetch(FetchDescriptor<SongBarBest>()).filter { $0.songID == "s" }
        #expect(rows.count == 2)
        #expect(rows.filter(\.cleanAtMyPace).map(\.bar) == [1])
    }

    /// Wednesday 2 December 2026, noon in Zurich.
    let wednesday = Date(timeIntervalSince1970: 1_796_209_200)

    func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    @Test func practiceDayIsStoredOncePerDay() throws {
        let monday = calendar(firstWeekday: 2)
        store.recordPracticeDay(wednesday, calendar: monday)
        store.recordPracticeDay(wednesday.addingTimeInterval(3600), calendar: monday)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PracticeDay>()) == 1)
        #expect(store.practiceDays == [monday.startOfDay(for: wednesday)])
    }
}
