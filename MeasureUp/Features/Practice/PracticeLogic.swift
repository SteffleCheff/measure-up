import Foundation

enum PracticeGame: String, Codable, CaseIterable, Identifiable, Hashable {
    case chordSprint, chordFamilies, earTraining, noteReading, progression, rhythmTap, touch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chordSprint: "Chord Sprint"
        case .chordFamilies: "Chord Families"
        case .earTraining: "Ear Training"
        case .noteReading: "Note Reading"
        case .progression: "Progression Player"
        case .rhythmTap: "Rhythm Tap"
        case .touch: "Touch"
        }
    }

    var subtitle: String {
        switch self {
        case .chordSprint: "See a chord name, play it fast. Any inversion counts."
        case .chordFamilies: "Pick a key. Play the I, IV, V and vi chords by number."
        case .earTraining: "Hear intervals and chords, then name them or play them back."
        case .noteReading: "A note on the staff. Find it on the keyboard."
        case .progression: "The app plays a progression with a beat. Play along."
        case .rhythmTap: "See a rhythm, then tap it in time on any key."
        case .touch: "Play soft and loud, joined and short, with the pedal. Needs a MIDI keyboard."
        }
    }

    /// What the game trains, for a learner who opens it the first time.
    var why: String {
        switch self {
        case .chordSprint: "Chords are the base of most songs. Find them fast and you can follow a chord sheet."
        case .chordFamilies: "These chords come back in most songs. Know them by number and you can play in any key."
        case .earTraining: "A trained ear helps you play songs you hear and notice a wrong note."
        case .noteReading: "New to bass clef? Its bottom line is G, its top line is A."
        case .progression: "Changing chords on the beat makes your playing sound like music."
        case .rhythmTap: "Here you only think about timing, so you learn to read and feel rhythm."
        case .touch: "How you press and let go of the keys makes the same notes sound like music."
        }
    }

    var levelTitle: String {
        switch self {
        case .chordSprint, .chordFamilies, .rhythmTap, .touch: "Difficulty"
        case .earTraining: "Mode"
        case .noteReading: "Clef"
        case .progression: "Progression"
        }
    }

    var levels: [String] {
        switch self {
        case .chordSprint: ["Major", "Minor", "7ths", "Mixed"]
        case .chordFamilies: ChordFamilies.degreesByLevel.map { $0.map { Key(tonic: 0, mode: .major).numerals[$0 - 1] }.joined(separator: " ") }
        case .earTraining: EarTraining.modes
        case .noteReading: ["Treble", "Bass", "Both", "Ledger lines", "Accidentals", "Intervals"]
        case .progression: Progression.common.map(\.name)
        case .rhythmTap: RhythmTap.levels
        case .touch: Touch.levels
        }
    }

    var usesKey: Bool { self == .chordFamilies || self == .progression }

    /// Timed games end after this many seconds; the others after `questionCount` questions.
    var roundSeconds: Int? {
        switch self {
        case .chordSprint, .noteReading: 60
        default: nil
        }
    }

    static let questionCount = 10
}

/// Points, combo and accuracy of one round. Every 3 hits in a row raise the multiplier, up to 4x.
struct GameScore: Equatable {
    private(set) var points = 0
    private(set) var combo = 0
    private(set) var bestCombo = 0
    private(set) var correct = 0
    private(set) var wrong = 0

    var multiplier: Int { min(1 + combo / 3, 4) }
    var accuracy: Double { correct + wrong == 0 ? 0 : Double(correct) / Double(correct + wrong) }

    /// Returns the points this hit earned.
    @discardableResult
    mutating func hit() -> Int {
        let earned = 10 * multiplier
        points += earned
        combo += 1
        bestCombo = max(bestCombo, combo)
        correct += 1
        return earned
    }

    mutating func miss() {
        combo = 0
        wrong += 1
    }
}

