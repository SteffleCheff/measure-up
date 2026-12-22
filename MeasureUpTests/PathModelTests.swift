import Foundation
import Testing
@testable import MeasureUp

struct PathModelTests {
    private static func model(passed: [String: Date] = [:], lastSongID: String = "", learned: ((id: String, day: Date)) -> Void = { _ in }) -> PathModel {
        let model = PathModel()
        model.refresh(songs: [PathProgressTests.waltz, PathProgressTests.duet], plays: [], passed: passed, lastSongID: lastSongID) { _ in false }.forEach(learned)
        return model
    }

    @Test func aNewLearnerStartsWithSomethingToLearnAndAPiece() {
        let model = Self.model()
        #expect(model.stage == 1)
        #expect(model.learnedCount == 0)
        #expect(model.today.learn == model.upNext.first)
        #expect(model.today.learn != nil && model.today.piece != nil)
    }

    @Test func theNextSongIsNeverTheOnePlayedNow() {
        #expect(Self.model(lastSongID: PathProgressTests.waltz.id).nextSong?.id == PathProgressTests.duet.id)
    }

    @Test func whatTheOldPathPassedIsReportedOnceToBeSaved() throws {
        let thing = try #require(LearningMap.bundled.things.first { $0.was?.count == 1 })
        let day = Date.now.addingTimeInterval(-86_400)
        var saved: [String: Date] = [try #require(thing.was?.first): day]
        let model = Self.model(passed: saved) { saved[MapProgress.recordKey($0.id)] = $0.day }
        #expect(model.state(of: thing).isLearned)
        #expect(saved[MapProgress.recordKey(thing.id)] == day)
        var again = 0
        _ = Self.model(passed: saved) { if $0.id == thing.id { again += 1 } }
        #expect(again == 0)
    }

    @Test func theSongsOfAStageComeNearestFirst() {
        let model = Self.model()
        for stage in 1...8 {
            let missing = model.songs(inStage: stage).map { model.distance(to: $0).missing.count }
            #expect(missing == missing.sorted())
        }
        #expect((1...8).flatMap(model.songs(inStage:)).count == 2)
    }
}
