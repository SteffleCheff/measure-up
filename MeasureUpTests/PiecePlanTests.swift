import Foundation
import Testing
@testable import MeasureUp

struct PiecePlanTests {
    private func starter() throws -> PilotPiece {
        let song = try #require(SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter })
        return try #require(PilotPiece(score: song))
    }

    @Test func noSectionLaunchIsSilentOrOutsideThePiece() throws {
        for score in SongLibrary.loadBundled().songs {
            let piece = try #require(PilotPiece(score: score))
            for line in piece.phrases {
                let plan = PiecePlan(piece: piece, memory: PhraseMemory(), selectedBar: line.bars.lowerBound, journal: PieceJournal())
                #expect(plan.previewBars == line.bars)
                #expect(plan.settings.bars.upperBound == score.barCount)
                #expect(!ScoreMoment.moments(in: score, bars: plan.previewBars, hands: plan.hands).isEmpty)
            }
        }
    }

    @Test func repeatedTimingRestoresTheSlowerExerciseAndOriginalTempo() throws {
        let piece = try starter()
        var journal = PieceJournal()
        var settings = PracticeSettings.lesson(piece.score, from: 1, hands: .both, inTime: true)
        settings.tempo = 0.8
        let moments = ScoreMoment.moments(in: piece.score, bars: settings.bars, hands: .both)
        let run = TeacherRun(settings: settings, moments: moments, wrong: moments.map { _ in 0 }, marks: moments.map { $0.start == 32 ? .late : .onTime })
        let decision = PracticeTeacher.next(piece: piece, settings: settings, run: run, previous: run, focused: false)
        journal.record(settings, score: piece.score, run: run, decision: decision, cleanBars: [])
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        journal.save(piece.score.id, in: defaults)
        let saved = PieceJournal.read(piece.score.id, in: defaults)
        #expect(saved == journal)
        var memory = PhraseMemory()
        memory.start = 8
        memory.revisit = 9
        let plan = PiecePlan(piece: piece, memory: memory, journal: saved)
        #expect(plan.settings.inTime)
        #expect(plan.settings.tempo == 0.7)
        #expect(plan.settings.bars == 8...10)
        #expect(plan.previewBars == 8...10)
        #expect(plan.settings.returnTempo == 0.8)
        #expect(plan.settings.returnBars == 1...16)
        let other = PiecePlan(piece: piece, memory: memory, selectedBar: 13, journal: saved)
        #expect(other.settings.bars == 13...16)
        #expect(other.settings.returnBars == nil)
    }

    @Test func partialPlayOverridesThePreviousRecommendation() throws {
        let piece = try starter()
        var memory = PhraseMemory()
        var journal = PieceJournal()
        let now = Date.now
        journal.next = TeachingDecision(action: .removeHints, title: "Fade", message: "Try", reason: "Test")
        journal.savedAt = now
        let today = PiecePlan(piece: piece, memory: memory, journal: journal)
        #expect(today.settings.withoutHints)
        memory.record(piece: piece, through: 4, hands: .both, misses: [], from: 1, nextBar: 5, now: now.addingTimeInterval(10))
        let updated = PiecePlan(piece: piece, memory: memory, journal: journal)
        #expect(updated.start == 5)
        #expect(!updated.settings.withoutHints)
        memory.record(piece: piece, through: 16, hands: .both, misses: [], from: 1, now: now)
        let tomorrow = PiecePlan(piece: piece, memory: memory, journal: journal, now: now.addingTimeInterval(86400))
        #expect(tomorrow.settings.recall)
        #expect(tomorrow.settings.view == .sheetMusic)
    }

    @Test func aWrittenRestAndTakingABreakAreNotHesitations() {
        var flow = PhraseFlow()
        let start = Date.now
        let tempo = TempoMap(secondsPerBeat: 0.5)
        for i in [0,1,2,3,4,8] {
            flow.match(beat: Double(i), at: start.addingTimeInterval(Double(i)), tempo: tempo)
        }
        #expect(flow.gaps.isEmpty)
        flow.match(beat: 9, at: start.addingTimeInterval(13), tempo: tempo)
        #expect(flow.gaps == [9])
        flow.interrupt()
        flow.match(beat: 10, at: start.addingTimeInterval(20), tempo: tempo)
        flow.match(beat: 11, at: start.addingTimeInterval(45), tempo: tempo)
        #expect(flow.gaps == [9])
    }

    @Test func scorePreferenceNeedsTwoDistinctPiecesAndCanBeReversed() {
        var preference = HintPreference()
        preference.observe(scoreID: "one", hintsVisible: false)
        preference.observe(scoreID: "one", hintsVisible: false)
        #expect(!preference.prefersScore)
        preference.observe(scoreID: "two", hintsVisible: false)
        #expect(preference.prefersScore)
        preference.observe(scoreID: "two", hintsVisible: true)
        #expect(!preference.prefersScore)
    }

    @Test func twoCleanTakesHideAPhraseUntilTheLearnerGetsStuck() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var help = PhraseHelp(songID: "song", in: defaults)
        help.addCleanTake(9...12, hands: .both)
        #expect(!help.isHidden(9...12, hands: .both))
        help.addCleanTake(9...12, hands: .both)
        #expect(help.isHidden(9...12, hands: .both))
        #expect(!help.isHidden(9...12, hands: .left))
        #expect(!help.isHidden(13...16, hands: .both))
        help.bringBack(9...12, hands: .both)
        // The take being played keeps the phrase hidden, the next one does not.
        #expect(help.isHidden(9...12, hands: .both))
        #expect(!PhraseHelp(songID: "song", in: defaults).isHidden(9...12, hands: .both))
    }
}
