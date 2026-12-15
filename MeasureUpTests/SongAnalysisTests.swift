import Foundation
import Testing
@testable import MeasureUp

struct SongAnalysisTests {
    static func score(key: String = "C", timeSignature: [Int] = [4, 4], tempo: Int = 60, chords: [ScoreChord]? = nil,
                      _ events: [ScoreEvent]) -> Score {
        Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: key, timeSignature: timeSignature, tempo: tempo,
              chords: chords, events: events)
    }

    static func note(_ start: Double, _ beats: Double, _ midi: [Int], _ hand: ScoreEvent.Hand = .right) -> ScoreEvent {
        ScoreEvent(start: start, beats: beats, midi: midi, hand: hand, finger: nil)
    }

    /// A five-finger melody in C, right hand alone, quarters and a half, then the left hand alone.
    static let firstSteps = score([
        note(0, 1, [60]), note(1, 1, [62]), note(2, 1, [64]), note(3, 1, [65]), note(4, 2, [67]),
        note(8, 1, [48], .left), note(9, 1, [50], .left), note(10, 2, [52], .left),
    ])

    @Test func firstStepsSong() {
        let analysis = SongAnalysis(score: Self.firstSteps)
        #expect(analysis.accidentals == 0)
        #expect(!analysis.isMinor)
        #expect(analysis.meter == .simple)
        #expect(analysis.shortestNote == 1)
        #expect(!analysis.hasEighths && !analysis.hasDots && !analysis.isSyncopated)
        #expect(analysis.rightRange == 7)
        #expect(analysis.isFiveFinger)
        #expect(!analysis.handsTogether)
        #expect(!analysis.leftChords)
        #expect(analysis.bars == 3)
        #expect(analysis.difficulty == 1, "every mark is 1")
    }

    @Test(arguments: [("C", 0), ("G", 1), ("F", 1), ("Dm", 1), ("Bb", 2), ("Bm", 2), ("Eb", 3), ("E", 4), ("F#", 6), ("Db", 5)])
    func accidentals(key: String, count: Int) {
        #expect(SongAnalysis.accidentals(of: Key(name: key)!) == count)
    }

    @Test func minorFromTheKeyNameOrTheLastBassNote() {
        #expect(SongAnalysis(score: Self.score(key: "Am", [Self.note(0, 1, [69])])).isMinor)
        let endsOnA = Self.score([Self.note(0, 4, [72]), Self.note(0, 4, [45], .left)])
        #expect(SongAnalysis(score: endsOnA).isMinor, "the importer reads A minor as C major")
        let endsOnC = Self.score([Self.note(0, 4, [69]), Self.note(0, 4, [48], .left)])
        #expect(!SongAnalysis(score: endsOnC).isMinor)
    }

    @Test(arguments: [([4, 4], SongAnalysis.Meter.simple), ([2, 4], .simple), ([3, 4], .triple), ([3, 8], .triple), ([6, 8], .compound), ([12, 8], .compound)])
    func meter(timeSignature: [Int], meter: SongAnalysis.Meter) {
        #expect(SongAnalysis(score: Self.score(timeSignature: timeSignature, [Self.note(0, 1, [60])])).meter == meter)
    }

    @Test func noteValues() {
        let analysis = SongAnalysis(score: Self.score([Self.note(0, 1.5, [60]), Self.note(1.5, 0.5, [62]), Self.note(2, 0.25, [64])]))
        #expect(analysis.hasDots && analysis.hasEighths)
        #expect(analysis.shortestNote == 0.25)
        #expect(analysis.marks[.noteValues] == 3)
    }

    @Test func syncopation() {
        let offBeat = Self.score([Self.note(0, 0.5, [60]), Self.note(0.5, 1, [62]), Self.note(1.5, 0.5, [64])])
        #expect(SongAnalysis(score: offBeat).isSyncopated, "the second note sounds over beat 2")
        let onBeat = Self.score([Self.note(0, 0.5, [60]), Self.note(0.5, 0.5, [62]), Self.note(1, 1, [64])])
        #expect(!SongAnalysis(score: onBeat).isSyncopated)
        let compound = Self.score(timeSignature: [6, 8], [Self.note(0, 1, [60]), Self.note(1, 0.5, [62]), Self.note(1.5, 1.5, [64])])
        #expect(!SongAnalysis(score: compound).isSyncopated, "in 6/8 the beat is a dotted quarter")
    }

    @Test func handsTogetherRaisesTheHandMarks() {
        let alone = SongAnalysis(score: Self.score([Self.note(0, 1, [60]), Self.note(1, 1, [48], .left)]))
        let together = SongAnalysis(score: Self.score([Self.note(0, 1, [60]), Self.note(0, 1, [48], .left)]))
        #expect(!alone.handsTogether && together.handsTogether)
        #expect(together.marks[.range]! == alone.marks[.range]! + 1)
        #expect(together.marks[.chords]! == alone.marks[.chords]! + 1)
        #expect(together.difficulty > alone.difficulty)
    }

    @Test func chordsFromTheNotesAndTheNames() {
        let analysis = SongAnalysis(score: Self.score(chords: [ScoreChord(start: 0, name: "Am"), ScoreChord(start: 4, name: "G7")],
                                                      [Self.note(0, 1, [72]), Self.note(0, 4, [45, 52, 57], .left)]))
        #expect(analysis.leftChords && !analysis.rightChords)
        #expect(analysis.hasMinorChords && analysis.hasSevenths)
    }

    @Test func notesPerSecondCountsAChordOnce() {
        // Four onsets in one bar of 4 seconds at 60 quarter notes a minute.
        let analysis = SongAnalysis(score: Self.score([Self.note(0, 1, [60, 64]), Self.note(1, 1, [62]), Self.note(2, 1, [64]), Self.note(3, 1, [65])]))
        #expect(analysis.notesPerSecond == 1)
    }

    @Test func largestLeapOfOneHand() {
        #expect(SongAnalysis(score: Self.firstSteps).largestLeap == 2)
        let leaps = Self.score([
            Self.note(0, 1, [60, 64, 79]), Self.note(1, 1, [60]),
            Self.note(0, 1, [36, 48], .left), Self.note(1, 1, [50], .left),
        ])
        #expect(SongAnalysis(score: leaps).largestLeap == 19, "the top note of a right-hand chord jumps 19 down")
        #expect(SongAnalysis(score: Self.score([Self.note(0, 1, [60]), Self.note(4, 1, [48], .left)])).largestLeap == 0, "two hands are not a leap")
    }

    @Test func theSongsOwnDifficultyWins() {
        var score = Self.firstSteps
        score.difficulty = 2.5
        #expect(SongAnalysis(score: score).difficulty == 2.5)
    }

    @Test(arguments: [(0.0, 1), (7, 1), (8, 2), (12, 2), (19, 3), (20, 4)])
    func mark(value: Double, mark: Int) {
        #expect(SongAnalysis.mark(value, bounds: PathTuning.rangeBounds) == mark)
    }

    /// Prints the built-in songs from easy to hard, to judge the order and tune `PathTuning`.
    @Test func printsTheSongsByDifficulty() {
        let songs = SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self)).songs
        let analysed = songs.map { ($0, SongAnalysis(score: $0)) }.sorted { $0.1.difficulty < $1.1.difficulty }
        for (song, analysis) in analysed {
            let marks = SongAnalysis.Axis.allCases.map { "\(analysis.marks[$0]!)" }.joined(separator: " ")
            print(String(format: "%.2f", analysis.difficulty), marks, song.title)
        }
        #expect(analysed.allSatisfy { (1...4).contains($0.1.difficulty) })
    }
}
