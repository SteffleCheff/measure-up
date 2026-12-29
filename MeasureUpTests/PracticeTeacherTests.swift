import Foundation
import Testing
@testable import MeasureUp

struct PracticeTeacherTests {
    private func piece(_ id: String = PilotPiece.starter) throws -> PilotPiece {
        let song = try #require(SongLibrary.loadBundled().songs.first { $0.id == id })
        return try #require(PilotPiece(score: song))
    }

    private func take(_ p: PilotPiece, _ s: PracticeSettings, mistake: TeacherRun.Issue? = nil,
                      mic: Bool = false, hints: Bool = true) -> TeacherRun {
        let events = ScoreMoment.moments(in: p.score, bars: s.bars, hands: s.hands)
        var wrong = Array(repeating: 0, count: events.count)
        var marks = Array<BeatFollower.Mark?>(repeating: .onTime, count: events.count)
        // The second note of bar 9: the first one belongs to `PassageTeacher` in free practice.
        if let i = events.firstIndex(where: { $0.start == 33 }) {
            switch mistake {
            case .late: marks[i] = .late
            case .early: marks[i] = .early
            case .missed: marks[i] = .missed
            case .pitch: wrong[i] = 2
            case .pause, nil: break
            }
        }
        return TeacherRun(settings: s, moments: events, wrong: wrong, marks: s.inTime ? marks : nil, microphone: mic, usedHints: hints)
    }

    @Test func hintWaitsForRepeatedReliableInput() {
        #expect(!PracticeTeacher.hint(wrong: 1, microphone: false, timed: false))
        #expect(PracticeTeacher.hint(wrong: 2, microphone: false, timed: false))
        #expect(!PracticeTeacher.hint(wrong: 4, microphone: true, timed: false))
        #expect(!PracticeTeacher.hint(wrong: 4, microphone: false, timed: true))
    }

    @Test func allFiveOfferARealNextStep() throws {
        for id in PilotPiece.ids {
            let p = try piece(id)
            let s = PracticeSettings.lesson(p.score, from: 1, hands: p.melodyFirst ? .right : .both)
            let result = PracticeTeacher.next(piece: p, settings: s, run: take(p, s), previous: nil, focused: false)
            #expect(result.action == (p.melodyFirst ? .addHand : .removeHints))
            let both = PracticeSettings.lesson(p.score, from: 1, hands: .both)
            #expect(PracticeTeacher.next(piece: p, settings: both, run: take(p, both, hints: false), previous: nil, focused: false).action == .timed)
        }
    }

    @Test func handChangeGetsAnApproachAndAnExit() throws {
        let p = try piece()
        var s = PracticeSettings.lesson(p.score, from: 1, hands: .both)
        let run = take(p, s, mistake: .pitch)
        let prefs = try #require(UserDefaults(suiteName: UUID().uuidString))
        defer { prefs.removeObject(forKey: "teacher.last." + p.score.id) }
        run.save(for: p.score.id, defaults: prefs)
        let saved = TeacherRun.previous(for: p.score.id, defaults: prefs)
        #expect(saved == run)
        #expect(PracticeTeacher.next(piece: p, settings: s, run: run, previous: saved, focused: false).action == .focus(8...10, pulse: false))
        s.bars = 8...10
        #expect(PracticeTeacher.next(piece: p, settings: s, run: take(p, s), previous: run, focused: true).action == .connect)
        s.bars = 1...4
        #expect(PracticeTeacher.next(piece: p, settings: s, run: take(p, s), previous: run, focused: false).action == .continueFrom(5))
    }

    @Test func onlyRepeatedPausesLeadToFocusedPractice() throws {
        let p = try piece()
        let settings = PracticeSettings.lesson(p.score, from: 1, hands: .both)
        var run = take(p, settings)
        run.issues[33] = .pause
        #expect(PracticeTeacher.next(piece: p, settings: settings, run: run, previous: nil, focused: false).action == .removeHints)
        #expect(PracticeTeacher.next(piece: p, settings: settings, run: run, previous: run, focused: false).action == .focus(8...10, pulse: false))
    }

