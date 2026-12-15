import Foundation

/// How score events look on a grand staff: the right hand on the treble staff, the left hand on the bass staff.
/// Steps count lines and spaces from the bottom line, like `Staff`: 0 is the bottom line, 8 the top line.
enum ScoreNotation {
    enum Accidental: String { case sharp = "♯", flat = "♭", natural = "♮" }

    struct NoteShape: Equatable {
        var isFilled = true
        var hasStem = true
        var flags = 0
        var isDotted = false
    }

    /// A note as it is written: its line or space, and the sign drawn before it, if any.
    struct WrittenNote: Equatable {
        let step: Int
        var accidental: Accidental?
    }

    static let topLine = 8

    /// Letters C to B as 0 to 6, in the order sharps enter the key signature: F C G D A E B.
    static let sharpOrder = [3, 0, 4, 1, 5, 2, 6]

    /// Sharps (above 0) or flats (below 0) of a key signature. Am has 0, like C; F#m has 3, like A.
    // shortcut: `Key` keeps only the pitch class, so F# major is drawn as Gb major and C# major as Db; store the spelling if a piece needs them.
    static func signatureCount(of key: Key) -> Int {
        let relativeMajor = key.mode == .major ? key.tonic : Note.pitchClass(key.tonic + 3)
        let fifths = relativeMajor * 7 % 12
        return key.usesFlats ? fifths - 12 : fifths
    }

    /// For each letter C to B: +1 when the key signature sharpens it, -1 when it flattens it, else 0.
    static func signature(of key: Key) -> [Int] {
        let count = signatureCount(of: key)
        var alterations = Array(repeating: 0, count: 7)
        for letter in (count > 0 ? sharpOrder : sharpOrder.reversed()).prefix(abs(count)) { alterations[letter] = count > 0 ? 1 : -1 }
        return alterations
    }

    /// Steps of the key signature signs, in drawing order. The bass staff sits two steps lower than treble.
    static func signatureSteps(of key: Key, hand: ScoreEvent.Hand) -> [Int] {
        let count = signatureCount(of: key)
        let treble = count > 0 ? [8, 5, 9, 6, 3, 7, 4] : [4, 7, 3, 6, 2, 5, 1]
        return treble.prefix(abs(count)).map { hand == .right ? $0 : $0 - 2 }
    }

    /// Semitones above the tonic of the black keys that no key signature or chord decides, 1 = sharp, -1 = flat.
    private static let majorDegreeSigns = [1: 1, 3: -1, 6: 1, 8: 1, 10: -1]
    private static let minorDegreeSigns = [1: -1, 4: 1, 6: 1, 9: 1, 11: 1]

    /// Chord suffixes as (semitones, letter steps) above the root.
    private static let chordTones: [String: [(semitones: Int, letters: Int)]] = [
        "": [(0, 0), (4, 2), (7, 4)], "m": [(0, 0), (3, 2), (7, 4)], "7": [(0, 0), (4, 2), (7, 4), (10, 6)],
        "maj7": [(0, 0), (4, 2), (7, 4), (11, 6)], "m7": [(0, 0), (3, 2), (7, 4), (10, 6)], "dim": [(0, 0), (3, 2), (6, 4)],
        "sus2": [(0, 0), (2, 1), (7, 4)], "sus4": [(0, 0), (5, 3), (7, 4)], "add9": [(0, 0), (4, 2), (7, 4), (2, 1)],
    ]

    private static let letterPitchClasses = [0, 2, 4, 5, 7, 9, 11]
    private static let letterIndices: [Character: Int] = ["C": 0, "D": 1, "E": 2, "F": 3, "G": 4, "A": 5, "B": 6]

