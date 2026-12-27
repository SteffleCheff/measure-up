import Foundation

enum PracticeGame: String, Codable, CaseIterable, Identifiable, Hashable {
    case chordSprint, chordFamilies, earTraining, noteReading, progression, rhythmTap, touch
    case sightReading, keyFinder, pulse, playByEar, leadSheet, twoHandRhythm, transpose, improvise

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
        case .sightReading: "Sight Reading"
        case .keyFinder: "Key Finder"
        case .pulse: "Steady Beat"
        case .playByEar: "Play by Ear"
        case .leadSheet: "Lead Sheet"
        case .twoHandRhythm: "Two-Hand Rhythm"
        case .transpose: "Transpose"
        case .improvise: "Improvise"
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
        case .sightReading: "A new piece each time. Look at it first, then play it once without stopping."
        case .keyFinder: "See a letter, find its key anywhere on the piano."
        case .pulse: "Play one key with the click. Then the click goes silent, and you go on."
        case .playByEar: "A famous tune starts. Find the next notes by ear."
        case .leadSheet: "Play the tune with the right hand and the chords from their names with the left."
        case .twoHandRhythm: "Two rhythms at once: first each hand alone, then both together."
        case .transpose: "See a tune in C and play it in another key."
        case .improvise: "The app plays a short idea over a band. You answer with your own."
        }
    }

    /// What the games train, in the order of the Games screen.
    enum Group: String, CaseIterable, Identifiable {
        case read = "Read", hear = "Hear", time = "Keep time", chords = "Chords", music = "Make music"

        var id: String { rawValue }
        var games: [PracticeGame] {
            switch self {
            case .read: [.noteReading, .sightReading, .keyFinder]
            case .hear: [.earTraining, .playByEar]
            case .time: [.rhythmTap, .pulse, .twoHandRhythm]
            case .chords: [.chordSprint, .chordFamilies, .progression, .leadSheet]
            case .music: [.touch, .transpose, .improvise]
            }
        }
    }

    /// The game in a few words, for its tile.
    var tagline: String {
        switch self {
        case .chordSprint: "Name to keys"
        case .chordFamilies: "I IV V in any key"
        case .earTraining: "Intervals and chords"
        case .noteReading: "Find the note"
        case .progression: "Change on the beat"
        case .rhythmTap: "Read and tap"
        case .touch: "Soft, loud, pedal"
        case .sightReading: "A new piece each time"
        case .keyFinder: "Letters to keys"
        case .pulse: "When the click stops"
        case .playByEar: "Famous tunes"
        case .leadSheet: "Tune and chord names"
        case .twoHandRhythm: "3 against 2"
        case .transpose: "Same tune, new key"
        case .improvise: "Answer the band"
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
        case .sightReading: "Reading new music is a skill of its own. It grows when you keep going, whatever happens."
        case .keyFinder: "The black keys come in twos and threes. They show you where every other key is."
        case .pulse: "Music needs a beat inside you, not only one that you follow."
        case .playByEar: "When your fingers find what your ear hears, you can play any tune you know."
        case .leadSheet: "Most popular songs are written like this. You choose how to play the chords."
        case .twoHandRhythm: "Hands that can do different things at the same time are what makes the piano sound full."
        case .transpose: "Think of a tune in numbers and you can play it in any key, high or low."
        case .improvise: "There are no wrong ideas here. The game only checks that your notes fit and are in time."
        }
    }

    var levelTitle: String {
        switch self {
        case .progression: "Progression"
        case .improvise: "Style"
        case .earTraining: "Mode"
        case .noteReading: "Clef"
        default: "Difficulty"
        }
    }

    var levels: [String] {
        switch self {
        case .chordSprint: ["Major", "Minor", "7ths", "Mixed", "C, F and G", "Dim and aug", "Ninths"]
        case .chordFamilies: ChordFamilies.levels.map(\.name)
        case .earTraining: EarTraining.modes
        case .noteReading: ["Treble", "Bass", "Both", "Ledger lines", "Accidentals", "Intervals", "Landmarks"]
        case .progression: Progression.all.map(\.name)
        case .rhythmTap: RhythmTap.levels
        case .touch: Touch.levels
        case .sightReading: SightReading.levels
        case .keyFinder: ["White keys"]
        case .pulse: ["Silent bars"]
        case .playByEar: ["Famous tunes"]
        case .leadSheet: LeadSheet.levels
        case .twoHandRhythm: TwoHandRhythm.levels
        case .transpose: ["Into easy keys"]
        case .improvise: Improvisation.levels
        }
    }

    /// The levels from easy to hard, as the learner picks them. Levels are saved by number, so a new one always gets the
    /// next number, wherever it belongs.
    var levelOrder: [Int] {
        switch self {
        case .chordSprint: [4, 0, 1, 2, 3, 5, 6]
        case .chordFamilies: [0, 3, 1, 2, 4]
        case .noteReading: [6, 0, 1, 2, 5, 4, 3]
        case .earTraining: [6, 1, 4, 3, 5, 7, 8, 9, 2, 0, 10, 11, 12, 13, 14, 15, 16]
        case .rhythmTap: [0, 4, 1, 2, 5, 6, 7, 8, 9, 10, 3, 11]
        case .touch: [0, 1, 5, 2, 4, 6, 3, 9, 8, 7]
        default: Array(levels.indices)
        }
    }

    /// The key of a level for the picked major key. The last chord families are in minor: they take the minor key with the
    /// same signs, so the learner stays in a key they know.
    func key(major tonic: Int, level: Int) -> Key {
        self == .chordFamilies && ChordFamilies.levels[level].mode == .minor ? Key(tonic: tonic + 9, mode: .minor) : Key(tonic: tonic, mode: .major)
    }

    /// Where a round starts without a picked key: C major or A minor, the keys without signs.
    func defaultKey(level: Int) -> Key { key(major: 0, level: level) }

    /// The notes are written, so the learner reads them and needs room for the music.
    var hasSheetMusic: Bool { self == .sightReading || self == .leadSheet }

    var usesKey: Bool { self == .chordFamilies || self == .progression }

    /// Timed games end after this many seconds; the others after `questionCount` questions.
    var roundSeconds: Int? {
        switch self {
        case .chordSprint, .noteReading: 60
        default: nil
        }
    }

    static let questionCount = 10

    /// How many questions a round has where no time limits it. A question of a game in time is a whole piece.
    func questions(level: Int) -> Int {
        switch self {
        case .sightReading: SightReading.pieces(level: level)
        case .pulse: Pulse.runs.count
        case .playByEar: 4
        case .leadSheet: LeadSheet.songs(level: level) * 2
        case .twoHandRhythm: TwoHandRhythm.runCount(level: level)
        case .improvise: 1
        default: Self.questionCount
        }
    }

    /// How long a round is, in words.
    func roundLength(level: Int) -> String {
        if let roundSeconds { return "\(roundSeconds) seconds" }
        let count = questions(level: level)
        return switch self {
        case .progression: "\(Progression.all[level].bars) bars"
        case .improvise: "\(Improvisation.make(level: level).chords.count) bars"
        case .sightReading: count == 1 ? "1 piece" : "\(count) pieces"
        case .pulse, .twoHandRhythm: "\(count) rounds"
        case .playByEar: "\(count) tunes"
        case .leadSheet: count == 2 ? "1 song" : "\(count / 2) songs"
        default: "\(count) questions"
        }
    }

    /// The report counts notes on time instead of first answers.
    var countsTiming: Bool { [.rhythmTap, .pulse, .twoHandRhythm].contains(self) }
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
        if target.quality.isNinth { return ninth(played: source == .midi ? pressed : tappedNotes, target: target) }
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

    /// A ninth is played in two hands: the root lowest, and the fifth may stay out. It is wrong as soon as a note does not
    /// belong, because its notes come one hand after the other.
    private mutating func ninth(played: Set<Int>, target: Chord) -> Result {
        let isComplete = target.matches(played)
        guard isComplete || !Set(played.map(Note.pitchClass)).isSubset(of: target.pitchClasses) else { return .pending }
        tappedNotes = []
        return isComplete && played.min().map(Note.pitchClass) == target.root ? .correct : .wrong
    }

    mutating func reset() { tappedNotes = [] }
}