    @Test func compareOnlyComparableTakes() throws {
        let p = try piece()
        var s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: true)
        s.tempo = 0.8
        let late = take(p, s, mistake: .late)
        #expect(PracticeTeacher.next(piece: p, settings: s, run: late, previous: late, focused: false).action == .focus(8...10, pulse: true))
        #expect(PracticeTeacher.next(piece: p, settings: s, run: late, previous: nil, focused: false).action == .repeatTake)
        #expect(PracticeTeacher.next(piece: p, settings: s, run: take(p, s), previous: late, focused: false).action == .finish)
        #expect(take(p, s, mistake: .early).repeated(after: late).isEmpty)
        #expect(take(p, s, mistake: .late, mic: true).repeated(after: late).isEmpty)
        s.tempo = 0.6
        #expect(take(p, s, mistake: .late).repeated(after: late).isEmpty)
        s.tempo = 0.8
        s.hands = .left
        #expect(take(p, s, mistake: .late).repeated(after: late).isEmpty)
    }

    @Test func silenceIsNotACompletedPerformance() throws {
        let p = try piece()
        let s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: true)
        var run = take(p, s)
        run.matched = 0
        #expect(PracticeTeacher.next(piece: p, settings: s, run: run, previous: nil, focused: false).action == .slower)
    }

    // MARK: The section that went worst

    /// A take of the whole piece with the given issues. In time, `missed` and `pitch` notes do not match the beat.
    private func take(_ s: PracticeSettings, _ p: PilotPiece, issues: [Double: TeacherRun.Issue], mic: Bool = false) -> TeacherRun {
        let events = ScoreMoment.moments(in: p.score, bars: s.bars, hands: s.hands)
        return TeacherRun(settings: s, moments: events, wrong: events.map { issues[$0.start] == .pitch ? 1 : 0 },
                          marks: s.inTime ? events.map {
                              switch issues[$0.start] {
                              case .late: .late
                              case .early: .early
                              case .pitch, .missed: .missed
                              case .pause, nil: .onTime
                              }
                          } : nil, microphone: mic)
    }

    private func wrong(_ beats: Double...) -> [Double: TeacherRun.Issue] {
        Dictionary(uniqueKeysWithValues: beats.map { ($0, .pitch) })
    }

    private func next(_ p: PilotPiece, _ s: PracticeSettings, _ run: TeacherRun, after previous: TeacherRun? = nil) -> TeachingDecision {
        PracticeTeacher.next(piece: p, settings: s, run: run, previous: previous, focused: false)
    }

    /// The same slip in bar 1 on both takes, and bars 9 to 12 mostly wrong.
    @Test(arguments: [true, false]) func theWorstSectionGoesBeforeAnEarlierRepeatedSlip(inTime: Bool) throws {
        let p = try piece()
        let s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: inTime)
        let first = take(s, p, issues: wrong(3, 32, 33, 36, 40))
        let second = take(s, p, issues: wrong(3, 32, 33, 34, 35, 38, 41, 42))
        #expect(second.sufficient)
        #expect(next(p, s, second, after: first).action == .focus(9...12, pulse: false))
    }

    @Test func oneTakeIsEnoughForABadSection() throws {
        let p = try piece()
        for inTime in [true, false] {
            let s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: inTime)
            let result = next(p, s, take(s, p, issues: wrong(32, 33, 34, 35, 36, 38)))
            #expect(result.action == .focus(9...12, pulse: false))
            #expect(result.title == "Practise bars 9–12")
            #expect(result.reason.contains("6 of 11 notes or chords in bars 9–12"))
            #expect(next(p, s, take(s, p, issues: wrong(32, 33, 34, 35, 36))).action == .repeatTake, "5 of 11 is less than half")
        }
    }

    @Test func aBadSectionIsSuggestedBelow80PercentWhenTheRestIsRight() throws {
        let p = try piece()
        let s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: true)
        let section: [Double] = [32, 33, 34, 35, 36, 38, 40, 41, 42, 43, 44]
        var issues = Dictionary(uniqueKeysWithValues: section.map { ($0, TeacherRun.Issue.missed) })
        let run = take(s, p, issues: issues)
        #expect(!run.sufficient)
        #expect(next(p, s, run).action == .focus(9...12, pulse: false))
        for beat in [0, 2, 4, 8, 16, 18, 48] as [Double] { issues[beat] = .missed }
        #expect(next(p, s, take(s, p, issues: issues)).action == .slower, "7 of the other 33 are missed too")
    }

    @Test func ofSeveralRepeatedProblemsTheOneInTheWorstSectionIsChosen() throws {
        let p = try piece()
        let s = PracticeSettings.lesson(p.score, from: 1, hands: .both)
        let run = take(s, p, issues: wrong(3, 20, 41, 43, 44, 50))
        let result = next(p, s, run, after: take(s, p, issues: wrong(3, 20, 41, 50)))
        #expect(result.action == .focus(10...12, pulse: false), "bar 11, although bars 1 and 6 repeat as well")
        #expect(result.reason.contains("the section with the most trouble"))
    }

    @Test func scatteredSlipsLeadToNoExercise() throws {
        let p = try piece()
        for inTime in [true, false] {
            let s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: inTime)
            #expect(next(p, s, take(s, p, issues: wrong(3, 20, 36, 50)), after: take(s, p, issues: wrong(4, 22, 38))).action == .repeatTake)
        }
    }

    @Test func aSteadyLagIsNotABadSection() throws {
        let p = try piece()
        let s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: true)
        let beats = ScoreMoment.moments(in: p.score, bars: s.bars, hands: s.hands).map(\.start)
        #expect(next(p, s, take(s, p, issues: Dictionary(uniqueKeysWithValues: beats.map { ($0, .late) }))).action == .repeatTake)
    }

    @Test func theMicrophoneNeverLeadsToAnExercise() throws {
        let p = try piece()
        for inTime in [true, false] {
            let s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: inTime)
            let run = take(s, p, issues: wrong(3, 32, 33, 34, 35, 36, 38), mic: true)
            #expect(next(p, s, run, after: run).action == .repeatTake)
            #expect(PracticeTeacher.revisitBar(piece: p, hands: .both, run: run, previous: run) == nil)
        }
    }

    /// The teacher, the bookmark, Home and the report of a run without the teacher.
    @Test func allSuggestionsAgree() throws {
        let p = try piece()
        let s = PracticeSettings.lesson(p.score, from: 1, hands: .both)
        // One hard note in bar 1 with many wrong keys, and one wrong key on most notes of bars 9 to 12.
        let run = take(s, p, issues: wrong(3, 32, 33, 34, 36, 40, 42))
        let decision = next(p, s, run, after: run)
        #expect(PracticeTeacher.revisitBar(piece: p, hands: .both, run: run, previous: run) == 9)

        var journal = PieceJournal()
        journal.record(s, score: p.score, run: run, decision: decision, cleanBars: [])
        #expect(PiecePlan(piece: p, memory: PhraseMemory(), journal: journal).settings.bars == 9...12)

        let mistakes = Dictionary(uniqueKeysWithValues: (1...16).map { ($0, [1: 6, 9: 3, 10: 1, 11: 2][$0] ?? 0) })
        let worst = PracticeTeacher.worstSection(piece: p, hands: .both, run: run, declined: [])?.phrase.bars
        let report = RunReport(bars: 1...16, mistakes: mistakes, worstSection: worst)
        #expect(report.practiceBars == 9...12)
        #expect(report.weakBars == [9, 11])
    }

    @Test func theLastSectionOfEveryPieceCanBeSuggested() throws {
        for score in SongLibrary.loadBundled().songs {
            let p = try #require(PilotPiece(score: score))
            let s = PracticeSettings.lesson(score, from: 1, hands: .both)
            let bars = try #require(p.phrases.last).bars
            let beats = ScoreMoment.moments(in: score, bars: bars, hands: .both).map(\.start)
            guard beats.count >= 2 else { continue }
            let run = take(s, p, issues: Dictionary(uniqueKeysWithValues: beats.map { ($0, .pitch) }))
            #expect(next(p, s, run).action == .focus(bars, pulse: false), "\(score.id)")
        }
    }
}
