import Foundation
import Testing
@testable import MeasureUp

/// The teacher's rules in music with chords and with phrases that start inside a bar, also in songs without this teacher.
struct PassageChordTests {
    /// The hard places of two songbook pieces.
    private static let places: [(song: String, bar: Int, entry: Attempt.Entry)] = [
        ("gymnopedie-1", 1, .start), ("gymnopedie-1", 2, .join), ("gymnopedie-1", 5, .start), ("gymnopedie-1", 17, .join),
        ("gymnopedie-1", 37, .start), ("gymnopedie-1", 37, .join),
        ("fur-elise", 13, .start), ("fur-elise", 16, .join), ("fur-elise", 26, .start), ("fur-elise", 26, .join),
        ("fur-elise", 31, .start), ("fur-elise", 31, .join), ("fur-elise", 83, .join)
    ]
    private static let songs = SongLibrary.loadBundled().songs

    /// A take that reaches the first step of the phrase with the press at `index`.
    private struct Played {
        let score: Score
        /// Where the phrase starts.
        let beat: Double
        let bar: Int
        let index: Int
        var take: Take

        init(_ score: Score, bar: Int, _ entry: Attempt.Entry, reversed: Bool = false) {
            self.init(score, beat: score.startBeat(ofBar: bar), entry, reversed: reversed)
        }

        init(_ score: Score, beat: Double, _ entry: Attempt.Entry, reversed: Bool = false) {
            let bar = score.bar(atBeat: beat)
            self.score = score
            self.beat = beat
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
            index = moments.prefix { $0.start < beat }.reduce(0) { $0 + $1.notes.count }
        }

        /// How many keys the first step of the phrase has.
        var firstStep: Int {
            ScoreMoment.moments(in: score, bars: bar...bar, hands: .both).first { $0.start >= beat }?.notes.count ?? 0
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

        func result() -> Attempt? { PassageTeacher.attempts(at: [beat], in: take, score: score).first }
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

    /// One line-up serves all phrases of a take. The rules can run away from the main thread, so a long take need not block the screen.
    @Test func aWholePieceIsJudgedInTheBackground() async throws {
        let song = try #require(Self.songs.first { $0.id == "fur-elise" })
        let beats = song.phraseStarts().map(\.beat)
        var whole = Take(scoreID: song.id, date: .now, bars: 1...song.barCount, hands: .both, tempo: nil, isExercise: false)
        whole.presses = ScoreMoment.moments(in: song, bars: whole.bars, hands: .both).flatMap { moment in
            moment.notes.sorted().map { Take.Press(note: $0, time: Int(moment.start * 1200), source: .midi) }
        }
        // Wrong keys, and going back to the beginning.
        for index in [700, 400, 100] { whole.presses.insert(.init(note: 105, time: whole.presses[index].time, source: .midi), at: index) }
        let end = whole.presses[350].time
        let take = whole.presses.prefix(350) + whole.presses.map { .init(note: $0.note, time: $0.time + end, source: .midi) }
        whole.presses = Array(take)
        let judged = await Task.detached { [whole] in PassageTeacher.attempts(at: beats, in: whole, score: song) }.value
        #expect(judged.count == beats.count)
        for (attempt, beat) in zip(judged, beats) {
            let alone = PassageTeacher.attempts(at: [beat], in: whole, score: song).first
            #expect(alone?.result == attempt.result && alone?.reason == attempt.reason, "\(beat)")
        }
    }

    // MARK: Phrases that start inside a bar

    /// Every phrase of two songbook pieces that starts inside a bar, away from the two ends of the piece.
    private static let leadIns: [(score: Score, beat: Double)] = ["fur-elise", "schumann-traumerei"].flatMap { id in
        songs.filter { $0.id == id }.flatMap { score in
            score.phraseStarts().map(\.beat).filter {
                let bar = score.bar(atBeat: $0)
                return $0 != score.startBeat(ofBar: bar) && (2...score.barCount - 3).contains(bar)
            }.map { (score, $0) }
        }
    }

    /// The first press of each step from the start of the phrase to the next bar line.
    private func stepsOfTheLeadIn(_ played: Played) -> [Int] {
        let moments = ScoreMoment.moments(in: played.score, bars: played.bar...played.bar, hands: .both).filter { $0.start >= played.beat }
        return moments.indices.map { step in moments[..<step].reduce(played.index) { $0 + $1.notes.count } }
    }

    @Test func aSlipInTheLeadInBelongsToTheNewPhrase() {
        #expect(Self.leadIns.count == 13)
        for (score, beat) in Self.leadIns {
            for entry in Attempt.Entry.allCases {
                let clean = Played(score, beat: beat, entry)
                #expect(clean.result() == Attempt(bar: clean.bar, entry: entry, result: .clean, reason: .firstTry, beat: beat))
                for step in stepsOfTheLeadIn(clean) {
                    var slips = clean
                    slips.insert([105], before: step)
                    expect(slips, .recovered, .wrongKey)
                    var stops = clean
                    stops.insert(wrongKeys, before: step)
                    stops.take.presses.removeSubrange((step + 2)...)
                    expect(stops, .broken, .stopped)
                }
            }
        }
    }

    @Test func aSlipJustBeforeTheLeadInDoesNot() {
        for (score, beat) in Self.leadIns {
            for entry in Attempt.Entry.allCases {
                var slips = Played(score, beat: beat, entry)
                slips.take.presses[slips.index - 1] = .init(note: 105, time: slips.take.presses[slips.index - 1].time, source: .midi)
                expect(slips, .clean, .firstTry)
            }
        }
    }

    /// Stuck in the lead-in, then once more from the start of the phrase, not from a bar line.
    @Test func startingThePhraseOverIsRecovered() {
        for (score, beat) in Self.leadIns {
            for entry in Attempt.Entry.allCases {
                var over = Played(score, beat: beat, entry)
                let again = over.take.presses[over.index...]
                over.take.presses.removeSubrange((over.index + 1)...)
                over.insert(wrongKeys, before: over.index)
                let wait = over.take.presses.last!.time + 1000 - again.first!.time
                over.take.presses += again.map { .init(note: $0.note, time: $0.time + wait, source: .midi) }
                #expect(over.result()?.result == .recovered, "\(score.id) \(beat)")
            }
        }
    }

    /// Stops after the first step of the phrase, then goes back to the bar line of the same bar or to the phrase itself.
    @Test func goingBackInsideTheBarIsLikeStartingThePhraseOver() throws {
        for (score, beat) in Self.leadIns {
            for entry in Attempt.Entry.allCases {
                let whole = Played(score, beat: beat, entry)
                let barLine = try #require(whole.take.presses.firstIndex {
                    $0.time >= Int((score.startBeat(ofBar: whole.bar) - score.startBeat(ofBar: whole.take.bars.lowerBound)) * 1200)
                })
                let results = [barLine, whole.index].map { back in
                    var over = whole
                    over.take.presses.removeSubrange((whole.index + whole.firstStep)...)
                    let wait = over.take.presses.last!.time + 8000 - whole.take.presses[back].time
                    over.take.presses += whole.take.presses[back...].map { .init(note: $0.note, time: $0.time + wait, source: .midi) }
                    return over.result()?.result
                }
                #expect(results[0] != .clean, "\(score.id) \(beat)")
                #expect(results[0] == results[1], "\(score.id) \(beat)")
            }
        }
    }