/// Checks a chord played by holding keys (MIDI, several fingers) or by playing its notes one after another
/// (taps on screen, or the microphone, which hears one note at a time).
struct ChordAnswer {
    enum Result { case pending, correct, wrong }

    private(set) var tappedNotes: Set<Int> = []

    mutating func noteOn(_ note: Int, source: NoteInput.Source, pressed: Set<Int>, target: Chord) -> Result {
        if source != .midi { tappedNotes.insert(note) }
        if target.matches(pressed) || target.matches(tappedNotes) {
            tappedNotes = []
            return .correct
        }
        let size = target.pitchClasses.count
        if Set(pressed.map(Note.pitchClass)).count >= size || Set(tappedNotes.map(Note.pitchClass)).count >= size {
            tappedNotes = []
            return .wrong
        }
        return .pending
    }

    mutating func reset() { tappedNotes = [] }
}

enum ChordSprint {
    static func qualities(level: Int) -> [ChordQuality] {
        switch level {
        case 0: [.major]
        case 1: [.minor]
        case 2: [.dominant7, .major7, .minor7]
        default: [.major, .minor, .dominant7, .major7, .minor7]
        }
    }

    static func question(level: Int, previous: Chord? = nil) -> Chord {
        var chord: Chord
        repeat {
            let root = Int.random(in: 0..<12)
            let quality = qualities(level: level).randomElement()!
            let isMinor = quality == .minor || quality == .minor7
            chord = Chord(root: root, quality: quality, flats: (isMinor ? [3, 10] : [1, 3, 8, 10]).contains(root))
        } while chord == previous
        return chord
    }
}

enum ChordFamilies {
    static let degreesByLevel = [[1, 4, 5], [1, 4, 5, 6], [1, 2, 3, 4, 5, 6]]

    static func question(level: Int, previous: Int? = nil) -> Int {
        degreesByLevel[level].filter { $0 != previous }.randomElement()!
    }
}

struct EarQuestion: Equatable {
    let prompt: String
    /// Played one group after another. A group with several notes is a chord.
    let sound: [[Int]]
    let choices: [String]
    let answer: String
    /// Echo mode: the notes to play back. Empty in the other modes.
    var melody: [Int] = []
}

enum EarTraining {
    static let modes = ["Intervals", "Major or minor", "Which chord?", "Echo melody"]
    static let intervals = [("Major 2nd", 2), ("Minor 3rd", 3), ("Major 3rd", 4), ("Perfect 4th", 5), ("Perfect 5th", 7), ("Octave", 12)]
    static let familyDegrees = [1, 4, 5, 6]

    static func question(mode: Int) -> EarQuestion {
        switch mode {
        case 0:
            let root = Int.random(in: 55...67)
            let (name, semitones) = intervals.randomElement()!
            let others = intervals.map(\.0).filter { $0 != name }.shuffled().prefix(3)
            return EarQuestion(prompt: "Which interval is this?", sound: [[root], [root + semitones]],
                               choices: ([name] + others).shuffled(), answer: name)
        case 1:
            let quality: ChordQuality = Bool.random() ? .major : .minor
            let chord = Chord(root: Int.random(in: 0..<12), quality: quality)
            return EarQuestion(prompt: "Is this chord major or minor?", sound: [chord.midiNotes],
                               choices: ["Major", "Minor"], answer: quality == .major ? "Major" : "Minor")
        case 2:
            let key = Key.allMajor.randomElement()!
            let degree = familyDegrees.randomElement()!
            return EarQuestion(prompt: "First you hear I, the home chord. Which chord comes next?",
                               sound: [key.chord(degree: 1).midiNotes, key.chord(degree: degree).midiNotes],
                               choices: familyDegrees.map { key.numerals[$0 - 1] }, answer: key.numerals[degree - 1])
        default:
            let melody = echoMelody()
            return EarQuestion(prompt: "Listen, then play the same 3 notes.", sound: melody.map { [$0] },
                               choices: [], answer: "", melody: melody)
        }
    }

