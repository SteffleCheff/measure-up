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
    @Test func rulesAreSureOnlyWhereTheListsAgree() throws {
        let songs = library.songs.filter { $0.phrases != nil }
        #expect(songs.count == 8)
        for score in songs {
            let listed = try #require(score.phrases)
            #expect(score.phraseStarts() == listed)
            let wanted = Set(listed.filter(\.isSure).map(\.beat)), open = Set(listed.filter { !$0.isSure }.map(\.beat))
            func report(_ name: String, _ starts: [Double]) {
                let right = wanted.intersection(starts).count
                print("\(score.id), \(name): \(right) right, \(wanted.count - right) missed, \(Set(starts).subtracting(wanted).subtracting(open).count) wrong")
            }
            report("sections", try #require(PilotPiece(score: score)).phrases.map { score.startBeat(ofBar: $0.bars.lowerBound) })
            let rules = byRules(score)
            report("rules", rules.map(\.beat))
            #expect(rules.filter(\.isSure).allSatisfy { wanted.union(open).contains($0.beat) }, "\(score.id)")
        }
    }

    @Test func rulesStartPhrasesOnPlayedNotes() {
        for score in library.songs {
            let starts = byRules(score), held = Set(score.events.filter(\.isTied).map(\.start))
            let played = Set(score.events.filter { !$0.isTied }.map(\.start))
            #expect(starts.first == PhraseStart(beat: played.min()!, isSure: true), "\(score.id)")
            #expect(starts.allSatisfy { played.contains($0.beat) }, "\(score.id)")
            #expect(starts.dropFirst().allSatisfy { !$0.isSure || !held.contains($0.beat) }, "\(score.id)")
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
            PhraseStart(beat: 3, isSure: true), PhraseStart(beat: 19, isSure: true), PhraseStart(beat: 35, isSure: false)
        ])
    }

    /// The tune returns at bar 4, but the new key at bar 5 is the clearer clue.
    @Test func aNewKeyWinsOverAReturnCloseToIt() {
        let tune = [72, 71, 69, 67, 65, 64, 65, 69, 67, 65, 64, 62]
        var score = song(bars: [], imported: true)
        score.events = (tune + tune + tune).enumerated().map { ScoreEvent(start: Double($0.offset), beats: 1, midi: [$0.element], hand: .right, finger: nil) }
        score.changes = [ScoreChange(start: 16, key: "G")]
        let starts = score.phraseStarts()
        #expect(starts.contains(PhraseStart(beat: 16, isSure: true)))
        #expect(!starts.contains { $0.beat == 12 })
    }

    @Test func aLongSlurIsOnlySureWhereTheNotesAgree() {
        var alone = song(bars: phrase + phrase, imported: true)
        alone.marks = [ScoreMark(kind: .slur, start: 11, end: 23, hand: .right)]
        #expect(alone.phraseStarts().contains(PhraseStart(beat: 11, isSure: false)))
        var agreed = twice(imported: true)
        agreed.marks = [ScoreMark(kind: .slur, start: 35, end: 45, hand: .right)]
        #expect(agreed.phraseStarts().last == PhraseStart(beat: 35, isSure: true))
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
