import Foundation

/// Reads a song the way a teacher looks through a new piece: which hand runs, leaps or holds two voices, which chords sound,
/// and in which bars. `SongDemands` turns this into things of the learning map.
nonisolated struct SongReader {
    /// What one hand starts at one moment, all its voices together.
    struct Moment {
        let start: Double
        let bar: Int
        /// Low to high.
        let midi: [Int]
        /// Where the last of its notes ends, with its ties.
        let end: Double
        /// Seconds since the moment before it in this hand.
        let wait: Double
    }

    /// Notes one after the other in one voice, all going the same way.
    struct Run {
        let hand: ScoreEvent.Hand
        let notes: [ScoreEvent]
        /// 1 for up, -1 for down.
        let direction: Int
        let notesPerSecond: Double

        var start: Double { notes[0].start }
        var end: Double { notes[notes.count - 1].start }
        /// In semitones.
        var span: Int { abs(notes[notes.count - 1].midi[0] - notes[0].midi[0]) }
    }

    /// The chord that sounds in a part of a bar.
    struct Harmony {
        let bar: Int
        let start: Double
        let root: Int
        let quality: Quality
        /// The key it is heard in. A song written with the signature of a major key can be in its relative minor.
        let key: Key

        enum Quality: CaseIterable {
            case major, minor, dominant7, major7, minor7, halfDiminished, diminished7, diminished, augmented

            var intervals: [Int] {
                switch self {
                case .major: [0, 4, 7]
                case .minor: [0, 3, 7]
                case .dominant7: [0, 4, 7, 10]
                case .major7: [0, 4, 7, 11]
                case .minor7: [0, 3, 7, 10]
                case .halfDiminished: [0, 3, 6, 10]
                case .diminished7: [0, 3, 6, 9]
                case .diminished: [0, 3, 6]
                case .augmented: [0, 4, 8]
                }
            }

            var isSeventh: Bool { intervals.count == 4 }
        }

        /// Semitones from the tonic to the root.
        var degree: Int { Note.pitchClass(root - key.tonic) }
        /// The major chord on the fifth note, with or without its seventh.
        var isFive: Bool { degree == 7 && [.major, .dominant7].contains(quality) }
        var isOne: Bool { degree == 0 && quality == (key.mode == .minor ? .minor : .major) }
    }

    let score: Score
    /// Notes that are played, not held over by a tie. Without a left hand the app wrote itself.
    let notes: [ScoreEvent]
    /// How long each of `notes` sounds with its ties, in beats.
    let sounding: [Double]
    let barCount: Int
    private let tempo: TempoMap
    private let barStarts: [Double]
    /// Of each bar, so nothing is looked up again for each note.
    private let keys: [Key], timeSignatures: [[Int]]
    /// The notes that sound in each bar, as indexes into `notes`.
    private let soundingInBar: [[Int]]
    /// Each voice of each hand, in order.
    let voices: [[ScoreEvent]]
    let moments: [ScoreEvent.Hand: [Moment]]
    private let starts: [ScoreEvent.Hand: Set<Double>]
    private let momentsByBar: [ScoreEvent.Hand: [Int: [Moment]]]
    /// The chords of the song, one or two for each bar. From the chord names where there are some, else from the notes.
    private(set) var harmonies: [Harmony] = []

    init(score: Score) {
        self.score = score
        let own = score.events.filter { !(score.generatedLeftHand == true && $0.hand == .left) }
        let count = max(score.barCount, 1)
        barCount = count
        let tempo = score.tempoMap()
        self.tempo = tempo
        let barStarts = (1...count + 1).map(score.startBeat(ofBar:))
        self.barStarts = barStarts
        keys = (1...count).map(score.keySignature(ofBar:))
        timeSignatures = (1...count).map(score.timeSignature(ofBar:))
        let played = own.filter { !$0.isTied && !$0.midi.isEmpty }.sorted { ($0.start, $0.hand.rawValue, $0.voiceNumber) < ($1.start, $1.hand.rawValue, $1.voiceNumber) }
        notes = played
        // The ties by hand and start, so a long song does not search all its notes for each tie.
        var ties: [ScoreEvent.Hand: [Double: [ScoreEvent]]] = [:]
        for event in own where event.isTied { ties[event.hand, default: [:]][event.start, default: []].append(event) }
        let sounding = played.map { event in
            var end = event.end
            while let next = ties[event.hand]?[end]?.first(where: { !Set($0.midi).isDisjoint(with: event.midi) }) { end = next.end }
            return end - event.start
        }
        self.sounding = sounding
        voices = Dictionary(grouping: played) { "\($0.hand.rawValue)\($0.voiceNumber)" }.sorted { $0.key < $1.key }.map(\.value)
        moments = Dictionary(grouping: zip(played, sounding), by: \.0.hand).mapValues { events in
            var last: Double?
            return Dictionary(grouping: events, by: \.0.start).sorted { $0.key < $1.key }.map { start, events in
                defer { last = start }
                return Moment(start: start, bar: Self.bar(at: start, in: barStarts), midi: Set(events.flatMap(\.0.midi)).sorted(),
                              end: events.map { $0.0.start + $0.1 }.max()!,
                              wait: last.map { tempo.seconds(from: $0, to: start) } ?? .infinity)
            }
        }
        var soundingInBar = [[Int]](repeating: [], count: count)
        for (index, note) in played.enumerated() {
            let last = Self.bar(at: note.start + sounding[index] - BeatGrid.tolerance * 2, in: barStarts)
            for bar in Self.bar(at: note.start, in: barStarts)...max(last, Self.bar(at: note.start, in: barStarts)) { soundingInBar[bar - 1].append(index) }
        }
        self.soundingInBar = soundingInBar
        starts = Dictionary(grouping: played, by: \.hand).mapValues { Set($0.map(\.start)) }
        momentsByBar = moments.mapValues { Dictionary(grouping: $0, by: \.bar) }
        harmonies = findHarmonies()
    }

    // MARK: Bars and time

    func bar(at beat: Double) -> Int { Self.bar(at: beat, in: barStarts) }

    private static func bar(at beat: Double, in starts: [Double]) -> Int {
        var low = 0, high = starts.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if starts[middle] <= beat + BeatGrid.tolerance { low = middle } else { high = middle }
        }
        return low + 1
    }

    /// The bars from one beat to another, both included.
    func bars(from start: Double, to end: Double) -> ClosedRange<Int> { bar(at: start)...max(bar(at: end), bar(at: start)) }

    func key(ofBar bar: Int) -> Key { keys[bar - 1] }
    func timeSignature(ofBar bar: Int) -> [Int] { timeSignatures[bar - 1] }
    func start(ofBar bar: Int) -> Double { barStarts[bar - 1] }
    func end(ofBar bar: Int) -> Double { barStarts[bar] }

    /// Where a note stands in its beat, from 0 to 1. The beat of 6/8 is a dotted quarter.
    func beat(at start: Double) -> (length: Double, offset: Double) {
        let bar = bar(at: start), signature = timeSignature(ofBar: bar)
        let length = Score.isCompound(signature) ? 12 / Double(signature[1]) : 4 / Double(signature[1])
        let offset = BeatGrid.snap(start - barStarts[bar - 1]).truncatingRemainder(dividingBy: length)
        return (length, length - offset < BeatGrid.tolerance ? 0 : offset)
    }

    func seconds(from: Double, to: Double) -> Double { tempo.seconds(from: from, to: to) }

    func moments(in bar: Int, of hand: ScoreEvent.Hand) -> [Moment] { momentsByBar[hand]?[bar] ?? [] }

    func hasNote(at start: Double, hand: ScoreEvent.Hand) -> Bool { starts[hand]?.contains(BeatGrid.snap(start)) ?? false }

    func hasChordsInBothHands(at start: Double) -> Bool {
        [ScoreEvent.Hand.right, .left].allSatisfy { hand in
            guard starts[hand]?.contains(BeatGrid.snap(start)) == true else { return false }
            return moments(in: bar(at: start), of: hand).first { $0.start == start }?.midi.count ?? 0 >= 2
        }
    }

    /// Whether the song is in minor there, also with the signature of its relative major.
    func isMinor(at start: Double) -> Bool { key(ofBar: bar(at: start)).mode == .minor || harmonies.last { $0.start <= start + 4 }?.key.mode == .minor }

    // MARK: Runs

    /// The longest runs of single notes where each step has a size in `steps`, with at least `count` notes.
    func runs(steps: ClosedRange<Int>, count: Int, note: (ScoreEvent) -> Int? = { $0.midi.count == 1 ? $0.midi[0] : nil }) -> [Run] {
        voices.flatMap { voice -> [Run] in
            var runs: [Run] = [], current: [ScoreEvent] = [], direction = 0
            func close() {
                if current.count >= count {
                    let seconds = tempo.seconds(from: current[0].start, to: current[current.count - 1].start)
                    runs.append(Run(hand: current[0].hand, notes: current, direction: direction, notesPerSecond: Double(current.count - 1) / max(seconds, 0.01)))
                }
            }
            for event in voice {
                guard let midi = note(event) else {
                    close()
                    (current, direction) = ([], 0)
                    continue
                }
                if let last = current.last {
                    let step = midi - note(last)!, isNext = event.start - last.start <= 1 + BeatGrid.tolerance
                    if isNext, steps.contains(abs(step)), direction == 0 || (step > 0) == (direction > 0) {
                        direction = step > 0 ? 1 : -1
                        current.append(event)
                        continue
                    }
                    close()
                    // The last note can start a run the other way.
                    (current, direction) = isNext && steps.contains(abs(step)) ? ([last, event], step > 0 ? 1 : -1) : ([event], 0)
                } else {
                    current = [event]
                }
            }
            close()
            return runs
        }
    }

    /// Whether two runs of different hands go on together for `count` notes.
    func together(_ a: Run, _ b: Run, count: Int) -> Bool {
        a.hand != b.hand && Set(a.notes.map(\.start)).intersection(b.notes.map(\.start)).count >= count
    }

    // MARK: Harmony

    private func findHarmonies() -> [Harmony] {
        var parts: [(bar: Int, start: Double, chord: (root: Int, quality: Harmony.Quality))] = []
        if let names = score.chords, !names.isEmpty {
            for name in names {
                guard let chord = Chord(name: name.name) else { continue }
                let quality: Harmony.Quality = switch chord.quality {
                case .major, .sus2, .sus4, .add9: .major
                case .minor: .minor
                // A ninth chord is a seventh chord with one more note.
                case .dominant7, .dominant9: .dominant7
                case .major7, .major9: .major7
                case .minor7, .minor9: .minor7
                case .diminished: .diminished
                case .diminished7: .diminished7
                case .augmented: .augmented
                }
                parts.append((bar(at: name.start), name.start, (chord.root, quality)))
            }
        } else {
            for bar in 1...barCount {
                let start = start(ofBar: bar), length = end(ofBar: bar) - start
                let halves = length >= 4 || length == 2 ? 2 : 1
                let whole = chord(in: bar, from: start, to: start + length)
                let split = halves == 2 ? (0..<2).compactMap { half -> (Double, (Int, Harmony.Quality, Double))? in
                    let from = start + Double(half) * length / 2
                    return chord(in: bar, from: from, to: from + length / 2).map { (from, $0) }
                } : []
                // Two chords in a bar when each half has a clearer one than the whole bar.
                if split.count == 2, split.map(\.1.2).min()! > (whole?.fit ?? 0) || whole == nil {
                    for (from, chord) in split { parts.append((bar, from, (chord.0, chord.1))) }
                } else if let whole {
                    parts.append((bar, start, (whole.root, whole.quality)))
                }
            }
        }
        // The relative minor when its own chord sounds more often than the major one, in each part with one signature.
        var heard: [Key: Key] = [:]
        for (key, parts) in Dictionary(grouping: parts, by: { key(ofBar: $0.bar) }) {
            let relative = Key(tonic: key.tonic + 9, mode: .minor)
            let isRelative = key.mode == .major && parts.filter { $0.chord.root == relative.tonic && $0.chord.quality == .minor }.count
                > parts.filter { $0.chord.root == key.tonic && $0.chord.quality == .major }.count
                && parts.contains { $0.chord.root == Note.pitchClass(relative.tonic + 7) && [.major, .dominant7].contains($0.chord.quality) }
            heard[key] = isRelative ? relative : key
        }
        return parts.map { Harmony(bar: $0.bar, start: $0.start, root: $0.chord.root, quality: $0.chord.quality, key: heard[key(ofBar: $0.bar)]!) }
    }

    /// The chord most of the sound between two beats belongs to, or nil when no chord is clear.
    private func chord(in bar: Int, from start: Double, to end: Double) -> (root: Int, quality: Harmony.Quality, fit: Double)? {
        var weights = [Double](repeating: 0, count: 12), lowest = Int.max
        for index in soundingInBar[bar - 1] {
            let note = notes[index]
            let overlap = min(note.start + sounding[index], end) - max(note.start, start)
            guard overlap > BeatGrid.tolerance else { continue }
            for midi in note.midi { weights[midi % 12] += min(overlap, 1) }
            lowest = min(lowest, note.midi.min()!)
        }
        let total = weights.reduce(0, +)
        guard weights.filter({ $0 > 0 }).count >= 3 else { return nil }
        var best: (root: Int, quality: Harmony.Quality, fit: Double)?
        for root in 0..<12 where weights[root] > 0 {
            for quality in Harmony.Quality.allCases {
                let tones = quality.intervals.map { weights[(root + $0) % 12] }
                // Each note of the chord sounds, and the seventh is more than a passing note.
                guard tones.allSatisfy({ $0 > total * 0.04 }), !quality.isSeventh || tones[3] > total * 0.1 else { continue }
                let fit = tones.reduce(0, +) / total + (root == lowest % 12 ? 0.08 : 0) - (quality.isSeventh ? 0.04 : 0)
                if fit > best?.fit ?? 0.8 { best = (root, quality, fit) }
            }
        }
        return best
    }
}