    /// The letter (C to B as 0 to 6) that a chord symbol gives each of its pitch classes. Empty for a name it does not know.
    private static func chordLetters(of name: String) -> [Int: Int] {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count <= 2, let first = parts.first else { return [:] }
        let rootLength = first.dropFirst().first.map { $0 == "#" || $0 == "b" } == true ? 2 : 1
        let root = first.prefix(rootLength)
        guard let rootLetter = root.first.flatMap({ letterIndices[$0] }),
              let rootClass = Note.pitchClass(named: root),
              let tones = chordTones[String(first.dropFirst(rootLength))] else { return [:] }
        var letters: [Int: Int] = [:]
        for tone in tones { letters[Note.pitchClass(rootClass + tone.semitones)] = (rootLetter + tone.letters) % 7 }
        if parts.count == 2 {
            guard let bassLetter = parts[1].first.flatMap({ letterIndices[$0] }),
                  let bassClass = Note.pitchClass(named: parts[1]) else { return [:] }
            if letters[bassClass] == nil { letters[bassClass] = bassLetter }
        }
        return letters
    }

    /// Spells a key: a white key is its letter, a black key a sharp or flat of a neighbour. For a black key, in this order:
    /// 1. the key signature decides;
    /// 2. the leading tone of a minor key is a sharp (G# in Am, C# in Dm);
    /// 3. a tone of `chord` is spelled as that chord spells it, when that is a plain sharp or flat (Bb in C7, C# in A7);
    /// 4. a note that goes up a semitone to a note of `next` is a sharp, one that goes down a semitone is a flat;
    /// 5. otherwise the scale degree decides: in C major Eb, F#, G#, Bb.
    /// `chord` is the symbol active at the note, `next` the notes of the next event of the same hand.
    static func spelling(of midi: Int, in key: Key, chord: String? = nil, next: [Int] = []) -> (diatonic: Int, alteration: Int) {
        let pitchClass = Note.pitchClass(midi)
        let letters = [0: 0, 2: 1, 4: 2, 5: 3, 7: 4, 9: 5, 11: 6]
        let octave = (midi / 12) * 7
        if let letter = letters[pitchClass] { return (octave + letter, 0) }
        let signature = signature(of: key)
        let sharpLetter = letters[pitchClass - 1]!, flatLetter = letters[pitchClass + 1]!
        let sharp = (diatonic: octave + sharpLetter, alteration: 1), flat = (diatonic: octave + flatLetter, alteration: -1)
        if signature[sharpLetter] == 1 { return sharp }
        if signature[flatLetter] == -1 { return flat }
        if key.mode == .minor && pitchClass == Note.pitchClass(key.tonic - 1) { return sharp }
        if let chord, let letter = chordLetters(of: chord)[pitchClass] {
            let offset = Note.pitchClass(pitchClass - letterPitchClasses[letter] + 6) - 6
            if offset == 1 || offset == -1 { return (octave + letter, offset) }
        }
        let rises = next.contains(midi + 1), falls = next.contains(midi - 1)
        if rises != falls { return rises ? sharp : flat }
        let signs = key.mode == .minor ? minorDegreeSigns : majorDegreeSigns
        let isSharp = signs[Note.pitchClass(pitchClass - key.tonic)].map { $0 > 0 } ?? !key.usesFlats
        return isSharp ? sharp : flat
    }

    /// The line or space of a key, spelled in `key`.
    static func step(of midi: Int, hand: ScoreEvent.Hand, in key: Key) -> Int {
        step(ofDiatonic: spelling(of: midi, in: key).diatonic, hand: hand)
    }

    /// Bottom lines: E4 (diatonic 37) in treble, G2 (diatonic 25) in bass.
    private static func step(ofDiatonic diatonic: Int, hand: ScoreEvent.Hand) -> Int {
        diatonic - (hand == .right ? 37 : 25)
    }

