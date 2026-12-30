import Foundation
import Testing
@testable import MeasureUp

struct PhraseStartsTests {
    private let library = SongLibrary.loadBundled()

    private func byRules(_ score: Score) -> [PhraseStart] {
        var score = score
        score.phrases = nil
        return score.phraseStarts()
    }

    /// Prints how the sections and the rules compare with the phrases read by hand. Starts that are not sure there count neither way.
    @Test func aListWinsOverTheRules() throws {
        let songs = library.songs.filter { $0.phrases != nil }
        #expect(songs.count == 54)
        for score in songs {
            let listed = try #require(score.phrases)
            #expect(score.phraseStarts() == listed)
            let wanted = Set(listed.filter(\.isSure).map(\.beat)), open = Set(listed.filter { !$0.isSure }.map(\.beat))
            func report(_ name: String, _ starts: [Double]) {
                let right = wanted.intersection(starts).count
                print("\(score.id), \(name): \(right) right, \(wanted.count - right) missed, \(Set(starts).subtracting(wanted).subtracting(open).count) wrong")
            }
            report("sections", try #require(PilotPiece(score: score)).phrases.map { score.startBeat(ofBar: $0.bars.lowerBound) })
            report("rules", byRules(score).map(\.beat))
        }
    }

    @Test func rulesStartOnPlayedNotesAndAreOnlySureOfTheFirst() {
        for score in library.songs {
            let starts = byRules(score)
            let played = Set(score.events.filter { !$0.isTied }.map(\.start))
            #expect(starts.first == PhraseStart(beat: played.min()!, isSure: true), "\(score.id)")
            #expect(starts.allSatisfy { played.contains($0.beat) }, "\(score.id)")
            #expect(starts.dropFirst().allSatisfy { !$0.isSure }, "\(score.id)")
        }
    }

    /// Quarter notes in 4/4, with one lead-in note before the first bar line.
    private func song(bars: [[Int]], imported: Bool) -> Score {
        let notes = [67] + bars.flatMap { $0 }
        return Score(id: "invented", title: "", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: 100,
                     events: notes.enumerated().map { ScoreEvent(start: Double($0.offset + 3), beats: 1, midi: [$0.element], hand: .right, finger: nil) },
                     importedAt: imported ? .now : nil)
    }

    private let phrase = [[72, 71, 69, 67], [65, 64, 65, 69], [67, 65, 64, 62], [64, 62, 60]]

    /// The phrase two times, then something new from beat 35 on.
    private func twice(imported: Bool) -> Score {
        song(bars: phrase + [[67]] + phrase + [[62], [66, 68, 70, 73], [75, 73, 70, 68], [66, 63, 61, 58]], imported: imported)
    }

    @Test(arguments: [false, true])
    func aReturnKeepsItsLeadInNote(imported: Bool) {
        #expect(twice(imported: imported).phraseStarts() == [
            PhraseStart(beat: 3, isSure: true), PhraseStart(beat: 19, isSure: false), PhraseStart(beat: 35, isSure: false)
        ])
    }

    /// The opening returns with its lead-in notes, close to a new key.
    @Test(arguments: [("beethoven-sonata-g-2", 87, 88, 2.0), ("rondo-alla-turca", 65, 65, 1.0)])
    func theReturnOfTheOpeningWinsOverANewKey(id: String, keyBar: Int, bar: Int, beat: Double) throws {
        let score = try #require(library.songs.first { $0.id == id })
        let newKey = score.startBeat(ofBar: keyBar)
        #expect(score.changes?.contains { $0.key != nil && $0.start == newKey } == true)
        let starts = byRules(score).map(\.beat)
        #expect(starts.contains(score.startBeat(ofBar: bar) + beat))
        #expect(!starts.contains(newKey))
    }

    @Test func aTuneWithoutCluesOnlyStartsOnce() {
        #expect(song(bars: phrase, imported: true).phraseStarts() == [PhraseStart(beat: 3, isSure: true)])
    }

    @Test func aScoreWithoutPlayedNotesHasNoPhrases() {
        var score = song(bars: [], imported: true)
        score.events = []
        #expect(score.phraseStarts().isEmpty)
    }
}
