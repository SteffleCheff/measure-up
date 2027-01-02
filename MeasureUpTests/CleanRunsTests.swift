import Foundation
import SwiftData
import Testing
@testable import MeasureUp

struct CleanRunsTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let song = SongLibrary.loadBundled().songs[0]

    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: now)! }

    private func clean(_ bars: [Int] = [1, 2, 3, 4], on offset: Int, item: String? = nil, hands: Hands = .both, tempo: Double? = nil,
                       keyHints: Bool = false) -> CleanRuns.Run {
        .init(item: item ?? TodayItem.song(song).key, date: day(offset), cleanBars: bars, hands: hands.rawValue, tempo: tempo, keyHints: keyHints)
    }

    private func state(_ id: Thing.ID, _ runs: [CleanRuns.Run] = [], plays: [PlayRecord] = [], passed: [String: Date] = [:],
                       hasPiece: Bool = true, since: Int = -100) -> ThingProgress {
        let demands = SongDemands(demands: [.init(thing: id, bars: [1, 2, 3, 4, 5, 6])], stage: 1, stageSource: .estimate)
        let history = MapProgress.History(plays: plays, passed: passed, songs: hasPiece ? [(song, demands)] : [],
                                          cleanRuns: .init(since: day(since), runs: runs))
        return MapProgress.states(history: history, now: now)[id]!
    }

    private func game(_ game: PracticeGame, _ level: Int, on offset: Int) -> PlayRecord {
        PlayRecord(date: day(offset), item: "game:\(game.rawValue):\(level)", result: 1)
    }

    @Test func twoCleanDaysInAPieceCountWithTheirProof() {
        let once = state("broken-chords", [clean(on: -5)])
        #expect(once.isKnown && !once.isLearned && once.proof.isEmpty)
        #expect(!state("broken-chords", [clean(on: -5), clean(on: -3)]).isLearned, "less than 3 days apart")
        let twice = state("broken-chords", [clean(on: -5), clean(on: -2)])
        #expect(twice.isLearned)
        #expect(twice.proof.map(\.title) == [song.title, song.title])
        #expect(twice.proof.map(\.date) == [day(-5), day(-2)])
    }

    @Test func onlyTheBarsThatNeedItCount() {
        #expect(!state("broken-chords", [clean([1, 2, 3, 7, 8, 9], on: -5)]).isKnown)
        #expect(!state("broken-chords", [clean(on: -5, hands: .right)]).isKnown, "the skill needs both hands")
    }

    @Test func rhythmNeedsTheBeatAndReadingNoKeyHints() {
        #expect(!state("eighths", [clean(on: -5)]).isKnown)
        #expect(state("eighths", [clean(on: -5, tempo: 0.75)]).isKnown)
        #expect(!state("ledger-lines", [clean(on: -5, keyHints: true)]).isKnown)
        #expect(state("ledger-lines", [clean(on: -5)]).isKnown)
    }

    @Test func aGameAloneCountsOnlyWithoutAPiece() {
        let plays = [game(.rhythmTap, 0, on: -5), game(.rhythmTap, 0, on: -1)]
        #expect(!state("quarters", plays: plays).isLearned)
        #expect(state("quarters", plays: plays, hasPiece: false).isLearned)
        // A game day and a piece day are enough.
        #expect(state("quarters", [clean(on: -1, tempo: 1)], plays: [plays[0]]).isLearned)
    }

    @Test func anExerciseAtMyPaceCounts() {
        let exercise = Practice.exercises["exercise-broken"]!
        let all = Array(1...exercise.barCount), item = TodayItem.song(exercise).key
        let runs = [clean(all, on: -5, item: item), clean(all, on: -1, item: item)]
        #expect(state("broken-chords", runs, hasPiece: false).isKnown == false, "not practised without its pass in the log")
        let plays = [PlayRecord(date: day(-5), item: item, result: 1, bars: 1...exercise.barCount, hands: .both, tempo: nil)]
        #expect(state("broken-chords", runs, plays: plays, hasPiece: false).isLearned)
        #expect(!state("broken-chords", runs, plays: plays).isLearned, "a piece is near")
    }

    @Test func whatWasEarnedBeforeStays() {
        let plays = [game(.rhythmTap, 0, on: -20), game(.rhythmTap, 0, on: -15)]
        #expect(state("quarters", plays: plays, since: -10).isLearned)
        #expect(state("quarters", passed: ["quarters": day(-20)], since: -10).isLearned)
        #expect(!state("quarters", passed: ["quarters": day(-1)], since: -10).isLearned)
    }

    @Test func stopsAndAnUnclearMicrophoneDoNotCount() {
        let moments = ScoreMoment.moments(in: song, bars: 1...2, hands: .both)
        var watch = RunWatch()
        for (index, moment) in moments.enumerated() {
            let stop: TimeInterval = index == moments.count - 1 ? 60 : 0
            watch.pace.match(beat: moment.start, at: now.addingTimeInterval(Double(index) + stop), tempo: song.tempoMap())
        }
        #expect(watch.run(of: song, moments: moments, cleanBars: [1, 2], hands: .both, tempo: nil, at: now)?.cleanBars == [1])
        #expect(watch.run(of: song, moments: moments, cleanBars: [1, 2], hands: .both, tempo: 1, at: now)?.cleanBars == [1, 2])
        watch.heardMicrophone = true
        #expect(watch.run(of: song, moments: moments, cleanBars: [1], hands: .both, tempo: 1, at: now) == nil)
        #expect(watch.run(of: song, moments: moments, cleanBars: [1, 2], hands: .both, tempo: 1, at: now) != nil)
    }

    @Test func aPieceIsOfferedUntilOneWasPlayedCleanly() {
        // A run from before `since` marks the step done but proves no day.
        let old = PlayRecord(date: day(-20), item: TodayItem.song(song).key, result: 1, bars: 1...song.barCount, hands: .both, tempo: 1)
        let demands = SongDemands(demands: [.init(thing: "broken-chords", bars: [1, 2])], stage: 1, stageSource: .estimate)
        let exercise = PlayRecord(date: day(-5), item: "song:exercise-broken", result: 1,
                                  bars: 1...Practice.exercises["exercise-broken"]!.barCount, hands: .both, tempo: 1)
        let history = MapProgress.History(plays: [old, exercise], songs: [(song, demands)], cleanRuns: .init(since: day(-10)))
        let states = MapProgress.states(history: history, now: now)
        #expect(states["broken-chords"]!.done.contains(.use))
        let guide = ThingGuide(thing: LearningMap.bundled.thing("broken-chords")!, plays: history.plays, songs: history.songs, states: states)
        #expect(guide.action(now: now) == .use(song.id, bars: 1...2))
    }

    @Test func theSinceDayOutlivesTheFileAndABadFileIsMovedAside() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let url = folder.appending(path: "clean-runs.json")
        let defaults = UserDefaults(suiteName: folder.lastPathComponent)!
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: folder.lastPathComponent)
        }
        var runs = CleanRuns.read(url, defaults: defaults, now: day(0))
        #expect(runs.since == day(0))
        runs.runs = [clean(on: 1)]
        runs.write(to: url)
        #expect(CleanRuns.read(url, defaults: defaults, now: day(3)) == runs)
        try Data("no".utf8).write(to: url)
        #expect(CleanRuns.read(url, defaults: defaults, now: day(4)) == .init(since: day(0)))
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(files.count == 1 && files[0].hasPrefix("clean-runs.json.bad-"))
        // Deleted while the database stays.
        try FileManager.default.removeItem(at: folder)
        #expect(CleanRuns.read(url, defaults: defaults, now: day(9)).since == day(0))
    }

    @MainActor @Test func oneDateForTheRunSoTheFirstReviewComesAfterAWeek() throws {
        let container = try ProgressSchema.makeContainer(inMemory: true)
        let store = ProgressStore(context: container.mainContext)
        let exercise = Practice.exercises["exercise-broken"]!
        let moments = ScoreMoment.moments(in: exercise, bars: 1...exercise.barCount, hands: .both)
        for offset in [-10, -7] {
            store.logRun(of: exercise, bars: 1...exercise.barCount, hands: .both, cleanBars: Set(1...exercise.barCount), tempo: nil,
                         at: day(offset), watch: RunWatch(), moments: moments)
        }
        #expect(store.cleanRuns.runs.map(\.date) == store.plays.map(\.date))
        let history = MapProgress.History(plays: store.plays, cleanRuns: .init(since: .distantPast, runs: store.cleanRuns.runs))
        #expect(MapProgress.states(history: history, now: now)["broken-chords"]!.state == .due)
    }
}
