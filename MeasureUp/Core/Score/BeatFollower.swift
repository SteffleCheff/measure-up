import Foundation
import Observation

/// Plays a passage at its tempo and checks that each moment comes on its beat.
/// Beats are counted from the start of the passage: 0 is its first beat, the count-in bar is negative.
@Observable
final class BeatFollower {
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
    /// Quick notes get less: half the time to the nearest note, or a note played with the next one would still count.
    static let bandShare = 0.5
    static let chordSpread: TimeInterval = 0.15

    let moments: [ScoreMoment]
    /// In beats of the score, see `firstBeat`.
    let tempo: TempoMap
    /// At the first beat, the tempo of the count-in.
    var secondsPerBeat: TimeInterval { tempo.secondsPerBeat(at: firstBeat) }
    /// The length of each bar of the passage, in beats.
    let barLengths: [Double]
    /// The count-in bar is as long as the first bar.
    var beatsPerBar: Double { barLengths.first ?? 4 }
    let firstBeat: Double
    /// From one click to the next, in beats. See `Score.clickBeats(ofBar:)`.
    let clickBeats: Double
    /// How far off each moment may be and still count, in seconds.
    let bands: [TimeInterval]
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

    init(moments: [ScoreMoment], tempo: TempoMap, barLengths: [Double], firstBeat: Double, clickBeats: Double = 1) {
        self.moments = moments
        self.tempo = tempo
        self.barLengths = barLengths
        self.firstBeat = firstBeat
        self.clickBeats = clickBeats
        let gaps = zip(moments, moments.dropFirst()).map { tempo.seconds(from: $0.start, to: $1.start) }
        bands = moments.indices.map { index in
            let nearest = min(index > 0 ? gaps[index - 1] : .infinity, index < gaps.count ? gaps[index] : .infinity)
            return min(Self.closeBand, nearest * Self.bandShare)
        }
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
        for length in [beatsPerBar] + barLengths where barStart < endBeat {
            // A bar of 3/8 is 1.5 quarter beats, so it is clicked in eighths.
            let isWhole = (length / clickBeats).rounded() == length / clickBeats
            for beat in stride(from: barStart, to: barStart + length, by: isWhole ? clickBeats : 0.5) {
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

    func noteOn(_ note: Int, at time: Date) {
        guard startDate != nil, !isFinished else { return }
        let match = moments.indices
            .filter { marks[$0] == nil && moments[$0].notes.contains(note) && hits[$0][note] == nil }
            .compactMap { index in dueDate(of: index).map { (index, offset: time.timeIntervalSince($0)) } }
            .filter { abs($0.offset) <= bands[$0.0] }
            .min { abs($0.offset) < abs($1.offset) }
        guard let index = match?.0 else {
            let nearest = moments.indices.min { abs(time.timeIntervalSince(dueDate(of: $0)!)) < abs(time.timeIntervalSince(dueDate(of: $1)!)) }
            if let nearest { wrongNotesByMoment[nearest] += 1 }
            lastWrongNote = note
            return
        }
        lastWrongNote = nil
        hits[index][note] = time
        guard moments[index].notes.isSubset(of: hits[index].keys) else { return }
        let first = hits[index].values.min()!
        guard time.timeIntervalSince(first) <= Self.chordSpread else {
            marks[index] = .missed
            return
        }
        let offset = first.timeIntervalSince(dueDate(of: index)!)
        marks[index] = abs(offset) <= min(Self.onTimeBand, bands[index]) ? .onTime : offset < 0 ? .early : .late
    }

    /// A note of two beats or more let go too early is marked missed. Half a beat of slack leaves room to lift before the next note.
    func noteOff(_ note: Int, at time: Date) {
        guard !isFinished, let index = moments.indices.last(where: { hits[$0][note] != nil }),
              marks[index] != nil, marks[index] != .missed,
              let beats = moments[index].events.map(\.beats).max(), beats >= 2,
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
            if let due = dueDate(of: index), time.timeIntervalSince(due) > bands[index] {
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