    /// Writes the events of one hand in one bar. A sign is drawn when a note differs from the key signature,
    /// or from an earlier note on the same line or space in this bar. A tied note never repeats its sign.
    /// Each event's notes come back sorted from low to high.
    /// `chords` and the next notes steer the spelling of black keys, see `spelling`. The next note of an event is the first
    /// untied event after it, in `events` or else in `following`: the later events of the same hand, over the bar line.
    static func written(_ events: [ScoreEvent], in key: Key, chords: [ScoreChord] = [], following: [ScoreEvent] = []) -> [[WrittenNote]] {
        let signature = signature(of: key)
        var barAlterations: [Int: Int] = [:]
        return events.enumerated().map { index, event in
            let chord = chords.last { $0.start <= event.start }?.name
            let next = (events[(index + 1)...].first { !$0.isTied } ?? following.first { !$0.isTied })?.midi ?? []
            return event.midi.sorted().map { midi in
                let (diatonic, alteration) = spelling(of: midi, in: key, chord: chord, next: next)
                let expected = barAlterations[diatonic] ?? signature[diatonic % 7]
                barAlterations[diatonic] = alteration
                let step = step(ofDiatonic: diatonic, hand: event.hand)
                guard alteration != expected, !event.isTied else { return WrittenNote(step: step) }
                return WrittenNote(step: step, accidental: alteration > 0 ? .sharp : alteration < 0 ? .flat : .natural)
            }
        }
    }

    static func ledgerSteps(for step: Int) -> [Int] {
        if step < 0 { return Array(stride(from: -2, through: step, by: -2)) }
        if step > topLine { return Array(stride(from: topLine + 2, through: step, by: 2)) }
        return []
    }

    static func shape(forBeats beats: Double) -> NoteShape {
        switch beats {
        case 4...: NoteShape(isFilled: false, hasStem: false)
        case 3..<4: NoteShape(isFilled: false, isDotted: true)
        case 2..<3: NoteShape(isFilled: false)
        case 1.5..<2: NoteShape(isDotted: true)
        case 1..<1.5: NoteShape()
        case 0.75..<1: NoteShape(flags: 1, isDotted: true)
        case 0.5..<0.75: NoteShape(flags: 1)
        default: NoteShape(flags: 2)
        }
    }

    /// Where each start beat sits in its bar, from 0 to 1. Short notes get more room than plain
    /// proportional spacing would give them, so an eighth next to a half note stays readable.
    static func columns(starts: [Double], barStart: Double, beatsPerBar: Double) -> [Double: Double] {
        let beats = Array(Set(starts)).sorted() + [barStart + beatsPerBar]
        let widths = zip(beats, beats.dropFirst()).map { ($1 - $0).squareRoot() }
        let total = widths.reduce(0, +)
        var columns: [Double: Double] = [:]
        var position = 0.0
        for (beat, width) in zip(beats, widths) {
            columns[beat] = position / total
            position += width
        }
        return columns
    }

    /// The narrowest a bar is drawn, in staff spaces. Simple bars (four quarters) all get this width.
    static let minBarWeight = 18.0

    /// How wide a bar wants to be, in staff spaces. The closest two notes of the bar get room for a note head
    /// with its flag or beam, the others grow like `columns` spaces them, and each sign before a note adds a space.
    static func barWeight(starts: [Double], barStart: Double, beatsPerBar: Double, accidentalColumns: Int = 0) -> Double {
        let beats = Array(Set(starts)).sorted() + [barStart + beatsPerBar]
        let gaps = zip(beats, beats.dropFirst()).map { ($1 - $0).squareRoot() }
        guard let smallest = gaps.min(), smallest > 0 else { return minBarWeight }
        return max(minBarWeight, 2.5 + 2.4 * gaps.reduce(0, +) / smallest + Double(accidentalColumns))
    }

    /// Breaks bars (1-based) into lines that fit `room` staff spaces. A line always holds at least one bar.
    /// Four-bar phrases stay together: a line of four or more bars ends on a multiple of four.
    /// A bar in `breaks` starts a new line, so a new key or time signature can be drawn at its start.
    static func lines(weights: [Double], room: Double, breaks: Set<Int> = []) -> [ClosedRange<Int>] {
        var lines: [ClosedRange<Int>] = []
        var first = 1
        while first <= weights.count {
            var last = first, used = weights[first - 1]
            while last < weights.count, !breaks.contains(last + 1), used + weights[last] <= room {
                used += weights[last]
                last += 1
            }
            if last - first + 1 >= 4, last < weights.count, !breaks.contains(last + 1), last / 4 * 4 >= first { last = last / 4 * 4 }
            lines.append(first...last)
            first = last + 1
        }
        return lines.isEmpty ? [1...1] : lines
    }

