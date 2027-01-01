import Foundation
import Testing
@testable import MeasureUp

/// The offer in the songbook and in imported songs: which phrases count, the bars, the words and what is kept.
struct SongOfferTests {
    private static let songs = SongLibrary.loadBundled().songs
    private let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 12))!

    private func song(_ id: String) throws -> Score { try #require(Self.songs.first { $0.id == id }) }

    private func recorder(_ score: Score) -> TakeRecorder {
        var recorder = TakeRecorder(score: score)
        recorder.file = .temporaryDirectory.appending(path: "\(UUID().uuidString)/\(score.id).json")
        return recorder
    }

    /// Plays `bars`, up to two wrong keys instead of the phrase in `brokenAt`.
    private func play(_ bars: ClosedRange<Int>, brokenAt beat: Double? = nil, at date: Date, in recorder: inout TakeRecorder) async {
        let score = recorder.score
        let opening = Take(scoreID: score.id, date: date, bars: bars, hands: .both, tempo: nil, isExercise: false)
        var keys: [(note: Int, beat: Double)] = []
        for moment in ScoreMoment.moments(in: score, bars: bars, hands: .both) {
            if let beat, moment.start >= beat {
                keys += [(105, moment.start), (106, moment.start + 0.5)]
                break
            }
            keys += moment.notes.sorted().map { ($0, moment.start) }
        }
        let start = score.startBeat(ofBar: bars.lowerBound)
        for (id, key) in keys.enumerated() {
            recorder.record(.init(id: id + 1, note: key.note, velocity: 90, source: .midi, held: [],
                                  time: date.addingTimeInterval((key.beat - start) * 0.9)), from: NoteInput(), opening: opening)
        }
        recorder.end(.finished, usedHints: false)
        await recorder.settled()
    }

    /// Gets stuck at each of `beats`, a minute apart, and gives the offer.
    private func offer(in score: Score, stuckAt beats: [Double], _ entry: Attempt.Entry, isElsewhere: Bool) async throws -> Place {
        var recorder = recorder(score)
        for (index, beat) in beats.enumerated() {
            let bar = score.bar(atBeat: beat)
            #expect(recorder.dueOffer(at: noon + 3600) == nil)
            await play((entry == .start ? bar : bar - 1)...bar + 2, brokenAt: beat, at: noon + Double(index) * 60, in: &recorder)
        }
        let place = try #require(recorder.dueOffer(at: noon + 3600))
        #expect(place.entry == entry)
        #expect(recorder.isElsewhere(place) == isElsewhere)
        return place
    }

    @Test func gymnopedie() async throws {
        let score = try song("gymnopedie-1")
        let start = try await offer(in: score, stuckAt: [13, 13], .start, isElsewhere: false)
        #expect(start.caption(in: score) == "Bar 5, beat 2")
        #expect(PracticeTeacher.exercise(start, in: score).title == "Practise bars 5–6")
        #expect(start.message(in: score) == "Play the chord together. Keep going.")
        let join = try await offer(in: score, stuckAt: [13, 13], .join, isElsewhere: false)
        #expect(PracticeTeacher.exercise(join, in: score).title == "Practise bars 4–6")
        #expect(join.message(in: score) == "Play into the chord without stopping.")
        #expect(join.visitBar(in: score) == 4 && start.visitBar(in: score) == 5)
    }

    @Test func furEliseCountsTheReturnsOfTheTuneTogether() async throws {
        let score = try song("fur-elise")
        let bar15 = 22.0, bar38 = 56.5, bar52 = 77.5
        let start = try await offer(in: score, stuckAt: [bar15, bar52], .start, isElsewhere: true)
        #expect(start.caption(in: score) == "Bar 1, beat 3")
        #expect(start.bars == 1...2)
        #expect(start.message(in: score) == "Play the lead-in notes and keep going.")
        let join = try await offer(in: score, stuckAt: [bar15, bar52], .join, isElsewhere: true)
        #expect(join.caption(in: score) == "Bar 15, beat 3")
        #expect(join.bars == 14...16)
        #expect(join.message(in: score) == "Keep going through the lead-in notes.")
        #expect(join.visitBar(in: score) == 14)
        // Bar 38 has another way in, and stuck last at the place itself needs no "Same tune".
        #expect(try await offer(in: score, stuckAt: [bar38, bar38], .join, isElsewhere: false).bar == 38)
        #expect(try await offer(in: score, stuckAt: [bar52, bar15], .join, isElsewhere: false).bar == 15)
        // One key on the bar line.
        let single = try await offer(in: score, stuckAt: [123, 123], .join, isElsewhere: false)
        #expect(single.caption(in: score) == "Bar 83, beat 1")
    }

    @Test func homeVisitsOnceShortlyBeforeTheJoin() throws {
        let score = try song("fur-elise")
        let recorder = recorder(score)
        let place = Place(bar: 15, entry: .join, beat: 22)
        recorder.offered(place, at: noon)
        recorder.exercised(place, at: noon + 60)
        let day2 = try #require(Calendar.current.date(byAdding: .day, value: 1, to: noon))
        let plan = PiecePlan(piece: try #require(PilotPiece(score: score)), memory: PhraseMemory(), journal: PieceJournal(), recorder: recorder, now: day2)
        #expect(plan.actionTitle == "Continue from bar 14")
        #expect(plan.settings.bars == 14...score.barCount)
        plan.useVisit()
        #expect(recorder.visit(at: day2 + 60) == nil)
    }

    /// The sheet opens with the bar before the phrase at the top, or in a low view with the phrase itself.
    @Test func theSheetOpensAtTheOffer() {
        let lines = [1...2, 3...4, 5...6, 7...8], heights: [CGFloat] = [150, 170, 160, 150]
        func top(_ bar: Int, in height: CGFloat) -> Int? { GrandStaffView.topLine(toShow: bar, lines: lines, in: height) { heights[$0] } }
        #expect(top(5, in: 500) == 1)
        #expect(top(5, in: 300) == 2)
        #expect(top(4, in: 330) == 1)
        #expect(top(1, in: 500) == 0)
        #expect(top(8, in: 500) == 3)
        #expect(top(9, in: 500) == nil)

        // Dense music can put each bar on its own line. Only those three lines need measuring.
        var measured: [Int] = []
        let dense = GrandStaffView.topLine(toShow: 5, lines: (1...8).map { $0...$0 }, in: 450) { index in
            measured.append(index)
            return 150
        }
        #expect(dense == 3)
        #expect(measured == [3, 4, 5])
    }

    // MARK: Which phrases

    @Test func onlySureStartsCount() throws {
        let gymnopedie = try song("gymnopedie-1"), listed = try #require(gymnopedie.phrases)
        #expect(listed.contains { !$0.isSure })
        #expect(PassageTeacher.starts(in: gymnopedie) == listed.filter(\.isSure).map(\.beat))
        #expect(PassageTeacher.starts(in: try song(PilotPiece.starter)) == [32, 48])
        for score in Self.songs {
            #expect(PassageTeacher.teaches(score))
            if PassageTeacher.guideBars[score.id] == nil {
                #expect(PassageTeacher.starts(in: score) == score.phraseStarts().filter(\.isSure).map(\.beat), "\(score.id)")
            } else if score.id != PilotPiece.starter {
                #expect(PassageTeacher.guideBars[score.id] == PilotPiece(score: score)?.phrases.map(\.bars.lowerBound), "\(score.id)")
            }
        }
        for exercise in Practice.exercises.values { #expect(!PassageTeacher.teaches(exercise)) }
    }

    /// Each way into each phrase that counts, played without a mistake.
    @Test func perfectPlayingIsCleanInEverySong() {
        for score in Self.songs {
            let ending = ScoreMoment.moments(in: score, bars: 1...score.barCount, hands: .both).suffix(4)
            for beat in PassageTeacher.starts(in: score) {
                let bar = score.bar(atBeat: beat)
                for first in [bar, max(1, bar - 4)] {
                    var take = Take(scoreID: score.id, date: noon, bars: first...min(score.barCount, bar + 8), hands: .both, tempo: nil, isExercise: false)
                    take.presses = ScoreMoment.moments(in: score, bars: take.bars, hands: .both).flatMap { moment in
                        moment.notes.map { Take.Press(note: $0, time: Int((moment.start - score.startBeat(ofBar: first)) * 1000), source: .midi) }
                    }
                    let attempts = PassageTeacher.attempts(in: take, score: score)
                    // The opening needs three more playable steps. A chord counts once.
                    let enoughSteps = ending.count { $0.start >= beat } == 4
                    let attempted = attempts.contains { $0.start(in: score) == beat }
                    #expect(attempted == enoughSteps, "\(score.id) beat \(beat) from bar \(first)")
                    #expect(attempts.allSatisfy { $0.result == .clean || $0.result == .notSure && $0.reason == .stopped }, "\(score.id) \(beat)")
                }
            }
        }
    }

    /// The guide keeps its sections and cues. The result card has the offer or its section, never both.
    @Test func aSongWithAGuideShowsOneSuggestion() async throws {
        let score = try song("ode-to-joy"), piece = try #require(PilotPiece(score: score))
        let place = try await offer(in: score, stuckAt: [32, 32], .start, isElsewhere: false)
        #expect(place == Place(bar: 9, entry: .start))
        let settings = PracticeSettings.lesson(score, from: 1, hands: .both), moments = ScoreMoment.moments(in: score, bars: 1...16, hands: .both)
        let run = TeacherRun(settings: settings, moments: moments, wrong: moments.map { (9...12).contains(score.bar(atBeat: $0.start)) ? 1 : 0 })
        func next(_ offer: Place?) -> TeachingDecision {
            PracticeTeacher.next(piece: piece, settings: settings, run: run, previous: nil, focused: false, offer: offer)
        }
        #expect(next(place) == PracticeTeacher.exercise(place, in: score))
        #expect(next(nil).message == piece.phrases[2].cue)
    }

    /// Nobody confirmed a start, so the takes are kept but silent. A confirmed start counts for them too, a removed one no more.
    @Test func anImportedSongNeedsStartsTheLearnerConfirmed() async throws {
        var score = try song("fur-elise")
        score.id = "imported-song"
        score.importedAt = noon
        score.phrases = nil
        #expect(PassageTeacher.teaches(score) && PassageTeacher.starts(in: score).isEmpty)
        var recorder = recorder(score)
        for minute in [0.0, 1] { await play(82...85, brokenAt: 123, at: noon + minute * 60, in: &recorder) }
        #expect(recorder.takeFile.takes().count == 2)
        #expect(recorder.dueOffer(at: noon + 70) == nil)

        func edit(_ edits: [PhraseEdit]?) async {
            score.phraseEdits = edits
            let (file, desk) = (recorder.file, recorder.desk)
            recorder = TakeRecorder(score: score)
            recorder.file = file
            recorder.desk = desk
            #expect(!recorder.isJudged)
            recorder.load()
            await recorder.settled()
        }
        await edit([PhraseEdit(suggested: 123, beat: 123)])
        #expect(recorder.dueOffer(at: noon + 70) == Place(bar: 83, entry: .join))
        await edit([PhraseEdit(suggested: 123, beat: nil)])
        #expect(recorder.dueOffer(at: noon + 70) == nil)
    }

    // MARK: The bars of the exercise

    /// One key at each of `beats`, in bars of `meter`.
    private func invented(_ beats: [Double], meter: [Int] = [4, 4]) -> Score {
        Score(id: "invented", title: "", composer: "", arranger: nil, source: "", key: "C", timeSignature: meter, tempo: 60,
              events: beats.enumerated().map { ScoreEvent(start: $1, beats: 0.1, midi: [60 + $0], hand: .right, finger: nil) })
    }

    private func place(_ score: Score, bar: Int, from first: Int) -> Place? {
        var take = Take(scoreID: score.id, date: noon, bars: first...score.barCount, hands: .both, tempo: nil, isExercise: false)
        take.presses = ScoreMoment.moments(in: score, bars: take.bars, hands: .both).flatMap { moment in
            moment.notes.map { Take.Press(note: $0, time: Int((moment.start - score.startBeat(ofBar: first)) * 1000), source: .midi) }
        }
        return PassageTeacher.attempts(at: [score.startBeat(ofBar: bar)], in: take, score: score).first?.place
    }

    @Test func shortBarsGetMoreOfThemAndTheEndGetsLess() throws {
        // One key in each bar: the first and three more are needed.
        let short = invented((0..<10).map { Double($0) * 2 }, meter: [2, 4])
        #expect(place(short, bar: 3, from: 3)?.bars == 3...6)
        #expect(place(short, bar: 3, from: 1)?.bars == 2...6)
        // Four keys in each bar. The last phrase is the last bar.
        let long = invented((0..<12).map(Double.init))
        #expect(place(long, bar: 2, from: 2)?.bars == 2...3)
        let last = try #require(place(long, bar: 3, from: 3))
        #expect(last.bars == 3...3)
        #expect(PracticeTeacher.exercise(last, in: long).title == "Practise bar 3")
        #expect(PracticeTeacher.exercise(last, in: long).message == "Get ready for the first note. Keep going.")
    }

    @Test func noExerciseWithoutAWayInOrWithTooFewNotes() {
        // Bar 2 is silent, so nothing leads into bar 3.
        let silent = invented([0, 1, 2, 3, 8, 9, 10, 11, 12])
        #expect(place(silent, bar: 3, from: 1) == nil)
        #expect(place(silent, bar: 3, from: 3)?.bars == 3...4)
        // Starting at bar 2 and joining it both need four steps from there.
        let three = invented([0, 1, 2, 3, 4, 5, 6])
        let four = invented([0, 1, 2, 3, 4, 5, 6, 7])
        for first in [2, 1] {
            #expect(place(three, bar: 2, from: first) == nil)
            #expect(place(four, bar: 2, from: first) != nil)
        }
    }

    // MARK: What is kept

    @Test func everySongHasItsOwnFile() async throws {
        #expect(TakeRecorder(score: try song(PilotPiece.starter)).file.lastPathComponent == "au-clair-de-la-lune.json")
        #expect(TakeRecorder(score: try song("fur-elise")).file.lastPathComponent == "fur-elise.json")
        var recorder = recorder(try song("fur-elise"))
        await play(1...4, at: noon, in: &recorder)
        recorder.offered(Place(bar: 1, entry: .start, beat: 1), at: noon)
        #expect(try FileManager.default.contentsOfDirectory(atPath: recorder.file.deletingLastPathComponent().path).count == 2)
        recorder.deleteAll()
        await recorder.settled()
        #expect(try FileManager.default.contentsOfDirectory(atPath: recorder.file.deletingLastPathComponent().path).isEmpty)
        #expect(recorder.isJudged && recorder.dueOffer(at: noon) == nil)
    }

    @Test func takesHaveALimit() throws {
        let score = try song("fur-elise")
        var recorder = recorder(score)
        var take = Take(scoreID: score.id, date: noon, bars: 1...score.barCount, hands: .both, tempo: nil, isExercise: false)
        for time in 0..<(PassageTeacher.longestTake + 5) {
            recorder.record(.init(id: 1, note: 40 + time % 40, velocity: 90, source: .midi, held: [], time: noon + Double(time) / 10), from: NoteInput(), opening: take)
        }
        take = try #require(recorder.take)
        #expect(take.presses.count == PassageTeacher.longestTake)
        #expect(PassageTeacher.attempts(in: take, score: score).isEmpty)
        #expect(TakeReport.reports(for: [(take, [])], score: score)[0].notJudged == "Not judged · Too long")

        // Six of them are more keys than a song keeps.
        let file = recorder.takeFile
        var kept: [JudgedTake] = []
        for index in 0...5 {
            let next = Take(scoreID: score.id, date: noon + Double(index), bars: take.bars, hands: .both, tempo: nil, isExercise: false)
            var whole = next
            whole.presses = take.presses
            kept = file.update(adding: whole)
        }
        #expect(kept.map(\.date) == (1...5).map { noon + Double($0) })
        #expect(try Data(contentsOf: file.url).count < 700_000)
    }

    /// The song played longest ago loses its takes first, and keeps its offers.
    @Test func allSongsTogetherHaveALimit() throws {
        let score = try song("ode-to-joy"), recorder = recorder(score), folder = recorder.file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, name) in ["old.json", "old.offers.json", "newer.json"].enumerated() {
            let file = folder.appending(path: name)
            try Data(count: TakeFile.keptBytes * 3 / 5).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date.now - 100 + Double(index)], ofItemAtPath: file.path)
        }
        _ = recorder.takeFile.update(adding: Take(scoreID: score.id, date: noon, bars: 1...4, hands: .both, tempo: nil, isExercise: false))
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["old.offers.json", "newer.json", "ode-to-joy.json"])
    }
}
