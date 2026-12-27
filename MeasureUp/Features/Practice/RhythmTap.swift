import Foundation

/// Short rhythms to read and tap. The pitch does not matter, so every note sits on B4, the middle line of the treble staff.
enum RhythmTap {
    enum Value: Equatable {
        case note(Double), rest(Double)
        /// Goes on from the note before it: held, not tapped again.
        case tied(Double)

        var beats: Double {
            switch self {
            case .note(let beats), .rest(let beats), .tied(let beats): beats
            }
        }

        var isRest: Bool { if case .rest = self { true } else { false } }
        var isTied: Bool { if case .tied = self { true } else { false } }
    }

    typealias Group = [Value]

    /// What rhythms of a level are made of.
    struct Pattern {
        var timeSignature = [4, 4]
        var bars = 1
        /// Quarters per minute, also in 6/8.
        var tempo = 70
        /// Random groups fill the bars.
        var groups: [Group] = []
        /// Or each bar is one of these layouts: a row of places, each with the groups that fit there. For metres whose beats
        /// are not all the same length.
        var layouts: [[[Group]]] = []
        /// The first bar is one of these, for tunes that start before the first strong beat.
        var openings: [Group] = []
        /// The first note of the second bar is tied to the last of the first.
        var isTiedOverTheBar = false
        /// What makes the level: every rhythm has at least one of each.
        var needs: [(Value) -> Bool] = []

        var beatsPerBar: Double { Score.beats(in: timeSignature) }
    }

    static let pitch = 71

    static let levels = ["Quarters and halves", "Eighths", "Dots and rests", "Syncopation", "Three beats: 3/4", "Ties and rests", "Upbeats",
                         "Sixteenths", "Dotted eighths", "Triplets", "6/8 and 9/8", "5/4 and 7/8"]

    private static let quarter: Group = [.note(1)], half: Group = [.note(2)], eighths: Group = [.note(0.5), .note(0.5)]
    private static let triplet: Group = Array(repeating: .note(1.0 / 3), count: 3)

    static func patterns(level: Int) -> [Pattern] {
        switch level {
        case 0: return [Pattern(groups: [quarter, half])]
        case 1: return [Pattern(groups: [quarter, eighths, half])]
        case 2: return [Pattern(bars: 2, groups: [quarter, eighths, half, [.rest(1)], [.note(1.5), .note(0.5)], [.note(3)]])]
        case 3: return [Pattern(bars: 2, groups: [quarter, eighths, [.rest(1)], [.rest(0.5), .note(0.5)], [.note(0.5), .note(1), .note(0.5)]])]
        case 4: return [Pattern(timeSignature: [3, 4], bars: 2, tempo: 80, layouts: [[[quarter], [quarter], [quarter]], [[half], [quarter]], [[quarter], [half]], [[[.note(3)]]]],
                                needs: [{ $0 == .note(1) }])]
        case 5: return [Pattern(bars: 2, groups: [quarter, eighths, half, [.rest(1)]], isTiedOverTheBar: true, needs: [\.isTied, \.isRest])]
        case 6: return [Pattern(bars: 2, groups: [quarter, eighths, half], openings: [[.rest(3), .note(1)], [.rest(3), .note(0.5), .note(0.5)], [.rest(2), .note(1), .note(1)]])]
        case 7:
            let fast: [Group] = [Array(repeating: .note(0.25), count: 4), [.note(0.5), .note(0.25), .note(0.25)], [.note(0.25), .note(0.25), .note(0.5)]]
            return [Pattern(tempo: 60, groups: fast + [quarter, eighths], needs: [{ $0 == .note(0.25) }, { $0 == .note(1) }])]
        case 8: return [Pattern(tempo: 60, groups: [[.note(0.75), .note(0.25)], quarter, eighths, half], needs: [{ $0 == .note(0.75) }])]
        case 9: return [Pattern(tempo: 66, groups: [triplet, quarter, eighths, half], needs: [{ $0 == triplet[0] }])]
        case 10:
            let beat: [Group] = [[.note(1.5)], [.note(0.5), .note(0.5), .note(0.5)], [.note(1), .note(0.5)]]
            return [Pattern(timeSignature: [6, 8], bars: 2, tempo: 90, layouts: [[beat, beat], [[[.note(3)]]]], needs: [{ $0 == .note(0.5) }]),
                    Pattern(timeSignature: [9, 8], bars: 1, tempo: 90, layouts: [[beat, beat, beat]], needs: [{ $0 == .note(0.5) }])]
        default:
            let two: [Group] = [[.note(1), .note(1)], half, eighths + quarter], three: [Group] = [[.note(1), .note(1), .note(1)], half + quarter, [.note(3)], quarter + eighths + quarter]
            // The groups of 7/8 in eighths: 3 and 4, or 4 and 3. Runs of eighths only where their beam shows the group.
            let long: [Group] = [[.note(1.5)], [.note(0.5), .note(0.5), .note(0.5)], [.note(1), .note(0.5)]]
            return [Pattern(timeSignature: [5, 4], tempo: 84, layouts: [[three, two], [two, three]], needs: [{ $0 == .note(1) }]),
                    Pattern(timeSignature: [7, 8], bars: 2, tempo: 84, layouts: [[long, [eighths, quarter], [quarter]], [[eighths, quarter], [quarter], [[.note(1.5)], [.note(1), .note(0.5)]]]])]
        }
    }

