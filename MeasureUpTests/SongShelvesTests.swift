import Foundation
import Testing
@testable import MeasureUp

struct SongShelvesTests {
    private static let map = LearningMap.bundled
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let known = Dictionary(uniqueKeysWithValues: map.things(inStage: 1).map {
        ($0.id, ThingProgress(state: .learned, knownSince: now.addingTimeInterval(-86_400 * 30)))
    })
    /// Things of stage 3, none of them learned.
    private static let open = map.things(inStage: 3).map(\.id)

    /// A song of eight bars that needs `things`, each in its own bar.
    private static func song(_ id: String, title: String? = nil, artist: String = "C", stage: Int = 3, needs things: [Thing.ID],
                             source: SongDemands.StageSource = .published) -> MapProgress.DemandingSong {
        let events = (0..<8).map { ScoreEvent(start: Double($0) * 4, beats: 4, midi: [60], hand: .right, finger: nil) }
        let score = Score(id: id, title: title ?? id, composer: artist, arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 90, events: events)
        let demands = things.enumerated().map { SongDemands.Demand(thing: $0.element, bars: [$0.offset + 1]) }
        return (score, SongDemands(demands: demands, stage: stage, stageSource: source))
    }

    private static func shelves(_ songs: [MapProgress.DemandingSong], states: [Thing.ID: ThingProgress] = known, plays: [PlayRecord] = [], last: String = "",
                                next: String? = nil, finished: Set<String> = []) -> SongShelves {
        SongShelves(songs: songs, states: states, plays: plays, lastSongID: last, nextSongID: next, isFinished: { finished.contains($0.id) }, now: now)
    }

    @Test func eachSongIsInOneGroup() {
        let shelves = Self.shelves([Self.song("a", needs: []), Self.song("b", needs: Array(Self.open.prefix(3))), Self.song("c", needs: Array(Self.open.prefix(4)))])
        #expect(shelves.ready.map(\.id) == ["a"])
        #expect(shelves.near.map(\.id) == ["b"])
        #expect(shelves.laterCount == 1)
        #expect(shelves.hasNear)
    }

    @Test func aFinishedSongIsReadyWhateverTheMapSays() {
        let shelves = Self.shelves([Self.song("a", needs: Self.open)], last: "a", finished: ["a"])
        #expect(shelves.ready.map(\.id) == ["a"])
        #expect(shelves.ready[0].mark == nil, "nothing to keep going with")
        #expect(shelves.ready[0].stateText == "Ready to play" && shelves.ready[0].readyBarCount == 8)
    }

    @Test func theSongPlayedNowAndTheNextOneComeFirst() {
        let one = Array(Self.open.prefix(1)), two = Array(Self.open.prefix(2))
        let near = Self.shelves([Self.song("a", needs: one), Self.song("b", needs: two), Self.song("c", needs: two)], last: "c", next: "b").near
        #expect(near.map(\.id) == ["c", "b", "a"])
        #expect(near.map(\.mark) == [.playing, .next, nil])
        let ready = Self.shelves([Self.song("a", stage: 1, needs: []), Self.song("b", stage: 4, needs: []), Self.song("c", stage: 2, needs: [])], last: "c").ready
        #expect(ready.map(\.id) == ["c", "b", "a"], "then the furthest stage")
    }

    @Test func theSongPlayedNowStaysInSightWhenItIsFarAway() {
        let shelves = Self.shelves([Self.song("a", needs: Self.open), Self.song("b", needs: [Self.open[0]])], last: "a")
        #expect(shelves.near.map(\.id) == ["a", "b"])
        #expect(shelves.laterCount == 0)
    }

    @Test func aBeginnerSeesTheNearestSongs() {
        let songs = (4...9).map { Self.song("s\($0)", needs: Array(Self.open.prefix($0))) }
        let shelves = Self.shelves(songs, next: "s5")
        #expect(shelves.ready.isEmpty && !shelves.hasNear)
        #expect(shelves.near.map(\.id) == ["s5", "s4", "s6"])
        #expect(shelves.laterCount == 3)
    }

