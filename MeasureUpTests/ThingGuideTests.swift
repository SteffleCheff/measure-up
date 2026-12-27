import Foundation
import Testing
@testable import MeasureUp

struct ThingGuideTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let map = LearningMap.bundled

    @Test func everyStageWithThingsHasATuneWithOneNoteForEachThing() {
        for stage in 1...6 {
            let count = Self.map.things(inStage: stage).count
            let tune = StageTune.all[stage]
            #expect(tune?.names.count == count, "stage \(stage)")
            #expect(tune?.steps.count == count, "stage \(stage)")
            #expect(tune?.score(stage: stage).events.count == count, "stage \(stage)")
            #expect(tune?.steps.allSatisfy { (-7...15).contains($0) } == true, "stage \(stage) stays near the staff")
        }
    }

    @Test func aTuneSitsOnTheRightLines() {
        // E4 is the bottom line, and Ode to Joy needs no other octave.
        #expect(StageTune.all[1]?.steps.prefix(4) == [0, 0, 1, 2])
    }

    @Test func aNewThingIsSeenThenTriedThenPractised() throws {
        let thing = try #require(Self.map.things.first { thing in
            let steps = LearningSteps.steps(for: thing.id)
            return steps?.demo != nil && steps?.practice?.compactMap(Practice.init(key:)).isEmpty == false
        })
        func action(_ progress: ThingProgress) -> ThingGuide.Action {
            ThingGuide(thing: thing, plays: [], songs: [], states: [thing.id: progress]).action(now: Self.now)
        }
        #expect(action(ThingProgress()) == .hear)
        #expect(action(ThingProgress(state: .started, done: [.see])) == .play(.attempt))
        guard case .practise = action(ThingProgress(state: .started, done: [.see, .attempt])) else { Issue.record("no practice"); return }
        let later = Self.now.addingTimeInterval(86_400)
        #expect(action(ThingProgress(state: .resting(until: later), done: [.see, .attempt, .practise])) == .wait(until: later))
        guard case .practise = action(ThingProgress(state: .resting(until: Self.now), done: [.see, .attempt, .practise])) else { Issue.record("not shown again"); return }
        #expect(action(ThingProgress(state: .learned, done: Set(LearningStep.allCases))) == .nothing)
    }

    @Test func everyThingAlwaysOffersSomethingToDoUntilItIsLearned() {
        for thing in Self.map.things {
            for progress in [ThingProgress(), ThingProgress(state: .started, done: [.see]), ThingProgress(state: .started, done: [.see, .attempt]), ThingProgress(state: .due)] {
                #expect(ThingGuide(thing: thing, plays: [], songs: [], states: [thing.id: progress]).action(now: Self.now) != .nothing, "\(thing.id)")
            }
        }
    }

    @Test func practiceGoesOnWithWhatIsNotPassedYet() throws {
        let thing = try #require(Self.map.things.first { (LearningSteps.steps(for: $0.id)?.practice ?? []).compactMap(Practice.init(key:)).filter { if case .game = $0 { true } else { false } }.count > 1 })
        let practices = (LearningSteps.steps(for: thing.id)?.practice ?? []).compactMap(Practice.init(key:))
        let first = try #require(practices.first)
        guard case .game = first else { return }
        let guide = ThingGuide(thing: thing, plays: [PlayRecord(date: Self.now, item: first.id, result: 1)], songs: [], states: [:])
        #expect(guide.passed == [first.id])
        #expect(guide.practise == .practise(practices[1]))
    }

    @Test func thePieceToUseItInHasTheFewestThingsMissing() {
        let thing = Self.map.things[0], other = Self.map.things[1]
        let hard = SongDemands(demands: [.init(thing: thing.id, bars: [1]), .init(thing: other.id, bars: [2])], stage: 1, stageSource: .estimate)
        let near = SongDemands(demands: [.init(thing: thing.id, bars: [3, 4, 5, 6, 9])], stage: 2, stageSource: .estimate)
        let guide = ThingGuide(thing: thing, plays: [], songs: [(PathProgressTests.waltz, hard), (PathProgressTests.duet, near)], states: [:])
        #expect(guide.use == .use(PathProgressTests.duet.id, bars: 3...6))
        let far = SongDemands(demands: near.demands, stage: thing.stage + 2, stageSource: .published)
        #expect(ThingGuide(thing: thing, plays: [], songs: [(PathProgressTests.duet, far)], states: [:]).use == nil, "a piece far above it is no use yet")
    }

    @Test func aGoalCanBeFurtherAheadThanTheUsualPracticePiece() throws {
        let thing = try #require(Self.map.thing("five-fingers"))
        let score = try #require(SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter })
        let demands = SongDemands(demands: [.init(thing: thing.id, bars: [1, 2, 3, 4])], stage: 4, stageSource: .published)
        let guide = ThingGuide(thing: thing, plays: [], songs: [(score, demands)], states: [:], preferredSong: score.id)
        #expect(guide.goalPassage?.bars == 1...4)
        #expect(guide.goalPassage?.cue?.contains("middle C") == true)
        #expect(guide.use == .use(score.id, bars: 1...4))
    }

    @Test func aTeachingExampleDoesNotCreateATimedRequirement() throws {
        let thing = try #require(Self.map.thing("chords-under-tune"))
        let score = try #require(SongLibrary.loadBundled().songs.first { $0.id == "mary-had-a-little-lamb" })
        let guide = ThingGuide(thing: thing, plays: [], songs: [(score, SongDemands(score: score))], states: [:], preferredSong: score.id)
        #expect(guide.goalPassage?.bars == 7...8)
        #expect(guide.use == nil)
    }

    @Test func aFirstTryAlwaysCountsAndALaterOneHasToBeNearlyClean() {
        #expect(ThingGuide.isGoodEnough([3, 1], for: .attempt))
        #expect(!ThingGuide.isGoodEnough([1, 0, 0, 0], for: .practise))
        #expect(ThingGuide.isGoodEnough([1] + Array(repeating: 0, count: 9), for: .show))
    }

    @Test func findsTheLongestRunOfKnownBars() {
        func distance(_ bars: [Int]) -> SongDistance {
            SongDistance(demands: SongDemands(demands: bars.isEmpty ? [] : [.init(thing: "thumb-under", bars: bars)], stage: 3, stageSource: .estimate), states: [:])
        }
        #expect(distance([3, 9]).knownBars(of: 10) == 4...8)
        #expect(distance([1]).knownBars(of: 8) == 2...8)
        #expect(distance([1, 2]).knownBars(of: 2) == nil)
        #expect(distance([]).knownBars(of: 8) == nil)
    }

    @Test func namesBars() {
        #expect(SongDistance.text(for: [21], of: 32) == "Bar 21")
        #expect(SongDistance.text(for: [3, 4, 5], of: 32) == "Bars 3 to 5")
        #expect(SongDistance.text(for: [3, 9], of: 32) == "2 bars")
        #expect(SongDistance.text(for: [1, 2], of: 2) == "Every bar")
    }
}