    /// Three different neighbouring notes from the C major scale, starting on middle C, E or G.
    static func echoMelody() -> [Int] {
        let scale = [60, 62, 64, 65, 67, 69, 71, 72]
        var index = [0, 2, 4].randomElement()!
        var melody = [scale[index]]
        while melody.count < 3 {
            let next = index + [-2, -1, 1, 2].randomElement()!
            guard scale.indices.contains(next) else { continue }
            index = next
            melody.append(scale[index])
        }
        return melody
    }
}

enum Clef: Hashable { case treble, bass }

struct StaffQuestion: Hashable {
    let clef: Clef
    let midi: Int
    /// A black key is written as a sharp, or as the flat of the letter above.
    var isFlat = false
    /// Intervals: the upper note, played with `midi`.
    var second: Int? = nil

    var notes: [Int] { [midi] + (second.map { [$0] } ?? []) }

    var step: Int { Staff.step(of: isFlat ? midi + 1 : midi, clef: clef) }
}

/// Where notes sit on a five-line staff. Steps count lines and spaces from the bottom line:
/// 0 is the bottom line, 1 the first space, 8 the top line. Below 0 and above 8 need ledger lines.
enum Staff {
    static let topLine = 8

    /// A black key sits on the step of the white key below it, as a sharp.
    static func step(of midi: Int, clef: Clef) -> Int {
        let letterIndex = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6][Note.pitchClass(midi)]
        let diatonic = (midi / 12) * 7 + letterIndex
        // Bottom lines: E4 (64) in treble, G2 (43) in bass.
        return diatonic - (clef == .treble ? 37 : 25)
    }

    static func ledgerSteps(for step: Int) -> [Int] {
        if step < 0 { return Array(stride(from: -2, through: step, by: -2)) }
        if step > topLine { return Array(stride(from: topLine + 2, through: step, by: 2)) }
        return []
    }

    /// Natural notes from `ledgerLines` ledger lines below to as many above the staff.
    static func notes(for clef: Clef, ledgerLines: Int = 1) -> [Int] {
        (21...108).filter { !Note.isBlack($0) && (-2 * ledgerLines...topLine + 2 * ledgerLines).contains(step(of: $0, clef: clef)) }
    }

    /// The keys a level needs: one clef, both, or for ledger lines the clef of the question.
    static func keyboardRange(mode: Int, clef: Clef) -> ClosedRange<Int> {
        let notes = switch mode {
        case 0: notes(for: .treble)
        case 1: notes(for: .bass)
        case 3: notes(for: clef, ledgerLines: 3)
        default: notes(for: .bass) + notes(for: .treble)
        }
        return notes.min()!...notes.max()!
    }

    /// Modes: treble, bass, both clefs, ledger lines (up to three, above and below), accidentals and intervals
    /// (a third to an octave, both notes played).
    static func question(mode: Int, previous: StaffQuestion? = nil) -> StaffQuestion {
        var question: StaffQuestion
        repeat {
            let clef: Clef = mode == 0 ? .treble : mode == 1 ? .bass : Bool.random() ? .treble : .bass
            switch mode {
            case 3:
                let ledgerNotes = notes(for: clef, ledgerLines: 3).filter { !ledgerSteps(for: step(of: $0, clef: clef)).isEmpty }
                question = StaffQuestion(clef: clef, midi: ledgerNotes.randomElement()!)
            case 4:
                let low = notes(for: clef).first!, high = notes(for: clef).last!
                question = StaffQuestion(clef: clef, midi: (low...high).filter(Note.isBlack).randomElement()!, isFlat: Bool.random())
            case 5:
                let naturals = notes(for: clef)
                let lower = Int.random(in: 0..<naturals.count - 2)
                let upper = min(lower + Int.random(in: 2...7), naturals.count - 1)
                question = StaffQuestion(clef: clef, midi: naturals[lower], second: naturals[upper])
            default:
                question = StaffQuestion(clef: clef, midi: notes(for: clef).randomElement()!)
            }
        } while question == previous
        return question
    }
}

