import Foundation
import Testing
@testable import MeasureUp

struct TakeRecorderTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let input = NoteInput()

    private let score = SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter }!

    private func recorder() -> TakeRecorder {
        var recorder = TakeRecorder(score: score)
        recorder.file = .temporaryDirectory.appending(path: "\(UUID().uuidString)/takes.json")
        return recorder
    }

    private func press(_ note: Int, after seconds: TimeInterval, source: NoteInput.Source = .midi) -> NoteInput.NoteOn {
        input.noteOn(note, source: source, at: start.addingTimeInterval(seconds))
        return input.lastNoteOn!
    }

    /// A key pressed on Home or on the result card.
    private func pressBefore(_ note: Int, after seconds: TimeInterval) {
        input.keepForTake(press(note, after: seconds))
    }

    private func record(_ noteOn: NoteInput.NoteOn, in recorder: inout TakeRecorder) {
        recorder.record(noteOn, from: input, opening: Take(
            scoreID: PilotPiece.starter, date: noteOn.time, bars: 1...16, hands: .both, tempo: nil, isExercise: false))
    }

    @Test func keepsThePressesTheFollowerIgnores() async throws {
        let follower = ScoreFollower(score: score, bars: 1...16, hands: .right)
        var recorder = recorder()
        // A wrong key, then the right one too fast to count.
        for noteOn in [press(62, after: 0), press(60, after: 0.1)] {
            record(noteOn, in: &recorder)
            follower.noteOn(noteOn.note, at: noteOn.time)
        }
        #expect(follower.currentIndex == 0)
        recorder.end(.left, usedHints: true)
        await recorder.settled()
        let take = try #require(recorder.takeFile.takes().first)
        #expect(take.presses == [.init(note: 62, time: 0, source: .midi), .init(note: 60, time: 100, source: .midi)])
        #expect(take.usedHints)
    }

    @Test func takesThePressesOfTheFiveSecondsBeforeTheStartOnlyOnce() async {
        var recorder = recorder()
        pressBefore(50, after: -6)
        pressBefore(62, after: -5)
        record(press(60, after: 0), in: &recorder)
        recorder.end(.restarted, usedHints: false)
        await recorder.settled()
        record(press(64, after: 1), in: &recorder)
        recorder.end(.restarted, usedHints: false)
        await recorder.settled()
        #expect(recorder.takeFile.takes().map { $0.presses.map(\.time) } == [[-5000, 0], [0]])
    }

    @Test func keysFromOtherScreensAreNotPartOfATake() async {
        var recorder = recorder()
        // The end of another piece, then a wrong first key on Home.
        _ = press(64, after: -3)
        _ = press(62, after: -2)
        pressBefore(59, after: -1)
        record(press(60, after: 0), in: &recorder)
        recorder.end(.left, usedHints: false)
        await recorder.settled()
        #expect(recorder.takeFile.takes().first?.presses.map(\.note) == [59, 60])
    }

    @Test func aLateMicrophoneNoteIsStoredInTimeOrder() async {
        var recorder = recorder()
        record(press(60, after: 1, source: .microphone), in: &recorder)
        record(press(62, after: 0.8, source: .microphone), in: &recorder)
        recorder.end(.left, usedHints: false)
        await recorder.settled()
        #expect(recorder.takeFile.takes().first?.presses.map(\.time) == [-200, 0])
        #expect(recorder.takeFile.takes().first?.presses.map(\.note) == [62, 60])
    }

    @Test(arguments: [Take.Ending.finished, .restarted, .left])
    func savesEachEndingOnce(ending: Take.Ending) async {
        var recorder = recorder()
        record(press(60, after: 0), in: &recorder)
        recorder.end(ending, usedHints: false)
        await recorder.settled()
        recorder.end(.left, usedHints: false)
        await recorder.settled()
        #expect(recorder.takeFile.takes().map(\.ended) == [ending])
    }

    @Test func aTakeSavedInTheBackgroundIsReplacedWhenItGoesOn() async {
        var recorder = recorder()
        record(press(60, after: 0), in: &recorder)
        recorder.end(.background, usedHints: false)
        await recorder.settled()
        #expect(recorder.takeFile.takes().map(\.ended) == [.background])
        record(press(62, after: 30), in: &recorder)
        recorder.end(.finished, usedHints: false)
        await recorder.settled()
        let takes = recorder.takeFile.takes()
        #expect(takes.map(\.ended) == [.finished])
        #expect(takes.first?.presses.map(\.note) == [60, 62])
        #expect(takes.first?.interruptions.count == 1)
    }

    @Test func keepsTheNewestTakes() async {
        var recorder = recorder()
        for i in 0..<(TakeFile.keptTakes + 2) {
            record(press(i, after: Double(i)), in: &recorder)
            recorder.end(.restarted, usedHints: false)
            await recorder.settled()
        }
        #expect(recorder.takeFile.takes().count == 50)
        #expect(recorder.takeFile.takes().first?.presses.first?.note == 2)
    }

    @Test func aLongTakeIsStoredWholeInASmallFile() async throws {
        var recorder = recorder()
        var random = SystemRandomNumberGenerator()
        var time = 0.0
        for _ in 0..<1000 {
            record(press(Int.random(in: 40...80, using: &random), after: time), in: &recorder)
            time += Double.random(in: 0.1...1, using: &random)
        }
        recorder.end(.finished, usedHints: false)
        await recorder.settled()
        #expect(recorder.takeFile.takes().first?.presses.count == 1000)
        #expect(try Data(contentsOf: recorder.file).count < 10_000)
    }

    @Test func readsAndKeepsTheTakesOfAnOlderFile() async throws {
        var recorder = recorder()
        let old = #"[{"scoreID":"au-clair-de-la-lune","date":799999000,"bars":[13,16],"hands":"both","isExercise":false,"usedHints":false,"ended":"finished","interruptions":[],"presses":[{"note":60,"time":0,"source":"midi"}]}]"#
        try FileManager.default.createDirectory(at: recorder.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: recorder.file)
        #expect(recorder.takeFile.takes().map(\.presses) == [[.init(note: 60, time: 0, source: .midi)]])
        record(press(62, after: 0), in: &recorder)
        recorder.end(.left, usedHints: false)
        await recorder.settled()
        #expect(recorder.takeFile.takes().map { $0.presses.map(\.note) } == [[60], [62]])
    }

    @Test func dropsTakesThatReachedNeitherPassageFirst() async {
        var recorder = recorder()
        let toBar9 = ScoreMoment.moments(in: score, bars: 1...9, hands: .both).flatMap(\.notes)
        func play(_ notes: [Int], at start: Double) async {
            for (i, note) in notes.enumerated() { record(press(note, after: start + Double(i) / 100), in: &recorder) }
            recorder.end(.left, usedHints: false)
            await recorder.settled()
        }
        await play(toBar9, at: 0)
        for i in 1...TakeFile.keptTakes { await play([60], at: Double(i * 10)) }
        #expect(recorder.takeFile.takes().count == 50)
        #expect(recorder.takeFile.takes().first?.presses.count == toBar9.count)
        #expect(recorder.takeFile.takes()[1].date == start.addingTimeInterval(20))
        for i in 1...TakeFile.keptTakes { await play(toBar9, at: Double(1000 + i * 10)) }
        // All of them reached bar 9 now, so the oldest went.
        #expect(recorder.takeFile.takes().first?.date == start.addingTimeInterval(1010))
    }

    @Test func takesWithTheBeatNeverPushOutAttempts() async {
        var recorder = recorder()
        let toBar9 = ScoreMoment.moments(in: score, bars: 1...9, hands: .both).flatMap(\.notes)
        func play(_ notes: [Int], at time: Double, withBeat: Bool = true) async {
            for (i, note) in notes.enumerated() {
                let noteOn = press(note, after: time + Double(i) / 100)
                recorder.record(noteOn, from: input, opening: Take(
                    scoreID: score.id, date: noteOn.time, bars: 1...16, hands: .both, tempo: withBeat ? 0.8 : nil,
                    downbeat: withBeat ? 0 : nil, isExercise: false))
            }
            recorder.end(.left, usedHints: false)
            await recorder.settled()
        }
        func kept() -> [TimeInterval] { recorder.takeFile.takes().map { $0.date.timeIntervalSince(start) } }
        await play(toBar9, at: 0, withBeat: false)
        await play([60], at: 10)
        await play([60], at: 20, withBeat: false)
        for i in 3...TakeFile.keptTakes { await play([60], at: Double(i * 10)) }
        // First the other take without attempts, although a take with the beat is older.
        #expect(Array(kept().prefix(3)) == [0, 10, 30])
        await play([60], at: 1000)
        // Then the oldest take with the beat. The one that reached bar 9 stays.
        #expect(Array(kept().prefix(2)) == [0, 30])
        #expect(kept().count == TakeFile.keptTakes)
    }

    @Test func theNewestTakesWithTheBeatStayWhenAllOthersHaveAttempts() async {
        var recorder = recorder()
        let toBar9 = ScoreMoment.moments(in: score, bars: 1...9, hands: .both).flatMap(\.notes)
        func play(_ notes: [Int], at time: Double, withBeat: Bool) async {
            for (i, note) in notes.enumerated() {
                let noteOn = press(note, after: time + Double(i) / 100)
                recorder.record(noteOn, from: input, opening: Take(
                    scoreID: score.id, date: noteOn.time, bars: 1...16, hands: .both, tempo: withBeat ? 0.8 : nil,
                    downbeat: withBeat ? 0 : nil, isExercise: false))
            }
            recorder.end(.left, usedHints: false)
            await recorder.settled()
        }
        for i in 0..<TakeFile.keptTakes { await play(toBar9, at: Double(i * 10), withBeat: false) }
        for i in 0..<TakeFile.keptBeatTakes + 2 { await play([60], at: Double(1000 + i * 10), withBeat: true) }
        let kept = recorder.takeFile.takes()
        #expect(kept.count == TakeFile.keptTakes)
        #expect(kept.filter { $0.downbeat != nil }.map { $0.date.timeIntervalSince(start) } == [1020, 1030, 1040, 1050, 1060])
    }

    @Test func aMissingOrDamagedFileLeavesProgressAlone() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var journal = PieceJournal()
        journal.covered = [1, 2]
        journal.save(PilotPiece.starter, in: defaults)
        var recorder = recorder()
        #expect(recorder.takeFile.takes().isEmpty)
        try FileManager.default.createDirectory(at: recorder.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: recorder.file)
        #expect(recorder.takeFile.takes().isEmpty)
        record(press(60, after: 0), in: &recorder)
        recorder.end(.left, usedHints: false)
        await recorder.settled()
        #expect(recorder.takeFile.takes().count == 1)
        #expect(PieceJournal.read(PilotPiece.starter, in: defaults) == journal)
    }
}
