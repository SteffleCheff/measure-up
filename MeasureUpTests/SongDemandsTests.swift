import Foundation
import Testing
@testable import MeasureUp

struct SongDemandsTests {
    typealias Event = ScoreEvent

    /// Notes one after the other, each `beats` long.
    func line(_ midi: [Int], _ beats: Double, from start: Double = 0, hand: Event.Hand = .right, voice: Int? = nil) -> [Event] {
        midi.enumerated().map { Event(start: start + Double($0) * beats, beats: beats, midi: [$1], hand: hand, finger: nil, voice: voice) }
    }

    func chord(_ midi: [Int], at start: Double, _ beats: Double, hand: Event.Hand = .right) -> Event {
        Event(start: start, beats: beats, midi: midi, hand: hand, finger: nil)
    }

    func demands(_ events: [Event], key: String = "C", time: [Int] = [4, 4], tempo: Int = 100, marks: [ScoreMark]? = nil,
                 changes: [ScoreChange]? = nil, clefs: [ScoreClef]? = nil) -> SongDemands {
        SongDemands(score: Score(id: "test", title: "Test", composer: "", arranger: nil, source: "", key: key, timeSignature: time, tempo: tempo,
                                 changes: changes, events: events, clefs: clefs, marks: marks))
    }

    /// `count` notes of the C major scale, going up from `low`.
    func scale(_ low: Int, _ count: Int) -> [Int] {
        (0..<count).map { low + [0, 2, 4, 5, 7, 9, 11][$0 % 7] + $0 / 7 * 12 }
    }

    // MARK: Technique

    @Test func aFiveFingerTuneNeedsNothingFromLaterStages() {
        let song = demands(line([60, 62, 64, 65, 67, 65, 64, 62], 1))
        #expect(song.things == ["five-fingers", "steps-skips", "quarters", "three-four"])
        #expect(song.stage == 1)
    }

    @Test func scalesByTheirLength() {
        let six = demands(line(scale(60, 6), 0.5)), eight = demands(line(scale(60, 8), 0.5)), two = demands(line(scale(60, 15), 0.25)), four = demands(line(scale(36, 29), 0.25))
        #expect(six.things.contains("thumb-under") && !six.things.contains("one-octave-scale"))
        #expect(eight.things.contains("one-octave-scale") && !eight.things.contains("two-octave-scales"))
        #expect(two.things.contains("two-octave-scales") && !two.things.contains("four-octave-scales"))
        #expect(four.things.contains("four-octave-scales"))
    }

    @Test func aScaleInAnotherBarIsFoundThere() {
        let song = demands(line([60, 62, 64, 62], 1) + line(scale(60, 8), 0.5, from: 4) + [chord([60], at: 8, 4)])
        #expect(song.bars(for: "one-octave-scale") == [2])
        #expect(song.bars(for: "eighths") == [2])
        #expect(song.bars(for: "quarters") == [1, 3])
    }

    @Test func scalesInBothHands() {
        let octaves = demands(line(scale(60, 8), 0.5) + line(scale(48, 8), 0.5, hand: .left))
        #expect(octaves.things.contains("scales-both-hands") && !octaves.things.contains("scales-thirds-sixths"))
        let thirds = demands(line(Array(scale(60, 10).dropFirst(2)), 0.5) + line(scale(48, 8), 0.5, hand: .left))
        #expect(thirds.things.contains("scales-thirds-sixths"))
    }

    @Test func arpeggiosAndBrokenChords() {
        let small = demands(line([60, 64, 67, 72], 0.5)), long = demands(line([48, 52, 55, 60, 64, 67, 72], 0.5))
        #expect(small.things.contains("broken-chords") && !small.things.contains("arpeggios"))
        #expect(long.things.contains("arpeggios"))
        let both = demands(line([60, 64, 67, 72, 76, 79, 84], 0.5) + line([36, 40, 43, 48, 52, 55, 60], 0.5, hand: .left))
        #expect(both.things.contains("arpeggios-both"))
        #expect(demands(line([48, 55, 52, 55, 48, 55, 52, 55], 0.5, hand: .left)).things.contains("broken-chords"), "an accompaniment that goes up and down")
        #expect(demands(line([59, 62, 65, 68], 0.5)).things.contains("sevenths-technique"))
    }

    @Test func doubleNotesInARow() {
        let thirds = demands(scale(60, 6).enumerated().map { chord([$1, scale(60, 8)[$0 + 2]], at: Double($0) * 0.25, 0.25) })
        #expect(thirds.things.contains("double-thirds"))
        let octaves = demands(scale(60, 6).enumerated().map { chord([$1, $1 + 12], at: Double($0) * 0.25, 0.25) })
        #expect(octaves.things.contains("octave-scales") && octaves.things.contains("octaves"))
    }

    @Test func aWaltzBassLeaps() {
        let bars = (0..<4).flatMap { bar in
            [chord([36], at: Double(bar) * 3, 1, hand: .left)] + [1.0, 2].map { chord([60, 64, 67], at: Double(bar) * 3 + $0, 1, hand: .left) }
        }
        #expect(demands(bars, time: [3, 4]).bars(for: "leaps") == [1, 2, 3, 4])
    }