    /// How far a beam rises from its first stem to its last, in spaces: a quarter of the interval in steps,
    /// at most one space and less over a narrow group. Flat when the notes go up and down.
    static func beamRise(steps: [Int], width: Double) -> Double {
        guard let first = steps.first, let last = steps.last, steps == steps.sorted() || steps == steps.sorted(by: >) else { return 0 }
        let limit = min(1, width / 8)
        return min(max(Double(last - first) / 4, -limit), limit)
    }

    /// Index ranges of `events` (one hand, one bar, sorted by start) that share a beam: eighths and shorter notes
    /// that follow each other without a rest inside one beat. `beatLength` is 1 in x/4 time and 1.5 in x/8 time.
    static func beamGroups(_ events: [ScoreEvent], barStart: Double, beatLength: Double) -> [Range<Int>] {
        var groups: [Range<Int>] = []
        var first = 0
        let beat = { (event: ScoreEvent) in Int(((event.start - barStart) / beatLength + 0.0001).rounded(.down)) }
        for index in events.indices {
            let isLast = index == events.count - 1
            let joinsNext = !isLast && shape(forBeats: events[index].beats).flags > 0 && shape(forBeats: events[index + 1].beats).flags > 0
                && abs(events[index + 1].start - events[index].start - events[index].beats) < 0.0001 && beat(events[index]) == beat(events[index + 1])
            if !joinsNext {
                if index > first { groups.append(first..<index + 1) }
                first = index + 1
            }
        }
        return groups
    }

    /// Rests that fill the gaps of one hand in one bar, as (start beat, length) pairs.
    /// A fully empty bar gets one whole rest, whatever the time signature.
    /// In x/8 time a rest never crosses a dotted-quarter beat, so 6/8 shows dotted quarter rests, not a half rest.
    static func rests(between events: [ScoreEvent], barStart: Double, beatsPerBar: Double, compound: Bool = false) -> [(start: Double, beats: Double)] {
        let barEnd = barStart + beatsPerBar
        guard !events.isEmpty else { return [(barStart, beatsPerBar)] }
        var rests: [(start: Double, beats: Double)] = []
        var cursor = barStart
        for event in events.sorted(by: { $0.start < $1.start }) + [ScoreEvent(start: barEnd, beats: 0, midi: [], hand: .right, finger: nil)] {
            while event.start - cursor >= 0.25 {
                let room = compound ? min(event.start - cursor, 1.5 - (cursor - barStart).truncatingRemainder(dividingBy: 1.5)) : event.start - cursor
                let length = (compound ? [1.5, 1, 0.5, 0.25] : [4, 2, 1, 0.5, 0.25]).first { $0 <= room }!
                rests.append((cursor, length))
                cursor += length
            }
            cursor = max(cursor, event.start + event.beats)
        }
        return rests
    }
}

/// Everything a score needs to be drawn, prepared once: the drawing asks for it on every frame.
struct ScoreLayout {
    struct Rest {
        let start: Double
        let beats: Double
    }

    /// One hand in one bar.
    struct Voice {
        var events: [ScoreEvent] = []
        var written: [[ScoreNotation.WrittenNote]] = []
        var rests: [Rest] = []
        var beams: [Range<Int>] = []
    }

    let score: Score
    /// Index 0 is bar 1.
    private(set) var right: [Voice]
    private(set) var left: [Voice]
    /// Start beats in each bar and the offset of each, see `ScoreNotation.columns`.
    private(set) var columns: [[Double: Double]]
    private(set) var weights: [Double]

