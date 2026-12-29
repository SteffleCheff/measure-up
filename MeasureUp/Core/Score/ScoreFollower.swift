import Foundation
import Observation

/// All events of a passage that start at the same beat. The learner plays them together.
/// Tied notes are left out: they are held, not played again.
nonisolated struct ScoreMoment: Hashable, Sendable {
    let start: Double
    let events: [ScoreEvent]

    var notes: Set<Int> { Set(events.flatMap(\.midi)) }

    static func moments(in score: Score, bars: ClosedRange<Int>, hands: Hands) -> [ScoreMoment] {
        Dictionary(grouping: score.events(inBars: bars, hands: hands).filter { !$0.isTied }, by: \.start)
            .map { ScoreMoment(start: $0.key, events: $0.value) }
            .sorted { $0.start < $1.start }
    }

    /// The bars in which every moment passes `isClean`, which gets the index of the moment.
    static func cleanBars(of moments: [ScoreMoment], in score: Score, isClean: (Int) -> Bool) -> Set<Int> {
        Set(Dictionary(grouping: moments.indices) { score.bar(atBeat: moments[$0].start) }
            .filter { $0.value.allSatisfy(isClean) }.keys)
    }

    /// How many mistakes each bar with moments has. `count` gets the index of the moment.
    static func mistakes(of moments: [ScoreMoment], in score: Score, count: (Int) -> Int) -> [Int: Int] {
        Dictionary(moments.indices.map { (score.bar(atBeat: moments[$0].start), count($0)) }, uniquingKeysWith: +)
    }
}

/// Waits for the learner to play a passage, moment by moment. Feed it every note-on.
/// A moment is done when all its notes were pressed within `chordWindow` seconds, or are still held.
/// A wrong note sets `lastWrongNote` and the moment must be played again.
/// Right notes within `wrongNoteLockout` after a wrong note do not count, so smudging two keys at once is not accepted.
@Observable
final class ScoreFollower {
    static let chordWindow: TimeInterval = 1
    static let wrongNoteLockout: TimeInterval = 0.2

    let moments: [ScoreMoment]
    private(set) var currentIndex = 0
    private(set) var lastWrongNote: Int?
    /// One per moment: the wrong notes played while it was the current one.
    private(set) var wrongNotesByMoment: [Int]
    /// Notes of the current moment with the time they went down.
    @ObservationIgnored private var hits: [Int: Date] = [:]
    @ObservationIgnored private var lastWrongNoteTime: Date?

    init(score: Score, bars: ClosedRange<Int>, hands: Hands) {
        moments = ScoreMoment.moments(in: score, bars: bars, hands: hands)
        wrongNotesByMoment = Array(repeating: 0, count: moments.count)
    }

    var current: ScoreMoment? { moments.indices.contains(currentIndex) ? moments[currentIndex] : nil }
    /// Never for a passage without notes: nothing was played.
    var isFinished: Bool { !moments.isEmpty && currentIndex >= moments.count }

    /// A quick next moment can be played before the microphone has reported this one.
    static let quickMoment: TimeInterval = 0.5

    /// The notes to listen for: those of the current moment, and of the next one when it follows quickly at the song's `tempo`.
    func expectedNotes(tempo: TempoMap) -> Set<Int> {
        guard let current else { return [] }
        guard moments.indices.contains(currentIndex + 1) else { return current.notes }
        let next = moments[currentIndex + 1]
        return tempo.seconds(from: current.start, to: next.start) < Self.quickMoment ? current.notes.union(next.notes) : current.notes
    }

    /// Bars played through with no wrong note.
    func cleanBars(in score: Score) -> Set<Int> {
        ScoreMoment.cleanBars(of: moments, in: score) { $0 < currentIndex && wrongNotesByMoment[$0] == 0 }
    }

    /// The wrong notes in each bar.
    func mistakes(in score: Score) -> [Int: Int] {
        ScoreMoment.mistakes(of: moments, in: score) { wrongNotesByMoment[$0] }
    }

    /// `held` is `NoteInput.pressedNotes`, so a chord can be built up slowly while holding keys.
    func noteOn(_ note: Int, held: Set<Int> = [], at time: Date = .now) {
        guard let current else { return }
        guard current.notes.contains(note) else {
            lastWrongNote = note
            wrongNotesByMoment[currentIndex] += 1
            lastWrongNoteTime = time
            hits = [:]
            return
        }
        if let lastWrongNoteTime, time.timeIntervalSince(lastWrongNoteTime) < Self.wrongNoteLockout { return }
        lastWrongNote = nil
        hits[note] = time
        let played = hits.filter { held.contains($0.key) || time.timeIntervalSince($0.value) <= Self.chordWindow }
        if current.notes.isSubset(of: played.keys) {
            hits = [:]
            currentIndex += 1
        }
    }

    func restart() {
        currentIndex = 0
        lastWrongNote = nil
        wrongNotesByMoment = Array(repeating: 0, count: moments.count)
        hits = [:]
        lastWrongNoteTime = nil
    }
}
