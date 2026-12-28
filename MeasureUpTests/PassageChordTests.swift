import Foundation
import Testing
@testable import MeasureUp

/// The teacher's rules in music with chords. The app itself still judges only Au clair de la lune.
struct PassageChordTests {
    /// The hard places of two songbook pieces.
    private static let places: [(song: String, bar: Int, entry: Attempt.Entry)] = [
        ("gymnopedie-1", 1, .start), ("gymnopedie-1", 2, .join), ("gymnopedie-1", 5, .start), ("gymnopedie-1", 17, .join),
        ("gymnopedie-1", 37, .start), ("gymnopedie-1", 37, .join),
        ("fur-elise", 13, .start), ("fur-elise", 16, .join), ("fur-elise", 26, .start), ("fur-elise", 26, .join),
        ("fur-elise", 31, .start), ("fur-elise", 31, .join), ("fur-elise", 83, .join)
    ]
    private static let songs = SongLibrary.loadBundled().songs

    /// A take that reaches the first step of the bar with the press at `index`.
    private struct Played {
        let score: Score
        let bar: Int
        let index: Int
        var take: Take

        init(_ score: Score, bar: Int, _ entry: Attempt.Entry, reversed: Bool = false) {
            self.score = score
            self.bar = bar
            let bars = (entry == .start ? bar : max(1, bar - 4))...min(bar + 4, score.barCount)
            take = Take(scoreID: score.id, date: .now, bars: bars, hands: .both, tempo: nil, isExercise: false)
            let moments = ScoreMoment.moments(in: score, bars: bars, hands: .both)
            take.presses = moments.flatMap { moment -> [Take.Press] in
                let notes = moment.notes.sorted()
                return (reversed ? notes.reversed() : notes).enumerated().map {
                    Take.Press(note: $1, time: Int((moment.start - moments[0].start) * 1200) + $0 * 10, source: .midi)
                }
            }
            index = moments.prefix { score.bar(atBeat: $0.start) < bar }.reduce(0) { $0 + $1.notes.count }
        }

        /// Adds keys before the press at `index`, 300 ms apart, and moves the rest back.
        mutating func insert(_ notes: [Int], before index: Int) {
            let time = take.presses[index].time
            wait(notes.count * 300, before: index)
            take.presses.insert(contentsOf: notes.enumerated().map { .init(note: $1, time: time + $0 * 300, source: .midi) }, at: index)
        }

        mutating func wait(_ milliseconds: Int, before index: Int) {
            for i in take.presses.indices.dropFirst(index) {
                take.presses[i] = .init(note: take.presses[i].note, time: take.presses[i].time + milliseconds, source: .midi)
            }
        }

        func result() -> Attempt? { PassageTeacher.attempts(at: [bar], in: take, score: score).first }
    }

    private func expect(_ played: Played, _ result: Attempt.Result, _ reason: Attempt.Reason, sourceLocation: SourceLocation = #_sourceLocation) {
        let attempt = played.result()
        #expect(attempt?.result == result, "\(played.score.id) \(played.bar)", sourceLocation: sourceLocation)
        #expect(attempt?.reason == reason, "\(played.score.id) \(played.bar)", sourceLocation: sourceLocation)
    }

