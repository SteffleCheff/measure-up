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
        if let i = events.firstIndex(where: { $0.start == 32 }) {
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
        run.issues[32] = .pause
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
        #expect(take(p, s, mistake: .early).repeated(after: late) == nil)
        #expect(take(p, s, mistake: .late, mic: true).repeated(after: late) == nil)
        s.tempo = 0.6
        #expect(take(p, s, mistake: .late).repeated(after: late) == nil)
        s.tempo = 0.8
        s.hands = .left
        #expect(take(p, s, mistake: .late).repeated(after: late) == nil)
    }

    @Test func silenceIsNotACompletedPerformance() throws {
        let p = try piece()
        let s = PracticeSettings.lesson(p.score, from: 1, hands: .both, inTime: true)
        var run = take(p, s)
        run.matched = 0
        #expect(PracticeTeacher.next(piece: p, settings: s, run: run, previous: nil, focused: false).action == .slower)
    }
}