    init(score: Score) {
        self.score = score
        let barCount = max(score.barCount, 1)
        var voices: [ScoreEvent.Hand: [Voice]] = [.right: Array(repeating: Voice(), count: barCount), .left: Array(repeating: Voice(), count: barCount)]
        columns = []
        weights = []
        for hand in [ScoreEvent.Hand.right, .left] {
            let sorted = score.events.filter { $0.hand == hand }.sorted { $0.start < $1.start }
            for event in sorted where score.bar(atBeat: event.start) <= barCount { voices[hand]![score.bar(atBeat: event.start) - 1].events.append(event) }
            var following = ArraySlice(sorted)
            for bar in 1...barCount {
                let events = voices[hand]![bar - 1].events
                following = following.dropFirst(events.count)
                let barStart = score.startBeat(ofBar: bar), isCompound = score.timeSignature(ofBar: bar).last == 8
                voices[hand]![bar - 1].written = ScoreNotation.written(events, in: score.keySignature(ofBar: bar), chords: score.chords ?? [], following: Array(following.prefix(8)))
                voices[hand]![bar - 1].rests = ScoreNotation.rests(between: events, barStart: barStart, beatsPerBar: score.beatsPerBar(ofBar: bar), compound: isCompound)
                    .map { Rest(start: $0.start, beats: $0.beats) }
                voices[hand]![bar - 1].beams = ScoreNotation.beamGroups(events, barStart: barStart, beatLength: isCompound ? 1.5 : 1)
            }
        }
        right = voices[.right]!
        left = voices[.left]!
        for bar in 1...barCount {
            let barStart = score.startBeat(ofBar: bar)
            let both = [right[bar - 1], left[bar - 1]]
            let starts = both.flatMap { $0.events.map(\.start) + $0.rests.map(\.start) }
            let signed = Set(both.flatMap { voice in zip(voice.events, voice.written).filter { $0.1.contains { $0.accidental != nil } }.map(\.0.start) })
            columns.append(ScoreNotation.columns(starts: starts, barStart: barStart, beatsPerBar: score.beatsPerBar(ofBar: bar)))
            weights.append(ScoreNotation.barWeight(starts: starts, barStart: barStart, beatsPerBar: score.beatsPerBar(ofBar: bar), accidentalColumns: signed.count))
        }
    }

    func voice(bar: Int, hand: ScoreEvent.Hand) -> Voice {
        let voices = hand == .right ? right : left
        return voices.indices.contains(bar - 1) ? voices[bar - 1] : Voice()
    }

    /// Spaces a line of these bars needs on top of its usual height, so notes far above or below the staves,
    /// with their stems and fingering, stay clear of the next line.
    func extraSpaces(bars: ClosedRange<Int>) -> (above: Double, below: Double) {
        var top = ScoreNotation.topLine + 6, bottom = -6
        for bar in bars {
            for hand in [ScoreEvent.Hand.right, .left] {
                let part = voice(bar: bar, hand: hand)
                for (index, event) in part.events.enumerated() {
                    // A beam gives the whole group one stem direction and reaches past its outer notes.
                    let group = part.written[part.beams.first { $0.contains(index) } ?? index..<index + 1]
                    guard let low = group.compactMap(\.first?.step).min(), let high = group.compactMap(\.last?.step).max() else { continue }
                    let hasStem = ScoreNotation.shape(forBeats: event.beats).hasStem, stemUp = low + high < ScoreNotation.topLine
                    // Same positions as the drawing: a stem is seven steps, fingering sits two steps past the stem or head.
                    if hand == .right {
                        let end = stemUp && hasStem ? high + 7 : high
                        top = max(top, event.finger == nil ? end + 1 : max(ScoreNotation.topLine + 2, end + 2) + 1)
                    } else {
                        let end = !stemUp && hasStem ? low - 7 : low
                        bottom = min(bottom, event.finger == nil ? end - 1 : min(-2, end - 2) - 1)
                    }
                }
            }
        }
        return (Double(top - ScoreNotation.topLine - 6) / 2, Double(-6 - bottom) / 2)
    }
}

