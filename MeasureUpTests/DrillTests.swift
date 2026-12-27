import Testing
@testable import MeasureUp

struct DrillTests {
    /// What the song screen relies on, like the songs' own rules in docs/CONTENT.md.
    @Test(arguments: Drill.all)
    func canBePlayedOnTheSongScreen(drill: Drill) {
        let score = drill.score
        #expect(Key(name: score.key) != nil)
        for hand in [ScoreEvent.Hand.right, .left] {
            let events = score.events.filter { $0.hand == hand }.sorted { $0.start < $1.start }
            #expect(!events.isEmpty)
            for (event, next) in zip(events, events.dropFirst()) {
                #expect(event.start + event.beats <= next.start, "\(drill) two notes at \(event.start)")
            }
            for event in events {
                #expect([0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4].contains(event.beats), "\(drill) \(event.beats) beats at \(event.start)")
                #expect(score.bar(atBeat: event.start) == score.bar(atBeat: event.start + event.beats - 0.001), "\(drill) crosses a bar line")
                #expect(event.midi.allSatisfy { (21...108).contains($0) })
            }
        }
    }

    @Test func idsAreUnique() {
        let ids = Drill.all.map(\.id) + TechniqueExercise.allCases.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func gMajorOverTwoOctaves() {
        let right = Drill(pattern: .scale2, key: "G").score.events.filter { $0.hand == .right }.prefix(15)
        #expect(right.flatMap(\.midi) == [67, 69, 71, 72, 74, 76, 78, 79, 81, 83, 84, 86, 88, 90, 91])
        #expect(right.map(\.finger) == [1, 2, 3, 1, 2, 3, 4, 1, 2, 3, 1, 2, 3, 4, 5])
    }

    /// The thumb never plays a black key in a scale.
    @Test(arguments: Drill.all.filter { $0.pattern == .scale2 || $0.pattern == .scale4 })
    func theThumbStaysOnWhiteKeys(drill: Drill) {
        #expect(drill.score.events.allSatisfy { $0.finger != 1 || !Note.isBlack($0.midi[0]) }, "\(drill)")
    }

    @Test func leftHandStartsWithTheLittleFinger() {
        let left = Drill(pattern: .scale4, key: "C").score.events.filter { $0.hand == .left }.prefix(9)
        #expect(left.map(\.finger) == [5, 4, 3, 2, 1, 3, 2, 1, 4])
    }
}
