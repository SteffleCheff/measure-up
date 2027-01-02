import Foundation
import Observation

/// Plays a passage at its tempo and checks that each moment comes on its beat.
/// Beats are counted from the start of the passage: 0 is its first beat, the count-in bar is negative.
@Observable
nonisolated final class BeatFollower {
    enum Mark { case onTime, early, late, missed }

    struct Summary: Equatable {
        var onTime = 0, early = 0, late = 0, missed = 0, wrongNotes = 0
        var closeFraction: Double { Double(onTime + early + late) / Double(max(onTime + early + late + missed, 1)) }
        /// Passed: at least 80% of the moments on time or close, and at most 3 wrong notes.
        var passed: Bool { closeFraction >= 0.8 && wrongNotes <= 3 }
        /// Said only when several notes are off and most of them to the same side.
        var tendency: String? {
            if early >= 3 && early >= 2 * late { return "You tend to rush." }
            if late >= 3 && late >= 2 * early { return "You tend to drag." }
            return nil
        }
    }

    // In seconds, not beats: human timing error stays about the same at any tempo.
    static let onTimeBand: TimeInterval = 0.10
    static let closeBand: TimeInterval = 0.25
    static let chordSpread: TimeInterval = 0.15

    let moments: [ScoreMoment]
    /// In beats of the score, see `firstBeat`.
    let tempo: TempoMap
    /// At the first beat, the tempo of the count-in.
    var secondsPerBeat: TimeInterval { tempo.secondsPerBeat(at: firstBeat) }
    /// The length of each bar of the passage, in beats.
    let barLengths: [Double]
    /// How far apart the clicks of each bar are, in beats. nil clicks quarters, or eighths in a bar like 3/8.
    let clickLengths: [Double]?
    /// The count-in bar is as long as the first bar.
    var beatsPerBar: Double { barLengths.first ?? 4 }
    let firstBeat: Double
    private(set) var startDate: Date?
    /// One per moment, nil while it is still pending.
    private(set) var marks: [Mark?]
    /// One per moment: the wrong notes played nearest to its beat.
    private(set) var wrongNotesByMoment: [Int]
    var wrongNotes: Int { wrongNotesByMoment.reduce(0, +) }
    private(set) var lastWrongNote: Int?
    private(set) var isFinished = false
    /// Notes played for each moment, with the time they went down.
    @ObservationIgnored private var hits: [[Int: Date]]

    convenience init(moments: [ScoreMoment], secondsPerBeat: TimeInterval, barLengths: [Double], firstBeat: Double) {
        self.init(moments: moments, tempo: TempoMap(secondsPerBeat: secondsPerBeat), barLengths: barLengths, firstBeat: firstBeat)
    }

    init(moments: [ScoreMoment], tempo: TempoMap, barLengths: [Double], clickLengths: [Double]? = nil, firstBeat: Double) {
        self.moments = moments
        self.tempo = tempo
        self.barLengths = barLengths
        self.clickLengths = clickLengths
        self.firstBeat = firstBeat
        marks = Array(repeating: nil, count: moments.count)
        hits = Array(repeating: [:], count: moments.count)
        wrongNotesByMoment = Array(repeating: 0, count: moments.count)
    }

    /// Starts the count-in bar now; the passage follows it.
    func start(at time: Date) {
        startDate = time
        marks = Array(repeating: nil, count: moments.count)
        hits = Array(repeating: [:], count: moments.count)
        wrongNotesByMoment = Array(repeating: 0, count: moments.count)
        lastWrongNote = nil
        isFinished = false
    }

    /// The count-in goes at the tempo of the first beat.
    private var countInSeconds: TimeInterval { beatsPerBar * secondsPerBeat }

    func beat(at time: Date) -> Double? {
        startDate.map { start in
            let seconds = time.timeIntervalSince(start) - countInSeconds
            return seconds < 0 ? seconds / secondsPerBeat : tempo.beat(after: seconds, from: firstBeat) - firstBeat
        }
    }

    func date(ofBeat beat: Double) -> Date? {
        startDate?.addingTimeInterval(countInSeconds + (beat < 0 ? beat * secondsPerBeat : tempo.seconds(from: firstBeat, to: firstBeat + beat)))
    }

    func dueDate(of index: Int) -> Date? { date(ofBeat: moments[index].start - firstBeat) }

    /// Metronome clicks from the count-in to the end of the last bar; the first beat of a bar gets an accent.
    var clicks: [(at: Date, isBarStart: Bool)] {
        var barStart = -beatsPerBar, clicks: [(at: Date, isBarStart: Bool)] = []
        for (index, length) in ([beatsPerBar] + barLengths).enumerated() where barStart < endBeat {
            // A bar of 3/8 is 1.5 quarter beats, so it is clicked in eighths.
            let step = clickLengths.map { $0[max(index - 1, 0)] } ?? (length.rounded() == length ? 1 : 0.5)
            for beat in stride(from: barStart, to: barStart + length, by: step) {
                if let date = date(ofBeat: beat) { clicks.append((date, beat == barStart)) }
            }
            barStart += length
        }
        return clicks
    }

    /// The microphone reports a key up to this long after it went down, when it had to listen twice.
    static let hearingDelay: TimeInterval = 0.5

    /// The notes the microphone may report at `time`: those of the moments due around now, and shortly before.
    func expectedNotes(at time: Date) -> Set<Int> {
        guard startDate != nil, !isFinished else { return [] }
        return moments.indices.reduce(into: []) { notes, index in
            guard let wait = dueDate(of: index)?.timeIntervalSince(time),
                  wait <= Self.closeBand, wait >= -Self.closeBand - Self.hearingDelay else { return }
            notes.formUnion(moments[index].notes)
        }
    }

    var summary: Summary {
        var summary = Summary(wrongNotes: wrongNotes)
        for mark in marks {
            switch mark {
            case .onTime: summary.onTime += 1
            case .early: summary.early += 1
            case .late: summary.late += 1
            case .missed: summary.missed += 1
            case nil: break
            }
        }
        return summary
    }

    /// Returns the index charged with a wrong note, if any.
    @discardableResult
    func noteOn(_ note: Int, at time: Date) -> Int? {
        guard startDate != nil, !isFinished else { return nil }
        let match = moments.indices
            .filter { marks[$0] == nil && moments[$0].notes.contains(note) && hits[$0][note] == nil }
            .compactMap { index in dueDate(of: index).map { (index, offset: time.timeIntervalSince($0)) } }
            .filter { abs($0.offset) <= Self.closeBand }
            .min { abs($0.offset) < abs($1.offset) }
        guard let index = match?.0 else {
            let nearest = moments.indices.min { abs(time.timeIntervalSince(dueDate(of: $0)!)) < abs(time.timeIntervalSince(dueDate(of: $1)!)) }
            if let nearest { wrongNotesByMoment[nearest] += 1 }
            lastWrongNote = note
            return nearest
        }
        lastWrongNote = nil
        hits[index][note] = time
        guard moments[index].notes.isSubset(of: hits[index].keys) else { return nil }
        let first = hits[index].values.min()!
        guard time.timeIntervalSince(first) <= Self.chordSpread else {
            marks[index] = .missed
            return nil
        }
        let offset = first.timeIntervalSince(dueDate(of: index)!)
        marks[index] = abs(offset) <= Self.onTimeBand ? .onTime : offset < 0 ? .early : .late
        return nil
    }

    /// A note of two beats or more let go too early is marked missed. Half a beat of slack leaves room to lift before the next note.
    func noteOff(_ note: Int, at time: Date) {
        guard !isFinished, let index = moments.indices.last(where: { hits[$0][note] != nil }),
              marks[index] != nil, marks[index] != .missed,
              let beats = moments[index].events.filter({ $0.midi.contains(note) }).map(\.beats).max(), beats >= 2,
              let due = dueDate(of: index),
              time < due.addingTimeInterval(tempo.seconds(from: moments[index].start, to: moments[index].start + beats - 0.5)) else { return }
        marks[index] = .missed
    }

    /// Bars with no wrong note and no moment missed.
    func cleanBars(in score: Score) -> Set<Int> {
        ScoreMoment.cleanBars(of: moments, in: score) { marks[$0] != nil && marks[$0] != .missed && wrongNotesByMoment[$0] == 0 }
    }

    /// The mistakes in each bar: wrong notes and missed moments. A wrong key played instead of the right one is one mistake, not two.
    func mistakes(in score: Score) -> [Int: Int] {
        ScoreMoment.mistakes(of: moments, in: score) { max(wrongNotesByMoment[$0], marks[$0] == nil || marks[$0] == .missed ? 1 : 0) }
    }

    /// Marks moments whose window has passed as missed. Call it on every frame or beat.
    func update(at time: Date) {
        for index in moments.indices where marks[index] == nil {
            if let due = dueDate(of: index), time.timeIntervalSince(due) > Self.closeBand {
                marks[index] = .missed
            }
        }
        if let end = date(ofBeat: endBeat) {
            // Without moments the run still ends, after its first bar.
            let lastWindow = moments.indices.last.flatMap(dueDate(of:))?.addingTimeInterval(Self.closeBand) ?? end
            // Set only on a change: every set redraws the views that read it, and this runs many times a second.
            let finished = time >= max(end, lastWindow)
            if finished != isFinished { isFinished = finished }
        }
    }

    /// The end of the bar that holds the last moment.
    private var endBeat: Double {
        let lastStart = (moments.last?.start ?? firstBeat) - firstBeat
        var end = 0.0
        for length in barLengths where end <= lastStart { end += length }
        return max(end, beatsPerBar)
    }
}
