import Foundation
import Testing
@testable import MeasureUp

/// Saved takes keep their results until `PassageTeacher.rules` goes up. These fixed takes lie just before and just after
/// each limit, so a changed rule or value changes a result here.
struct PassageRulesTests {
    private static let expectedRules = 2
    private static let expected = """
        clean join: clean firstTry, clean firstTry
        wait 2.4 s: clean firstTry
        wait 2.6 s: recovered longGap
        wait 14.9 s: recovered longGap
        wait 15.1 s: notSure gapTooLong
        slow, wait 1.48 times: clean firstTry
        slow, wait 1.52 times: recovered longGap
        2 of 11 wrong before: clean firstTry
        3 of 11 wrong before: notSure unclearApproach
        pace from 3 notes: notSure unknownPace
        pace from 4 notes: clean firstTry
        wrong first, slip at step 3: broken moreMistakes
        wrong first, slip at step 4: recovered wrongKey
        1 wrong key, stop: notSure stopped
        2 wrong keys, stop: broken stopped
        started over: recovered startedOver
        repeated note skipped: notSure repeatedNoteSkipped
        interrupted: notSure interrupted
        microphone: notSure microphone
        early key 0.9 s after the take before: clean firstTry
        early key 1.1 s after the take before: notSure wrongKeyBeforeStart
        chord: clean firstTry
        chord key missing: notSure chordIncomplete
        chord key again after 0.29 s: clean firstTry
        chord key again after 0.31 s: notSure laterSlip
        stop of 2.4 s in the chord: clean firstTry
        stop of 2.6 s in the chord: recovered longGap
        stop of 15.1 s in the chord: notSure gapTooLong
        slip at the end of a fast beat: notSure laterSlip
        slip after a fast beat: clean firstTry
        """

