import Foundation
import Testing
@testable import MeasureUp

struct LearningMapTests {
    let map = LearningMap.bundled

    @Test func theMapHasEightStagesAndUniqueThings() {
        #expect(map.stages.map(\.number) == Array(1...8))
        #expect(map.things.count == 120)
        #expect(Set(map.things.map(\.id)).count == map.things.count)
        for stage in 1...6 { #expect(!map.things(inStage: stage).isEmpty) }
        for stage in map.stages.suffix(2) { #expect(stage.goals?.isEmpty == false) }
    }

    @Test func everyOldSkillHasAPlaceOnTheMap() {
        let old = map.things.flatMap { $0.was ?? [] }
        #expect(Set(old) == Set(Skill.all.map(\.id)))
        #expect(Set(old).count == old.count)
    }

    @Test(arguments: await SongLibrary.loadBundled().songs)
    func everySongHasDemandsOnTheMap(song: Score) {
        let demands = SongDemands(score: song)
        #expect(!demands.demands.isEmpty)
        #expect((1...8).contains(demands.stage))
        let bars = 1...song.barCount
        for demand in demands.demands {
            #expect(map.thing(demand.thing)?.found != nil, "\(demand.thing)")
            #expect(!demand.bars.isEmpty && demand.bars == demand.bars.sorted())
            #expect(demand.bars.allSatisfy { bars.contains($0) })
        }
        let order = map.things.map(\.id)
        #expect(demands.things == demands.things.sorted { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! })
    }

    @Test func theStageOfASongFileWins() {
        var song = SongLibrary.loadBundled().songs[0]
        song.stage = nil
        #expect(SongDemands(score: song).stageSource == .estimate)
        song.stage = 5
        #expect(SongDemands(score: song).stage == 5)
        #expect(SongDemands(score: song).stageSource == .published)
        song.importedAt = .now
        #expect(SongDemands(score: song).stageSource == .learner)
    }

    @Test func songsUnderALicenseNameItInTheirCredit() {
        let licensed = SongLibrary.loadBundled().songs.filter { $0.license != nil }
        #expect(!licensed.isEmpty)
        for song in licensed { #expect(song.source.contains(song.license!), "\(song.id)") }
    }
}