    /// Stops after the first step, goes back to the bar line and stops anywhere again, without a wrong key.
    @Test func replayingTheBarIsNeverBroken() throws {
        for (score, beat) in Self.leadIns {
            let whole = Played(score, beat: beat, .start)
            let wait = whole.take.presses[whole.index].time + 1500
            for again in 1...whole.index + 5 {
                var over = whole
                over.take.presses.removeSubrange((whole.index + whole.firstStep)...)
                over.take.presses += whole.take.presses.prefix(again).map { .init(note: $0.note, time: $0.time + wait, source: .midi) }
                #expect(over.result()?.result != .broken, "\(score.id) \(beat), \(again) keys")
            }
        }
    }

    /// Stops after the first key or the first step of a phrase, goes back to the phrase or to a bar line up to four bars before
    /// it, and stops again, without a wrong key. At every phrase that can bring an offer, and at the hard places.
    @Test func goingBackAndStoppingAgainIsNeverBroken() {
        let offered = Self.songs.flatMap { score in PassageTeacher.starts(in: score).map { (score: score, beat: $0) } }
        let hard = (Self.leadIns + Self.places.map { place in
            let score = Self.songs.first { $0.id == place.song }!
            return (score, score.startBeat(ofBar: place.bar))
        }).filter { place in !offered.contains { $0.score.id == place.score.id && $0.beat == place.beat } }
        for (score, beat) in offered + hard {
            for entry in Attempt.Entry.allCases where entry == .start || score.bar(atBeat: beat) > 1 {
                let whole = Played(score, beat: beat, entry), keys = whole.take.presses
                let moments = ScoreMoment.moments(in: score, bars: whole.take.bars, hands: .both)
                let barLines = [whole.take.bars.lowerBound, whole.bar - 1, whole.bar].map { bar in
                    moments.prefix { bar > 1 && $0.start < score.startBeat(ofBar: bar) }.reduce(0) { $0 + $1.notes.count }
                }
                for back in Set(barLines + [whole.index]) where back <= whole.index {
                    let phrase = whole.index - back
                    for stop in Set([1, whole.firstStep]) {
                        for again in Set([1, 2, 3, 5, phrase, phrase + whole.firstStep]) where (1...phrase + whole.firstStep).contains(again) {
                            var over = whole
                            over.take.presses.removeSubrange((whole.index + stop)...)
                            let wait = over.take.presses.last!.time + 6000 - keys[back].time
                            over.take.presses += keys[back...].prefix(again).map { .init(note: $0.note, time: $0.time + wait, source: .midi) }
                            #expect(over.result()?.result != .broken, "\(score.id) \(beat) \(entry), back \(phrase) keys, \(stop) and \(again) keys")
                        }
                    }
                }
            }
        }
    }

