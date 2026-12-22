import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct LessonTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func session(_ id: String, step: Int = 0, isProof: Bool = false) -> LessonSession {
        let session = LessonSession(lesson: Lesson.with(id: id)!, isProof: isProof)
        for _ in 0..<step { session.next() }
        return session
    }

    /// Plays notes at the learner's pace, `seconds` apart, `pauses` longer before some of them.
    static func play(_ session: LessonSession, _ notes: [Int], seconds: Double = 1, pauses: [Int: Double] = [:]) {
        var time = start
        for (index, note) in notes.enumerated() {
            time += seconds + (pauses[index] ?? 0)
            session.noteOn(note, at: time)
        }
    }

    /// Plays every moment of a run in time, `offset` seconds off.
    static func playInTime(_ session: LessonSession, leavingOut missing: Set<Int> = [], offset: Double = 0) throws {
        let beat = try #require(session.startBeat(at: start))
        for (index, moment) in beat.moments.enumerated() where !missing.contains(index) {
            session.noteOn(moment.notes.min()!, at: beat.dueDate(of: index)! + offset)
        }
        session.tick(at: start + 120)
    }

    // MARK: Content

    @Test func everyLessonHasStepsAProofAndItsOwnId() {
        #expect(Set(Lesson.all.map(\.id)).count == Lesson.all.count)
        for lesson in Lesson.all {
            #expect(!lesson.steps.isEmpty && !lesson.proof.isEmpty, "\(lesson.id)")
            #expect(TodayItem(key: "lesson:\(lesson.id)", songs: [])?.lesson?.id == lesson.id)
            for score in (lesson.steps + lesson.proof).compactMap(\.score) {
                #expect(!score.events.isEmpty && score.events.allSatisfy { $0.finger != nil && $0.midi.count == 1 }, "\(score.id) has a finger on every note")
            }
        }
    }

    @Test func aProofNeverLightsTheKeys() {
        for lesson in Lesson.all {
            for step in lesson.proof {
                if case .play(_, let show, _) = step.task { #expect(!show.lightsKeys, "\(lesson.id)") }
                if case .find(let find) = step.task { #expect(find.lit.isEmpty, "\(lesson.id)") }
            }
        }
    }

    @Test func theTunesAreTheOnesOfTheSongbook() throws {
        let songs = SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self)).songs
        func matches(_ song: String, _ phrase: Lesson.Phrase) throws {
            let score = try #require(songs.first { $0.id == song })
            var start = 0.0
            var expected: [[Double]] = []
            for note in phrase {
                if note.key > 0 { expected.append([start, Double(note.key), note.beats]) }
                start += note.beats
            }
            #expect(score.events.prefix(expected.count).map { [$0.start, Double($0.midi[0]), $0.beats] } == expected, "\(song)")
        }
        try matches("au-clair-de-la-lune", Lesson.auClair)
        try matches("summ-summ-summ", Lesson.summ)
    }

    // MARK: The coach

    @Test func aCleanPhraseMovesOn() {
        let session = Self.session("right-five")
        Self.play(session, [60, 62, 64])
        #expect(session.phase == .stepDone)
        session.next()
        #expect(session.stepIndex == 1 && session.phase == .working)
    }

    @Test func aWrongKeyIsNamedAndDrilled() {
        let session = Self.session("right-five")
        Self.play(session, [60, 65, 62, 64])
        #expect(session.phase == .advice(.wrongKey(index: 1, played: 65, times: 1)))
        #expect(session.text(for: .wrongKey(index: 1, played: 65, times: 1)) == "You went too far right: F in place of D. D is under finger 2.")
        session.startDrill()
        #expect(session.phase == .drilling)
        #expect(session.moments.map { $0.notes.min()! } == [60, 62, 60, 62, 60, 62], "only the move that went wrong, three times")
        #expect(session.show == .keys)
        Self.play(session, [60, 62, 60, 62, 60, 62])
        #expect(session.phase == .working && session.isAgain && session.stepIndex == 0, "then the whole phrase again")
        Self.play(session, [60, 62, 64])
        #expect(session.phase == .stepDone)
    }

    @Test func aPauseAtTheSameMoveIsNoticed() {
        // C D E F G F E D C, slow each time before the F.
        let session = Self.session("right-five", step: 2)
        Self.play(session, [60, 62, 64, 65, 67, 65, 64, 62, 60], pauses: [3: 2])
        #expect(session.phase == .advice(.hesitates(index: 3, times: 1)))
        #expect(session.text(for: .hesitates(index: 3, times: 1)) == "You slow down from E to F.")
        #expect(session.text(for: .hesitates(index: 3, times: 2)) == "You slow down each time from E to F.")
    }

    @Test func evenPlayingIsNoPauseAtAnySpeed() {
        for seconds in [0.4, 1, 3] {
            let session = Self.session("right-five", step: 2)
            Self.play(session, [60, 62, 64, 65, 67, 65, 64, 62, 60], seconds: seconds)
            #expect(session.phase == .stepDone, "\(seconds) s")
        }
    }

    @Test func inTimeAMissedBeatIsNamed() throws {
        let session = Self.session("right-five", step: 3)
        try Self.playInTime(session, leavingOut: [3])
        #expect(session.phase == .advice(.offTheBeat(index: 3, times: 1)))
    }

    @Test func runningAheadGetsASlowerClick() throws {
        let session = Self.session("right-five", step: 3)
        try Self.playInTime(session, offset: -0.18)
        #expect(session.phase == .advice(.rushes))
        session.startDrill()
        #expect(session.pace == .inTime(0.75 * LessonCoach.slowerShare))
        try Self.playInTime(session)
        #expect(session.phase == .working && session.isAgain)
        try Self.playInTime(session)
        #expect(session.phase == .stepDone)
    }

    @Test func aLongNoteLetGoTooEarlyIsNamed() throws {
        let session = Self.session("beat", step: 1)
        let beat = try #require(session.startBeat(at: Self.start))
        for index in beat.moments.indices {
            let due = beat.dueDate(of: index)!
            session.noteOn(60, at: due)
            session.noteOff(60, at: due + (index == 1 ? 0.5 : 1.8))
        }
        session.tick(at: Self.start + 60)
        #expect(session.phase == .advice(.letsGo(index: 1, times: 1)))
    }

    // MARK: Finding keys and proofs

    @Test func findingKeysNeedsDifferentOnes() {
        let session = Self.session("keys", step: 2)
        Self.play(session, [60, 60, 48])
        #expect(session.found == [48, 60] && session.phase == .working)
        Self.play(session, [72])
        #expect(session.phase == .stepDone)
    }

    @Test func aProofRunsWithoutHelpAndGivesAShare() {
        let session = Self.session("keys", isProof: true)
        Self.play(session, [48, 60, 72, 53, 65, 60])
        #expect(session.phase == .finished)
        #expect(session.result == 1)
    }

    @Test func aWeakProofSaysWhatToWorkOnAndTheLessonStartsAgain() {
        let session = Self.session("copy", isProof: true)
        Self.play(session, [64, 67, 65, 65, 67])
        #expect(session.stepIndex == 1)
        Self.play(session, [60, 62, 64, 64, 62, 65, 60])
        #expect(session.phase == .finished)
        #expect(session.result! < LessonProgress.passShare)
        #expect(session.weakSpot?.contains("G in place of F") == true)
        session.startLesson()
        #expect(!session.isProof && session.stepIndex == 0 && session.result == nil)
    }

    @Test func theProofOfAnExerciseAlsoPassesItsSkill() throws {
        let container = try ProgressSchema.makeContainer(inMemory: true)
        let store = ProgressStore(context: container.mainContext)
        let session = Self.session("right-five", isProof: true)
        try Self.playInTime(session)
        #expect(session.result == 1 && session.provesSkill)
        store.recordLesson(session.lesson, proof: session.result, provesSkill: session.provesSkill, at: Self.start)
        #expect(Set(store.skillsLastPassed.keys) == ["five-finger-right"])
        #expect(LessonProgress.states(plays: store.plays, now: Self.start)["right-five"] == .proved)
    }

    @Test func aLessonIsLearnedTodayAndDueTomorrow() {
        let plays = [PlayRecord(date: Self.start, item: "lesson:keys", result: 1)]
        #expect(LessonProgress.states(plays: plays, now: Self.start)["keys"] == .learned)
        let tomorrow = Self.start.addingTimeInterval(86_400)
        #expect(LessonProgress.states(plays: plays, now: tomorrow)["keys"] == .due)
        let weak = plays + [PlayRecord(date: tomorrow, item: "proof:keys", result: 0.5)]
        #expect(LessonProgress.states(plays: weak, now: tomorrow)["keys"] == .due, "a weak proof asks again")
        let good = weak + [PlayRecord(date: tomorrow, item: "proof:keys", result: 0.9)]
        #expect(LessonProgress.states(plays: good, now: tomorrow)["keys"] == .proved)
    }

    // MARK: An honest end

    @Test func goingOnPastAMistakeLeavesTheLessonOpen() {
        let session = Self.session("right-five")
        Self.play(session, [60, 65, 62, 64])
        session.next()
        #expect(session.done.isEmpty && session.stepIndex == 1)
        while session.phase != .finished { session.next() }
        #expect(session.openSteps.count == 4 && session.learnedShare == 0)
    }

    @Test func oneSlipInALongPhraseIsFine() {
        let session = Self.session("right-five", step: 2)
        Self.play(session, [60, 62, 64, 67, 65, 67, 65, 64, 62, 60])
        guard case .advice = session.phase else { Issue.record("the coach still names it"); return }
        session.next()
        #expect(session.done == [2])
    }

    @Test func theOpenStepsComeAgainAndOnlyThose() {
        let session = Self.session("keys")
        session.next()
        session.next()
        // Find C is left out, the rest is right.
        session.next()
        Self.play(session, [53, 65])
        session.next()
        Self.play(session, [50, 62])
        session.next()
        Self.play(session, [60])
        session.next()
        #expect(session.phase == .finished)
        #expect(session.openSteps.map(\.title) == ["Find C"])
        session.startOpenSteps()
        #expect(session.stepIndex == 2 && session.phase == .working)
        Self.play(session, [48, 60, 72])
        session.next()
        #expect(session.phase == .finished, "the steps already right do not come again")
        #expect(session.openSteps.isEmpty && session.learnedShare == 1)
    }

    @Test func aLessonWithOpenStepsIsNotLearned() {
        let tomorrow = Self.start.addingTimeInterval(86_400)
        let plays = [PlayRecord(date: Self.start, item: "lesson:keys", result: 0.5)]
        #expect(LessonProgress.states(plays: plays, now: Self.start)["keys"] == .started)
        #expect(LessonProgress.states(plays: plays, now: tomorrow)["keys"] == .started, "no proof is asked of it")
        let finished = plays + [PlayRecord(date: Self.start, item: "lesson:keys", result: 1)]
        #expect(LessonProgress.states(plays: finished, now: Self.start)["keys"] == .learned)
    }

    // MARK: Where to start

    private static func round(of placement: Placement) -> LessonSession? {
        if case .playing(let session) = placement.phase { session } else { nil }
    }

    @Test func fiveNotesByHeartShowTheFirstThreeLessons() throws {
        let placement = Placement(states: LessonProgress.states(plays: [], now: Self.start))
        #expect(placement.roundCount == 7)
        placement.begin()
        let session = try #require(Self.round(of: placement))
        #expect(session.lesson.id == "right-five" && session.isProof)
        try Self.playInTime(session)
        #expect(placement.finish(session).map(\.id) == ["keys", "fingers", "right-five"])
        #expect(Self.round(of: placement)?.lesson.id == "copy")
    }

    @Test func theLessonsStartWhereARoundDoesNotWork() throws {
        let placement = Placement(states: LessonProgress.states(plays: [], now: Self.start))
        placement.begin()
        try Self.playInTime(#require(Self.round(of: placement)))
        _ = placement.finish(try #require(Self.round(of: placement)))
        let session = try #require(Self.round(of: placement))
        Self.play(session, [64, 67, 65, 65, 67])
        Self.play(session, [60, 62, 64, 64, 62, 65, 60])
        #expect(placement.finish(session).isEmpty)
        guard case .missed = placement.phase else { Issue.record("asks for another try first"); return }
        placement.startHere()
        #expect(placement.start?.id == "beat")
    }

    @Test func whoHasShownEveryLessonNeedsNoPlacement() {
        let plays = Lesson.all.map { PlayRecord(date: Self.start, item: "proof:\($0.id)", result: 1) }
        #expect(!Placement.isUseful(states: LessonProgress.states(plays: plays, now: Self.start)))
        #expect(Placement.isUseful(states: LessonProgress.states(plays: [], now: Self.start)))
    }

    @Test func whoPassedTheTestsNeedNotDoTheirLessons() {
        let states = LessonProgress.states(plays: [], passed: ["treble"], now: Self.start)
        #expect(states["treble-five"] == .proved && states["steps-skips"] == .proved)
        #expect(states["landmarks"] == .new, "it teaches a note of the bass clef too")
        #expect(states["keys"] == .new)
    }

    // MARK: On the staff

    @Test func noNoteOfALessonCrossesABarLine() {
        for score in Lesson.all.flatMap({ $0.steps + $0.proof }).compactMap(\.score) {
            for event in score.events {
                #expect(score.bar(atBeat: event.start) == score.bar(atBeat: event.start + event.beats - 0.001), "\(score.id) at \(event.start)")
            }
        }
    }

    @Test func aDrillOfAStaffPhraseStaysOnTheStaff() {
        let session = Self.session("treble-five", step: 2)
        #expect(session.show == .staff && session.targets == nil)
        Self.play(session, [64, 60, 62, 65, 64, 67, 60])
        session.startDrill()
        #expect(session.show == .staffAndKeys && session.targets != nil)
    }

    @Test func bothHandsReadOneAfterTheOther() {
        let session = Self.session("both-read", step: 2)
        #expect(session.moments.count == 10 && session.score?.barCount == 4)
        Self.play(session, [67, 65, 64, 55, 53, 52, 64, 62, 60, 48])
        #expect(session.phase == .stepDone)
    }
}