    private func played(_ place: (song: String, bar: Int, entry: Attempt.Entry), reversed: Bool = false) throws -> Played {
        Played(try #require(Self.songs.first { $0.id == place.song }), bar: place.bar, place.entry, reversed: reversed)
    }

    /// A and B flat of the top octave are in none of these pieces.
    private let wrongKeys = [105, 106]

    @Test func perfectPlayingIsCleanAtTheHardPlaces() throws {
        for place in Self.places {
            for reversed in [false, true] {
                let played = try played(place, reversed: reversed)
                #expect(played.result() == Attempt(bar: place.bar, entry: place.entry, result: .clean, reason: .firstTry), "\(place)")
            }
        }
    }

    @Test func twoWrongKeysThenAStopIsBroken() throws {
        for place in Self.places {
            var stops = try played(place)
            stops.insert(wrongKeys, before: stops.index)
            stops.take.presses.removeSubrange((stops.index + 2)...)
            expect(stops, .broken, .stopped)
        }
    }

    @Test func aLongStopBeforeAJoinIsFound() throws {
        for place in Self.places where place.entry == .join {
            var waits = try played(place)
            waits.wait(12_000, before: waits.index)
            expect(waits, .recovered, .longGap)
        }
    }

    @Test func aRestartAfterTroubleIsRecovered() throws {
        for place in Self.places {
            var over = try played(place)
            let again = over.take.presses
            over.take.presses.removeSubrange((over.index + 1)...)
            // Stuck after the first key, then once more from the beginning of the take.
            over.insert(wrongKeys, before: over.index)
            let time = over.take.presses.last!.time + 1000
            over.take.presses += again.map { .init(note: $0.note, time: $0.time + time, source: .midi) }
            #expect(over.result()?.result == .recovered, "\(place)")
        }
    }

    /// The bass note before these bars belongs to the chord before it. A key of that chord is still a wrong key here.
    @Test(arguments: [64, 75])
    func aKeyOfTheChordBeforeIsWrong(bar: Int) throws {
        let song = try #require(Self.songs.first { $0.id == "fur-elise" })
        let moments = ScoreMoment.moments(in: song, bars: 1...song.barCount, hands: .both)
        let first = try #require(moments.firstIndex { song.bar(atBeat: $0.start) == bar })
        let near = moments[(first - 1)...(first + 1)].reduce(into: Set<Int>()) { $0.formUnion($1.notes) }
        let keys = moments[first - 2].notes.subtracting(near)
        #expect(!keys.isEmpty)
        for key in keys {
            var wrong = Played(song, bar: bar, .join)
            wrong.insert([key], before: wrong.index)
            expect(wrong, .recovered, .wrongKey)
        }
    }

    // MARK: Invented music

    private func score(_ steps: [(start: Double, notes: [Int])]) -> Score {
        Score(id: "invented", title: "", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: 60,
              events: steps.map { ScoreEvent(start: $0.start, beats: 0.1, midi: $0.notes, hand: .right, finger: nil) })
    }

    @Test func wrongAndMissingKeysOfAChord() {
        let chords = score((0..<8).map { (start: Double($0), notes: $0.isMultiple(of: 2) ? [60, 64, 67] : [62, 65, 69]) })
        // Three keys per step.
        var inside = Played(chords, bar: 2, .start)
        inside.insert([61], before: 1)
        expect(inside, .recovered, .wrongKey)
        var instead = Played(chords, bar: 2, .start)
        instead.take.presses[1] = .init(note: 63, time: 10, source: .midi)
        expect(instead, .recovered, .wrongKey)
        for index in [1, 4] {
            var missing = Played(chords, bar: 2, .start)
            missing.take.presses.remove(at: index)
            expect(missing, .notSure, .chordIncomplete)
        }
        var stops = Played(chords, bar: 2, .start)
        stops.take.presses.removeSubrange(11...)
        expect(stops, .notSure, .stopped)
        stops.insert([61, 63], before: 0)
        expect(stops, .broken, .stopped)
    }

    @Test func aStopInsideAChordIsTrouble() throws {
        let gaps: [(Int, Attempt.Result, Attempt.Reason)] = [
            (80, .clean, .firstTry), (2400, .clean, .firstTry), (12_000, .recovered, .longGap), (16_000, .notSure, .gapTooLong)
        ]
        // Bar 37 of Gymnopédie and bar 26 of Für Elise begin with two keys.
        for place in Self.places where [26, 37].contains(place.bar) {
            for gap in gaps {
                var stops = try played(place)
                stops.wait(gap.0, before: stops.index + 1)
                expect(stops, gap.1, gap.2)
            }
        }
    }

    @Test func strikingAChordAgainIsNoMistake() throws {
        for place in Self.places where [26, 37].contains(place.bar) {
            for again in [[0], [1], [0, 1]] {
                for wrong in [[], [105]] {
                    var repeated = try played(place)
                    let chord = repeated.take.presses[repeated.index...].prefix(2)
                    repeated.take.presses.insert(contentsOf: again.map {
                        let press = chord[chord.startIndex + $0]
                        return .init(note: press.note, time: press.time + 100, source: .midi)
                    }, at: repeated.index + 2)
                    repeated.insert(wrong, before: repeated.index)
                    expect(repeated, wrong.isEmpty ? .clean : .recovered, wrong.isEmpty ? .firstTry : .wrongKey)
                }
            }
        }
    }

    @Test func aSingleKeyAfterItsChordCanBeStruckAgain() {
        let chords = score([(0, [60, 64, 67]), (1, [60]), (2, [62, 65]), (3, [64]), (4, [65])])
        for note in [60, 67] {
            var repeated = Played(chords, bar: 1, .start)
            repeated.take.presses.insert(.init(note: note, time: 200, source: .midi), at: 3)
            expect(repeated, .clean, .firstTry)
        }
    }

    @Test func theLookCoversAWholeBeat() {
        // Six steps in the first beat, then one per beat.
        var steps: [(start: Double, notes: [Int])] = []
        for index in 0..<6 { steps.append((Double(index) / 6, [60 + index])) }
        for beat in 1..<8 { steps.append((Double(beat), [70 + beat])) }
        let fast = score(steps)
        expect(Played(fast, bar: 1, .start), .clean, .firstTry)
        var slip = Played(fast, bar: 1, .start)
        slip.take.presses[5] = .init(note: 50, time: slip.take.presses[5].time, source: .midi)
        expect(slip, .notSure, .laterSlip)
        slip = Played(fast, bar: 1, .start)
        slip.take.presses[6] = .init(note: 50, time: slip.take.presses[6].time, source: .midi)
        expect(slip, .clean, .firstTry)
    }
}
