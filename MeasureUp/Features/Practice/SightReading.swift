import Foundation

/// Writes short new pieces, so the learner reads and never plays by heart. They follow the rules simple tunes follow: phrases
/// of four bars that ask and answer, a rhythm that comes back, chord notes on the strong beats and steps between them,
/// and an end at home.
enum SightReading {
    static let levels = ["Five fingers", "The hand moves", "Two hands", "Longer, more keys", "A whole page"]

    /// How many pieces a round has, and how long the learner may look at each.
    static func pieces(level: Int) -> Int { [4, 3, 3, 2, 1][level] }
    static func lookSeconds(level: Int) -> Int { [15, 20, 30, 45, 60][level] }

    static func run(level: Int) -> TimedRun {
        var random = SystemRandomNumberGenerator()
        let score = piece(level: level, using: &random)
        return TimedRun(score: score, hands: hands(of: score), keys: .asWritten, forgivingBars: Set(1...score.barCount), staysUntilPassed: false,
                        lookSeconds: lookSeconds(level: level))
    }

    private static func hands(of score: Score) -> Hands {
        let hands = Set(score.events.map(\.hand))
        return hands.count == 2 ? .both : hands == [.left] ? .left : .right
    }

    // MARK: Writing a piece

    private struct Plan {
        let key: String
        var timeSignature = [4, 4]
        var bars = 4
        var tempo = 60
        /// Lengths that fill one bar.
        let rhythms: [[Double]]
        /// The widest step between two notes, in scale steps.
        let leap: Int
        /// The lowest and highest note of the tune, in scale steps from the tonic, for each phrase of four bars.
        let ranges: [ClosedRange<Int>]
        var hand = ScoreEvent.Hand.right
        var accompaniments: [Accompaniment] = []
    }

    private enum Accompaniment { case held, rootAndFifth, chords, broken, waltz, alberti }

    private static let quarters: [[Double]] = [[1, 1, 1, 1], [2, 1, 1], [1, 1, 2], [2, 2]]
    private static let withEighths: [[Double]] = quarters + [[0.5, 0.5, 1, 1, 1], [1, 1, 0.5, 0.5, 1], [1, 0.5, 0.5, 2], [1.5, 0.5, 1, 1]]
    private static let inThree: [[Double]] = [[1, 1, 1], [2, 1], [1, 0.5, 0.5, 1], [1.5, 0.5, 1]]
    private static let quick: [[Double]] = [[0.5, 0.5, 0.5, 0.5, 1, 1], [1.5, 0.5, 0.5, 0.5, 1], [1, 0.5, 0.5, 0.5, 0.5, 1], [2, 0.5, 0.5, 1]]

    private static func plan(level: Int, using random: inout some RandomNumberGenerator) -> Plan {
        switch level {
        case 0:
            return Plan(key: ["C", "G"].randomElement(using: &random)!, rhythms: quarters, leap: 2, ranges: [0...4],
                        hand: Bool.random(using: &random) ? .right : .left)
        case 1:
            // The second phrase lies higher or lower. The long note at the end of the first gives time to move.
            let second = [3...7, 4...8, -3...1].randomElement(using: &random)!
            return Plan(key: ["C", "F", "G"].randomElement(using: &random)!, bars: 8, tempo: 63, rhythms: withEighths, leap: 2, ranges: [0...4, second])
        case 2:
            let isInThree = Int.random(in: 0..<3, using: &random) == 0
            return Plan(key: ["C", "G", "F", "D", "Am", "Dm"].randomElement(using: &random)!, timeSignature: isInThree ? [3, 4] : [4, 4],
                        bars: Bool.random(using: &random) ? 4 : 8, tempo: 63, rhythms: isInThree ? inThree : withEighths, leap: 3,
                        ranges: [0...5, 0...7], accompaniments: [.held, .rootAndFifth])
        case 3:
            let isInThree = Bool.random(using: &random)
            return Plan(key: ["G", "F", "D", "Bb", "A", "Eb", "Em", "Gm", "Cm"].randomElement(using: &random)!, timeSignature: isInThree ? [3, 4] : [4, 4],
                        bars: Bool.random(using: &random) ? 8 : 16, tempo: 72, rhythms: isInThree ? inThree : withEighths + quick, leap: 4,
                        ranges: [0...7, -1...8], accompaniments: isInThree ? [.waltz, .held] : [.chords, .broken, .rootAndFifth])
        default:
            let isInThree = Int.random(in: 0..<3, using: &random) == 0
            return Plan(key: ["D", "Bb", "A", "Eb", "E", "Ab", "Bm", "Cm", "Fm", "F#m"].randomElement(using: &random)!, timeSignature: isInThree ? [3, 4] : [4, 4],
                        bars: 32, tempo: 76, rhythms: isInThree ? inThree : withEighths + quick, leap: 5,
                        ranges: [0...7, -1...9], accompaniments: isInThree ? [.waltz, .held, .broken] : [.alberti, .broken, .chords])
        }
    }

