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
        gymnopedie-1 1 start: Bar 1, beat 1, bars 1-2: clean, recovered, broken, recovered, notSure
        gymnopedie-1 5 start: Bar 5, beat 2, bars 5-6: clean, recovered, broken, recovered, notSure
        gymnopedie-1 13 start: Bar 5, beat 2, bars 5-6: clean, recovered, broken, recovered, notSure
        gymnopedie-1 22 start: Bar 22, beat 1, bars 22-23: clean, recovered, broken, recovered, notSure
        gymnopedie-1 40 start: Bar 1, beat 1, bars 1-2: clean, recovered, broken, recovered, notSure
        gymnopedie-1 44 start: Bar 5, beat 2, bars 5-6: clean, recovered, broken, recovered, notSure
        gymnopedie-1 52 start: Bar 5, beat 2, bars 5-6: clean, recovered, broken, recovered, notSure
        gymnopedie-1 61 start: Bar 22, beat 1, bars 22-23: clean, recovered, broken, recovered, notSure
        gymnopedie-1 5 join: Bar 5, beat 2, bars 4-6: clean, recovered, broken, recovered, notSure
        gymnopedie-1 13 join: Bar 5, beat 2, bars 4-6: clean, recovered, broken, recovered, notSure
        gymnopedie-1 22 join: Bar 22, beat 1, bars 21-23: clean, recovered, broken, recovered, notSure
        gymnopedie-1 40 join: Bar 40, beat 1, bars 39-41: clean, recovered, broken, recovered, notSure
        gymnopedie-1 44 join: Bar 5, beat 2, bars 4-6: clean, recovered, broken, recovered, notSure
        gymnopedie-1 52 join: Bar 5, beat 2, bars 4-6: clean, recovered, broken, recovered, notSure
        gymnopedie-1 61 join: Bar 22, beat 1, bars 21-23: clean, recovered, broken, recovered, notSure
        gymnopedie-3 1 start: Bar 1, beat 1, bars 1-2: clean, recovered, broken, recovered, notSure
        gymnopedie-3 5 start: Bar 5, beat 1, bars 5-6: clean, recovered, broken, recovered, notSure
        gymnopedie-3 10 start: Bar 10, beat 1, bars 10-11: clean, recovered, broken, recovered, notSure
        gymnopedie-3 14 start: Bar 14, beat 2, bars 14-15: clean, recovered, broken, recovered, notSure
        gymnopedie-3 21 start: Bar 21, beat 1, bars 21-22: clean, recovered, broken, recovered, notSure
        gymnopedie-3 31 start: Bar 5, beat 1, bars 5-6: clean, recovered, broken, recovered, notSure
        gymnopedie-3 43 start: Bar 43, beat 1, bars 43-44: clean, recovered, broken, recovered, notSure
        gymnopedie-3 49 start: Bar 21, beat 1, bars 21-22: clean, recovered, broken, recovered, notSure
        gymnopedie-3 5 join: Bar 5, beat 1, bars 4-6: clean, recovered, broken, recovered, notSure
        gymnopedie-3 10 join: Bar 10, beat 1, bars 9-11: clean, recovered, broken, recovered, notSure
        gymnopedie-3 14 join: Bar 14, beat 2, bars 13-15: clean, recovered, broken, recovered, notSure
        gymnopedie-3 21 join: Bar 21, beat 1, bars 20-22: clean, recovered, broken, recovered, notSure
        gymnopedie-3 31 join: Bar 5, beat 1, bars 4-6: clean, recovered, broken, recovered, notSure
        gymnopedie-3 43 join: Bar 43, beat 1, bars 42-44: clean, recovered, broken, recovered, notSure
        gymnopedie-3 49 join: Bar 21, beat 1, bars 20-22: clean, recovered, broken, recovered, notSure
        fur-elise 1 start: Bar 1, beat 3, bars 1-2: clean, recovered, broken, recovered, notSure
        fur-elise 9 start: Bar 9, beat 2.5, bars 9-10: clean, recovered, broken, recovered, notSure
        fur-elise 15 start: Bar 1, beat 3, bars 1-2: clean, recovered, broken, recovered, recovered
        fur-elise 38 start: Bar 1, beat 3, bars 1-2: clean, recovered, broken, recovered, recovered
        fur-elise 46 start: Bar 9, beat 2.5, bars 9-10: clean, recovered, broken, recovered, notSure
        fur-elise 52 start: Bar 1, beat 3, bars 1-2: clean, recovered, broken, recovered, recovered
        fur-elise 61 start: Bar 61, beat 1, bars 61-62: clean, recovered, broken, recovered, notSure
        fur-elise 83 start: Bar 83, beat 1, bars 83-84: clean, recovered, broken, recovered, notSure
        fur-elise 90 start: Bar 9, beat 2.5, bars 9-10: clean, recovered, broken, recovered, notSure
        fur-elise 96 start: Bar 1, beat 3, bars 1-2: clean, recovered, broken, recovered, recovered
        fur-elise 9 join: Bar 9, beat 2.5, bars 8-10: clean, recovered, broken, recovered, notSure
        fur-elise 15 join: Bar 15, beat 3, bars 14-16: clean, recovered, broken, recovered, recovered
        fur-elise 38 join: Bar 38, beat 3, bars 37-39: clean, recovered, broken, recovered, recovered
        fur-elise 46 join: Bar 9, beat 2.5, bars 8-10: clean, recovered, broken, recovered, notSure
        fur-elise 52 join: Bar 15, beat 3, bars 14-16: clean, recovered, broken, recovered, recovered
        fur-elise 61 join: Bar 61, beat 1, bars 60-62: clean, recovered, broken, recovered, notSure
        fur-elise 83 join: Bar 83, beat 1, bars 82-84: clean, recovered, broken, recovered, notSure
        fur-elise 90 join: Bar 9, beat 2.5, bars 8-10: clean, recovered, broken, recovered, notSure
        fur-elise 96 join: Bar 15, beat 3, bars 14-16: clean, recovered, broken, recovered, recovered
        ode-to-joy 1 start: Bar 1, beat 1, bars 1-2: clean, recovered, broken, recovered, notSure
        ode-to-joy 5 start: Bar 1, beat 1, bars 1-2: clean, recovered, broken, recovered, notSure
        ode-to-joy 9 start: Bar 9, beat 1, bars 9-10: clean, recovered, broken, recovered, notSure
        ode-to-joy 13 start: Bar 13, beat 1, bars 13-14: clean, recovered, broken, recovered, notSure
        ode-to-joy 5 join: Bar 5, beat 1, bars 4-6: clean, recovered, broken, recovered, notSure
        ode-to-joy 9 join: Bar 9, beat 1, bars 8-10: clean, recovered, broken, recovered, notSure
        ode-to-joy 13 join: Bar 13, beat 1, bars 12-14: clean, recovered, broken, recovered, notSure
        """

    @Test func aChangedRuleRaisesTheNumber() {
        let songs = SongLibrary.loadBundled().songs
        var results = Self.results(song: songs.first { $0.id == PilotPiece.starter }!)
        for id in ["gymnopedie-1", "gymnopedie-3", "fur-elise", "ode-to-joy"] { results += "\n" + Self.results(everyPhraseOf: songs.first { $0.id == id }!) }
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

    /// Five takes at each phrase of a song: clean, one wrong key, two and a stop, two and then played on, and a stop with a
    /// replay of the bar. In front the place they count for and its exercise.
    private static func results(everyPhraseOf score: Score) -> String {
        let beats = PassageTeacher.starts(in: score)
        var lines: [String] = []
        for entry in Attempt.Entry.allCases {
            for beat in beats {
                let bar = score.bar(atBeat: beat)
                let bars = max(1, entry == .start ? bar : bar - 2)...min(score.barCount, bar + 4)
                let moments = ScoreMoment.moments(in: score, bars: bars, hands: .both)
                guard entry == .start || bars.lowerBound < bar, let first = moments.firstIndex(where: { $0.start >= beat }) else { continue }
                func keys(_ moments: ArraySlice<ScoreMoment>, at time: Int = 0) -> [Key] {
                    moments.flatMap { moment in moment.notes.sorted().map { ($0, time + Int((moment.start - moments.first!.start) * 1200)) } }
                }
                let before = keys(moments[..<first]), from = keys(moments[first...], at: Int((beat - moments[0].start) * 1200))
                let wrong: [Key] = [(105, from[0].time), (106, from[0].time + 300)]
                let late = from.map { (note: $0.note, time: $0.time + 1000) }
                // Stops after the first key, and plays the bar again up to there.
                let again = moments.firstIndex { score.bar(atBeat: $0.start) == bar }!
                let replay = [from[0]] + keys(moments[again...], at: from[0].time + 1500).prefix(keys(moments[again..<first]).count + 1)
                let results = [before + from, before + wrong.prefix(1) + late, before + wrong, before + wrong + late, before + replay].map { keys in
                    var take = Take(scoreID: score.id, date: .distantPast, bars: bars, hands: .both, tempo: nil, isExercise: false)
                    take.presses = keys.map { .init(note: $0.note, time: $0.time, source: .midi) }
                    return PassageTeacher.attempts(in: take, score: score).first { $0.start(in: score) == beat }
                }
                let place = results[0].map { "\($0.place.caption(in: score)), bars \($0.place.bars.lowerBound)-\($0.place.bars.upperBound)" } ?? "none"
                lines.append("\(score.id) \(bar) \(entry): \(place): " + results.map { $0.map { "\($0.result)" } ?? "-" }.joined(separator: ", "))
            }
        }
        return lines.joined(separator: "\n")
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
        judge("clean join", join, bars: 5...16, at: [9, 13])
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