    @Test func mirroredHands() {
        let song = demands(line([60, 62, 64, 65], 1) + line([60, 59, 57, 55], 1, hand: .left))
        #expect(song.things.contains("mirror-hands"))
        #expect(!demands(line([60, 62, 64, 65], 1) + line([48, 50, 52, 53], 1, hand: .left)).things.contains("mirror-hands"))
    }

    // MARK: Rhythm

    @Test func tripletsAgainstEighths() {
        let triplets = (0..<3).map { Event(start: Double($0) / 3, beats: 1.0 / 3, midi: [60 + $0], hand: .right, finger: nil) }
        #expect(demands(triplets).things.contains("triplets"))
        #expect(!demands(triplets).things.contains("two-against-three"))
        #expect(demands(triplets + line([48, 50], 0.5, hand: .left)).things.contains("two-against-three"))
        let four = demands(triplets + line([48, 50, 52, 50], 0.25, hand: .left))
        #expect(four.things.contains("three-against-four") && !four.things.contains("two-against-three"))
        // A dotted eighth and a sixteenth over a triplet, like in the Moonlight Sonata, is neither.
        let dotted = [chord([48], at: 0, 0.75, hand: .left), chord([50], at: 0.75, 0.25, hand: .left)]
        #expect(demands(triplets + dotted).things.allSatisfy { !$0.contains("against") })
    }

    @Test func syncopationHasToComeBack() {
        let bar = { (start: Double) in [chord([60], at: start, 0.5), chord([62], at: start + 0.5, 1), chord([64], at: start + 1.5, 0.5), chord([60], at: start + 2, 2)] }
        #expect(demands(bar(0) + bar(4)).bars(for: "syncopation") == [1, 2])
        #expect(!demands(bar(0) + line([60, 62, 64, 62], 1, from: 4)).things.contains("syncopation"))
    }

    @Test func metres() {
        #expect(demands(line(scale(60, 6), 0.5), time: [6, 8]).things.contains("six-eight"))
        #expect(demands(line(scale(60, 5), 1), time: [5, 4]).things.contains("odd-metres"))
        #expect(demands(line([60, 62, 64], 1), time: [3, 4]).things.contains("three-four"))
    }

    @Test func restsTiesAndUpbeats() {
        #expect(demands(line([60], 1) + line([62], 1, from: 2)).bars(for: "rests-ties") == [1])
        #expect(demands(line([60, 62, 64, 62], 1)).bars(for: "rests-ties") == [])
        #expect(demands(line([60, 62], 1, from: 3)).bars(for: "upbeats") == [1])
    }

    // MARK: Reading and harmony

    @Test func keysByTheirSigns() {
        let tune = line([62, 64, 66, 67], 1)
        #expect(demands(tune, key: "G").things.contains("keys-one"))
        #expect(demands(tune, key: "D").things.contains("keys-two-three"))
        #expect(demands(tune, key: "E").things.contains("scales-four"))
        #expect(demands(tune, key: "Db").things.contains("keys-five-more"))
        let changed = demands(tune + line([62, 64, 66, 67], 1, from: 4), key: "G", changes: [ScoreChange(start: 4, key: "D")])
        #expect(changed.bars(for: "keys-one") == [1] && changed.bars(for: "keys-two-three") == [2] && changed.bars(for: "key-changes") == [2])
    }

    @Test func theLedgerLinesDependOnTheClef() {
        let low = line([48, 50, 52, 53], 1, hand: .left)
        #expect(!demands(low).things.contains("ledger-lines"))
        #expect(demands(low, clefs: [ScoreClef(start: 0, hand: .left, clef: .treble)]).things.contains("ledger-lines"))
        #expect(!demands(line([60, 62], 2)).things.contains("ledger-lines"), "middle C")
    }

    @Test func chordsOfAKey() {
        let chords = [[60, 64, 67], [60, 65, 69], [59, 62, 65, 67], [60, 64, 67]].enumerated().map { chord($1, at: Double($0) * 4, 4) }
        let song = demands(chords)
        #expect(song.bars(for: "one-four-five") == [1, 2, 3, 4])
        #expect(song.bars(for: "five-seven") == [3])
        #expect(song.bars(for: "inversions") == [2])
        #expect(!song.things.contains("cadences"), "only one hand plays chords")
        let full = demands(chords + [36, 41, 43, 48].enumerated().map { chord([$1, $1 + 7], at: Double($0) * 4, 4, hand: .left) })
        #expect(full.bars(for: "cadences") == [4])
    }

    @Test func aMinorSongWithTheSignatureOfItsMajorKey() {
        // A minor, E7, A minor, as the PDF importer reads it: in C major.
        let song = demands([[57, 60, 64], [56, 59, 62, 64], [57, 60, 64]].enumerated().map { chord($1, at: Double($0) * 4, 4) })
        #expect(song.bars(for: "minor-harmony") == [2])
    }

    // MARK: Voices