    /// The chords of a phrase that asks (ends on V) and of one that answers (ends at home).
    private static let asking = [[1, 4, 1, 5], [1, 6, 4, 5], [1, 4, 2, 5], [6, 4, 1, 5]]
    private static let answering = [[1, 4, 5, 1], [6, 4, 5, 1], [4, 1, 5, 1], [1, 2, 5, 1]]

    /// A part that comes back may start far from the note before it. Then another piece is written.
    static func piece(level: Int, using random: inout some RandomNumberGenerator) -> Score {
        while true {
            let score = write(level: level, using: &random), hand: ScoreEvent.Hand = score.events.contains { $0.hand == .right } ? .right : .left
            let tune = score.events.filter { $0.hand == hand }.map { $0.midi[0] }
            if zip(tune, tune.dropFirst()).allSatisfy({ abs($0 - $1) <= 12 }) { return score }
        }
    }

    private static func write(level: Int, using random: inout some RandomNumberGenerator) -> Score {
        let plan = plan(level: level, using: &random), key = Key(name: plan.key)!
        // Four bars answer. Eight ask and answer. Longer pieces go A A B A, in phrases of four or eight bars.
        let phraseCount = plan.bars / 4
        var phrases: [Phrase] = []
        for index in 0..<phraseCount {
            let part = phraseCount < 4 ? index : index * 4 / phraseCount, isAnswer = phraseCount == 1 || !index.isMultiple(of: 2)
            // In A A B A the third part is new, the others come back as they were.
            if phraseCount == 8, part == 1 || part == 3 { phrases.append(phrases[index % 2]); continue }
            if phraseCount == 4, index == 3 { phrases.append(phrases[1]); continue }
            var range = phraseCount == 2 ? plan.ranges[index % plan.ranges.count] : plan.ranges[part == 2 || index == 2 ? plan.ranges.count - 1 : 0]
            // Over a left hand, a tune in A flat or higher starts below its tonic's octave: it moves up, so the hands do not meet.
            if key.tonic > 7, !plan.accompaniments.isEmpty { range = range.lowerBound + 3...range.upperBound + 3 }
            phrases.append(phrase(plan, key: key, chords: (isAnswer ? answering : asking).randomElement(using: &random)!, range: range, isAnswer: isAnswer,
                                  from: phrases.last?.steps.last, using: &random))
        }

        let beatsPerBar = Score.beats(in: plan.timeSignature)
        // The accompaniment holds for a part, so the left hand can settle.
        let patterns = phrases.indices.map { _ in plan.accompaniments.randomElement(using: &random) }
        var events: [ScoreEvent] = []
        for (index, phrase) in phrases.enumerated() {
            let start = Double(index) * 4 * beatsPerBar
            let isNewPlace = index == 0 || (level == 1 && index == 1)
            events += tune(phrase, plan: plan, key: key, from: start, showsFinger: isNewPlace && level < 2)
            guard let pattern = patterns[index / 2 * 2] else { continue }
            for (bar, degree) in phrase.chords.enumerated() {
                let isLast = index == phrases.count - 1 && bar == 3
                events += accompaniment(isLast ? .held : pattern, chord: chord(degree, in: key), at: start + Double(bar) * beatsPerBar, beatsPerBar: beatsPerBar)
            }
        }
        return Score(id: UUID().uuidString, title: "New piece", composer: "MeasureUp", arranger: nil, source: "Written by MeasureUp", key: plan.key,
                     timeSignature: plan.timeSignature, tempo: plan.tempo, events: events.sorted { $0.start < $1.start })
    }