enum ChordSprint {
    static func qualities(level: Int) -> [ChordQuality] {
        switch level {
        case 0: [.major]
        case 1: [.minor]
        case 2: [.dominant7, .major7, .minor7]
        case 4: [.major]
        case 5: [.diminished, .augmented]
        case 6: [.dominant9, .major9, .minor9]
        default: [.major, .minor, .dominant7, .major7, .minor7]
        }
    }

    static func question(level: Int, previous: Chord? = nil) -> Chord {
        var chord: Chord
        repeat {
            let root = level == 4 ? [0, 5, 7].randomElement()! : Int.random(in: 0..<12)
            let quality = qualities(level: level).randomElement()!
            let isMinor = [.minor, .minor7, .minor9, .diminished].contains(quality)
            chord = Chord(root: root, quality: quality, flats: (isMinor ? [3, 10] : [1, 3, 8, 10]).contains(root))
        } while chord == previous
        return chord
    }
}

enum ChordFamilies {
    /// The chords of a key that a level asks for, by their numbers.
    struct Level {
        let degrees: [Int]
        var mode = Key.Mode.major
        /// Chords that differ from the scale: the V7, and the major V of a minor key.
        var qualities: [Int: ChordQuality] = [:]

        func chord(degree: Int, in key: Key) -> Chord {
            let chord = key.chord(degree: degree)
            return qualities[degree].map { Chord(root: chord.root, quality: $0, flats: chord.flats) } ?? chord
        }

        func numeral(degree: Int, in key: Key) -> String { Key.numeral(degree: degree, quality: chord(degree: degree, in: key).quality) }

        /// "I IV V"
        var name: String {
            let key = Key(tonic: 0, mode: mode)
            return degrees.map { numeral(degree: $0, in: key) }.joined(separator: " ")
        }
    }

