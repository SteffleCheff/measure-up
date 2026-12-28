import Foundation
import Testing
@testable import MeasureUp

struct MapProgressTests {
    let map = LearningMap.bundled
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: now)! }

    private func round(_ game: PracticeGame, _ level: Int, _ result: Double, on offset: Int) -> PlayRecord {
        PlayRecord(date: day(offset), item: "game:\(game.rawValue):\(level)", result: result)
    }

    private func run(_ score: Score, _ result: Double = 1, tempo: Double? = 1, bars: ClosedRange<Int>? = nil, hands: Hands = .both,
                     on offset: Int) -> PlayRecord {
        PlayRecord(date: day(offset), item: "song:\(score.id)", result: result, bars: bars ?? 1...score.barCount, hands: hands, tempo: tempo)
    }

    private func state(_ id: Thing.ID, plays: [PlayRecord] = [], passed: [String: Date] = [:], songs: [MapProgress.DemandingSong] = []) -> ThingProgress {
        MapProgress.states(history: .init(plays: plays, passed: passed, songs: songs), now: now)[id]!
    }

    // MARK: Steps and content

    @Test func everyThingHasSteps() {
        #expect(LearningSteps.bundled.things.map(\.id) == map.things.map(\.id))
        for steps in LearningSteps.bundled.things { #expect(!steps.how.isEmpty) }
    }

    /// What the map asks for that is not made yet is listed here. Take it off the list when it is.
    @Test func everyPracticeIsKnownOrPlanned() {
        let planned: Set<String> = ["mode:memory"]
        for key in LearningSteps.bundled.things.flatMap({ $0.practice ?? [] }) where Practice(key: key) == nil {
            #expect(planned.contains(key) || key.contains("exercise-twoVoices"), "\(key)")
        }
    }

    @Test func aPhraseReadsAsNotes() {
        let events = Phrase.events("C4e:1 -e C#4+Eb4h. A4t B4t C5t", hand: .right)
        #expect(events.map(\.midi) == [[60], [61, 63], [69], [71], [72]])
        let third = 1.0 / 3
        #expect(events.map(\.beats) == [0.5, 3, third, third, third])
        #expect(events[0].finger == 1 && events[1].start == 1 && events[2].start == 4)
    }

    @Test func everyDemoHasNotesInEachBar() {
        for steps in LearningSteps.bundled.things {
            guard let score = steps.demo?.score(id: steps.id, title: steps.id) else { continue }
            #expect(Key(name: score.key) != nil, "\(steps.id)")
            #expect(Set(score.events.map { score.bar(atBeat: $0.start) }).count == score.barCount, "\(steps.id)")
        }
    }

    // MARK: States

    @Test func aNewThing() {
        #expect(state("quarters").state == .new)
        #expect(state("quarters").next == .see)
    }

    @Test func aStepStartsIt() {
        let progress = state("quarters", plays: [PlayRecord(date: day(0), item: LearningStep.see.key(for: "quarters"), result: 1)])
        #expect(progress.state == .started)
        #expect(progress.next == .attempt)
    }

    @Test func practisedRestsUntilItIsShownAgain() {
        let progress = state("quarters", plays: [round(.rhythmTap, 0, 0.95, on: 0)])
        guard case .resting(let until) = progress.state else { Issue.record("\(progress.state)"); return }
        #expect(until == Calendar.current.startOfDay(for: day(PathTuning.showAgainDays)))
        #expect(progress.isKnown && !progress.isLearned)
        #expect(state("quarters", plays: [round(.rhythmTap, 0, 0.8, on: 0)]).state == .new)
    }

    @Test func shownAgainOnALaterDayIsLearned() {
        #expect(state("quarters", plays: [round(.rhythmTap, 0, 1, on: -5), round(.rhythmTap, 0, 1, on: -4)]).state != .learned)
        #expect(state("quarters", plays: [round(.rhythmTap, 0, 1, on: -5), round(.rhythmTap, 0, 1, on: -1)]).state == .learned)
    }

    @Test func aThingWithTwoPracticesNeedsBoth() {
        let right = TechniqueExercise.fiveFingerRight.score, left = TechniqueExercise.fiveFingerLeft.score
        #expect(state("five-fingers", plays: [run(right, on: -1)]).isKnown == false)
        #expect(state("five-fingers", plays: [run(right, on: -1), run(left, on: 0)]).isKnown)
        // Too slow, or only a part of it.
        #expect(state("five-fingers", plays: [run(right, on: -1), run(left, tempo: 0.5, on: 0)]).isKnown == false)
        #expect(state("five-fingers", plays: [run(right, on: -1), run(left, bars: 1...1, on: 0)]).isKnown == false)
    }

    @Test func learnedComesBackAfterAWhileAndStaysLearned() {
        let old = state("quarters", passed: [MapProgress.recordKey("quarters"): day(-30)])
        #expect(old.state == .due && old.isLearned)
        #expect(state("quarters", plays: [round(.rhythmTap, 0, 1, on: -1)], passed: [MapProgress.recordKey("quarters"): day(-30)]).state == .learned)
    }

    @Test func theOldPathStillCounts() {
        #expect(state("quarters", passed: ["quarters": day(-1)]).state == .learned)
        // Two old skills make one thing.
        #expect(state("landmarks", passed: ["treble": day(-1)]).state == .new)
        #expect(state("landmarks", passed: ["treble": day(-1), "bass": day(-2)]).state == .learned)
    }

    @Test func aSongRunShowsTheThingsItNeeds() {
        let song = SongLibrary.loadBundled().songs[0]
        let demands = SongDemands(demands: [.init(thing: "quarters", bars: [1, 2])], stage: 1, stageSource: .estimate)
        let songs: [MapProgress.DemandingSong] = [(song, demands)]
        let plays = [round(.rhythmTap, 0, 1, on: -10), run(song, on: -1)]
        #expect(state("quarters", plays: plays, songs: songs).state == .learned)
        #expect(state("quarters", plays: [run(song, 0.5, on: -1)], songs: songs).state == .new)
        #expect(state("quarters", plays: [run(song, on: -1)], songs: songs).done.contains(.use))
    }

    // MARK: What comes next

    private var mary: MapProgress.DemandingSong {
        let song = SongLibrary.loadBundled().songs.first { $0.id == "mary-had-a-little-lamb" }!
        return (song, SongDemands(score: song))
    }

    /// The things a clean run of the song counts as used.
    private func used(_ song: MapProgress.DemandingSong, _ hands: Hands, on offset: Int = -1, ruleFrom: Int = -5) -> Set<Thing.ID> {
        let history = MapProgress.History(plays: [run(song.score, hands: hands, on: offset)], songs: [song], handsCountFrom: day(ruleFrom))
        let states = MapProgress.states(history: history, now: now)
        return Set(song.demands.things.filter { states[$0]!.done.contains(.use) })
    }

    @Test func oneHandShowsOnlyWhatThatHandPlays() {
        let song = mary, right = used(song, .right), left = used(song, .left)
        #expect(used(song, .both) == Set(song.demands.things))
        #expect(!right.contains("both-staves") && !right.contains("major-minor-chords"))
        #expect(!left.contains("both-staves") && !left.contains("steps-skips"))
        // What sits in one hand counts with that hand alone.
        #expect(right.contains("steps-skips") && left.contains("major-minor-chords"))
    }

    @Test func aRunFromBeforeTheHandsRuleKeepsItsCredit() {
        let song = mary
        #expect(used(song, .right, on: -6).contains("both-staves"))
        #expect(!used(song, .right, on: -4).contains("both-staves"))
        // Without a saved day every run counts as before.
        let states = MapProgress.states(history: .init(plays: [run(song.score, hands: .right, on: -1)], songs: [song]), now: now)
        #expect(states["both-staves"]!.done.contains(.use))
    }

    @Test func theDayOfTheHandsRuleDoesNotMove() {
        let defaults = UserDefaults(suiteName: "hands-rule-test")!
        defaults.removePersistentDomain(forName: "hands-rule-test")
        #expect(MapProgress.handsCountFrom(in: defaults, now: day(0)) == day(0))
        #expect(MapProgress.handsCountFrom(in: defaults, now: day(3)) == day(0))
    }

    @Test func theFirstDaysMixTheAreas() {
        let states = MapProgress.states(history: .init(), now: now)
        #expect(MapProgress.currentStage(states: states) == 1)
        let next = MapProgress.upNext(states: states)
        #expect(Set(next.prefix(5).map(\.area)).count == 5)
        #expect(next.allSatisfy { $0.stage == 1 && !$0.area.isSideRoad })
    }

    @Test func theSideRoadHoldsNoStageBack() {
        let passed = Dictionary(uniqueKeysWithValues: map.things(inStage: 1).filter { !$0.area.isSideRoad }.map { (MapProgress.recordKey($0.id), day(-1)) })
        #expect(MapProgress.currentStage(states: MapProgress.states(history: .init(passed: passed), now: now)) == 2)
    }

    @Test func theDistanceToASong() {
        let demands = SongDemands(demands: [.init(thing: "quarters", bars: [1, 2, 3]), .init(thing: "thumb-under", bars: [3])], stage: 3, stageSource: .published)
        let known = MapProgress.states(history: .init(passed: [MapProgress.recordKey("quarters"): day(-1)]), now: now)
        let distance = SongDistance(demands: demands, states: known)
        #expect(distance.missing.map(\.thing) == ["thumb-under"])
        #expect(distance.newBars == [3])
        #expect(distance.reach == .near)
    }

    @Test func todayFollowsThePiece() {
        let songs = SongLibrary.loadBundled().songs
        let near = SongDemands(demands: [.init(thing: "eighths", bars: [1])], stage: 1, stageSource: .estimate)
        let far = SongDemands(demands: [.init(thing: "octaves", bars: [1]), .init(thing: "leaps", bars: [2])], stage: 1, stageSource: .estimate)
        let states = MapProgress.states(history: .init(), now: now)
        let plan = MapPlan.today(states: states, songs: [(songs[0], far), (songs[1], near)], isFinished: { _ in false }, now: now)
        #expect(plan.piece?.id == songs[1].id)
        #expect(plan.learn?.id == "eighths")
        #expect(plan.review == nil)
        let going = MapPlan.today(states: states, songs: [(songs[0], far), (songs[1], near)], lastSongID: songs[0].id, isFinished: { _ in false }, now: now)
        #expect(going.piece?.id == songs[0].id)
    }

    @Test func theNextPieceIsNotOutgrown() {
        let songs = SongLibrary.loadBundled().songs
        let states = MapProgress.states(history: .init(), now: now)
        let tune = SongDemands(demands: [], stage: 1, stageSource: .published)
        let piece = SongDemands(demands: ["octaves", "leaps", "eighths"].map { .init(thing: $0, bars: [1]) }, stage: 3, stageSource: .published)
        let next = { MapPlan.nextPiece(songs: [(songs[0], tune), (songs[1], piece)], stage: $0, states: states, lastSongID: nil) { _ in false }?.score.id }
        #expect(next(3) == songs[1].id)
        #expect(next(2) == songs[0].id, "never above the learner's stage")
    }

    @Test func theLongestWaitingIsShownFirst() {
        let states = MapProgress.states(history: .init(passed: [MapProgress.recordKey("quarters"): day(-40), MapProgress.recordKey("eighths"): day(-60)]), now: now)
        #expect(MapProgress.toShow(states: states, now: now).map(\.id) == ["eighths", "quarters"])
    }
}