    private struct Phrase {
        let chords: [Int]
        let range: ClosedRange<Int>
        /// The lengths of all notes, bar by bar.
        let rhythm: [[Double]]
        /// Scale steps from the tonic, one for each note.
        var steps: [Int] = []
        /// The chord under each note.
        var degrees: [Int] = []
    }

    private static func phrase(_ plan: Plan, key: Key, chords: [Int], range: ClosedRange<Int>, isAnswer: Bool, from previous: Int?,
                               using random: inout some RandomNumberGenerator) -> Phrase {
        let beatsPerBar = Score.beats(in: plan.timeSignature)
        // The first bar's rhythm comes back in the third, and the phrase ends on a long note.
        let motif = plan.rhythms.randomElement(using: &random)!, other = plan.rhythms.randomElement(using: &random)!
        let rhythm = [motif, other, motif, isAnswer || beatsPerBar == 3 ? [beatsPerBar] : [2, 2]]
        var phrase = Phrase(chords: chords, range: range, rhythm: rhythm)
        // The end is home: the tonic inside the range that lies nearest to its middle.
        let homes = range.filter { $0.isMultiple(of: 7) }
        let home = homes.first ?? range.lowerBound
        let noteCount = rhythm.joined().count
        var last = previous.map { min(max($0, range.lowerBound), range.upperBound) }
        for (bar, lengths) in rhythm.enumerated() {
            let tones = range.filter { isTone($0, of: chords[bar]) }
            var beat = 0.0
            for length in lengths {
                let index = phrase.steps.count, isStrong = beat == 0 || (beatsPerBar == 4 && beat == 2)
                let step: Int
                if isAnswer && index == noteCount - 1 {
                    step = home
                } else if isAnswer && index == noteCount - 2 {
                    // The note before the end leads into it by step.
                    step = [home + 1, home - 1].first(where: range.contains) ?? home
                } else if let from = last {
                    let near = isStrong ? tones.filter { abs($0 - from) <= plan.leap && $0 != from } : [from - 1, from + 1].filter(range.contains)
                    step = near.randomElement(using: &random) ?? tones.min { abs($0 - from) < abs($1 - from) } ?? from
                } else {
                    step = tones.randomElement(using: &random) ?? home
                }
                phrase.steps.append(step)
                phrase.degrees.append(chords[bar])
                last = step
                beat += length
            }
        }
        return phrase
    }

    /// Whether a scale step is a note of the triad on `degree`.
    private static func isTone(_ step: Int, of degree: Int) -> Bool { [0, 2, 4].contains((step - (degree - 1) + 14) % 7) }

    /// V is major also in a minor key, because its raised third pulls home.
    private static func chord(_ degree: Int, in key: Key) -> Chord {
        let chord = key.chord(degree: degree)
        return key.mode == .minor && degree == 5 ? Chord(root: chord.root, quality: .major, flats: chord.flats) : chord
    }

    private static func tune(_ phrase: Phrase, plan: Plan, key: Key, from start: Double, showsFinger: Bool) -> [ScoreEvent] {
        // From C to B above middle C, or from the C below for a left hand. High tonics start lower, so the tune stays near the staff.
        let tonic = (plan.hand == .left ? 48 : 60) + key.tonic - (key.tonic > 7 || (plan.hand == .left && key.tonic > 5) ? 12 : 0)
        let scale = key.mode == .major ? [0, 2, 4, 5, 7, 9, 11] : [0, 2, 3, 5, 7, 8, 10]
        var beat = start
        return zip(phrase.steps, phrase.rhythm.joined()).enumerated().map { index, note in
            let (step, beats) = note
            let octave = Int((Double(step) / 7).rounded(.down)), place = step - 7 * octave
            let isLeadingTone = key.mode == .minor && place == 6 && phrase.degrees[index] == 5
            defer { beat += beats }
            let place5 = step - phrase.range.lowerBound + 1
            return ScoreEvent(start: beat, beats: beats, midi: [tonic + 12 * octave + scale[place] + (isLeadingTone ? 1 : 0)], hand: plan.hand,
                              finger: showsFinger && index == 0 && (1...5).contains(place5) ? (plan.hand == .right ? place5 : 6 - place5) : nil)
        }
    }

