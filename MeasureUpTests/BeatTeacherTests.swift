import Foundation
import Testing
@testable import MeasureUp

/// Takes with the beat, as the developer inspector shows them.
struct BeatTeacherTests {
    private let score = SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter }!

    /// Every note of the piece `late` seconds after its beat. The count-in lasted 3 seconds from the first key.
    private func take(tempo: Double = 0.8, late: Double = 0, without missed: Range<Double> = 0..<0, minute: Int = 0) -> Take {
        var take = Take(scoreID: score.id, date: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(minute) * 60),
                        bars: 1...16, hands: .both, tempo: tempo, downbeat: 3000, isExercise: false)
        take.ended = .finished
        let map = score.tempoMap(share: tempo)
        take.presses = ScoreMoment.moments(in: score, bars: 1...16, hands: .both).filter { !missed.contains($0.start) }.map {
            .init(note: $0.notes.first!, time: 3000 + Int((map.seconds(from: 0, to: $0.start) + late) * 1000), source: .midi)
        }
        return take
    }

    /// Lost at bar 9, back at the end of bar 10.
    private func lost(tempo: Double = 0.8, minute: Int) -> Take { take(tempo: tempo, without: 32..<39, minute: minute) }

    /// What each take says, oldest first.
    private func lines(_ takes: [Take]) -> [[String]] {
        TakeReport.reports(for: takes.map { ($0, []) }, score: score).reversed().map { $0.beat ?? [] }
    }

    @Test func secondStuckAtTheSamePlaceOffersTheSection() {
        let said = lines([lost(minute: 0), take(without: 32..<33, minute: 1), lost(minute: 2)])
        #expect(said[0] == ["With the beat at 80%", "Bar 9 · Join · Stuck", "Bar 13 · Join · Clean", "Bar 9 got away. Play it once more."])
        #expect(said[1][1] == "Bar 9 · Join · Recovered")
        #expect(said[2].last == "Offers Practise bars 8–10")
    }

    @Test(arguments: [0.8, 0.7])
    func aCleanPassOrAnotherTempoStartsAgain(tempo: Double) {
        let between = tempo == 0.8 ? [take(minute: 1)] : []
        #expect(lines([lost(minute: 0)] + between + [lost(tempo: tempo, minute: 2)]).last?.last == "Bar 9 got away. Play it once more.")
    }

    @Test func smallSlipsAreAGoodTake() {
        var slip = take()
        slip.presses.insert(contentsOf: (0..<4).map { .init(note: 65, time: $0 * 500, source: .midi) }, at: 0)
        slip.presses.insert(.init(note: 65, time: slip.presses[20].time, source: .midi), at: 20)
        #expect(lines([slip])[0].last == "That went well at 80%.")
        #expect(lines([take(late: 0.2)])[0].last == "That went well at 80%.")
        #expect(lines([take(tempo: 1)])[0].last == "Done for today, or choose another song.")
    }

    private func runs(_ takes: [Take]) -> [BeatTeacher.Run] { takes.compactMap { BeatTeacher.judge($0, score: score) } }

    @Test func aGoodTakeSaysDoneFirstAndOffersFasterBelowFullTempo() throws {
        let good = try #require(BeatTeacher.suggestion(after: runs([take()]), in: score))
        #expect(good.decision.action == .finish && good.decision.title == "Done for today")
        #expect(abs(try #require(good.decision.fasterTempo) - 0.9) < 0.001)
        #expect(BeatTeacher.suggestion(after: runs([take(tempo: 1)]), in: score)?.decision.fasterTempo == nil)
    }

    @Test func notNowAndADoneExerciseSilenceTheOffer() throws {
        let takes = runs([lost(minute: 0), lost(minute: 2)])
        let step = try #require(BeatTeacher.suggestion(after: takes, in: score))
        #expect(step.decision.action == .focus(8...10, pulse: false))
        var offer = PassageOffer(place: try #require(step.offer), offered: takes[1].date)
        offer.declined = takes[1].date
        #expect(BeatTeacher.suggestion(after: takes, in: score, offers: [offer])?.offer == nil)
        offer.declined = nil
        offer.exercised = takes[1].date.addingTimeInterval(-60)
        let again = BeatTeacher.suggestion(after: takes, in: score, offers: [offer])
        #expect(again?.decision.message == "Bar 9 got away. Play it once more.")
    }

    /// First the keys at my pace, then the beat one step slower, then back to the piece.
    @Test func theExerciseAddsTheBeatAfterTheKeys() throws {
        let piece = try #require(PilotPiece(score: score))
        var settings = PracticeSettings.lesson(score, from: 8, hands: .both)
        settings.bars = 8...10
        let moments = ScoreMoment.moments(in: score, bars: 8...10, hands: .both)
        func next(_ mark: BeatFollower.Mark?) -> TeachingDecision.Action {
            let run = TeacherRun(settings: settings, moments: moments, wrong: moments.map { _ in 0 },
                                 marks: mark.map { mark in moments.map { _ in mark } })
            return PracticeTeacher.next(piece: piece, settings: settings, run: run, previous: nil, focused: true, returnTempo: 0.8).action
        }
        #expect(next(nil) == .focus(8...10, pulse: true))
        settings.inTime = true
        settings.tempo = 0.7
        #expect(next(.late) == .connect)
        #expect(next(.missed) == .slower)
    }

    @Test func aPhraseInTheLastBarNamesNoBarPastTheEnd() throws {
        var short = score
        // The phrase at bar 13 is then in the last bar.
        short.events.removeAll { $0.start >= score.startBeat(ofBar: 14) }
        try #require(short.barCount == 13)
        var played = take()
        played.presses = played.presses.filter { $0.time < 3000 + Int(score.tempoMap(share: 0.8).seconds(from: 0, to: 56) * 1000) }
        let bars = try #require(BeatTeacher.judge(Take(scoreID: played.scoreID, date: played.date, bars: 1...13, hands: .both,
                                                       tempo: 0.8, downbeat: 3000, isExercise: false, ended: .finished,
                                                       presses: played.presses), score: short)).places.map(\.place.bars)
        #expect(bars.last == 12...13)
    }

    /// What the card says about a take with these marks: the helper's answer and the older rules together.
    private func card(missed: Range<Double> = 0..<0, late: Double? = nil, wrong: Double? = nil, twice: Bool = false,
                      playedTo: Double = .infinity) throws -> TeachingDecision.Action {
        let piece = try #require(PilotPiece(score: score))
        var settings = PracticeSettings.lesson(score, from: 1, hands: .both, inTime: true)
        settings.tempo = 0.8
        let moments = ScoreMoment.moments(in: score, bars: 1...16, hands: .both)
        let run = TeacherRun(settings: settings, moments: moments, wrong: moments.map { $0.start == wrong ? 1 : 0 },
                             marks: moments.map { missed.contains($0.start) ? .missed : $0.start == late ? .late : .onTime })
        let beat = try #require(BeatTeacher.suggestion(after: runs([take()]), in: score)).decision
        return PracticeTeacher.next(piece: piece, settings: settings, run: run, previous: twice ? run : nil, focused: false,
                                    beat: beat, playedTo: playedTo).action
    }

    @Test func halfASectionMissedIsNotDoneForToday() throws {
        // Six of the eleven notes in bars 5–8.
        let missed = 16.0..<ScoreMoment.moments(in: score, bars: 5...8, hands: .both)[6].start
        #expect(try #require(BeatTeacher.suggestion(after: runs([take(without: missed)]), in: score)).decision.action == .finish)
        #expect(try card(missed: missed) == .focus(5...8, pulse: false))
        // Not played after a stop, so not counted.
        #expect(try card(missed: missed, playedTo: 15) == .finish)
    }

    @Test func theOlderRulesForRepeatedProblemsStay() throws {
        #expect(try card(wrong: 20) == .finish)
        #expect(try card(wrong: 20, twice: true) == .focus(5...7, pulse: false))
        #expect(try card(late: 20, twice: true) == .focus(5...7, pulse: true))
        // At the start of bar 9 being stuck replaces them.
        #expect(try card(wrong: 32, twice: true) == .finish)
    }

    @Test func theDayAfterNotNowTheCountStartsAgain() throws {
        let day = 24 * 60
        let takes = runs([lost(minute: 0), lost(minute: 2), lost(minute: day), lost(minute: day + 2)])
        let place = try #require(BeatTeacher.suggestion(after: Array(takes.prefix(2)), in: score)?.offer)
        var offer = PassageOffer(place: place, offered: takes[1].date)
        offer.declined = takes[1].date
        let next = { (count: Int) in BeatTeacher.suggestion(after: Array(takes.prefix(count)), in: score, offers: [offer]) }
        #expect(next(3)?.offer == nil)
        #expect(next(4)?.offer == place)
    }

    @Test func stoppingAtBar13IsStuckThere() {
        let said = lines([take(without: 48..<100)])[0]
        #expect(Array(said[1...]) == ["Bar 9 · Join · Clean", "Bar 13 · Join · Stuck", "Bar 13 got away. Play it once more."])
    }

    @Test func theMicrophoneNeverCausesAnOffer() {
        var heard = lost(minute: 0)
        heard.presses = heard.presses.map { .init(note: $0.note, time: $0.time, source: .microphone) }
        #expect(lines([heard])[0][1] == "Bar 9 · Join · Not sure")
    }

    @Test func takesWithoutASavedBeatStaySilent() {
        var old = take()
        old.downbeat = nil
        let report = TakeReport.reports(for: [(old, [])], score: score)[0]
        #expect(report.beat == nil && report.notJudged == "Not judged · Practice in time")
    }
}
