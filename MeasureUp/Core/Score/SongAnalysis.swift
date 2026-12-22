import Foundation

/// What a song asks of the player, computed from its score: the features that link it to skills, and one rough difficulty
/// to sort songs by. Works the same for built-in and imported songs, so no song is tagged by hand.
nonisolated struct SongAnalysis: Equatable, Sendable {
    enum Meter: Equatable, Sendable { case simple, triple, compound }

    /// The axes of the difficulty, each with a mark from 1 to 4.
    enum Axis: CaseIterable, Sendable { case key, meter, noteValues, speed, range, chords, length }

    /// Sharps or flats in the key signature at the start.
    let accidentals: Int
    let isMinor: Bool
    let meter: Meter
    /// In quarter-note beats.
    let shortestNote: Double
    let hasEighths: Bool
    let hasDots: Bool
    let isSyncopated: Bool
    /// Notes started per second at the song's tempo, chords counted once.
    let notesPerSecond: Double
    /// Semitones from the lowest to the highest note of the right hand.
    let rightRange: Int
    /// Each hand stays within a fifth, so it never moves out of one hand position.
    let isFiveFinger: Bool
    /// Both hands start notes together somewhere in the song.
    let handsTogether: Bool
    let leftChords: Bool
    let rightChords: Bool
    /// From the chord names above the staff.
    let hasMinorChords: Bool
    let hasSevenths: Bool
    let bars: Int
    /// The largest jump between two notes in a row of one hand, in semitones. Chords count with their top note in the
    /// right hand and their bottom note in the left.
    let largestLeap: Int
    let marks: [Axis: Int]
    /// The weighted mean of the marks, from 1 to 4, or the song's own `difficulty`. Rough: use it to sort, not as a grade.
    let difficulty: Double

    init(score: Score) {
        // A left hand the app wrote for a lead sheet tells nothing about the hands the composer asks for.
        let notes = score.events.filter { !$0.isTied && !(score.generatedLeftHand == true && $0.hand == .left) }
        let right = notes.filter { $0.hand == .right }, left = notes.filter { $0.hand == .left }
        let key = score.keySignature(ofBar: 1)

        accidentals = Self.accidentals(of: key)
        isMinor = key.mode == .minor || Self.endsOnRelativeMinor(score, key: key)
        meter = switch (score.timeSignature[0], score.timeSignature[1]) {
        case (6, 8), (9, 8), (12, 8): .compound
        case (3, _): .triple
        default: .simple
        }
        shortestNote = notes.map(\.beats).min() ?? 1
        hasEighths = notes.contains { $0.beats == 0.5 || $0.start.truncatingRemainder(dividingBy: 1) == 0.5 }
        hasDots = notes.contains { [0.75, 1.5, 3].contains($0.beats) }
        // In compound time the beat is a dotted quarter.
        let beat = meter == .compound ? 1.5 : 1
        let tieStarts = Set(score.events.filter(\.isTied).map(\.start))
        let syncopated = notes.filter { note in
            let offBeat = note.start.truncatingRemainder(dividingBy: beat)
            // Looking for the tied notes searches the whole song, so only where one follows.
            let beats = tieStarts.contains(note.end) ? score.soundingBeats(of: note) : note.beats
            return offBeat > 0 && offBeat + beats > beat
        }
        isSyncopated = !notes.isEmpty && Double(syncopated.count) / Double(notes.count) >= PathTuning.syncopatedShare
        let seconds = score.tempoMap().seconds(from: 0, to: score.startBeat(ofBar: score.barCount + 1))
        notesPerSecond = Double(Set(notes.map(\.start)).count) / max(seconds, 1)
        let range = { (hand: [ScoreEvent]) in (hand.flatMap(\.midi).max() ?? 0) - (hand.flatMap(\.midi).min() ?? 0) }
        rightRange = range(right)
        isFiveFinger = range(right) <= 7 && range(left) <= 7
        handsTogether = !Set(right.map(\.start)).isDisjoint(with: left.map(\.start))
        let chordShare = { (hand: [ScoreEvent]) in hand.isEmpty ? 0 : Double(hand.filter { $0.midi.count > 1 }.count) / Double(hand.count) }
        leftChords = chordShare(left) >= PathTuning.chordShareBounds[0]
        rightChords = chordShare(right) >= PathTuning.chordShareBounds[0]
        let chords = (score.chords ?? []).compactMap { Chord(name: $0.name) }
        hasMinorChords = chords.contains { $0.quality == .minor || $0.quality == .minor7 }
        hasSevenths = chords.contains { [.dominant7, .major7, .minor7].contains($0.quality) }
        bars = score.barCount
        let leap = { (hand: [ScoreEvent], note: ([Int]) -> Int?) in
            let notes = hand.sorted { $0.start < $1.start }.compactMap { note($0.midi) }
            return zip(notes, notes.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        }
        largestLeap = max(leap(right) { $0.max() }, leap(left) { $0.min() })

        let shortestMark = Self.mark(-shortestNote, bounds: [-1, -0.5, -0.25])
        let handsMark = handsTogether ? 1 : 0
        marks = [
            .key: Self.mark(Double(accidentals), bounds: PathTuning.accidentalBounds),
            .meter: meter == .simple ? 1 : meter == .triple ? 2 : 3,
            .noteValues: min(shortestMark + (isSyncopated ? 1 : 0), 4),
            .speed: Self.mark(notesPerSecond, bounds: PathTuning.notesPerSecondBounds),
            .range: min(Self.mark(Double(rightRange), bounds: PathTuning.rangeBounds) + handsMark, 4),
            .chords: min(Self.mark(max(chordShare(left), chordShare(right)), bounds: PathTuning.chordShareBounds) + handsMark, 4),
            .length: Self.mark(Double(bars), bounds: PathTuning.barBounds),
        ]
        let weights = PathTuning.weights
        let marks = marks
        difficulty = score.difficulty ?? Axis.allCases.map { Double(marks[$0]!) * weights[$0]! }.reduce(0, +) / weights.values.reduce(0, +)
    }

    /// 1 up to the first bound, 2 up to the second, 3 up to the third, 4 above.
    static func mark(_ value: Double, bounds: [Double]) -> Int {
        (bounds.firstIndex { value <= $0 } ?? bounds.count) + 1
    }

    /// Sharps or flats of a key signature, from the circle of fifths.
    static func accidentals(of key: Key) -> Int {
        let major = key.mode == .major ? key.tonic : Note.pitchClass(key.tonic + 3)
        // The number of fifths up from C, folded so flat keys count their flats.
        let fifths = (major * 7) % 12
        return min(fifths, 12 - fifths)
    }

    /// The importer reads every key signature as major. A song in a major key name that ends with the lowest note on the
    /// relative minor's tonic is most likely in that minor key.
    private static func endsOnRelativeMinor(_ score: Score, key: Key) -> Bool {
        let end = score.events.map { $0.start + $0.beats }.max() ?? 0
        guard key.mode == .major,
              let lowest = score.events.filter({ $0.start + $0.beats == end }).flatMap(\.midi).min() else { return false }
        return Note.pitchClass(lowest) == Note.pitchClass(key.tonic + 9)
    }
}
