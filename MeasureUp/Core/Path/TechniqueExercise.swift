import Foundation

/// A short technique exercise with its fingering. It is built as a score, so the learner practises it on the song screen,
/// in time, like a song. Exercises for one hand play the right hand first, then the left hand. Scales and arpeggios come
/// in the keys of `ExerciseKey`, the other patterns in C.
nonisolated struct TechniqueExercise: Hashable, Sendable, CustomStringConvertible {
    enum Pattern: String, CaseIterable, Sendable {
        case fiveFingerRight, fiveFingerLeft, contraryMotion, triads, scale, scaleHandsTogether, arpeggio, chromatic
    }

    /// The raw value is the key as a score writes it.
    enum ExerciseKey: String, CaseIterable, Sendable {
        case c = "C", g = "G", d = "D", f = "F", aMinor = "Am", eMinor = "Em", dMinor = "Dm"

        var isMinor: Bool { rawValue.hasSuffix("m") }
        var name: String { "\(rawValue.prefix(1)) \(isMinor ? "minor" : "major")" }
        /// The tonic of the right hand, from G below middle C to F above it.
        var tonic: Int {
            let pitchClass = Note.pitchClass(named: rawValue.prefix(1))!
            return pitchClass <= 5 ? 60 + pitchClass : 48 + pitchClass
        }
    }

    let pattern: Pattern
    var key: ExerciseKey = .c

    static let fiveFingerRight = Self(pattern: .fiveFingerRight)
    static let fiveFingerLeft = Self(pattern: .fiveFingerLeft)
    static let contraryMotion = Self(pattern: .contraryMotion)
    static let triads = Self(pattern: .triads)
    static let scale = Self(pattern: .scale)
    static let scaleHandsTogether = Self(pattern: .scaleHandsTogether)
    static let arpeggio = Self(pattern: .arpeggio)
    static let chromatic = Self(pattern: .chromatic)

    static let allCases = Pattern.allCases.map { Self(pattern: $0) }
        + ExerciseKey.allCases.dropFirst().flatMap { [Self(pattern: .scale, key: $0), Self(pattern: .arpeggio, key: $0)] }

    static let tempo = 80

    var description: String { id }

    /// C keeps the ids from before keys, so results played then still count.
    var id: String { "exercise-\(pattern.rawValue)\(key == .c ? "" : "-\(key.rawValue)")" }

    var title: String {
        switch pattern {
        case .fiveFingerRight: "Five-finger pattern, right hand"
        case .fiveFingerLeft: "Five-finger pattern, left hand"
        case .contraryMotion: "Five-finger pattern, contrary motion"
        case .triads: "Triads and inversions"
        case .scale: key.isMinor ? "\(key.name) scale, harmonic" : "\(key.name) scale"
        case .scaleHandsTogether: "C major scale, hands together"
        case .arpeggio: "\(key.name) arpeggio"
        case .chromatic: "Chromatic scale"
        }
    }

    /// The title in at most two short lines, for the notes on home.
    var shortTitle: String {
        switch pattern {
        case .fiveFingerRight: "Five fingers, right"
        case .fiveFingerLeft: "Five fingers, left"
        case .contraryMotion: "Contrary motion"
        case .triads: "Triads"
        case .scaleHandsTogether: "Scale, both hands"
        case .arpeggio: key == .c ? "Arpeggio" : "\(key.name) arpeggio"
        case .scale, .chromatic: title
        }
    }

    var score: Score {
        Score(id: id, title: title, composer: "Technique", arranger: nil, source: "MeasureUp exercise", key: key.rawValue,
              timeSignature: [4, 4], tempo: Self.tempo, events: events)
    }

    /// Notes with their fingers, right hand around middle C, left hand an octave lower.
    private typealias Part = [(midi: Int, finger: Int?)]

    private var events: [ScoreEvent] {
        switch pattern {
        case .fiveFingerRight: Self.quarters(Self.fiveFingerNotes.right, hand: .right)
        case .fiveFingerLeft: Self.quarters(Self.fiveFingerNotes.left, hand: .left)
        case .contraryMotion:
            Self.quarters(Self.fiveFingerNotes.right, hand: .right)
                + Self.quarters([48, 47, 45, 43, 41, 43, 45, 47, 48].enumerated().map { ($1, [1, 2, 3, 4, 5, 4, 3, 2, 1][$0]) }, hand: .left)
        case .triads: Self.triads(hand: .right) + Self.triads(hand: .left)
        case .scale: Self.oneHandAfterTheOther(scaleNotes)
        case .scaleHandsTogether: Self.quarters(scaleNotes.right, hand: .right) + Self.quarters(scaleNotes.left, hand: .left)
        case .arpeggio: Self.oneHandAfterTheOther(arpeggioNotes)
        case .chromatic: Self.oneHandAfterTheOther(Self.chromaticNotes)
        }
    }

    private static func part(_ notes: [Int], _ fingers: [Int]) -> Part { zip(notes, fingers).map { ($0, $1) } }

    private static let fiveFingerNotes = (
        right: part([60, 62, 64, 65, 67, 65, 64, 62, 60], [1, 2, 3, 4, 5, 4, 3, 2, 1]),
        left: part([48, 50, 52, 53, 55, 53, 52, 50, 48], [5, 4, 3, 2, 1, 2, 3, 4, 5])
    )
    /// One octave up and down, the major or harmonic minor scale, with the standard fingering: F major has its own in the
    /// right hand, every other key the fingering of C.
    private var scaleNotes: (right: Part, left: Part) {
        let steps = key.isMinor ? [0, 2, 3, 5, 7, 8, 11, 12] : [0, 2, 4, 5, 7, 9, 11, 12]
        let right = key == .f ? [1, 2, 3, 4, 1, 2, 3, 4] : [1, 2, 3, 1, 2, 3, 4, 5]
        return (Self.upAndDown(steps.map { key.tonic + $0 }, right), Self.upAndDown(steps.map { key.tonic - 12 + $0 }, [5, 4, 3, 2, 1, 3, 2, 1]))
    }

    private var arpeggioNotes: (right: Part, left: Part) {
        let steps = [0, key.isMinor ? 3 : 4, 7, 12]
        return (Self.upAndDown(steps.map { key.tonic + $0 }, [1, 2, 3, 5]), Self.upAndDown(steps.map { key.tonic - 12 + $0 }, [5, 4, 2, 1]))
    }

    /// The notes up, then down again with the same fingers.
    private static func upAndDown(_ notes: [Int], _ fingers: [Int]) -> Part {
        part(notes + notes.reversed().dropFirst(), fingers + fingers.reversed().dropFirst())
    }

    /// Black keys take finger 3, white keys the thumb, and the second of two white keys in a row finger 2 (right) or the first (left).
    private static let chromaticNotes = (
        right: chromaticPart(from: 60, fingers: [1, 3, 1, 3, 1, 2, 3, 1, 3, 1, 3, 1], top: 2),
        left: chromaticPart(from: 48, fingers: [1, 3, 1, 3, 2, 1, 3, 1, 3, 1, 3, 2], top: 1)
    )

    private static func chromaticPart(from start: Int, fingers: [Int], top: Int) -> Part {
        let up = (start..<start + 12).map { ($0, fingers[$0 - start]) }
        return up + [(start + 12, top)] + up.reversed()
    }

    /// Each triad broken, then together: root position, first and second inversion, and the root position held.
    private static func triads(hand: ScoreEvent.Hand) -> [ScoreEvent] {
        let isRight = hand == .right
        let root = isRight ? 60 : 48, offset = isRight ? 0.0 : 16
        let positions = [[0, 4, 7], [4, 7, 12], [7, 12, 16]].map { $0.map { root + $0 } }
        let fingers = isRight ? [[1, 3, 5], [1, 2, 5], [1, 3, 5]] : [[5, 3, 1], [5, 3, 1], [5, 2, 1]]
        var events: [ScoreEvent] = []
        for (bar, notes) in positions.enumerated() {
            let start = offset + Double(bar) * 4
            for (index, note) in notes.enumerated() {
                events.append(ScoreEvent(start: start + Double(index), beats: 1, midi: [note], hand: hand, finger: fingers[bar][index]))
            }
            events.append(ScoreEvent(start: start + 3, beats: 1, midi: notes, hand: hand, finger: nil))
        }
        events.append(ScoreEvent(start: offset + 12, beats: 4, midi: positions[0], hand: hand, finger: nil))
        return events
    }

    /// The right hand, then the left hand from the next bar.
    private static func oneHandAfterTheOther(_ parts: (right: Part, left: Part)) -> [ScoreEvent] {
        let right = quarters(parts.right, hand: .right)
        let end = right.map { $0.start + $0.beats }.max() ?? 0
        return right + quarters(parts.left, hand: .left, from: end)
    }

    /// Quarter notes, and the last note held to the end of its bar.
    private static func quarters(_ part: Part, hand: ScoreEvent.Hand, from start: Double = 0) -> [ScoreEvent] {
        part.enumerated().map { index, note in
            let isLast = index == part.count - 1
            return ScoreEvent(start: start + Double(index), beats: isLast ? Double(4 - index % 4) : 1, midi: [note.midi], hand: hand, finger: note.finger)
        }
    }
}
