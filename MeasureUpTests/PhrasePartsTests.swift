import Foundation
import Testing
@testable import MeasureUp

struct PhrasePartsTests {
    /// Invented quarter notes in 4/4, with the phrase starts given.
    private func song(bars: Int, starts: [Double], edits: [PhraseEdit]? = nil) -> Score {
        var score = Score(id: "invented", title: "Invented", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: 100,
                          events: (0..<bars * 4).map { ScoreEvent(start: Double($0), beats: 1, midi: [60 + $0 % 5], hand: .right, finger: nil) })
        score.phrases = starts.map { PhraseStart(beat: $0, isSure: $0 == 0) }
        score.phraseEdits = edits
        return score
    }

    /// Beat 3 of bar 15 is 58, beat 1 of bar 20 is 76.
    @Test func aPartHoldsTheLeadInAndEndsBeforeTheNextStart() {
        #expect(song(bars: 24, starts: [0, 58, 76]).phraseParts().map(\.bars) == [1...15, 15...19, 20...24])
    }

    @Test func theLastPartEndsWithTheSong() {
        #expect(song(bars: 6, starts: [0, 20]).phraseParts().map(\.bars) == [1...5, 6...6])
    }

    @Test func oneStartGivesTheWholeSong() {
        #expect(song(bars: 6, starts: [0]).phraseParts() == [PhrasePart(bars: 1...6, starts: [PhraseStart(beat: 0, isSure: true)])])
    }

    @Test func startsWithTheSameBarsShareAPart() {
        let parts = song(bars: 6, starts: [0, 8, 9, 10, 16]).phraseParts()
        #expect(parts.map(\.bars) == [1...2, 3...3, 3...4, 5...6])
        #expect(parts[1].starts.map(\.beat) == [8, 9])
    }

    /// The parts follow the edits, also after a part was practised and its bars kept for the song.
    @Test func editsAfterPracticeChangeTheParts() throws {
        let defaults = try #require(UserDefaults(suiteName: "PhrasePartsTests"))
        defer { defaults.removePersistentDomain(forName: "PhrasePartsTests") }
        var score = song(bars: 8, starts: [0, 16])
        var practised = PracticeSettings.saved(for: score, in: defaults)
        practised.bars = score.phraseParts()[1].bars
        practised.save(for: score, in: defaults)

        var editor = PhraseEditor(score: score)
        editor.set(editor.starts[1], to: 24)
        score.phraseEdits = editor.edits
        #expect(score.phraseParts().map(\.bars) == [1...6, 7...8])
        #expect(score.phraseParts()[1].starts == [PhraseStart(beat: 24, isSure: true)])
        #expect(PracticeSettings.saved(for: score, in: defaults).bars == 5...8)
    }
}
