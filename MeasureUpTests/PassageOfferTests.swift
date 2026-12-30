import Foundation
import Testing
@testable import MeasureUp

/// Offering an exercise and checking it later: the test takes of docs/teacher-first-milestone.md, section 6,
/// that need offer history. Dates are injected.
struct PassageOfferTests {
    private let score = SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter }!
    private var piece: PilotPiece { PilotPiece(score: score)! }
    /// Noon, so that a few minutes later is still the same day.
    private let day1 = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 12))!
    private var day2: Date { Calendar.current.date(byAdding: .day, value: 1, to: day1)! }
    private var day3: Date { Calendar.current.date(byAdding: .day, value: 2, to: day1)! }
    private let join = Place(bar: 9, entry: .join)
    private let start = Place(bar: 13, entry: .start)

    private func recorder() -> TakeRecorder {
        var recorder = TakeRecorder(score: score)
        recorder.file = .temporaryDirectory.appending(path: "\(UUID().uuidString)/takes.json")
        return recorder
    }

    /// Plays a clean take of `bars`. With `brokenAt`, two wrong keys instead of that bar's first note, then a stop.
    private func play(_ bars: ClosedRange<Int>, brokenAt: Int? = nil, on date: Date, exercise: Bool = false,
                      in recorder: inout TakeRecorder) async {
        let moments = ScoreMoment.moments(in: score, bars: bars, hands: .both)
        var presses = moments.map { (note: $0.notes.first!, beat: $0.start - score.startBeat(ofBar: bars.lowerBound)) }
        if let brokenAt, let index = moments.firstIndex(where: { score.bar(atBeat: $0.start) == brokenAt }) {
            let beat = presses[index].beat
            presses = presses.prefix(index) + [(65, beat), (67, beat + 1)]
        }
        let take = Take(scoreID: score.id, date: date, bars: bars, hands: .both, tempo: nil, isExercise: exercise)
        for (id, press) in presses.enumerated() {
            recorder.record(.init(id: id + 1, note: press.note, velocity: 90, source: .midi, held: [],
                                  time: date.addingTimeInterval(press.beat * 0.6)), from: NoteInput(), opening: take)
        }
        recorder.end(.finished, usedHints: false)
        await recorder.settled()
    }

    /// Two broken joins at bar 9, offered on the first day.
    private func offeredJoin() async -> TakeRecorder {
        var recorder = recorder()
        await play(5...16, brokenAt: 9, on: day1, in: &recorder)
        #expect(recorder.dueOffer(at: day1) == nil)
        await play(5...16, brokenAt: 9, on: day1 + 60, in: &recorder)
        #expect(recorder.dueOffer(at: day1 + 60) == join)
        recorder.offered(join, at: day1 + 61)
        return recorder
    }

    /// The saved takes keep their attempts, but a file without them, or with some that cannot be read, gives the same offer.
    @Test func judgesTheTakesAgainWhenTheirAttemptsAreMissing() async throws {
        var recorder = await offeredJoin()
        let takes = recorder.takeFile.takes()
        func startAppAgain() async {
            recorder.desk = TakeDesk()
            #expect(!recorder.isJudged && recorder.dueOffer(at: day1 + 60) == nil)
            recorder.load()
            await recorder.settled()
            #expect(recorder.isJudged)
        }
        let json = try NSData(contentsOf: recorder.file).decompressed(using: .lzfse) as Data
        var saved = try #require(JSONSerialization.jsonObject(with: json) as? [[String: Any]])
        for index in saved.indices {
            #expect(saved[index]["judgement"] != nil)
            saved[index]["judgement"] = Data("other rules".utf8).base64EncodedString()
        }
        try (JSONSerialization.data(withJSONObject: saved) as NSData).compressed(using: .lzfse).write(to: recorder.file)
        await startAppAgain()
        #expect(recorder.takeFile.takes() == takes)
        #expect(recorder.dueOffer(at: day1 + 60) == join)
        // As the app saved them before takes were stored whole.
        try JSONEncoder().encode(takes).write(to: recorder.file)
        await startAppAgain()
        #expect(recorder.takeFile.takes() == takes)
        #expect(recorder.dueOffer(at: day1 + 60) == join)
        await play(1...16, on: day1 + 120, in: &recorder)
        #expect(recorder.dueOffer(at: day1 + 120) == nil)
    }

    /// The screens wait for the last take, so they never show what was due before it.
    @Test func aTakeOnItsWayIsNotJudgedYet() async {
        var recorder = await offeredJoin()
        let journal = journal(join)
        #expect(plan(recorder, journal: journal, at: day1 + 70).isReady)
        for second in [100.0, 200] {
            recorder.record(.init(id: 1, note: 60, velocity: 90, source: .midi, held: [], time: day1 + second), from: NoteInput(),
                            opening: Take(scoreID: score.id, date: day1 + second, bars: 1...16, hands: .both, tempo: nil, isExercise: false))
            recorder.end(.left, usedHints: false)
        }
        #expect(!recorder.isJudged)
        #expect(!plan(recorder, journal: journal, at: day1 + 210).isReady)
        await recorder.settled()
        #expect(recorder.isJudged)
        #expect(plan(recorder, journal: journal, at: day1 + 210).isReady)
        // One after another, so neither overwrites the other.
        #expect(recorder.takeFile.takes().map(\.date) == [0, 60, 100, 200].map { day1 + $0 })
        // Without an offer in the journal there is nothing to wait for when the app starts.
        recorder.desk = TakeDesk()
        #expect(!plan(recorder, journal: journal, at: day1 + 210).isReady)
        #expect(plan(recorder, journal: PieceJournal(), at: day1 + 210).isReady)
    }

    /// The offer as the journal keeps it after the result card.
    private func journal(_ place: Place, from: Int = 5) -> PieceJournal {
        var journal = PieceJournal()
        journal.next = PracticeTeacher.exercise(place, in: score)
        journal.offer = place
        journal.from = from
        journal.last = 16
        journal.hands = Hands.both.rawValue
        journal.savedAt = day1 + 61
        return journal
    }

    private func plan(_ recorder: TakeRecorder, journal: PieceJournal, at now: Date) -> PiecePlan {
        var memory = PhraseMemory()
        memory.lastVisit = day1
        return PiecePlan(piece: piece, memory: memory, journal: journal, recorder: recorder, now: now)
    }

    @Test func homeShowsAnUnansweredOfferUntilACleanWholePieceWithdrawsIt() async {
        var recorder = await offeredJoin()
        let pending = plan(recorder, journal: journal(join), at: day1 + 70)
        #expect(pending.settings.bars == 8...10)
        #expect(pending.settings.returnBars == 5...16)
        // The button names the bars, the heading keeps the phrase.
        #expect(pending.title == piece.phrase(at: 9).title)

        await play(1...16, on: day1 + 120, in: &recorder)
        #expect(recorder.dueOffer(at: day1 + 130) == nil)
        let withdrawn = plan(recorder, journal: journal(join), at: day1 + 130)
        #expect(withdrawn.settings.returnBars == nil)
    }

    @Test func notNowLastsTheDayAndThenNeedsTwoNewBreaks() async {
        var recorder = await offeredJoin()
        recorder.declined(join, at: day1 + 70)
        #expect(recorder.dueOffer(at: day1 + 80) == nil)
        await play(5...16, brokenAt: 9, on: day1 + 200, in: &recorder)
        await play(5...16, brokenAt: 9, on: day1 + 300, in: &recorder)
        #expect(recorder.dueOffer(at: day1 + 310) == nil)
        #expect(recorder.dueOffer(at: day2) == nil)
        await play(5...16, brokenAt: 9, on: day2, in: &recorder)
        #expect(recorder.dueOffer(at: day2 + 10) == nil)
        await play(5...16, brokenAt: 9, on: day2 + 60, in: &recorder)
        #expect(recorder.dueOffer(at: day2 + 70) == join)
    }

    @Test func notNowKeepsTheOlderRulesAwayFromThoseBarsForTheDay() async {
        let recorder = await offeredJoin()
        recorder.declined(join, at: day1 + 70)
        #expect(recorder.declinedBars(at: day1 + 80) == [8...10])
        #expect(recorder.declinedBars(at: day2) == [])

        let settings = PracticeSettings.lesson(score, from: 1, hands: .both)
        let moments = ScoreMoment.moments(in: score, bars: 1...16, hands: .both)
        func next(wrongAt beats: [Double], declined: [ClosedRange<Int>]) -> TeachingDecision.Action {
            var run = TeacherRun(settings: settings, moments: moments, wrong: moments.map { _ in 0 }, marks: nil)
            for beat in beats { run.issues[beat] = .pitch }
            return PracticeTeacher.next(piece: piece, settings: settings, run: run, previous: run, focused: false,
                                        declined: declined).action
        }
        // The second note of a bar, which the older rule still covers.
        let (nine, thirteen) = (score.startBeat(ofBar: 9) + 1, score.startBeat(ofBar: 13) + 1)
        #expect(next(wrongAt: [nine], declined: []) == .focus(8...10, pulse: false))
        #expect(next(wrongAt: [nine], declined: [8...10]) != .focus(8...10, pulse: false))
        #expect(next(wrongAt: [thirteen], declined: [13...14]) != .focus(12...14, pulse: false))
        #expect(next(wrongAt: [nine, thirteen], declined: [13...14]) == .focus(8...10, pulse: false))
        // The whole phrase 9 to 12 overlaps too.
        let phrase = moments.map(\.start).filter { (32..<48).contains($0) }
        #expect(next(wrongAt: phrase, declined: [8...10]) != .focus(9...12, pulse: false))

        var memory = PhraseMemory()
        memory.revisit = 9
        memory.lastVisit = day1
        let home = PiecePlan(piece: piece, memory: memory, journal: PieceJournal(), recorder: recorder, now: day1 + 80)
        #expect(home.title != "Join into bar 9")
        #expect(PiecePlan(piece: piece, memory: memory, journal: PieceJournal(), recorder: recorder, now: day2).title == "Join into bar 9")
    }

    @Test(arguments: [(9, 5), (13, 9)]) func notNowForAStartAlsoSilencesTheJoinThere(bar: Int, from: Int) async {
        var recorder = recorder()
        await play(from...16, brokenAt: bar, on: day1, in: &recorder)
        await play(from...16, brokenAt: bar, on: day1 + 60, in: &recorder)
        await play(bar...16, brokenAt: bar, on: day1 + 120, in: &recorder)
        await play(bar...16, brokenAt: bar, on: day1 + 180, in: &recorder)
        let start = Place(bar: bar, entry: .start), join = Place(bar: bar, entry: .join)
        #expect(recorder.dueOffer(at: day1 + 190) == start)
        recorder.offered(start, at: day1 + 190)
        recorder.declined(start, at: day1 + 200)
        #expect(recorder.dueOffer(at: day1 + 210) == nil)
        await play(from...16, brokenAt: bar, on: day1 + 300, in: &recorder)
        #expect(recorder.dueOffer(at: day1 + 310) == nil)
        // The next day the joins before the decline are gone too.
        #expect(recorder.dueOffer(at: day2) == nil)
        await play(from...16, brokenAt: bar, on: day2, in: &recorder)
        #expect(recorder.dueOffer(at: day2 + 10) == nil)
        await play(from...16, brokenAt: bar, on: day2 + 60, in: &recorder)
        #expect(recorder.dueOffer(at: day2 + 70) == join)
    }

    @Test func notNowLeavesTheOtherPlaceItsOffer() async {
        var recorder = await offeredJoin()
        recorder.declined(join, at: day1 + 70)
        await play(9...16, brokenAt: 13, on: day1 + 100, in: &recorder)
        await play(9...16, brokenAt: 13, on: day1 + 160, in: &recorder)
        #expect(recorder.dueOffer(at: day1 + 170) == Place(bar: 13, entry: .join))
    }

    @Test func theRunReportDoesNotSuggestDeclinedBars() {
        func practice(_ mistakes: [Int: Int], worst: ClosedRange<Int>? = nil, declined: [ClosedRange<Int>]) -> ClosedRange<Int>? {
            let all = Dictionary(uniqueKeysWithValues: (1...16).map { ($0, mistakes[$0] ?? 0) })
            return RunReport(bars: 1...16, mistakes: all, worstSection: worst, declined: declined).practiceBars
        }
        #expect(practice([9: 3, 10: 2], declined: []) == 9...10)
        #expect(practice([9: 3, 10: 2], declined: [8...10]) == nil)
        #expect(practice([13: 3, 14: 2], declined: [13...14]) == nil)
        // Another place is still suggested.
        #expect(practice([9: 3, 2: 2], declined: [8...10]) == 2...3)
        let report = RunReport(bars: 1...16, mistakes: [9: 3, 1: 0], declined: [8...10])
        #expect(report.weakBars == [9])
    }

    @Test func anotherSongDoesNotAnswerAnOffer() async {
        let recorder = await offeredJoin()
        var other = TakeRecorder(score: SongLibrary.loadBundled().songs.first { $0.id == "ode-to-joy" }!)
        other.file = recorder.file.deletingLastPathComponent().appending(path: other.file.lastPathComponent)
        #expect(recorder.openOffer(practising: 8...10) == join)
        #expect(other.openOffer(practising: 8...10) == nil)
    }

    @Test func aCleanExerciseIsCheckedInThePieceAndOnALaterDay() async {
        var recorder = await offeredJoin()
        #expect(recorder.openOffer(practising: 8...10) == join)
        await play(8...10, on: day1 + 120, exercise: true, in: &recorder)
        recorder.exercised(join, at: day1 + 130)
        #expect(recorder.dueOffer(at: day1 + 140) == nil)
        // An exercise take is never an attempt, and a start is not the check of a join.
        #expect(recorder.offers()[0].improved == nil)
        await play(9...16, on: day1 + 150, in: &recorder)
        #expect(recorder.offers()[0].improved == nil)

        await play(5...16, on: day1 + 200, in: &recorder)
        #expect(recorder.offers()[0].improved == true)
        #expect(recorder.offers()[0].held == nil)
        #expect(recorder.visit(at: day1 + 300) == nil)
        #expect(recorder.visit(at: day2) == join)

        await play(5...16, on: day2, in: &recorder)
        #expect(recorder.offers()[0].held == true)
        #expect(recorder.visit(at: day3) == nil)
        #expect(recorder.offers()[0].history.suffix(2) == ["Improved in the piece", "Held on a later day"])
    }

    @Test func aBreakOnTheLaterDayCountsAsTheFirstOfTwo() async {
        var recorder = await offeredJoin()
        recorder.exercised(join, at: day1 + 130)
        await play(5...16, brokenAt: 9, on: day2, in: &recorder)
        #expect(recorder.offers()[0].improved == false)
        #expect(recorder.offers()[0].held == false)
        #expect(recorder.dueOffer(at: day2 + 10) == nil)
        await play(5...16, brokenAt: 9, on: day2 + 60, in: &recorder)
        #expect(recorder.dueOffer(at: day2 + 70) == join)
    }

    @Test func homeVisitsThePassageOnceOnALaterDay() {
        let recorder = recorder()
        for (place, bar) in [(start, 13), (join, 5), (Place(bar: 13, entry: .join), 9), (Place(bar: 9, entry: .start), 9)] {
            recorder.deleteTakes()
            try? FileManager.default.removeItem(at: recorder.file.deletingLastPathComponent())
            recorder.offered(place, at: day1)
            recorder.exercised(place, at: day1 + 60)
            #expect(plan(recorder, journal: PieceJournal(), at: day1 + 70).visit == nil)
            let visit = plan(recorder, journal: PieceJournal(), at: day2)
            #expect(visit.visit == place)
            #expect(visit.settings.bars == bar...16)
            #expect(visit.settings.hands == .both && !visit.settings.inTime)
            #expect(visit.title == piece.phrase(at: bar).title)
            // Starting from Home and from the song page both come here.
            visit.useVisit()
            #expect(plan(recorder, journal: PieceJournal(), at: day2 + 60).visit == nil)
        }
    }

    @Test func aDueOfferBeatsTheWorstPhraseAndTheRepeatedProblem() {
        let settings = PracticeSettings.lesson(score, from: 1, hands: .both)
        var run = TeacherRun(settings: settings, moments: ScoreMoment.moments(in: score, bars: 1...16, hands: .both),
                             wrong: Array(repeating: 0, count: 44), marks: nil)
        for event in ScoreMoment.moments(in: score, bars: 1...4, hands: .both) { run.issues[event.start] = .pitch }
        func next(_ offer: Place?, focused: Bool = false) -> TeachingDecision.Action {
            PracticeTeacher.next(piece: piece, settings: settings, run: run, previous: run, focused: focused, offer: offer).action
        }
        #expect(next(nil) == .focus(1...4, pulse: false))
        #expect(next(start) == .focus(13...14, pulse: false))
        #expect(next(join) == .focus(8...10, pulse: false))
        #expect(next(join, focused: true) == .repeatTake)
    }

    @Test func theOldRulesSkipTheFirstBeatsOfBars9And13InFreePracticeWithBothHandsOnly() {
        let beat9 = score.startBeat(ofBar: 9)
        func run(hands: Hands, at beat: Double) -> TeacherRun {
            let settings = PracticeSettings.lesson(score, from: 1, hands: hands)
            let moments = ScoreMoment.moments(in: score, bars: 1...16, hands: hands)
            var run = TeacherRun(settings: settings, moments: moments, wrong: Array(repeating: 0, count: moments.count), marks: nil)
            run.issues = [beat: .pitch]
            return run
        }
        func revisit(_ hands: Hands, _ beat: Double) -> Int? {
            PracticeTeacher.revisitBar(piece: piece, hands: hands, run: run(hands: hands, at: beat), previous: run(hands: hands, at: beat))
        }
        #expect(revisit(.both, beat9) == nil)
        #expect(revisit(.both, score.startBeat(ofBar: 13)) == nil)
        #expect(revisit(.both, beat9 + 1) == 9)
        #expect(revisit(.right, beat9) == 9)

        var memory = PhraseMemory()
        for _ in 1...2 { memory.record(piece: piece, through: 16, hands: .both, misses: [beat9], from: 1) }
        #expect(memory.revisit == nil)
        for _ in 1...2 { memory.record(piece: piece, through: 16, hands: .both, misses: [beat9 + 1], from: 1) }
        #expect(memory.revisit == 9)
    }

    @Test func dataSavedBeforeOffersStillLoads() async throws {
        let old = #"{"covered":[1],"clean":[],"playedWithoutHints":false,"recalled":false,"from":1,"last":16}"#
        let journal = try JSONDecoder().decode(PieceJournal.self, from: Data(old.utf8))
        #expect(journal.covered == [1] && journal.offer == nil)

        var recorder = recorder()
        await play(5...16, brokenAt: 9, on: day1, in: &recorder)
        await play(5...16, brokenAt: 9, on: day1 + 60, in: &recorder)
        // Takes recorded before there were offers make one due.
        #expect(recorder.offers().isEmpty)
        #expect(recorder.dueOffer(at: day2) == join)
    }

    @Test func theInspectorKeepsOldDecisionsAndSaysDeclined() async {
        var recorder = await offeredJoin()
        recorder.declined(join, at: day1 + 70)
        await play(5...16, brokenAt: 9, on: day1 + 200, in: &recorder)
        let reports = TakeReport.reports(for: recorder.takeFile.judgedTakes(), offers: recorder.offers(), score: score)
        #expect(reports.map { $0.passages.first?.decision } ==
                ["Silent · Declined today", "Would offer · Practise bars 8–10", "Silent · First break"])
        #expect(reports[0].outstanding == nil)
    }
}