struct Progression {
    let degrees: [Int]

    static let common = [[1, 5, 6, 4], [6, 4, 1, 5], [2, 5, 1, 1], [1, 6, 4, 5]].map(Progression.init)
    static let bpm = 80.0
    static let beatsPerBar = 4
    /// 20 bars at 80 bpm is a one-minute round.
    static let bars = 20

    var name: String {
        let numerals = Key(tonic: 0, mode: .major).numerals
        var seen: [Int] = []
        for degree in degrees where seen.last != degree { seen.append(degree) }
        return seen.map { numerals[$0 - 1] }.joined(separator: "–")
    }

    func chords(in key: Key) -> [Chord] { degrees.map(key.chord(degree:)) }

    func chord(atBar bar: Int, in key: Key) -> Chord { chords(in: key)[bar % degrees.count] }
}

/// Short rhythms in 4/4 to read and tap. The pitch does not matter, so every note sits on B4, the middle line of the treble staff.
enum RhythmTap {
    enum Value: Equatable {
        case note(Double), rest(Double)

        var beats: Double {
            switch self {
            case .note(let beats), .rest(let beats): beats
            }
        }

        var isRest: Bool { if case .rest = self { true } else { false } }
    }

    static let levels = ["Quarters and halves", "Eighths", "Dots and rests", "Syncopation"]
    static let tempo = 70
    static let pitch = 71
    static let beatsPerBar = 4.0

    /// The groups a rhythm is built from, one to three beats long, per level.
    static let groupsByLevel: [[[Value]]] = [
        [[.note(1)], [.note(2)]],
        [[.note(1)], [.note(0.5), .note(0.5)], [.note(2)]],
        [[.note(1)], [.note(0.5), .note(0.5)], [.note(2)], [.rest(1)], [.note(1.5), .note(0.5)], [.note(3)]],
        [[.note(1)], [.note(0.5), .note(0.5)], [.rest(1)], [.rest(0.5), .note(0.5)], [.note(0.5), .note(1), .note(0.5)]],
    ]

    static func bars(level: Int) -> Int { level < 2 ? 1 : 2 }

    /// Fills the level's bars with random groups. A group longer than a beat starts on beat 1 or 3, which keeps it easy to read,
    /// and a rest never follows a rest.
    static func values(level: Int) -> [Value] {
        var values: [Value] = []
        var beat = 0.0
        while beat < Double(bars(level: level)) * beatsPerBar {
            let beatInBar = beat.truncatingRemainder(dividingBy: beatsPerBar)
            let group = groupsByLevel[level].filter { group in
                let length = group.map(\.beats).reduce(0, +)
                return length <= beatsPerBar - beatInBar
                    && (length == 1 || beatInBar.truncatingRemainder(dividingBy: 2) == 0)
                    && !(values.last?.isRest == true && group[0].isRest)
            }.randomElement()!
            values += group
            beat += group.map(\.beats).reduce(0, +)
        }
        return values
    }

    /// A new rhythm as a score, different from `previous`.
    static func rhythm(level: Int, previous: Score? = nil) -> Score {
        var events: [ScoreEvent]
        repeat {
            events = []
            var beat = 0.0
            for value in values(level: level) {
                if case .note(let beats) = value { events.append(ScoreEvent(start: beat, beats: beats, midi: [pitch], hand: .right, finger: nil)) }
                beat += value.beats
            }
        } while events == previous?.events
        // A new id for every rhythm: the staff caches its layout by id.
        return Score(id: UUID().uuidString, title: "Rhythm", composer: "", arranger: nil, source: "", key: "C",
                     timeSignature: [4, 4], tempo: tempo, events: events)
    }
}

/// Touch: the same keys played soft or loud, joined or short, with the pedal. Judged from the MIDI velocity, how long
/// keys are held and when the pedal moves, so only a MIDI keyboard can play it.
enum Touch {
    static let levels = ["Soft and loud", "Legato and staccato", "Crescendo", "Pedal", "Melody over accompaniment"]
    /// Legato, staccato and crescendo: C D E F G, in any octave.
    static let fiveNotes = [0, 2, 4, 5, 7]