    /// Two phrases of the Nocturne start in bar 17, so the bar alone does not name the place.
    @Test func twoPhrasesInOneBarAreTwoPlaces() throws {
        let song = try #require(Self.songs.first { $0.id == "chopin-nocturne-e-flat" })
        let beats = song.phraseStarts().map(\.beat).filter { song.bar(atBeat: $0) == 17 }
        #expect(beats.count == 2)
        let played = Played(song, beat: beats[1], .join)
        #expect(PassageTeacher.attempts(at: beats, in: played.take, score: song).map { $0.start(in: song) } == beats)
        let broken = beats.map { Attempt(bar: 17, entry: .join, result: .broken, reason: .stopped, beat: $0) }
        #expect(PassageTeacher.dueOffer(after: broken) == nil)
        #expect(PassageTeacher.dueOffer(after: broken + broken.suffix(1)) == broken.last?.place)
    }

    // MARK: Repeats

    /// The bars of Für Elise where each phrase counts, when the learner starts there or plays into it.
    private func places(_ entry: Attempt.Entry) throws -> [Int: Int] {
        let song = try #require(Self.songs.first { $0.id == "fur-elise" })
        let beats = song.phraseStarts().map(\.beat)
        return beats.reduce(into: [:]) { places, beat in
            let played = Played(song, beat: beat, entry)
            places[played.bar] = PassageTeacher.attempts(at: beats, in: played.take, score: song).first { $0.bar == played.bar }?.place.bar
        }
    }

    @Test func theSameMusicIsOnePlace() throws {
        let starts = try places(.start)
        #expect([1, 15, 38, 52, 96].allSatisfy { starts[$0] == 1 })
        #expect([9, 46, 90].allSatisfy { starts[$0] == 9 })
        #expect(starts[23] == 23)
    }

    /// Bar 38 has the tune of bar 15, but another way into it.
    @Test func aJoinNeedsTheSameWayIn() throws {
        let joins = try places(.join)
        #expect([15, 52, 96].allSatisfy { joins[$0] == 15 })
        #expect(joins[38] == 38)
    }

    @Test func troubleInRepeatedMusicCountsTogether() throws {
        let song = try #require(Self.songs.first { $0.id == "fur-elise" })
        let beats = song.phraseStarts().map(\.beat)
        func attempt(_ bar: Int, _ entry: Attempt.Entry, wrong: [Int]) throws -> Attempt {
            var played = Played(song, beat: try #require(beats.first { song.bar(atBeat: $0) == bar }), entry)
            played.insert(wrong, before: played.index)
            if wrong.count > 1 { played.take.presses.removeSubrange((played.index + wrong.count)...) }
            return try #require(PassageTeacher.attempts(at: beats, in: played.take, score: song).first { $0.bar == bar })
        }
        let first = try attempt(15, .join, wrong: wrongKeys), again = try attempt(52, .join, wrong: wrongKeys)
        #expect(PassageTeacher.dueOffer(after: [first]) == nil)
        #expect(PassageTeacher.dueOffer(after: [first, again]) == first.place)
        // A clean one at the repeat starts the count again, a recovered one stays silent.
        #expect(PassageTeacher.dueOffer(after: [first, try attempt(96, .join, wrong: []), again]) == nil)
        #expect(PassageTeacher.dueOffer(after: [first, try attempt(52, .join, wrong: [105])]) == nil)
        #expect(PassageTeacher.dueOffer(after: [first, try attempt(38, .join, wrong: wrongKeys)]) == nil)
        #expect(PassageTeacher.dueOffer(after: [first, try attempt(52, .start, wrong: wrongKeys)]) == nil)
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

    /// A run of six notes per beat that starts half a beat before bar 2: the look covers the beat after the last note of the lead-in.
    @Test func theLookBeginsAfterTheLeadIn() {
        var steps: [(start: Double, notes: [Int])] = [(0, [48]), (1, [50]), (2, [52]), (3, [53])]
        for index in 0..<24 { steps.append((3.5 + Double(index) / 6, [60 + index])) }
        let run = score(steps)
        for (step, result, reason) in [(3, Attempt.Result.notSure, Attempt.Reason.laterSlip), (7, .notSure, .laterSlip), (8, .clean, .firstTry)] {
            var slip = Played(run, beat: 3.5, .start)
            slip.take.presses[slip.index + step] = .init(note: 40, time: slip.take.presses[slip.index + step].time, source: .midi)
            expect(slip, result, reason)
        }
    }
}