    /// A rhythm of the pattern. In free bars a group longer than a beat starts on beat 1 or 3, which keeps it easy to read,
    /// and a rest never follows a rest.
    static func values(for pattern: Pattern) -> [Value] {
        while true {
            var values: [Value] = []
            for bar in 0..<pattern.bars {
                let first = values.count
                if bar == 0, let opening = pattern.openings.randomElement() {
                    values += opening
                } else if let layout = pattern.layouts.randomElement() {
                    values += layout.flatMap { $0.randomElement()! }
                } else {
                    fillBar(&values, pattern)
                }
                if bar == 1, pattern.isTiedOverTheBar, case .note(let beats) = values[first], !values[first - 1].isRest { values[first] = .tied(beats) }
            }
            if pattern.needs.allSatisfy({ need in values.contains { need($0) } }) { return values }
        }
    }

    private static func fillBar(_ values: inout [Value], _ pattern: Pattern) {
        var beat = 0.0
        while beat < pattern.beatsPerBar {
            let group = pattern.groups.filter { group in
                let length = Self.length(of: group)
                return length <= pattern.beatsPerBar - beat
                    && (length == 1 || beat.truncatingRemainder(dividingBy: 2) == 0)
                    && !(values.last?.isRest == true && group[0].isRest)
            }.randomElement()!
            values += group
            beat += length(of: group)
        }
    }

    private static func length(of group: Group) -> Double { BeatGrid.snap(group.map(\.beats).reduce(0, +)) }

    static func events(_ values: [Value]) -> [ScoreEvent] {
        var beat = 0.0
        return values.compactMap { value in
            defer { beat = BeatGrid.snap(beat + value.beats) }
            return value.isRest ? nil : ScoreEvent(start: beat, beats: value.beats, midi: [pitch], hand: .right, finger: nil, tie: value.isTied ? true : nil)
        }
    }

    /// A new rhythm as a score, different from `previous`.
    static func rhythm(level: Int, previous: Score? = nil) -> Score {
        while true {
            let pattern = patterns(level: level).randomElement()!, events = events(values(for: pattern))
            // A new id for every rhythm: the staff caches its layout by id.
            if events != previous?.events {
                return Score(id: UUID().uuidString, title: "Rhythm", composer: "", arranger: nil, source: "", key: "C",
                             timeSignature: pattern.timeSignature, tempo: pattern.tempo, events: events)
            }
        }
    }
}