    struct Played: Equatable {
        let note: Int
        let velocity: Int
        let on: Date
        var off: Date?
    }

    struct Question: Equatable {
        /// What to play, big: "p", "f", "Legato", "Staccato", "cresc.", "C to F", "Melody".
        let prompt: String
        let detail: String
        /// Soft and loud: loud. Legato and staccato: legato.
        var isLoud = false
        var isLegato = false
        /// Pedal: the two chords.
        var chords: [Chord] = []
    }

    static let calibration = Question(prompt: "Ready?", detail: "Play any key \(PathTuning.touchCalibrationNotes) times at your usual touch.")

    static func question(level: Int) -> Question {
        switch level {
        case 0:
            let isLoud = Bool.random()
            return Question(prompt: isLoud ? "f" : "p", detail: isLoud ? "Play any key loudly." : "Play any key softly.", isLoud: isLoud)
        case 1:
            let isLegato = Bool.random()
            return Question(prompt: isLegato ? "Legato" : "Staccato",
                            detail: isLegato ? "Play C D E F G, each key let go as the next goes down." : "Play C D E F G, each key short.",
                            isLegato: isLegato)
        case 2:
            return Question(prompt: "cresc.", detail: "Play C D E F G, each louder than the one before.")
        case 3:
            let key = Key(tonic: 0, mode: .major)
            let chords = [[1, 4], [4, 5], [5, 1], [1, 5]].randomElement()!.map(key.chord(degree:))
            return Question(prompt: chords.map(\.name).joined(separator: " to "),
                            detail: "Pedal down on \(chords[0].name). Play \(chords[1].name), then lift the pedal and press it again.", chords: chords)
        default:
            return Question(prompt: "Melody", detail: "Hold a chord in the left hand and play a louder note in the right.")
        }
    }

    static func median(_ velocities: [Int]) -> Double {
        let sorted = velocities.sorted()
        guard !sorted.isEmpty else { return 64 }
        return sorted.count % 2 == 1 ? Double(sorted[sorted.count / 2]) : Double(sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
    }

    static func isDynamic(_ velocity: Int, loud: Bool, median: Double) -> Bool {
        loud ? Double(velocity) >= median + PathTuning.touchVelocityMargin : Double(velocity) <= median - PathTuning.touchVelocityMargin
    }

    /// Each key let go after the next one went down, and not long after.
    static func isLegato(_ notes: [Played]) -> Bool {
        zip(notes, notes.dropFirst()).allSatisfy { note, next in
            guard let off = note.off else { return false }
            return off >= next.on && off.timeIntervalSince(next.on) <= PathTuning.touchLegatoOverlap
        }
    }

    static func isStaccato(_ notes: [Played]) -> Bool {
        notes.allSatisfy { note in note.off.map { $0.timeIntervalSince(note.on) < PathTuning.touchStaccatoMax } ?? false }
    }

    static func isCrescendo(_ notes: [Played]) -> Bool {
        zip(notes, notes.dropFirst()).allSatisfy { $1.velocity > $0.velocity }
    }

    /// The pedal went up and down again after the new chord, both within the window.
    static func isPedalChange(after chord: Date, pedal: [(down: Bool, time: Date)]) -> Bool {
        let window = pedal.filter { $0.time >= chord && $0.time.timeIntervalSince(chord) <= PathTuning.touchPedalWindow }
        guard let up = window.firstIndex(where: { !$0.down }) else { return false }
        return window[up...].contains { $0.down }
    }

    static func isBalanced(melody: Int, accompaniment: [Int]) -> Bool {
        guard !accompaniment.isEmpty else { return false }
        return Double(melody) - Double(accompaniment.reduce(0, +)) / Double(accompaniment.count) >= PathTuning.touchBalanceMargin
    }
}