    @Test func aHeldNoteUnderATuneIsASecondVoice() {
        let song = demands(line([67, 69, 71, 72], 1) + [Event(start: 0, beats: 4, midi: [60], hand: .right, finger: nil, voice: 2)])
        #expect(song.bars(for: "two-voices") == [1])
        #expect(!demands(line([67, 69, 71, 72], 1)).things.contains("two-voices"))
    }

    @Test func aFugueBringsItsThemeBack() {
        let theme = [60, 59, 60, 55, 56, 60, 59, 60], rhythm = 0.5
        let up = theme.map { $0 + 7 }, down = theme.map { $0 - 12 }
        // Three voices enter one after the other, each while the others go on.
        let song = line(theme, rhythm, voice: 2) + line(up, rhythm, from: 4) + line([62, 63, 65, 63], 1, from: 4, voice: 2)
            + line(down, rhythm, from: 8, hand: .left) + line([74, 72, 70, 72], 1, from: 8) + line([67, 65, 63, 65], 1, from: 8, voice: 2)
            + line(theme.map { $0 - 5 }, rhythm, from: 12, hand: .left) + line([75, 74, 72, 74], 1, from: 12) + line([67, 68, 67, 65], 1, from: 12, voice: 2)
        let found = demands(song, key: "Cm")
        #expect(found.bars(for: "fugue-voice") == [2, 3, 4])
        #expect(!demands(line(theme, rhythm) + line(theme, rhythm, from: 4)).things.contains("fugue-voice"), "a tune that repeats is no fugue")
    }

    // MARK: Signs

    @Test func signsOnTheSheetMusic() {
        let tune = line([60, 62, 64, 65, 67, 65, 64, 62], 1)
        let song = demands(tune, marks: [
            ScoreMark(kind: .p, start: 0), ScoreMark(kind: .slur, start: 0, end: 4, hand: .right), ScoreMark(kind: .crescendo, start: 1, end: 3),
            ScoreMark(kind: .pedal, start: 4, end: 6), ScoreMark(kind: .pedal, start: 6, end: 8), ScoreMark(kind: .trill, start: 5, hand: .right),
        ])
        #expect(song.bars(for: "loud-soft") == [1])
        #expect(song.bars(for: "phrases") == [1] && song.bars(for: "shape-phrase") == [1] && song.bars(for: "crescendo") == [1])
        #expect(song.bars(for: "first-pedal") == [2] && song.bars(for: "pedal-harmony") == [2] && song.bars(for: "ornaments") == [2])
    }

    @Test func aLeftHandWrittenByTheAppAsksForNothing() {
        var score = Score(id: "test", title: "Test", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: 100,
                          events: line([60, 62, 64, 62], 1) + line([36, 43, 48, 55], 1, hand: .left))
        #expect(SongDemands(score: score).things.contains("both-staves"))
        score.generatedLeftHand = true
        #expect(!SongDemands(score: score).things.contains("both-staves"))
    }

    // MARK: Stage

    @Test func theEstimateFollowsWhatAPieceAsks() throws {
        let songs = Dictionary(uniqueKeysWithValues: SongLibrary.loadBundled().songs.map { ($0.id, $0) })
        let stage = { (id: String) throws -> Int in
            var song = try #require(songs[id])
            song.stage = nil
            return SongDemands(score: song).stage
        }
        #expect(try stage("mary-had-a-little-lamb") == 1)
        #expect(try stage("ode-to-joy") == 2)
        #expect(try (3...4).contains(stage("minuet-in-g")))
        #expect(try stage("minuet-in-g") <= stage("fur-elise"))
        #expect(try stage("fur-elise") <= stage("joplin-entertainer"))
    }

    @Test func anEmptySongDoesNotCrash() {
        #expect(demands([]).stage == 1)
    }

    /// A song imported before voices, clefs and signs were read still opens, and is analysed like the others.
    @Test func aSongSavedBeforeStillReads() throws {
        let json = """
        {"id": "imported-1", "title": "Old", "composer": "", "source": "old.pdf", "key": "F", "timeSignature": [3, 4], "tempo": 90, "importedAt": 700000000,
         "guessedTempo": true, "chords": [{"start": 0, "name": "F"}], "events": [
           {"start": 0, "beats": 1.5, "midi": [65], "hand": "R"}, {"start": 1.5, "beats": 0.5, "midi": [67], "hand": "R"},
           {"start": 2, "beats": 1, "midi": [69], "hand": "R", "finger": 3}, {"start": 3, "beats": 3, "midi": [69], "hand": "R", "tie": true},
           {"start": 0, "beats": 3, "midi": [41, 48], "hand": "L"}]}
        """
        let score = try JSONDecoder().decode(Score.self, from: Data(json.utf8))
        #expect(score.id == "imported-1" && score.events.count == 5 && score.barCount == 2)
        #expect(score.soundingBeats(of: score.events[2]) == 4)
        let song = SongDemands(score: score)
        #expect(song.stageSource == .estimate)
        #expect(song.bars(for: "dotted-notes") == [1] && song.bars(for: "keys-one") == [1, 2])
    }
}
