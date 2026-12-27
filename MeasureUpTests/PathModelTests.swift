import Foundation
import Testing
@testable import MeasureUp

struct PathModelTests {
    private static func model(passed: [String: Date] = [:], lastSongID: String = "", learned: ((id: String, day: Date)) -> Void = { _ in }) async -> PathModel {
        let model = PathModel(), songs = [PathProgressTests.waltz, PathProgressTests.duet]
        await model.read(songs)
        model.refresh(songs: songs, plays: [], passed: passed, lastSongID: lastSongID) { _ in false }.forEach(learned)
        return model
    }

    @Test func aNewLearnerStartsWithSomethingToLearnAndAPiece() async {
        let model = await Self.model()
        #expect(model.stage == 1)
        #expect(model.learnedCount == 0)
        #expect(model.today.learn == model.upNext.first)
        #expect(model.today.learn != nil && model.today.piece != nil)
    }

    @Test func theNextSongIsNeverTheOnePlayedNow() async {
        let next = await Self.model(lastSongID: PathProgressTests.waltz.id)
        #expect(next.nextSong?.id == PathProgressTests.duet.id)
    }

    @Test func whatTheOldPathPassedIsReportedOnceToBeSaved() async throws {
        let thing = try #require(LearningMap.bundled.things.first { $0.was?.count == 1 })
        let day = Date.now.addingTimeInterval(-86_400)
        var saved: [String: Date] = [try #require(thing.was?.first): day]
        let model = await Self.model(passed: saved) { saved[MapProgress.recordKey($0.id)] = $0.day }
        #expect(model.state(of: thing).isLearned)
        #expect(saved[MapProgress.recordKey(thing.id)] == day)
        var again = 0
        _ = await Self.model(passed: saved) { if $0.id == thing.id { again += 1 } }
        #expect(again == 0)
    }

    @Test func theSongsOfAStageComeNearestFirst() async {
        let model = await Self.model()
        for stage in 1...8 {
            let missing = model.songs(inStage: stage).map { model.distance(to: $0).missing.count }
            #expect(missing == missing.sorted())
        }
        #expect((1...8).flatMap(model.songs(inStage:)).count == 2)
    }

    @Test func thereAreNoSongsUntilTheyAreRead() {
        let model = PathModel()
        _ = model.refresh(songs: [PathProgressTests.waltz], plays: [], passed: [:], lastSongID: "") { _ in false }
        #expect(!model.isReady && model.songs.isEmpty)
        #expect(model.today.learn != nil, "there is something to learn at once")
    }

    @Test func aSongMovesWhenTheLearnerSetsItsStage() async {
        var song = PathProgressTests.waltz
        let model = PathModel()
        for stage in [2, 5] {
            song.stage = stage
            await model.read([song])
            _ = model.refresh(songs: [song], plays: [], passed: [:], lastSongID: "") { _ in false }
            #expect(model.songs(inStage: stage).count == 1)
        }
    }
}