    private static func accompaniment(_ pattern: Accompaniment, chord: Chord, at start: Double, beatsPerBar: Double) -> [ScoreEvent] {
        // The root from F2 to E3, and the chord close above it, below middle C.
        let root = 41 + Note.pitchClass(chord.root - 41), third = root + chord.quality.intervals[1], fifth = root + chord.quality.intervals[2]
        let events = { (notes: [[Int]], beats: Double) in
            notes.enumerated().map { ScoreEvent(start: start + Double($0) * beats, beats: beats, midi: $1, hand: .left, finger: nil) }
        }
        switch pattern {
        case .held: return events([[root]], beatsPerBar)
        case .rootAndFifth: return beatsPerBar == 4 ? events([[root], [fifth]], 2) : events([[root]], 3)
        case .chords: return events(Array(repeating: [root, third, fifth], count: 2), beatsPerBar / 2)
        case .broken: return events(beatsPerBar == 4 ? [[root], [third], [fifth], [third]] : [[root], [third], [fifth]], 1)
        case .waltz: return events([[root], [third, fifth], [third, fifth]], 1)
        case .alberti: return events((0..<Int(beatsPerBar)).flatMap { _ in [[root], [fifth], [third], [fifth]] }.prefix(Int(beatsPerBar * 2)).map { $0 }, 0.5)
        }
    }

    // MARK: Look first

    struct Look: Hashable {
        let title: String
        let text: String
    }

    /// What a good reader looks at before playing: the key, the time, the first notes and the hardest bar.
    static func lookAt(_ score: Score) -> [Look] {
        let key = score.keySignature(ofBar: 1)
        let signs = zip(["C", "D", "E", "F", "G", "A", "B"], ScoreNotation.signature(of: key)).filter { $0.1 != 0 }.map(\.0)
        let sign = ScoreNotation.signatureCount(of: key) > 0 ? "sharp" : "flat"
        var keyText = "\(Note.name(pitchClass: key.tonic, flats: key.usesFlats)) \(key.mode == .major ? "major" : "minor"). "
            + (signs.isEmpty ? "No sharps or flats." : signs.count == 1 ? "Every \(signs[0]) is \(sign)." : "\(signs.joined(separator: ", ")) are \(sign).")
        if key.mode == .minor { keyText += " Look out for \(Note.name(pitchClass: key.tonic + 11, flats: false))." }

        let first = { (hand: ScoreEvent.Hand) in score.events.first { $0.hand == hand }.map { event in
            event.midi.sorted().map { spelled($0, in: key) }.joined(separator: " ")
        } }
        let start = switch (first(.right), first(.left)) {
        case (let right?, let left?): right == left ? "Both hands on \(right)." : "Right hand on \(right), left hand on \(left)."
        case (let right?, nil): "Right hand on \(right)."
        case (nil, let left?): "Left hand on \(left)."
        case (nil, nil): ""
        }
        return [Look(title: "Key", text: keyText), Look(title: "Beat", text: "Count to \(score.timeSignature[0])."), Look(title: "Start", text: start),
                movingBar(in: score).map { Look(title: "Moves", text: "The hand moves in bar \($0).") }
                    ?? Look(title: "Hardest", text: "Bar \(hardestBar(in: score)). Look at it twice.")]
    }

    private static func spelled(_ note: Int, in key: Key) -> String {
        let spelling = ScoreNotation.spelling(of: note, in: key)
        return ["C", "D", "E", "F", "G", "A", "B"][spelling.diatonic % 7] + (spelling.alteration > 0 ? "#" : spelling.alteration < 0 ? "b" : "")
    }

    /// The bar of the second finger number: where the hand takes a new place.
    private static func movingBar(in score: Score) -> Int? {
        score.events.filter { $0.finger != nil }.dropFirst().first.map { score.bar(atBeat: $0.start) }
    }

    /// The most notes, leaps and signs.
    static func hardestBar(in score: Score) -> Int {
        let key = score.keySignature(ofBar: 1)
        func cost(_ bar: Int) -> Int {
            [ScoreEvent.Hand.right, .left].map { hand -> Int in
                let notes = score.events.filter { $0.hand == hand && score.bar(atBeat: $0.start) == bar }
                let leaps = zip(notes, notes.dropFirst()).filter { abs($0.midi[0] - $1.midi[0]) > 4 }.count
                return notes.count + 2 * leaps + 2 * notes.flatMap(\.midi).filter { !key.scale.contains(Note.pitchClass($0)) }.count
            }.reduce(0, +)
        }
        return (1...score.barCount).max { (cost($0), -$0) < (cost($1), -$1) } ?? 1
    }
}
