import Foundation

/// Touch: the same keys played soft or loud, joined or short, with the pedal. Judged from the MIDI velocity, how long
/// keys are held and when the pedal moves, so only a MIDI keyboard can play it.
enum Touch {
    static let levels = ["Soft and loud", "Legato and staccato", "Crescendo", "Pedal", "Melody over accompaniment",
                         "Phrases", "First pedal", "Half pedal", "One voice of a chord", "Shape a phrase"]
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
        var prompt: String
        let detail: String
        /// Soft and loud: loud. Legato and staccato: legato.
        var isLoud = false
        var isLegato = false
        /// Pedal: the two chords. First pedal, half pedal and one voice of a chord: the chord.
        var chords: [Chord] = []
        /// The notes to play one after another, as pitch classes.
        var notes = Touch.fiveNotes
        /// Phrases: how many notes the first phrase has. The hand lifts after it.
        var firstPhrase = 0
        /// One voice of a chord: which note, counted from the lowest.
        var voice = 0

        /// "C D E F G", with a comma where the hand lifts.
        var noteNames: String {
            notes.indices.map { Note.name(pitchClass: notes[$0]) + (firstPhrase == $0 + 1 ? "," : "") }.joined(separator: " ")
        }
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
        case 5:
            let (notes, first) = [([0, 2, 4, 0, 4, 5, 7], 4), ([7, 5, 4, 5, 4, 2], 3), ([4, 2, 0, 4, 2, 0], 3), ([0, 4, 7, 5, 4, 2, 0], 3)].randomElement()!
            var question = Question(prompt: "", detail: "Two phrases. Join the notes, let the last one of each be softer, and lift the hand at the comma.",
                                    notes: notes, firstPhrase: first)
            question.prompt = question.noteNames
            return question
        case 6:
            let chord = majorChord
            return Question(prompt: chord.name, detail: "Play the chord, press the pedal, then let go of the keys. The sound stays.", chords: [chord])
        case 7:
            let chord = majorChord
            return Question(prompt: chord.name, detail: "Play the chord with the pedal down and hold it. Let the pedal up half way, then press it down again.", chords: [chord])
        case 8:
            let chord = Chord(root: [0, 5, 7, 9, 2].randomElement()!, quality: Bool.random() ? .major : .minor), voice = Int.random(in: 0...2)
            return Question(prompt: chord.name, detail: "Play all three notes together, with the \(voiceNames[voice]) note the loudest.", chords: [chord], voice: voice)
        case 9:
            let notes = [[0, 2, 4, 7, 4, 2, 0], [4, 5, 7, 9, 7, 5, 4], [0, 4, 7, 4, 0], [7, 9, 0, 9, 7]].randomElement()!
            var question = Question(prompt: "", detail: "Grow to the highest note, then relax.", notes: notes)
            question.prompt = question.noteNames
            return question
        default:
            return Question(prompt: "Melody", detail: "Hold a chord in the left hand and play a louder note in the right.")
        }
    }

    /// How loud the notes of an answer were, to see what the ear should hear.
    struct Picture: Equatable {
        struct Bar: Equatable {
            let name: String
            let velocity: Int
        }

        let bars: [Bar]
        /// The note that should be the loudest, where one should.
        var sings: Int?
        /// The velocity it has to reach over the others.
        var line: Int?

        init(_ notes: [Played], sings: Int? = nil, margin: Int? = nil) {
            bars = notes.map { Bar(name: Note.name(pitchClass: $0.note), velocity: $0.velocity) }
            self.sings = sings
            if let margin, let sings { line = notes.indices.filter { $0 != sings }.map { notes[$0].velocity }.max().map { $0 + margin } }
        }
    }

    static let voiceNames = ["lowest", "middle", "highest"]

    private static var majorChord: Chord { Chord(root: [0, 5, 7].randomElement()!, quality: .major) }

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

    // MARK: Phrases

    /// What can go wrong in two phrases, in the order a teacher would mention it.
    enum PhraseSlip: String {
        case join, breath, ending

        var advice: String {
            switch self {
            case .join: "Join the notes inside each phrase"
            case .breath: "Lift the hand between the phrases"
            case .ending: "Let the last note of each phrase be softer"
            }
        }

        var reportName: String {
            switch self {
            case .join: "the joined notes"
            case .breath: "the breaths"
            case .ending: "the soft endings"
            }
        }
    }

    /// nil when both phrases are joined, end softer, and the hand lifts between them.
    static func phraseSlip(_ notes: [Played], firstPhrase: Int) -> PhraseSlip? {
        let phrases = [Array(notes.prefix(firstPhrase)), Array(notes.dropFirst(firstPhrase))]
        guard phrases.allSatisfy(isLegato) else { return .join }
        guard let off = phrases[0].last?.off, let next = phrases[1].first, off < next.on else { return .breath }
        let endsSofter = { (phrase: [Played]) in phrase.count > 1 && phrase[phrase.count - 1].velocity <= phrase[phrase.count - 2].velocity - PathTuning.touchPhraseEnding }
        return phrases.allSatisfy(endsSofter) ? nil : .ending
    }

    /// Grows to the highest note and relaxes after it. A note may fall back a little on the way, as fingers do.
    static func isShaped(_ notes: [Played]) -> Bool {
        guard let first = notes.first, let last = notes.last, let top = notes.indices.max(by: { notes[$0].note < notes[$1].note }),
              top > 0, top < notes.count - 1 else { return false }
        let slack = PathTuning.touchShapeSlack, peak = notes[top].velocity
        let grows = zip(notes[...top], notes[1...top]).allSatisfy { $1.velocity >= $0.velocity - slack }
        let relaxes = zip(notes[top...], notes[(top + 1)...]).allSatisfy { $1.velocity <= $0.velocity + slack }
        return grows && relaxes && peak >= first.velocity + PathTuning.touchShapeRise && peak >= last.velocity + PathTuning.touchShapeRise
    }

    /// `voice` counts from the lowest note.
    static func bringsOut(voice: Int, of notes: [Played]) -> Bool {
        let velocities = notes.sorted { $0.note < $1.note }.map(\.velocity)
        guard velocities.indices.contains(voice), velocities.count > 1 else { return false }
        return velocities.indices.allSatisfy { $0 == voice || velocities[$0] <= velocities[voice] - PathTuning.touchVoiceMargin }
    }

    // MARK: Half pedal

    /// Follows the pedal from down to half way and back. Positions go from 0 (up) to 127 (down).
    struct HalfPedal: Equatable {
        enum Result { case pending, half, tooFar }

        /// Some pianos send only up and down. Then this level cannot be played on them.
        private(set) var sendsPositions = false
        /// The highest the pedal came up since it was down. nil until it is down.
        private var lowest: Int?

        mutating func move(to position: Int) -> Result {
            if (1...126).contains(position) { sendsPositions = true }
            guard let lowest else {
                if position >= PathTuning.pedalDown { self.lowest = position }
                return .pending
            }
            self.lowest = min(lowest, position)
            guard position >= PathTuning.pedalDown, lowest <= PathTuning.halfPedal.upperBound else { return .pending }
            self.lowest = position
            return lowest >= PathTuning.halfPedal.lowerBound ? .half : .tooFar
        }
    }
}