    @Test func aChangedRuleRaisesTheNumber() {
        let results = Self.results(song: SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter }!)
        #expect(results == Self.expected, """
            The rules judge these takes differently now. Count up PassageTeacher.rules, or saved takes keep their old results. \
            Then set expectedRules to the new number and copy the new results to expected.
            """)
        #expect(PassageTeacher.rules == Self.expectedRules, "PassageTeacher.rules changed: set expectedRules to the same number.")
    }

    // MARK: The takes

    private typealias Key = (note: Int, time: Int)
    /// Bars 5 to 16 of Au clair de la lune, written out so that a changed score shows too.
    private static let opening = [60, 60, 60, 62, 64, 62, 60, 64, 62, 62, 60]
    private static let middle = [62, 62, 62, 62, 57, 57, 62, 60, 59, 57, 55]
    private static let beats = [1, 1, 1, 1, 2, 2, 1, 1, 1, 1, 4]

    private static func keys(_ notes: [Int], pace: Int = 600) -> [Key] {
        var time = 0
        return notes.enumerated().map { index, note in
            defer { time += beats[index % beats.count] * pace }
            return (note, time)
        }
    }

    /// Moves everything from `index` on back.
    private static func wait(_ milliseconds: Int, before index: Int, in keys: [Key]) -> [Key] {
        keys.enumerated().map { ($1.note, $1.time + ($0 >= index ? milliseconds : 0)) }
    }

    private static func replace(_ indices: [Int], in keys: [Key]) -> [Key] {
        keys.enumerated().map { (indices.contains($0) ? 71 : $1.note, $1.time) }
    }

    private static func results(song: Score) -> String {
        var lines: [String] = []
        func judge(_ name: String, _ keys: [Key], bars: ClosedRange<Int>, at places: [Int], score: Score? = nil,
                   source: NoteInput.Source = .midi, interruptions: [Int] = [], after previous: Take? = nil, date: Date = .distantPast) {
            let score = score ?? song
            var take = Take(scoreID: score.id, date: date, bars: bars, hands: .both, tempo: nil, isExercise: false)
            take.presses = keys.map { .init(note: $0.note, time: $0.time, source: source) }
            take.interruptions = interruptions
            let attempts = PassageTeacher.attempts(at: places.map(score.startBeat(ofBar:)), in: take, after: previous, score: score)
            lines.append("\(name): " + attempts.map { "\($0.result) \($0.reason)" }.joined(separator: ", "))
        }

        // Into bar 9, which begins with key 11 after a note of 4 beats.
        let join = keys(opening + middle + opening)
        judge("clean join", join, bars: 5...16, at: PassageTeacher.bars)
        for (name, extra) in [("2.4", 2400), ("2.6", 2600), ("14.9", 14_900), ("15.1", 15_100)] {
            judge("wait \(name) s", wait(extra, before: 11, in: join), bars: 5...16, at: [9])
        }
        let slow = keys(opening + middle + opening, pace: 1500)
        judge("slow, wait 1.48 times", wait(2880, before: 11, in: slow), bars: 5...16, at: [9])
        judge("slow, wait 1.52 times", wait(3120, before: 11, in: slow), bars: 5...16, at: [9])
        judge("2 of 11 wrong before", replace([2, 5], in: join), bars: 5...16, at: [9])
        judge("3 of 11 wrong before", replace([2, 5, 8], in: join), bars: 5...16, at: [9])
        // Bar 12 is one note.
        var short: [Key] = [(55, 0)]
        short += keys(opening).map { ($0.note, $0.time + 2400) }
        judge("pace from 3 notes", Array(short.prefix(5)), bars: 12...16, at: [13])
        judge("pace from 4 notes", Array(short.prefix(6)), bars: 12...16, at: [13])

        // From bar 13 on.
        let start = keys(opening)
        judge("wrong first, slip at step 3", replace([0, 3], in: start), bars: 13...16, at: [13])
        judge("wrong first, slip at step 4", replace([0, 4], in: start), bars: 13...16, at: [13])
        let stuck: [Key] = [(65, 0), (67, 300)]
        judge("1 wrong key, stop", Array(stuck.prefix(1)) + [(60, 600)], bars: 13...16, at: [13])
        judge("2 wrong keys, stop", stuck, bars: 13...16, at: [13])
        var over: [Key] = stuck + [(60, 600), (71, 900)]
        over += start.map { ($0.note, $0.time + 2000) }
        judge("started over", over, bars: 13...16, at: [13])
        judge("repeated note skipped", Array(join[..<12] + join[13...]), bars: 5...16, at: [9])
        judge("interrupted", join, bars: 5...16, at: [9], interruptions: [join[11].time - 100])
        judge("microphone", stuck, bars: 13...16, at: [13], source: .microphone)
        var previous = Take(scoreID: song.id, date: .distantPast, bars: 13...16, hands: .both, tempo: nil, isExercise: false)
        previous.presses = [.init(note: 60, time: 0, source: .midi)]
        for (name, early) in [("0.9", -2100), ("1.1", -1900)] {
            judge("early key \(name) s after the take before", [(62, early)] + start, bars: 13...16, at: [13], after: previous,
                  date: .distantPast + 3)
        }

        // Invented music: chords of three keys, one per beat.
        func invented(_ steps: [(start: Double, notes: [Int])]) -> Score {
            Score(id: "invented", title: "", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: 60,
                  events: steps.map { ScoreEvent(start: $0.start, beats: 0.1, midi: $0.notes, hand: .right, finger: nil) })
        }
        let steps = (0..<8).map { beat -> (start: Double, notes: [Int]) in
            (Double(beat), beat.isMultiple(of: 2) ? [60, 64, 67] : [62, 65, 69])
        }
        let chords = invented(steps)
        let played: [Key] = steps.flatMap { step in step.notes.map { ($0, Int(step.start * 1000)) } }
        judge("chord", played, bars: 1...2, at: [1], score: chords)
        judge("chord key missing", Array(played.dropFirst()), bars: 1...2, at: [1], score: chords)
        for (name, again) in [("0.29", 290), ("0.31", 310)] {
            var struck = played
            struck.insert((60, again), at: 3)
            judge("chord key again after \(name) s", struck, bars: 1...2, at: [1], score: chords)
        }
        for (name, stop) in [("2.4", 2400), ("2.6", 2600), ("15.1", 15_100)] {
            judge("stop of \(name) s in the chord", wait(stop, before: 2, in: played), bars: 1...2, at: [1], score: chords)
        }
        // Six keys in the first beat, then one per beat.
        var fast: [(start: Double, notes: [Int])] = []
        for index in 0..<6 { fast.append((Double(index) / 6, [60 + index])) }
        for beat in 1..<8 { fast.append((Double(beat), [71 + beat])) }
        let quick: [Key] = fast.map { ($0.notes[0], Int($0.start * 1000)) }
        judge("slip at the end of a fast beat", replace([5], in: quick), bars: 1...2, at: [1], score: invented(fast))
        judge("slip after a fast beat", replace([6], in: quick), bars: 1...2, at: [1], score: invented(fast))
        return lines.joined(separator: "\n")
    }
}
