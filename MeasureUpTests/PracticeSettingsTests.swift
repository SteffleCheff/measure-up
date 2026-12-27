import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct PracticeSettingsTests {
    /// Four bars of 4/4, one note on each beat.
    let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "src", key: "C", timeSignature: [4, 4], tempo: 100,
                      events: (0..<16).map { ScoreEvent(start: Double($0), beats: 1, midi: [60], hand: .right, finger: 1) })

    private func emptyDefaults() -> UserDefaults {
        let name = "PracticeSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func aNewSongOpensWholeWithBothHandsAtMyPace() {
        let settings = PracticeSettings.saved(for: score, in: emptyDefaults())
        #expect(settings == PracticeSettings(bars: 1...4, hands: .both, tempo: 0.6, inTime: false, click: true, view: .sheetMusic,
                                             repeats: false, playsOtherHand: false))
    }

    @Test func aSongOpensWithItsLastSettings() {
        let defaults = emptyDefaults()
        let picked = PracticeSettings(bars: 2...3, hands: .left, tempo: 0.8, inTime: true, click: false, view: .fallingNotes,
                                      repeats: true, playsOtherHand: true)
        picked.save(for: score, in: defaults)
        #expect(PracticeSettings.saved(for: score, in: defaults) == picked)
    }

    @Test func justPlayStartsWholeAndLeavesTheSavedPassageIntact() {
        let defaults = emptyDefaults()
        let picked = PracticeSettings(bars: 2...3, hands: .right, tempo: 0.8, inTime: true, click: true, view: .fallingNotes,
                                      repeats: true, playsOtherHand: true)
        picked.save(for: score, in: defaults)
        let whole = PracticeSettings.playThrough(score, in: defaults)
        #expect(whole == PracticeSettings(bars: 1...4, hands: .both, tempo: 0.8, inTime: false, click: false, view: .fallingNotes,
                                          repeats: false, playsOtherHand: false))
        #expect(PracticeSettings.saved(for: score, in: defaults) == picked)
    }

    /// The keys of the old setup screen, so the choices a learner made before the settings sheet still count.
    @Test func readsTheChoicesOfTheOldSetupScreen() {
        let defaults = emptyDefaults()
        defaults.set(3, forKey: "song.s.firstBar")
        defaults.set(4, forKey: "song.s.lastBar")
        defaults.set("R", forKey: "song.s.hands")
        defaults.set(true, forKey: "song.s.withMetronome")
        defaults.set(0.5, forKey: "song.s.tempo")
        let settings = PracticeSettings.saved(for: score, in: defaults)
        #expect(settings.bars == 3...4)
        #expect(settings.hands == .right)
        #expect(settings.inTime)
        #expect(settings.tempo == 0.5)
    }

    @Test func barsStayInsideASongThatGotShorter() {
        let defaults = emptyDefaults()
        defaults.set(6, forKey: "song.s.firstBar")
        defaults.set(9, forKey: "song.s.lastBar")
        #expect(PracticeSettings.saved(for: score, in: defaults).bars == 4...4)
    }

    /// The song has only right-hand notes.
    @Test func aHandWithoutNotesOpensWithBothHands() {
        var settings = PracticeSettings.saved(for: score, in: emptyDefaults())
        settings.hands = .left
        #expect(settings.playable(in: score).hands == .both)
        settings.hands = .right
        #expect(settings.playable(in: score) == settings)
    }

    @Test func aSongNeverSetUpHasNoSummary() {
        #expect(PracticeSettings.savedSummary(for: score, in: emptyDefaults()) == nil)
    }

    @Test func theSummarySaysWhereTheSongStarts() {
        let defaults = emptyDefaults()
        PracticeSettings(bars: 2...3, hands: .right, tempo: 0.8, inTime: true, click: true, view: .sheetMusic, repeats: false,
                         playsOtherHand: false).save(for: score, in: defaults)
        #expect(PracticeSettings.savedSummary(for: score, in: defaults) == "Bars 2 to 3, right hand, in time at 80%")
        PracticeSettings(bars: 1...4, hands: .both, tempo: 0.6, inTime: false, click: true, view: .sheetMusic, repeats: false,
                         playsOtherHand: false).save(for: score, in: defaults)
        #expect(PracticeSettings.savedSummary(for: score, in: defaults) == "Whole song, both hands")
    }

    @Test func savingCountsUp() {
        let defaults = emptyDefaults()
        PracticeSettings.saved(for: score, in: defaults).save(for: score, in: defaults)
        PracticeSettings.saved(for: score, in: defaults).save(for: score, in: defaults)
        #expect(defaults.integer(forKey: PracticeSettings.savedVersionKey) == 2)
    }
}