    @Test func aSongIsNewForAWeekOrUntilItIsPlayed() {
        let thing = Self.open[0], song = Self.song("a", needs: [thing])
        func mark(daysAgo: Double, plays: [PlayRecord] = []) -> SongShelves.Item.Mark? {
            var states = Self.known
            states[thing] = ThingProgress(state: .learned, knownSince: Self.now.addingTimeInterval(-86_400 * daysAgo))
            return Self.shelves([song], states: states, plays: plays).ready.first?.mark
        }
        #expect(mark(daysAgo: 1) == .new)
        #expect(mark(daysAgo: 8) == nil)
        #expect(mark(daysAgo: 1, plays: [PlayRecord(date: Self.now, item: "song:a", result: 0.4)]) == nil)
        #expect(Self.shelves([Self.song("a", needs: [])]).ready[0].mark == nil, "it was always ready")
    }

    @Test func theMostNeededThingIsNeededByMoreThanOneSong() throws {
        let shelves = Self.shelves([Self.song("a", needs: [Self.open[0], Self.open[1]]), Self.song("b", needs: [Self.open[1]]), Self.song("c", needs: [Self.open[2]])])
        let most = try #require(shelves.mostNeeded)
        #expect(most.thing == Self.open[1] && most.count == 2)
        #expect(Self.shelves([Self.song("a", needs: [Self.open[0]]), Self.song("b", needs: [Self.open[1]])]).mostNeeded == nil)
    }

    @Test func aStageListsItsSongsNearestFirst() {
        let shelves = Self.shelves([Self.song("a", needs: Array(Self.open.prefix(5))), Self.song("b", needs: []), Self.song("c", stage: 4, needs: [])])
        #expect(shelves.songs(inStage: 3).map(\.id) == ["b", "a"])
        #expect(shelves.songs(inStage: 8).isEmpty)
    }

    @Test func searchesTitleAndArtistIgnoringCaseAndAccents() {
        let shelves = Self.shelves([Self.song("a", title: "Für Elise", artist: "Beethoven", needs: [Self.open[0]]), Self.song("b", title: "Ode to Joy", artist: "Beethoven", needs: []),
                                    Self.song("c", title: "Minuet", artist: "Petzold", needs: [])])
        #expect(shelves.songs(matching: "fur").map(\.id) == ["a"])
        #expect(shelves.songs(matching: " BEETHOVEN ").map(\.id) == ["b", "a"], "the nearest first")
        #expect(shelves.songs(matching: "").count == 3)
        #expect(shelves.all.map(\.id) == ["a", "c", "b"], "by title")
    }

    @Test func saysWhatASongNeeds() {
        let ids = ["thumb-under", "broken-chords"]
        let item = Self.shelves([Self.song("a", needs: ids, source: .estimate)]).near[0]
        #expect(item.needsText(map: Self.map) == "To learn: thumb under and broken chords")
        #expect(item.barsText == "6 of 8 bars ready" && item.stateText == "2 to learn" && item.stageText == "About stage 3")
        let far = Self.shelves([Self.song("a", needs: ids + Self.open.filter { !ids.contains($0) }.prefix(3))], last: "a").near[0]
        #expect(far.needsText(map: Self.map).hasSuffix("and 3 more things"))
    }

    @Test func groupsWhatIsMissingByStage() {
        let two = Self.map.things(inStage: 2)[0].id, five = Self.map.things(inStage: 5).prefix(2).map(\.id)
        let distance = SongDistance(demands: Self.song("a", needs: five + [two] + [Self.map.things(inStage: 1)[0].id]).demands, states: Self.known)
        let groups = distance.missingByStage(map: Self.map)
        #expect(groups.map(\.stage) == [2, 5])
        #expect(groups.map(\.demands.count) == [1, 2])
    }

    @Test func thePathKnowsSinceWhenAThingIsKnown() throws {
        let thing = try #require(Self.map.things.first)
        let day = Self.now.addingTimeInterval(-86_400 * 2)
        let states = MapProgress.states(history: .init(passed: [MapProgress.recordKey(thing.id): day]), now: Self.now)
        #expect(states[thing.id]?.knownSince == day)
        #expect(states[Self.map.things[1].id]?.knownSince == nil)
    }
}
