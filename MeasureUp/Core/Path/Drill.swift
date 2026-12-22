import Foundation

/// The exercises of the learning map beyond `TechniqueExercise`: scales and arpeggios over more octaves and in more keys,
/// and the patterns of left hands. Each is built as a score with its fingering and practised on the song screen.
nonisolated struct Drill: Hashable, Sendable, CustomStringConvertible {
    enum Pattern: String, CaseIterable, Sendable {
        /// Two octaves, one hand after the other.
        case scale2
        case scale2Both, scale4, arpeggio2, arpeggio4Both
        case dominant7, diminished7
        case scaleThird, scaleSixth, octaveScale
        case broken, cadence
        case octaves, leaps, trill, doubleThirds, alberti, waltz
    }

    let pattern: Pattern
    /// A key name, as in a score. nil for the patterns that come only in C.
    var key: String?

    static let all: [Drill] = {
        func keys(_ pattern: Pattern, _ names: String...) -> [Drill] { names.map { Drill(pattern: pattern, key: $0) } }
        return keys(.scale2, "C", "G", "F", "D", "A", "E", "B", "Bb", "Eb", "Ab", "Db", "Gb")
            + keys(.scale2Both, "G")
            + keys(.scale4, "C", "G", "D", "A", "E", "B", "Gb", "Db", "Ab", "Eb", "Bb", "F")
            + keys(.arpeggio2, "C", "G", "Am") + keys(.arpeggio4Both, "C", "G", "F")
            + keys(.dominant7, "C") + keys(.diminished7, "B")
            + keys(.scaleThird, "C") + keys(.scaleSixth, "C") + keys(.octaveScale, "C", "G")
            + keys(.cadence, "C", "G", "F")
            + [.broken, .octaves, .leaps, .trill, .doubleThirds, .alberti, .waltz].map { Drill(pattern: $0) }
    }()

    var description: String { id }
    var id: String { "exercise-\(pattern.rawValue)\(key.map { "-\($0)" } ?? "")" }

    var title: String {
        let key = Self.name(of: key ?? "C")
        return switch pattern {
        case .scale2: "\(key) scale, two octaves"
        case .scale2Both: "\(key) scale, two octaves, both hands"
        case .scale4: "\(key) scale, four octaves"
        case .arpeggio2: "\(key) arpeggio, two octaves"
        case .arpeggio4Both: "\(key) arpeggio, both hands"
        case .dominant7: "Dominant seventh of \(key)"
        case .diminished7: "Diminished seventh on \(self.key ?? "B")"
        case .scaleThird: "\(key) scale, a third apart"
        case .scaleSixth: "\(key) scale, a sixth apart"
        case .octaveScale: "\(key) scale in octaves"
        case .broken: "Broken chords"
        case .cadence: "Cadence in \(key)"
        case .octaves: "Octaves"
        case .leaps: "Leaps in the left hand"
        case .trill: "Trills"
        case .doubleThirds: "Double thirds"
        case .alberti: "Left hand: low, high, middle, high"
        case .waltz: "Left hand: waltz"
        }
    }

    var score: Score {
        let isWaltz = pattern == .waltz || pattern == .leaps
        // The dominant seventh of C has the notes of C major, the diminished seventh on B those of C minor.
        let scoreKey = pattern == .diminished7 ? "Cm" : key ?? "C"
        return Score(id: id, title: title, composer: "Technique", arranger: nil, source: "MeasureUp exercise", key: scoreKey,
                     timeSignature: isWaltz ? [3, 4] : [4, 4], tempo: tempo, events: events)
    }

    private var tempo: Int {
        switch pattern {
        case .leaps, .waltz: 96
        case .scale4: 72
        case .octaves, .doubleThirds, .octaveScale, .arpeggio4Both, .trill: 60
        default: 72
        }
    }

    private static func name(of key: String) -> String {
        let letter = key.hasSuffix("m") ? String(key.dropLast()) : key
        return "\(letter.replacing("b", with: "♭")) \(key.hasSuffix("m") ? "minor" : "major")"
    }

    // MARK: Notes

    private struct Step {
        let midi: [Int]
        var finger: Int?

        init(_ midi: [Int], _ finger: Int?) {
            self.midi = midi
            self.finger = finger
        }
    }

    private typealias Part = [Step]

    /// The tonic of the right hand from C4 to B4, or lower where the pattern goes far up.
    private var pitchClass: Int { Note.pitchClass(named: (key ?? "C").prefix { $0 != "m" }) ?? 0 }
    private var isMinor: Bool { key?.hasSuffix("m") == true }

    private var events: [ScoreEvent] {
        switch pattern {
        case .scale2: Self.oneAfterTheOther(scale(.right, from: 60, octaves: 2), scale(.left, from: 36, octaves: 2), 0.5)
        case .scale2Both: Self.together(scale(.right, from: 60, octaves: 2), scale(.left, from: 36, octaves: 2), 0.5)
        case .scale4: Self.together(scale(.right, from: 48, octaves: 4), scale(.left, from: 36, octaves: 4), 0.25)
        case .arpeggio2: Self.oneAfterTheOther(arpeggio(.right, from: 60, octaves: 2), arpeggio(.left, from: 36, octaves: 2), 0.5)
        case .arpeggio4Both: Self.together(arpeggio(.right, from: 48, octaves: 4), arpeggio(.left, from: 36, octaves: 4), 0.5)
        case .dominant7: seventh([0, 4, 7, 10], right: 55, left: 43)
        case .diminished7: seventh([0, 3, 6, 9], right: 59, left: 47)
        case .scaleThird: apart(rightSteps: 2, leftSteps: 0)
        case .scaleSixth: apart(rightSteps: 0, leftSteps: 2)
        case .octaveScale: Self.oneAfterTheOther(octaveScale(from: 60), octaveScale(from: 36), 0.5)
        case .broken: Self.oneAfterTheOther(Self.broken(.right), Self.broken(.left), 0.5)
        case .cadence: cadence
        case .octaves: Self.oneAfterTheOther(Self.octaves(from: 60), Self.octaves(from: 36), 1)
        case .leaps: Self.leaps
        case .trill: Self.oneAfterTheOther(Self.trill(from: 67, [2, 3]), Self.trill(from: 43, [3, 2]), 0.25)
        case .doubleThirds: Self.oneAfterTheOther(Self.thirds(from: 60, isRight: true), Self.thirds(from: 48, isRight: false), 1)
        case .alberti: Self.phrase("E5h G5h F5h D5h E5h D5h C5w",
                                   "C4e:5 G4e:1 E4e:3 G4e:1 C4e:5 G4e:1 E4e:3 G4e:1 B3e:5 G4e:1 D4e:3 G4e:1 B3e:5 G4e:1 F4e:2 G4e:1 "
                                       + "C4e:5 G4e:1 E4e:3 G4e:1 B3e:5 G4e:1 F4e:2 G4e:1 C4w:5")
        case .waltz: Self.phrase("E5h. G5h. F5h. D5h. E5h. D5h. C5h. C5h.",
                                 "C3:5 E3+G3 E3+G3 C3:5 E3+G3 E3+G3 D3:5 F3+A3 F3+A3 G2:5 F3+B3 F3+B3 "
                                     + "C3:5 E3+G3 E3+G3 G2:5 F3+B3 F3+B3 C3:5 E3+G3 E3+G3 C3h.")
        }
    }

    private static func phrase(_ right: String, _ left: String) -> [ScoreEvent] {
        Phrase.events(right, hand: .right) + Phrase.events(left, hand: .left)
    }

    /// The fingers of one octave going up, and the finger of the last note at the top.
    private static let scaleFingers: [String: (right: [Int], rightTop: Int, left: [Int], leftTop: Int)] = {
        let white = ([1, 2, 3, 1, 2, 3, 4], 5, [1, 4, 3, 2, 1, 3, 2], 1)
        return [
            "C": white, "G": white, "D": white, "A": white, "E": white,
            "B": ([1, 2, 3, 1, 2, 3, 4], 5, [1, 3, 2, 1, 4, 3, 2], 1),
            "F": ([1, 2, 3, 4, 1, 2, 3], 4, [1, 4, 3, 2, 1, 3, 2], 1),
            "Bb": ([4, 1, 2, 3, 1, 2, 3], 4, [3, 2, 1, 4, 3, 2, 1], 3),
            "Eb": ([3, 1, 2, 3, 4, 1, 2], 3, [3, 2, 1, 4, 3, 2, 1], 3),
            "Ab": ([3, 4, 1, 2, 3, 1, 2], 3, [3, 2, 1, 4, 3, 2, 1], 3),
            "Db": ([2, 3, 1, 2, 3, 4, 1], 2, [3, 2, 1, 4, 3, 2, 1], 3),
            "Gb": ([2, 3, 4, 1, 2, 3, 1], 2, [4, 3, 2, 1, 3, 2, 1], 4),
        ]
    }()

    private static let majorSteps = [0, 2, 4, 5, 7, 9, 11]

    /// A major scale up and down again.
    private func scale(_ hand: ScoreEvent.Hand, from octaveStart: Int, octaves: Int) -> Part {
        let fingers = Self.scaleFingers[key ?? "C"]!
        let tonic = octaveStart + pitchClass
        var up: Part = (0..<octaves).flatMap { octave in
            Self.majorSteps.enumerated().map { index, step in
                Step([tonic + 12 * octave + step], hand == .right ? fingers.right[index] : fingers.left[index])
            }
        }
        // The left hand of a key on a white key starts with the little finger, the thumb comes only at each later octave.
        if hand == .left, fingers.left[0] == 1 { up[0].finger = key == "B" ? 4 : 5 }
        up.append(Step([tonic + 12 * octaves], hand == .right ? fingers.rightTop : fingers.leftTop))
        return Self.upAndDown(up)
    }

    private func arpeggio(_ hand: ScoreEvent.Hand, from octaveStart: Int, octaves: Int) -> Part {
        let tonic = octaveStart + pitchClass
        let steps = [0, isMinor ? 3 : 4, 7]
        let fingers = hand == .right ? [1, 2, 3] : [1, 4, 2]
        var up: Part = (0..<octaves).flatMap { octave in steps.enumerated().map { Step([tonic + 12 * octave + $1], fingers[$0]) } }
        if hand == .left { up[0].finger = 5 }
        up.append(Step([tonic + 12 * octaves], hand == .right ? 5 : 1))
        return Self.upAndDown(up)
    }

    private func seventh(_ steps: [Int], right: Int, left: Int) -> [ScoreEvent] {
        func part(from root: Int, fingers: [Int], top: Int) -> Part {
            Self.upAndDown((0..<2).flatMap { octave in steps.enumerated().map { Step([root + 12 * octave + $1], fingers[octave * 4 + $0]) } }
                + [Step([root + 24], top)])
        }
        return Self.oneAfterTheOther(part(from: right, fingers: [1, 2, 3, 4, 1, 2, 3, 4], top: 5),
                                     part(from: left, fingers: [5, 4, 3, 2, 1, 4, 3, 2], top: 1), 0.5)
    }

    /// The scale with each hand starting on its own step of it: two octaves up and down, both hands together.
    private func apart(rightSteps: Int, leftSteps: Int) -> [ScoreEvent] {
        func part(_ hand: ScoreEvent.Hand, from octaveStart: Int, startingAt first: Int) -> Part {
            let fingers = hand == .right ? [1, 2, 3, 1, 2, 3, 4] : [1, 4, 3, 2, 1, 3, 2]
            var up: Part = (first...first + 14).map { index in
                Step([octaveStart + pitchClass + 12 * (index / 7) + Self.majorSteps[index % 7]], fingers[index % 7])
            }
            if hand == .left, first == 0 { up[0].finger = 5 }
            return Self.upAndDown(up)
        }
        return Self.together(part(.right, from: 60, startingAt: rightSteps), part(.left, from: 36, startingAt: leftSteps), 0.5)
    }

    private func octaveScale(from octaveStart: Int) -> Part {
        let tonic = octaveStart + pitchClass
        return Self.upAndDown((Self.majorSteps + [12]).map { Step([tonic + $0, tonic + $0 + 12], nil) })
    }

    /// I, IV, I, V7, I: the right hand plays the chords in their nearest shapes, the left hand the roots.
    private var cadence: [ScoreEvent] {
        // Down to the notes around middle C, so the chords of every key stay in the middle of the staff.
        let tonic = pitchClass > 5 ? 48 + pitchClass : 60 + pitchClass
        let chords = [[0, 4, 7], [0, 5, 9], [0, 4, 7], [-1, 5, 7], [0, 4, 7]]
        let roots = [0, 5, 0, -5, 0]
        return chords.indices.flatMap { index -> [ScoreEvent] in
            let start = Double(index) * 2, beats = index == chords.count - 1 ? 4.0 : 2
            return [ScoreEvent(start: start, beats: beats, midi: chords[index].map { tonic + $0 }, hand: .right, finger: nil),
                    ScoreEvent(start: start, beats: beats, midi: [tonic - 12 + roots[index]], hand: .left, finger: nil)]
        }
    }

    /// C, F, G and C, each up and down again in eighths.
    private static func broken(_ hand: ScoreEvent.Hand) -> Part {
        let root = hand == .right ? 60 : 48
        let fingers = hand == .right ? [1, 2, 3, 5, 3, 2, 1, 2] : [5, 4, 2, 1, 2, 4, 5, 4]
        return [0, -7, -5].flatMap { chord in
            zip([0, 4, 7, 12, 7, 4, 0, 4], fingers).map { Step([root + chord + $0], $1) }
        } + [Step([root], fingers[0])]
    }

    private static func octaves(from root: Int) -> Part {
        [0, 2, 4, 5, 7, 5, 4, 2, 0].map { Step([root + $0, root + $0 + 12], nil) }
    }

    /// Two beats of trill and a held note, on three neighbours.
    private static func trill(from top: Int, _ fingers: [Int]) -> Part {
        [0, -2, -3].flatMap { step in
            (0..<16).map { index in Step([top + step + (index.isMultiple(of: 2) ? 0 : 2)], index.isMultiple(of: 2) ? fingers[0] : fingers[1]) }
        } + [Step([top - 3], fingers[0])]
    }

    private static func thirds(from root: Int, isRight: Bool) -> Part {
        let pairs = [[0, 4], [2, 5], [4, 7], [5, 9], [7, 11], [5, 9], [4, 7], [2, 5], [0, 4]]
        return pairs.map { Step($0.map { root + $0 }, nil) }
    }

    /// Bass, chord, chord: the hand leaps from the low note to the chord and back.
    private static let leaps: [ScoreEvent] = phrase(
        "E5h. D5h. E5h. F5h. E5h. D5h. C5h. C5h.",
        "C2:5 C4+E4+G4 C4+E4+G4 G2:5 B3+D4+G4 B3+D4+G4 C2:5 C4+E4+G4 C4+E4+G4 F2:5 A3+C4+F4 A3+C4+F4 "
            + "C2:5 C4+E4+G4 C4+E4+G4 G2:5 B3+D4+G4 B3+D4+G4 C2:5 C4+E4+G4 C4+E4+G4 C2h."
    )

    // MARK: Building events

    private static func upAndDown(_ up: Part) -> Part { up + up.reversed().dropFirst() }

    /// Notes of `beats` each. The last one is held to the end of its bar of four beats.
    private static func line(_ part: Part, hand: ScoreEvent.Hand, beats: Double, from start: Double = 0) -> [ScoreEvent] {
        part.enumerated().map { index, note in
            let at = Double(index) * beats
            let left = 4 - at.truncatingRemainder(dividingBy: 4)
            return ScoreEvent(start: start + at, beats: index == part.count - 1 ? left : beats, midi: note.midi, hand: hand, finger: note.finger)
        }
    }

    private static func together(_ right: Part, _ left: Part, _ beats: Double) -> [ScoreEvent] {
        line(right, hand: .right, beats: beats) + line(left, hand: .left, beats: beats)
    }

    private static func oneAfterTheOther(_ right: Part, _ left: Part, _ beats: Double) -> [ScoreEvent] {
        let first = line(right, hand: .right, beats: beats)
        return first + line(left, hand: .left, beats: beats, from: first.map { $0.start + $0.beats }.max() ?? 0)
    }
}