    static let levels = [Level(degrees: [1, 4, 5]), Level(degrees: [1, 4, 5, 6]), Level(degrees: [1, 2, 3, 4, 5, 6]),
                         Level(degrees: [1, 4, 5], qualities: [5: .dominant7]), Level(degrees: [1, 4, 5], mode: .minor, qualities: [5: .major])]

    static func question(level: Int, previous: Int? = nil) -> Int {
        levels[level].degrees.filter { $0 != previous }.randomElement()!
    }
}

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
        case 6: landmarks.map(\.midi)
        default: notes(for: .bass) + notes(for: .treble)
        }
        return notes.min()!...notes.max()!
    }

    /// Five notes to know by heart. Every other note is read from the nearest one. Middle C is on both staves.
    static let landmarks = [60, 67, 72].map { StaffQuestion(clef: .treble, midi: $0) } + [60, 53, 48].map { StaffQuestion(clef: .bass, midi: $0) }

    /// How to remember a landmark: what is special about its place on the staff.
    static func landmarkHint(for note: Int) -> String {
        switch note {
        case 48: "Low C: the second space of the bass staff"
        case 53: "F: between the two dots of the bass clef"
        case 60: "Middle C: one short line between the staves"
        case 67: "G: the treble clef curls around its line"
        default: "High C: the third space of the treble staff"
        }
    }

    /// Modes: treble, bass, both clefs, ledger lines (up to three, above and below), accidentals, intervals
    /// (a third to an octave, both notes played) and landmarks.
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
            case 6:
                question = landmarks.randomElement()!
            default:
                question = StaffQuestion(clef: clef, midi: notes(for: clef).randomElement()!)
            }
        } while question == previous
        return question
    }
}

struct Progression {
    /// One bar: a chord by its distance from the home note.
    struct Step: Equatable {
        let semitones: Int
        let quality: ChordQuality
        let numeral: String
        /// The chord belongs to a new key, this far above the first one.
        var newKey: Int? = nil
    }

    let name: String
    let steps: [Step]
    /// 20 bars at 80 bpm is a one-minute round.
    var bars = 20

    static let common = [[1, 5, 6, 4], [6, 4, 1, 5], [2, 5, 1, 1], [1, 6, 4, 5]].map { Progression(degrees: $0) }
    /// Goes to the key a fifth up and back. Bar 5 belongs to both keys, which makes the way there smooth.
    static let toANewKey = Progression(name: "To a new key", steps: [
        Step(semitones: 0, quality: .major, numeral: "I"), Step(semitones: 5, quality: .major, numeral: "IV"),
        Step(semitones: 7, quality: .dominant7, numeral: "V7"), Step(semitones: 0, quality: .major, numeral: "I"),
        Step(semitones: 9, quality: .minor, numeral: "ii", newKey: 7), Step(semitones: 2, quality: .dominant7, numeral: "V7", newKey: 7),
        Step(semitones: 7, quality: .major, numeral: "I", newKey: 7), Step(semitones: 7, quality: .dominant7, numeral: "V7"),
    ], bars: 24)
    /// Two sevenths that pull to the chord after them, and the sad IV of the minor key.
    static let borrowed = Progression(name: "Borrowed chords", steps: [
        Step(semitones: 0, quality: .major, numeral: "I"), Step(semitones: 4, quality: .dominant7, numeral: "V7 of vi"),
        Step(semitones: 9, quality: .minor, numeral: "vi"), Step(semitones: 0, quality: .dominant7, numeral: "V7 of IV"),
        Step(semitones: 5, quality: .major, numeral: "IV"), Step(semitones: 5, quality: .minor, numeral: "iv, borrowed from minor"),
        Step(semitones: 0, quality: .major, numeral: "I"), Step(semitones: 7, quality: .dominant7, numeral: "V7"),
    ], bars: 24)
    static let all = common + [toANewKey, borrowed]

    static let bpm = 80.0
    static let beatsPerBar = 4

    init(name: String, steps: [Step], bars: Int) {
        self.name = name
        self.steps = steps
        self.bars = bars
    }

    /// Chords of the major scale, by number.
    init(degrees: [Int]) {
        let key = Key(tonic: 0, mode: .major), numerals = key.numerals
        steps = degrees.map { Step(semitones: key.scale[$0 - 1], quality: key.chord(degree: $0).quality, numeral: numerals[$0 - 1]) }
        var seen: [Int] = []
        for degree in degrees where seen.last != degree { seen.append(degree) }
        name = seen.map { numerals[$0 - 1] }.joined(separator: "–")
    }

    func chords(in key: Key) -> [Chord] {
        steps.map { Chord(root: key.tonic + $0.semitones, quality: $0.quality, flats: home(of: $0, in: key).usesFlats) }
    }

    func chord(atBar bar: Int, in key: Key) -> Chord { chords(in: key)[bar % steps.count] }

    /// "V7", or "V7 in G" once the music has moved to a new key.
    func numeral(atBar bar: Int, in key: Key) -> String {
        let step = steps[bar % steps.count]
        return step.newKey == nil ? step.numeral : "\(step.numeral) in \(home(of: step, in: key).name)"
    }

    private func home(of step: Step, in key: Key) -> Key { step.newKey.map { Key(tonic: key.tonic + $0, mode: key.mode) } ?? key }
}
