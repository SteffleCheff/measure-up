import Foundation
import Testing
@testable import MeasureUp

struct ThingGroupTests {
    private let map = LearningMap.bundled

    @Test func everyThingOfAStageIsInOneGroup() {
        for stage in map.stages {
            let things = map.things(inStage: stage.number), groups = ThingGroup.groups(of: things)
            #expect(groups.flatMap(\.things).map(\.id).sorted() == things.map(\.id).sorted())
            #expect(Set(groups.map(\.area)).count == groups.count)
        }
    }

    @Test func theLineSaysWhatIsLeft() throws {
        let rhythm = try #require(ThingGroup.groups(of: map.things(inStage: 1)).first { $0.area == .rhythm })
        #expect(rhythm.summary([:], next: nil) == "A steady beat, Quarter, half and whole notes, Counting in three and four")
        #expect(rhythm.summary([:], next: "steady-beat") == "Quarter, half and whole notes, Counting in three and four")
        let learned = MapProgress.states(history: .init(passed: Dictionary(uniqueKeysWithValues: rhythm.things.map { (MapProgress.recordKey($0.id), .now) })), now: .now)
        #expect(rhythm.summary(learned, next: nil) == "All learned")
        #expect(rhythm.learnedCount(learned) == 3 && rhythm.learnedCount([:]) == 0)
        // The only one left is the next one: then its name is better than an empty line.
        let last = learned.filter { $0.key != "quarters" }
        #expect(rhythm.summary(last, next: "quarters") == "Quarter, half and whole notes")
    }
}
