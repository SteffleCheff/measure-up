import Foundation
import Testing
@testable import MeasureUp

struct TechniqueExerciseTests {
    /// The rules of docs/CONTENT.md that the song screen relies on.
    @Test(arguments: TechniqueExercise.allCases)
    func followsTheContentRules(exercise: TechniqueExercise) {
        let score = exercise.score
        for hand in [ScoreEvent.Hand.right, .left] {
            let events = score.events.filter { $0.hand == hand }.sorted { $0.start < $1.start }
            for (event, next) in zip(events, events.dropFirst()) {
                #expect(event.start + event.beats <= next.start, "\(exercise) one voice per hand at \(event.start)")
            }
            for event in events {
                #expect([0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4].contains(event.beats))
                #expect(score.bar(atBeat: event.start) == score.bar(atBeat: event.start + event.beats - 0.001), "\(exercise) crosses a bar line")
                #expect(event.midi.allSatisfy { hand == .right ? (55...96).contains($0) : (28...67).contains($0) })
            }
        }
        #expect(!ScoreMoment.moments(in: score, bars: 1...score.barCount, hands: .both).isEmpty)
    }

    @Test func oneHandAfterTheOther() {
        let events = TechniqueExercise.scale.score.events
        let rightEnd = events.filter { $0.hand == .right }.map { $0.start + $0.beats }.max()!
        #expect(events.filter { $0.hand == .left }.map(\.start).min() == rightEnd)
    }

    @Test func handsTogether() {
        let starts = { (hand: ScoreEvent.Hand) in TechniqueExercise.scaleHandsTogether.score.events.filter { $0.hand == hand }.map(\.start) }
        #expect(starts(.right) == starts(.left))
    }

    @Test func chromaticGoesUpAndDownAnOctave() {
        let right = TechniqueExercise.chromatic.score.events.filter { $0.hand == .right }.flatMap(\.midi)
        #expect(right.count == 25)
        #expect(right.first == 60 && right[12] == 72 && right.last == 60)
    }

    @Test func cKeepsItsIdsAndOtherKeysAddTheirName() {
        #expect(TechniqueExercise.scale.score.id == "exercise-scale")
        #expect(TechniqueExercise(pattern: .arpeggio, key: .eMinor).score.id == "exercise-arpeggio-Em")
        #expect(Set(TechniqueExercise.allCases.map(\.id)).count == TechniqueExercise.allCases.count)
    }

    /// The right hand going up, with its fingers, for each key.
    @Test(arguments: [
        (TechniqueExercise.ExerciseKey.c, [60, 62, 64, 65, 67, 69, 71, 72], [1, 2, 3, 1, 2, 3, 4, 5]),
        (.g, [55, 57, 59, 60, 62, 64, 66, 67], [1, 2, 3, 1, 2, 3, 4, 5]),
        (.d, [62, 64, 66, 67, 69, 71, 73, 74], [1, 2, 3, 1, 2, 3, 4, 5]),
        (.f, [65, 67, 69, 70, 72, 74, 76, 77], [1, 2, 3, 4, 1, 2, 3, 4]),
        (.aMinor, [57, 59, 60, 62, 64, 65, 68, 69], [1, 2, 3, 1, 2, 3, 4, 5]),
        (.eMinor, [64, 66, 67, 69, 71, 72, 75, 76], [1, 2, 3, 1, 2, 3, 4, 5]),
        (.dMinor, [62, 64, 65, 67, 69, 70, 73, 74], [1, 2, 3, 1, 2, 3, 4, 5]),
    ])
    func scaleOfEachKey(key: TechniqueExercise.ExerciseKey, notes: [Int], fingers: [Int]) {
        let events = TechniqueExercise(pattern: .scale, key: key).score.events
        let right = events.filter { $0.hand == .right }, left = events.filter { $0.hand == .left }
        #expect(right.prefix(8).flatMap(\.midi) == notes)
        #expect(right.prefix(8).map(\.finger) == fingers)
        #expect(right.suffix(8).map(\.finger) == fingers.reversed(), "down with the same fingers")
        #expect(left.prefix(8).flatMap(\.midi) == notes.map { $0 - 12 })
        #expect(left.prefix(8).map(\.finger) == [5, 4, 3, 2, 1, 3, 2, 1])
    }

    @Test func arpeggiosAreMajorOrMinor() {
        let notes = { (key: TechniqueExercise.ExerciseKey) in
            TechniqueExercise(pattern: .arpeggio, key: key).score.events.filter { $0.hand == .right }.prefix(4).flatMap(\.midi)
        }
        #expect(notes(.c) == [60, 64, 67, 72])
        #expect(notes(.f) == [65, 69, 72, 77])
        #expect(notes(.dMinor) == [62, 65, 69, 74])
        let left = TechniqueExercise(pattern: .arpeggio, key: .g).score.events.filter { $0.hand == .left }.prefix(4).map(\.finger)
        #expect(left == [5, 4, 2, 1])
    }
}
