import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct TodayPlanTests {
    static let today = Date(timeIntervalSince1970: 1_800_000_000)
    static let newLearner = PathProgress.states(lastPassed: [:])

    @Test func aNewLearnerGetsAWarmUpGameAndTheFirstTest() {
        let items = TodayPlan.items(states: Self.newLearner, song: nil)
        let test = Skill.all.first { Self.newLearner[$0.id] == .next }!
        #expect(items.count == 2)
        #expect(items.last == .test(test.id))
        guard case .warmUp = items.first else { Issue.record("starts with \(items)"); return }
    }

    @Test func theSongSitsBetweenWarmUpAndTest() {
        let items = TodayPlan.items(states: Self.newLearner, song: PathProgressTests.waltz)
        #expect(items.count == 3)
        #expect(items[1] == .song(PathProgressTests.waltz))
    }

    @Test func aRetestComesBeforeTheNextSkills() {
        let skill = Skill.all[0]
        let states = [skill.id: PathProgress.State.checkAgain, Skill.all[1].id: .next]
        #expect(TodayPlan.items(states: states, song: nil).last == .test(skill.id))
    }

    @Test func thePieceLeadsTheDay() {
        let piece = PathProgress.Piece(score: PathProgressTests.duet, hands: .right, missing: ["quarters", "hands-together"])
        let items = TodayPlan.items(states: Self.newLearner, piece: piece, song: PathProgressTests.waltz)
        #expect(items == [.warmUp(.rhythmTap, level: 0), .song(PathProgressTests.duet), .test("hands-together")])
    }

    @Test func anExerciseWarmUpIsPlayedLikeASongAndKeptInThePlan() {
        let piece = PathProgress.Piece(score: PathProgressTests.duet, hands: .right, missing: ["scale"])
        let items = TodayPlan.items(states: Self.newLearner, piece: piece, song: nil)
        #expect(items.first == .song(TechniqueExercise.scale.score))
        #expect(items.first?.skill?.id == "scale")
        let record = TodayPlan.record(items, on: Self.today)
        #expect(TodayPlan.saved(record, on: Self.today, songs: [PathProgressTests.duet]) == items)
    }

    @Test func thePlanIsKeptForItsDayOnly() {
        let songs = [PathProgressTests.waltz]
        let items = TodayPlan.items(states: Self.newLearner, song: PathProgressTests.waltz)
        let record = TodayPlan.record(items, on: Self.today)
        #expect(TodayPlan.saved(record, on: Self.today, songs: songs) == items)
        #expect(TodayPlan.saved(record, on: Self.today.addingTimeInterval(86_400), songs: songs) == nil)
        #expect(TodayPlan.saved("", on: Self.today, songs: songs) == nil)
    }

    @Test func thePlanIsKeptForTheLearnersOwnDayNotTheDayInUTC() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 23, minute: 30))!
        let songs = [PathProgressTests.waltz]
        let items = TodayPlan.items(states: Self.newLearner, song: PathProgressTests.waltz)
        let record = TodayPlan.record(items, on: evening, calendar: calendar)
        // 23:30 in New York is already the next day in UTC, and so is 08:00 the next morning.
        let nextMorning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 8))!
        #expect(TodayPlan.saved(record, on: nextMorning, calendar: calendar, songs: songs) == nil)
        let earlierThatEvening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 18))!
        #expect(TodayPlan.saved(record, on: earlierThatEvening, calendar: calendar, songs: songs) == items)
    }

    @Test func aFullDayKeepsThePlanAndThenTheLatestNotes() {
        let notes = Array(1...12)
        #expect(TodayPlan.fitting(notes, room: 4, keepingFirst: 3) == [1, 2, 3, 12])
        #expect(TodayPlan.fitting(notes, room: 4) == [9, 10, 11, 12])
        #expect(TodayPlan.fitting(Array(1...3), room: 4, keepingFirst: 3) == [1, 2, 3])
        #expect(TodayPlan.fitting(notes, room: 2, keepingFirst: 3) == [1, 2, 3], "the plan always keeps its place")
    }

    @Test func aPlanWithASongNoLongerInTheLibraryIsMadeAgain() {
        let items = TodayPlan.items(states: Self.newLearner, song: PathProgressTests.waltz)
        let record = TodayPlan.record(items, on: Self.today)
        #expect(TodayPlan.saved(record, on: Self.today, songs: []) == nil)
    }

    @Test func anItemIsDoneOnlyWithAFinishedRoundRunOrPass() {
        let warmUp = TodayItem.warmUp(.noteReading, level: 0)
        let song = TodayItem.song(PathProgressTests.waltz)
        let plays = [PlayRecord(date: Self.today, item: warmUp.key, result: 0.9)]
        #expect(TodayPlan.result(of: warmUp, plays: plays, passedToday: []) == 0.9)
        #expect(TodayPlan.result(of: song, plays: plays, passedToday: []) == nil)
        #expect(TodayPlan.result(of: .test("treble"), plays: plays, passedToday: []) == 0.9, "the treble test is a Note Reading round")
        #expect(TodayPlan.result(of: .test("five-finger-right"), plays: plays, passedToday: ["five-finger-right"]) == 1)
    }

    @Test func aDayOnTheMapIsReviewThenNewThenThePiece() {
        let things = LearningMap.bundled.things
        let items = TodayPlan.items(MapPlan(review: things[0], learn: things[1], piece: PathProgressTests.waltz))
        #expect(items == [.thing(things[0].id), .thing(things[1].id), .song(PathProgressTests.waltz)])
        #expect(TodayPlan.saved(TodayPlan.record(items, on: Self.today), on: Self.today, songs: [PathProgressTests.waltz]) == items)
    }

    @Test func aThingCountsForTheDayOncePractisedNotWhenSeen() {
        let id = LearningMap.bundled.things[0].id
        func plays(_ step: LearningStep) -> [PlayRecord] { [PlayRecord(date: Self.today, item: step.key(for: id), result: 1)] }
        #expect(TodayPlan.result(of: .thing(id), plays: plays(.see), passedToday: []) == nil)
        #expect(TodayPlan.result(of: .thing(id), plays: plays(.practise), passedToday: []) == 1)
        #expect(TodayItem(key: LearningStep.see.key(for: id), songs: []) == nil)
        #expect(TodayItem(key: LearningStep.show.key(for: id), songs: []) == .thing(id))
    }
}
