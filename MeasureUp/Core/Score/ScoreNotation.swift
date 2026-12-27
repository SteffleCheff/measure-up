import Foundation

/// How score events look on a grand staff: the right hand on the treble staff, the left hand on the bass staff.
/// Steps count lines and spaces from the bottom line, like `Staff`: 0 is the bottom line, 8 the top line.
nonisolated enum ScoreNotation {
    enum Accidental: String {
        case sharp = "♯", flat = "♭", natural = "♮", doubleSharp = "𝄪", doubleFlat = "𝄫"

        /// The sign for semitones above the letter, -2 to 2.
        init(alteration: Int) {
            self = switch alteration {
            case 2...: .doubleSharp
            case 1: .sharp
            case 0: .natural
            case -1: .flat
            default: .doubleFlat
            }
        }
    }

    struct NoteShape: Equatable {
        var isFilled = true
        var hasStem = true
        var flags = 0
        var isDotted = false
        var isDoubleDotted = false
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

    static func signatureSteps(of key: Key, hand: ScoreEvent.Hand) -> [Int] { signatureSteps(of: key, clef: Clef(hand)) }

    /// Steps of the key signature signs, in drawing order. In bass clef they sit two steps lower than in treble.
    static func signatureSteps(of key: Key, clef: Clef) -> [Int] {
        let count = signatureCount(of: key)
        let treble = count > 0 ? [8, 5, 9, 6, 3, 7, 4] : [4, 7, 3, 6, 2, 5, 1]
        return treble.prefix(abs(count)).map { clef == .treble ? $0 : $0 - 2 }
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

    /// A note by its given name, like "Eb" or "F##". nil when the name does not fit the key.
    static func spelling(of midi: Int, named name: String) -> (diatonic: Int, alteration: Int)? {
        guard let letter = name.first.flatMap({ letterIndices[$0] }), let alteration = ["": 0, "#": 1, "##": 2, "b": -1, "bb": -2][name.dropFirst()] else { return nil }
        let natural = midi - alteration
        guard Note.pitchClass(natural) == letterPitchClasses[letter] else { return nil }
        return (natural / 12 * 7 + letter, alteration)
    }

    /// The line or space of a key, spelled in `key`.
    static func step(of midi: Int, hand: ScoreEvent.Hand, in key: Key) -> Int { step(of: midi, clef: Clef(hand), in: key) }

    static func step(of midi: Int, clef: Clef, in key: Key) -> Int { step(ofDiatonic: spelling(of: midi, in: key).diatonic, clef: clef) }

    /// Bottom lines: E4 (diatonic 37) in treble, G2 (diatonic 25) in bass.
    private static func step(ofDiatonic diatonic: Int, clef: Clef) -> Int { diatonic - (clef == .treble ? 37 : 25) }

    /// Writes the events of one staff in one bar, in the order they start. A sign is drawn when a note differs from the key
    /// signature, or from an earlier note on the same line or space in this bar. A tied note never repeats its sign.
    /// Each event's notes come back sorted from low to high.
    /// `chords` and the next notes steer the spelling of black keys, see `spelling`. The next note of an event is the first
    /// untied event after it in its voice, in `events` or else in `following`: the later events, over the bar line.
    static func written(_ events: [ScoreEvent], in key: Key, chords: [ScoreChord] = [], following: [ScoreEvent] = [],
                        clef: (ScoreEvent) -> Clef = { Clef($0.writtenStaff) }) -> [[WrittenNote]] {
        let signature = signature(of: key)
        var barAlterations: [Int: Int] = [:]
        return events.enumerated().map { index, event in
            let chord = chords.last { $0.start <= event.start }?.name
            let isNext = { (next: ScoreEvent) in !next.isTied && next.isInVoice(of: event) }
            let next = (events[(index + 1)...].first(where: isNext) ?? following.first(where: isNext))?.midi ?? []
            let names = event.names.flatMap { $0.count == event.midi.count ? $0 : nil }
            return event.midi.indices.sorted { event.midi[$0] < event.midi[$1] }.map { index in
                let midi = event.midi[index]
                let (diatonic, alteration) = names.flatMap { spelling(of: midi, named: $0[index]) } ?? spelling(of: midi, in: key, chord: chord, next: next)
                let expected = barAlterations[diatonic] ?? signature[diatonic % 7]
                let step = step(ofDiatonic: diatonic, clef: clef(event))
                // A tie over the bar line keeps its sign, but only for that note.
                if !event.isTied { barAlterations[diatonic] = alteration }
                return WrittenNote(step: step, accidental: alteration == expected || event.isTied ? nil : Accidental(alteration: alteration))
            }
        }
    }

    static func ledgerSteps(for step: Int) -> [Int] {
        if step < 0 { return Array(stride(from: -2, through: step, by: -2)) }
        if step > topLine { return Array(stride(from: topLine + 2, through: step, by: 2)) }
        return []
    }

    /// `beats` as written, see `WrittenLength`.
    static func shape(forBeats beats: Double) -> NoteShape {
        let flags = beats >= 1 ? 0 : beats >= 0.5 ? 1 : beats >= 0.25 ? 2 : beats >= 0.125 ? 3 : 4
        let undotted = beats >= 4 ? 4 : beats >= 2 ? 2 : pow(0.5, Double(flags))
        return NoteShape(isFilled: beats < 2, hasStem: beats < 4, flags: flags, isDotted: beats / undotted >= 1.5, isDoubleDotted: beats / undotted >= 1.75)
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
        barWeight(staves: [starts], barStart: barStart, beatsPerBar: beatsPerBar, accidentalColumns: accidentalColumns)
    }

    /// With the starts of each staff apart: notes on different staves can stand closer, like in three against four.
    static func barWeight(staves: [[Double]], barStart: Double, beatsPerBar: Double, accidentalColumns: Int = 0) -> Double {
        let columns = columns(starts: staves.flatMap { $0 }, barStart: barStart, beatsPerBar: beatsPerBar)
        let smallestGap = { (starts: [Double]) -> Double in
            let places = Set(starts).compactMap { columns[$0] }.sorted() + [1]
            return zip(places, places.dropFirst()).map { $1 - $0 }.min() ?? 1
        }
        let needed = (staves.map { 2.4 / smallestGap($0) } + [1 / smallestGap(staves.flatMap { $0 })]).max() ?? 0
        guard needed.isFinite, !columns.isEmpty else { return minBarWeight }
        return max(minBarWeight, 2.5 + needed + Double(accidentalColumns))
    }

    /// How much smaller the music is drawn so that its widest bar fits `room` staff spaces, from 0.7 to 1.
    /// Notes can stand a little closer than they want to before that.
    static func shrink(weights: [Double], room: Double) -> Double {
        guard let widest = weights.max(), room > 0 else { return 1 }
        return min(1, max(0.7, room / (widest * 0.75)))
    }

    /// Breaks bars (1-based) into lines that fit `room` staff spaces, including the header at each start.
    /// Work backwards so an extra bar on this line can't strand a single bar on the next one.
    static func lines(weights: [Double], room: Double, breaks: Set<Int> = [], barsPerLine: Int? = nil,
                      header: (Int) -> Double = { _ in 0 }) -> [ClosedRange<Int>] {
        guard !weights.isEmpty else { return [1...1] }
        typealias Cost = (singleBars: Int, lines: Int, phraseBreaks: Int)
        var costs: [Cost] = Array(repeating: (0, 0, 0), count: weights.count + 1)
        var ends = Array(repeating: 0, count: weights.count)
        for first in weights.indices.reversed() {
            var used = header(first + 1)
            for last in first..<weights.count {
                if last > first && (breaks.contains(last + 1) || last - first >= (barsPerLine ?? weights.count)) { break }
                used += weights[last]
                // A bar wider than the page still gets a line of its own.
                if last > first && used > room { break }
                let rest = costs[last + 1]
                let phraseBreak = last + 1 == weights.count || breaks.contains(last + 2) || (last + 1).isMultiple(of: 4) ? 0 : 1
                let cost: Cost = (rest.singleBars + (first == last ? 1 : 0), rest.lines + 1, rest.phraseBreaks + phraseBreak)
                // Prefer a full line when two arrangements are otherwise equally good.
                if last == first || cost <= costs[first] {
                    costs[first] = cost
                    ends[first] = last + 1
                }
            }
        }
        var lines: [ClosedRange<Int>] = []
        var first = 0
        while first < weights.count {
            lines.append((first + 1)...ends[first])
            first = ends[first]
        }
        return lines
    }

    /// How far a beam rises from its first stem to its last, in spaces: a quarter of the interval in steps,
    /// at most one space and less over a narrow group. Flat when the notes go up and down.
    static func beamRise(steps: [Int], width: Double) -> Double {
        guard let first = steps.first, let last = steps.last, steps == steps.sorted() || steps == steps.sorted(by: >) else { return 0 }
        let limit = min(1, width / 8)
        return min(max(Double(last - first) / 4, -limit), limit)
    }

    /// Index ranges of `events` (one hand, one bar, sorted by start) that share a beam: eighths and shorter notes
    /// that follow each other without a rest inside one beat. `beatLength` is 1 in x/4 time, 1.5 in x/8 and 0.75 in x/16.
    static func beamGroups(_ events: [ScoreEvent], barStart: Double, beatLength: Double) -> [Range<Int>] {
        var groups: [Range<Int>] = []
        var first = 0
        let beat = { (event: ScoreEvent) in Int(((event.start - barStart) / beatLength + BeatGrid.tolerance).rounded(.down)) }
        for index in events.indices {
            let isLast = index == events.count - 1
            let joinsNext = !isLast && events[index].written.beats < 1 && events[index + 1].written.beats < 1
                && abs(events[index + 1].start - events[index].end) < BeatGrid.tolerance && beat(events[index]) == beat(events[index + 1])
            if !joinsNext {
                if index > first { groups.append(first..<index + 1) }
                first = index + 1
            }
        }
        return groups
    }

    /// Rests that fill the gaps of one staff in one bar, where none of its voices sounds.
    /// A fully empty bar gets one whole rest, whatever the time signature.
    /// In x/8 time a rest never crosses a dotted-quarter beat, so 6/8 shows dotted quarter rests, not a half rest.
    static func rests(between events: [ScoreEvent], barStart: Double, beatsPerBar: Double, compound: Bool = false) -> [ScoreLayout.Rest] {
        guard !events.isEmpty else { return [ScoreLayout.Rest(start: barStart, beats: beatsPerBar)] }
        var rests: [ScoreLayout.Rest] = []
        var cursor = barStart
        for (start, end) in events.sorted(by: { $0.start < $1.start }).map({ ($0.start, $0.end) }) + [(barStart + beatsPerBar, 0)] {
            // Less than a 64th is the rounding of a group like 11 notes in a beat.
            while start - cursor > 0.06 {
                let gap = start - cursor
                if let rest = tupletRest(at: cursor, gap: gap) {
                    rests.append(rest)
                } else {
                    var room = compound ? min(gap, 1.5 - (cursor - barStart).truncatingRemainder(dividingBy: 1.5)) : gap
                    // After a sixteenth or shorter, a short rest first fills up the half beat.
                    let offBeat = (cursor - barStart).truncatingRemainder(dividingBy: 0.5)
                    if offBeat > BeatGrid.tolerance { room = min(room, 0.5 - offBeat) }
                    let lengths = compound ? [1.5, 1, 0.5, 0.25, 0.125, 0.0625] : [4, 2, 1, 0.5, 0.25, 0.125, 0.0625]
                    guard let length = lengths.first(where: { $0 <= room + BeatGrid.tolerance }) else { break }
                    rests.append(ScoreLayout.Rest(start: cursor, beats: length))
                }
                cursor = BeatGrid.snap(cursor + rests.last!.beats)
            }
            cursor = max(cursor, end)
        }
        return rests
    }

    /// The rest at `start` when the gap begins or ends inside a group of 3, 5, 7 or 9, like the rest in a triplet.
    private static func tupletRest(at start: Double, gap: Double) -> ScoreLayout.Rest? {
        let isPlain = { (beat: Double) in abs(beat * 16 - (beat * 16).rounded()) < BeatGrid.tolerance * 16 }
        guard !isPlain(start) || !isPlain(start + gap) else { return nil }
        // The part of the gap up to the next beat, or after the last one, belongs to the group.
        let nextBeat = (start + BeatGrid.tolerance).rounded(.down) + 1
        if isPlain(start), start + gap > nextBeat + BeatGrid.tolerance {
            return ScoreLayout.Rest(start: start, beats: nextBeat - start)
        }
        for tuplet in [[3, 2], [5, 4], [7, 4], [9, 8]] {
            let ratio = Double(tuplet[0]) / Double(tuplet[1])
            guard let length = [2, 1, 0.5, 0.25, 0.125, 0.0625].first(where: { $0 <= gap * ratio + BeatGrid.tolerance }),
                  isPlain(gap * ratio) else { continue }
            return ScoreLayout.Rest(start: start, beats: BeatGrid.snap(length / ratio), tuplet: tuplet)
        }
        return nil
    }

    /// The notes and rests of one voice that share a group sign like the 3 of a triplet, in the order they start.
    /// A group ends where its notes add up to a plain length again.
    static func tuplets(events: [ScoreEvent], rests: [ScoreLayout.Rest], beams: [Range<Int>]) -> [ScoreLayout.Tuplet] {
        typealias Member = (start: Double, end: Double, written: WrittenLength, event: Int?)
        let members: [Member] = (events.enumerated().map { ($1.start, $1.end, $1.written, $0) } + rests.map { ($0.start, BeatGrid.snap($0.start + $0.beats), $0.written, nil) })
            .sorted { $0.start < $1.start }
        var groups: [ScoreLayout.Tuplet] = [], open: [Member] = []
        for member in members {
            if let last = open.last, last.written.tuplet != member.written.tuplet || abs(last.end - member.start) > BeatGrid.tolerance { open = [] }
            guard let tuplet = member.written.tuplet else { continue }
            open.append(member)
            let length = member.end - open[0].start, unit = open.map(\.written.beats).min()!
            let isPlain = abs(length * 16 - (length * 16).rounded()) < BeatGrid.tolerance * 16
            guard isPlain, length > unit * Double(tuplet[1]) - BeatGrid.tolerance else { continue }
            let indices = open.compactMap(\.event)
            if let first = indices.first, let last = indices.last {
                let isBeamed = indices.count == open.count && beams.contains { $0.contains(first) && $0.contains(last) }
                groups.append(ScoreLayout.Tuplet(number: tuplet[0], start: open[0].start, lastStart: member.start, events: first..<last + 1, isBeamed: isBeamed))
            }
            open = []
        }
        return groups
    }
}

/// Everything a score needs to be drawn, prepared once: the drawing asks for it on every frame.
nonisolated struct ScoreLayout {
    struct System {
        let bars: ClosedRange<Int>
        let spacing: CGFloat
    }

    /// The distance from the left edge to the music, in staff spaces. Only the first line
    /// and a change of meter need the time signature. A key signature repeats on every line.
    func headerSpaces(before bar: Int) -> Double {
        let signs = abs(ScoreNotation.signatureCount(of: score.keySignature(ofBar: bar)))
        return (showsTime(before: bar) ? 10 : 7) + Double(signs)
    }

    func showsTime(before bar: Int) -> Bool {
        bar == 1 || score.timeSignature(ofBar: bar) != score.timeSignature(ofBar: bar - 1)
    }

    /// Allow a small adjustment to fit a fuller line. An unusually dense bar can shrink
    /// further on its own without making every other line of the piece smaller.
    func systems(width: CGFloat, spacing: CGFloat, barsPerLine: Int? = nil) -> [System] {
        let available = Double(width - 1)
        let minimum = min(spacing, max(6, spacing * 0.75))
        let room = available / Double(minimum)
        let lines = ScoreNotation.lines(weights: weights, room: room, breaks: score.changeBars,
                                        barsPerLine: barsPerLine, header: headerSpaces)
        return lines.map { bars in
            let weight = weights[(bars.lowerBound - 1)..<bars.upperBound].reduce(0, +)
            let fit = CGFloat(available / (headerSpaces(before: bars.lowerBound) + weight))
            return System(bars: bars, spacing: min(spacing, max(spacing * 0.56, fit)))
        }
    }

    struct Rest: Equatable {
        let start: Double
        /// How long it lasts.
        let beats: Double
        var tuplet: [Int]? = nil

        var written: WrittenLength { WrittenLength(beats: beats, tuplet: tuplet) }
    }

    /// Notes under one number, like the 3 of a triplet.
    struct Tuplet: Equatable {
        let number: Int
        /// Where the first and the last note or rest of the group start.
        let start: Double
        let lastStart: Double
        let events: Range<Int>
        /// One beam joins the whole group, so the number needs no bracket.
        let isBeamed: Bool
    }

    /// One voice on one staff in one bar.
    struct Voice {
        var events: [ScoreEvent] = []
        var written: [[ScoreNotation.WrittenNote]] = []
        var rests: [Rest] = []
        var beams: [Range<Int>] = []
        var tuplets: [Tuplet] = []
        /// Set where the staff has more than one voice in the bar: the stems of the upper one go up, of the lower one down.
        var stemUp: Bool?
        /// How far each event moves to the right, in staff spaces, to stand clear of another voice.
        var shifts: [Double] = []
        /// Which notes of each event go on from the ones before.
        var held: [[Bool]] = []
        /// The events whose keys stay down after their written length.
        var ringing: Set<Int> = []
        /// The ties that end at each event, by note.
        var ties: [[Int: Tie]] = []
        /// The notes of each event that are tied into a later bar, and whether that tie goes above.
        var tiedOnward: [[Int: Bool]] = []

        /// The direction of the stem of an event. A beam gives its whole group one direction.
        func stemUp(at index: Int) -> Bool {
            if let stemUp { return stemUp }
            let group = written[beams.first { $0.contains(index) } ?? index..<index + 1]
            return (group.compactMap(\.first?.step).min() ?? 0) + (group.compactMap(\.last?.step).max() ?? 0) < ScoreNotation.topLine
        }

        /// Where the heads of an event stand beside its stem, in staff spaces.
        func headOffsets(at index: Int) -> [Double] { ScoreNotation.headOffsets(steps: written[index].map(\.step), stemUp: stemUp(at: index)) }
    }

    /// A curve from an earlier note to the same note.
    struct Tie: Equatable {
        /// Where the earlier note starts, and how far from its column the head with its dot stands, in staff spaces.
        let start: Double
        let offset: Double
        let above: Bool
    }

    let score: Score
    /// By bar, index 0 is bar 1. Each bar has at least one voice, which holds the rests.
    private var staves: [ScoreEvent.Hand: [[Voice]]]
    /// Start beats in each bar and the offset of each, see `ScoreNotation.columns`.
    private(set) var columns: [[Double: Double]]
    private(set) var weights: [Double]
    /// Room the signs before the notes at a start beat need, in staff spaces from the column.
    private var leads: [ScoreEvent.Hand: [Double: Double]] = [.right: [:], .left: [:]]

    init(score: Score) {
        self.score = score
        let barCount = max(score.barCount, 1)
        columns = []
        weights = []
        staves = [:]
        let sorted = score.events.sorted { ($0.start, $0.voiceNumber) < ($1.start, $1.voiceNumber) }
        var byBar: [[ScoreEvent]] = Array(repeating: [], count: barCount)
        for event in sorted { byBar[min(max(score.bar(atBeat: event.start), 1), barCount) - 1].append(event) }
        let tiedNotes = Set(sorted.filter(\.isTied).flatMap { event in event.midi.map { NoteStart(hand: event.hand, midi: $0, start: event.start) } })
        for staff in [ScoreEvent.Hand.right, .left] {
            staves[staff] = (1...barCount).map { bar in
                let inBar = byBar[bar - 1].filter { $0.writtenStaff == staff }
                let following = bar < barCount ? byBar[bar].filter { $0.writtenStaff == staff } : []
                let signature = score.timeSignature(ofBar: bar), barStart = score.startBeat(ofBar: bar)
                let written = ScoreNotation.written(inBar, in: score.keySignature(ofBar: bar), chords: score.chords ?? [], following: following) {
                    score.clef(of: staff, atBeat: $0.start)
                }
                // The upper voice first: the right hand over the left where they share the staff.
                let order = { (event: ScoreEvent) in (event.hand == .right ? 0 : 10) + [1: 0, 3: 1, 2: 2][event.voiceNumber, default: 0] }
                let notes = zip(inBar, written).map { Shown(event: $0, notes: $1) }
                let shown = [ScoreEvent.Hand.right, .left].flatMap { hand in
                    Self.readable(notes.filter { $0.event.hand == hand }) { tiedNotes.contains(NoteStart(hand: hand, midi: $0, start: $1.end)) }
                }
                let keys = Set(shown.map { order($0.event) }).sorted()
                var voices = keys.map { key in
                    let shown = shown.filter { order($0.event) == key }
                    var voice = Voice(events: shown.map(\.event), written: shown.map(\.notes), held: shown.map(\.held),
                                      ringing: Set(shown.indices.filter { shown[$0].rings }))
                    voice.beams = ScoreNotation.beamGroups(voice.events, barStart: barStart, beatLength: signature[1] >= 8 ? 12 / Double(signature[1]) : 1)
                    voice.shifts = Array(repeating: 0, count: shown.count)
                    return voice
                }
                if voices.isEmpty { voices = [Voice()] }
                if voices.count > 1 {
                    let last = voices.count - 1
                    for index in voices.indices { voices[index].stemUp = index < last }
                    for index in 1...last { voices[index].avoid(voices[..<index]) }
                }
                // A hand that writes on the other staff is not resting on its own.
                let sounding = byBar[bar - 1].filter { $0.writtenStaff == staff || $0.hand == staff }
                voices[0].rests = ScoreNotation.rests(between: sounding, barStart: barStart, beatsPerBar: score.beatsPerBar(ofBar: bar), compound: signature[1] == 8)
                for index in voices.indices {
                    voices[index].tuplets = ScoreNotation.tuplets(events: voices[index].events, rests: voices[index].rests, beams: voices[index].beams)
                }
                return voices
            }
        }
        findTies(in: sorted)
        for bar in 1...barCount { place(bar: bar) }
    }

    private struct NoteStart: Hashable {
        let hand: ScoreEvent.Hand
        let midi: Int
        let start: Double
    }

    /// Joins each held note with the drawn note it goes on from, also over notes that are left out, see `readable`.
    private mutating func findTies(in events: [ScoreEvent]) {
        var places: [NoteStart: (staff: ScoreEvent.Hand, bar: Int, voice: Int, event: Int, note: Int)] = [:]
        for (staff, bars) in staves {
            for (bar, voices) in bars.enumerated() {
                for (number, voice) in voices.enumerated() {
                    staves[staff]![bar][number].ties = voice.events.map { _ in [:] }
                    staves[staff]![bar][number].tiedOnward = voice.events.map { _ in [:] }
                    for (index, event) in voice.events.enumerated() {
                        for (note, midi) in event.midi.sorted().enumerated() {
                            places[NoteStart(hand: event.hand, midi: midi, start: event.start)] = (staff, bar, number, index, note)
                        }
                    }
                }
            }
        }
        // A key can end once at a beat only, so its last note before is known by its end.
        var before: [NoteStart: Double] = [:]
        for event in events { for midi in event.midi { before[NoteStart(hand: event.hand, midi: midi, start: event.end)] = event.start } }
        for (key, end) in places {
            let voice = staves[end.staff]![end.bar][end.voice]
            guard voice.held[end.event][end.note] else { continue }
            var start = before[key]
            while let earlier = start, places[NoteStart(hand: key.hand, midi: key.midi, start: earlier)] == nil {
                start = before[NoteStart(hand: key.hand, midi: key.midi, start: earlier)]
            }
            guard let start, start < key.start, let origin = places[NoteStart(hand: key.hand, midi: key.midi, start: start)] else { continue }
            let from = staves[origin.staff]![origin.bar][origin.voice]
            let heads = voice.written[end.event].count, step = voice.written[end.event][end.note].step
            // The notes of a roll rise to their chord, so the room is under them.
            let isRolled = heads > 1 && from.written[origin.event].count < heads && voice.stemUp == nil && from.events[origin.event].beats < 0.5
            let above = !isRolled && (voice.stemUp ?? (heads > 1 ? end.note * 2 >= heads : step >= ScoreNotation.topLine / 2))
            // The curve starts after the dots, which stand past all heads.
            let offsets = from.headOffsets(at: origin.event), isDotted = ScoreNotation.shape(forBeats: from.events[origin.event].written.beats).isDotted
            let offset = from.shifts[origin.event] + (isDotted ? max(offsets.max() ?? 0, 0) + 0.75 : offsets[origin.note])
            staves[end.staff]![end.bar][end.voice].ties[end.event][end.note] = Tie(start: start, offset: offset, above: above)
            if origin.bar < end.bar { staves[origin.staff]![origin.bar][origin.voice].tiedOnward[origin.event][origin.note] = above }
        }
    }

    /// Spaces the columns of a bar like `ScoreNotation.columns`, and moves those apart whose heads, signs, dots or clefs would touch.
    private mutating func place(bar: Int) {
        let barStart = score.startBeat(ofBar: bar), beatsPerBar = score.beatsPerBar(ofBar: bar), barEnd = barStart + beatsPerBar
        let hands = [ScoreEvent.Hand.right, .left]
        let both = hands.map { voices(bar: bar, staff: $0) }
        let starts = both.map { $0.flatMap { $0.events.map(\.start) + $0.rests.map(\.start) } }
        let width = ScoreNotation.barWeight(staves: starts, barStart: barStart, beatsPerBar: beatsPerBar) - 2.5
        let natural = ScoreNotation.columns(starts: starts.flatMap { $0 }, barStart: barStart, beatsPerBar: beatsPerBar)
        // The room each start needs on both sides of its column, by staff.
        var room = hands.map { _ in [Double: (left: Double, right: Double)]() }
        for (staff, voices) in both.enumerated() {
            for voice in voices {
                for index in voice.events.indices {
                    let sides = voice.sides(at: index), start = voice.events[index].start, known = room[staff][start]
                    room[staff][start] = (max(known?.left ?? 0, sides.left), max(known?.right ?? 0, sides.right))
                }
                for rest in voice.rests where room[staff][rest.start] == nil && rest.beats < beatsPerBar { room[staff][rest.start] = (0.6, 0.6) }
            }
            for (start, sides) in room[staff] { leads[hands[staff]]![start] = sides.left }
            for clef in score.clefs ?? [] where clef.hand == hands[staff] && clef.start > barStart && clef.start < barEnd { room[staff][clef.start]?.left += 3 }
        }
        var places: [Double: Double] = [:], shift = 0.0
        for start in natural.keys.sorted() {
            // The first notes stand two spaces after the bar line.
            var place = natural[start]! * width + shift
            for staff in room.indices {
                guard let left = room[staff][start]?.left else { continue }
                let before = room[staff].filter { $0.key < start }.compactMap { other in places[other.key].map { $0 + other.value.right } }.max()
                place = max(place, before.map { $0 + left + 0.2 } ?? left - 1.8)
            }
            places[start] = place
            shift = place - natural[start]! * width
        }
        var end = width + shift
        for staff in room.indices {
            let clef: Double = (score.clefs ?? []).contains { $0.hand == hands[staff] && $0.start == barEnd } ? 1.9 : -0.3
            for (start, sides) in room[staff] { end = max(end, (places[start] ?? 0) + sides.right + clef) }
        }
        columns.append(places.mapValues { $0 / end })
        weights.append(max(ScoreNotation.minBarWeight, end + 2.5))
    }

    /// The room signs, dots and heads take to the left of the column at `start`, in staff spaces.
    func lead(at start: Double, staff: ScoreEvent.Hand) -> Double { leads[staff]?[start] ?? 0.6 }

    /// The voices on a staff, the upper one first. Never empty for a bar of the score.
    func voices(bar: Int, staff: ScoreEvent.Hand) -> [Voice] {
        let bars = staves[staff] ?? []
        return bars.indices.contains(bar - 1) ? bars[bar - 1] : [Voice()]
    }

    /// The upper voice on the staff of `hand`.
    func voice(bar: Int, hand: ScoreEvent.Hand) -> Voice { voices(bar: bar, staff: hand)[0] }

    /// The lowest and highest step the notes of a voice reach with their stems and fingering.
    private func reach(of part: Voice, staff: ScoreEvent.Hand) -> (low: Int, high: Int)? {
        let fingersAbove = part.stemUp ?? (staff == .right)
        var reach: (low: Int, high: Int)?
        for (index, event) in part.events.enumerated() {
            // A beam gives the whole group one stem direction and reaches past its outer notes.
            let range = part.beams.first { $0.contains(index) } ?? index..<index + 1, group = part.written[range]
            guard let low = group.compactMap(\.first?.step).min(), let high = group.compactMap(\.last?.step).max() else { continue }
            let hasStem = ScoreNotation.shape(forBeats: event.written.beats).hasStem, stemUp = part.stemUp(at: index)
            // Same positions as the drawing: a stem is seven steps, longer for 32nds and 64ths, a group number takes three more, and
            // fingering sits two steps past the stem or head.
            let shortest = part.beams.first { $0.contains(index) }.flatMap { part.events[$0].map(\.written.beats).min() } ?? event.written.beats
            // A sign under the beam moves the beam away, too.
            let hasSignUnderBeam = part.written[range.dropFirst()].contains { (stemUp ? $0.last : $0.first)?.accidental != nil }
            let stem = (hasStem ? 7 : 0) + (hasSignUnderBeam ? 3 : 0) + (shortest < 0.125 ? 3 : shortest < 0.25 ? 2 : 0) + (part.tuplets.contains { $0.events.contains(index) } ? 3 : 0)
            var top = stemUp ? high + stem : high, bottom = stemUp ? low : low - stem
            if event.finger != nil {
                if fingersAbove { top = max(ScoreNotation.topLine + 2, top + 2) } else { bottom = min(-2, bottom - 2) }
            }
            for (note, above) in Array(part.ties[index].mapValues(\.above)) + Array(part.tiedOnward[index]) {
                let step = part.written[index][note].step
                if above { top = max(top, step + 3) } else { bottom = min(bottom, step - 3) }
            }
            reach = (min(reach?.low ?? bottom, bottom), max(reach?.high ?? top, top))
        }
        return reach
    }

    private func reach(bar: Int, staff: ScoreEvent.Hand) -> (low: Int, high: Int)? {
        let reaches = voices(bar: bar, staff: staff).compactMap { reach(of: $0, staff: staff) }
        return reaches.isEmpty ? nil : (reaches.map(\.low).min()!, reaches.map(\.high).max()!)
    }

    /// The step a bar number inside a line stands on: over the staff, and over the first notes of the bar with their signs and ties.
    func numberStep(ofBar bar: Int) -> Double {
        let start = score.startBeat(ofBar: bar)
        return voices(bar: bar, staff: .right).reduce(12.2) { result, voice in
            guard let index = voice.events.firstIndex(where: { $0.start == start }) else { return result }
            let notes = voice.written[index].enumerated().map { note, written in
                Double(written.step) + (voice.ties[index][note]?.above == true ? 3.2 : written.accidental != nil ? 3 : 1.5)
            }
            return max(result, notes.max() ?? 0)
        }
    }

    /// Spaces a line of these bars needs on top of its usual height, so notes far above or below the staves,
    /// with their stems and fingering, stay clear of the next line.
    func extraSpaces(bars: ClosedRange<Int>) -> (above: Double, below: Double) {
        // The number of the first bar stands at the start of the line, next to the clef.
        let numbers = bars.dropFirst().map { Int(numberStep(ofBar: $0).rounded(.up)) + 1 }
        let top = max(ScoreNotation.topLine + 6, (bars.compactMap { reach(bar: $0, staff: .right)?.high }.max() ?? 0) + 1, numbers.max() ?? 0)
        let bottom = min(-6, (bars.compactMap { reach(bar: $0, staff: .left)?.low }.min() ?? 0) - 1)
        return (Double(top - ScoreNotation.topLine - 6) / 2, Double(-6 - bottom) / 2)
    }

    /// Spaces the staves of a line move apart, so low notes of the upper staff stay clear of high notes of the lower one.
    func extraSpaceBetween(bars: ClosedRange<Int>) -> Double {
        // The bottom line of the upper staff is 17 steps above the one of the lower staff.
        bars.map { bar in
            let low = min(reach(bar: bar, staff: .right)?.low ?? 0, 0), high = max(reach(bar: bar, staff: .left)?.high ?? 0, ScoreNotation.topLine)
            return Double(max(high + 1 - (low + 17), 0)) / 2
        }.max() ?? 0
    }
}

private nonisolated extension ScoreLayout.Voice {
    /// The room an event takes on both sides of its column, in staff spaces.
    func sides(at index: Int) -> (left: Double, right: Double) {
        let notes = written[index], offsets = headOffsets(at: index), shape = ScoreNotation.shape(forBeats: events[index].written.beats)
        let first = offsets.min() ?? 0, last = offsets.max() ?? 0
        let columns = ScoreNotation.signColumns(of: notes).compactMap { $0 }
        let hasLedger = notes.contains { !ScoreNotation.ledgerSteps(for: $0.step).isEmpty }
        let left = columns.max().map { 2.1 - first * 1.25 + Double($0) * 1.1 } ?? max(0.62 - first, hasLedger ? 1 : 0)
        let hasFlag = shape.flags > 0 && !beams.contains { $0.contains(index) }
        let dots = shape.isDoubleDotted ? 1.9 : shape.isDotted ? 1.35 : 0
        let right = max(last + max(0.62, dots), hasLedger ? 1 : 0, hasFlag ? 1.5 : 0)
        return (left - shifts[index], right + shifts[index])
    }

    /// Moves notes to the right that would touch a note of `others` that starts with them. Two voices on the same note share its
    /// head when it looks the same in both.
    mutating func avoid(_ others: ArraySlice<Self>) {
        for index in events.indices {
            for other in others {
                guard let beside = other.events.firstIndex(where: { $0.start == events[index].start }) else { continue }
                let steps = written[index].map(\.step), otherSteps = other.written[beside].map(\.step)
                guard let high = steps.last, let low = otherSteps.first, high >= low - 1 else { continue }
                let shape = ScoreNotation.shape(forBeats: events[index].written.beats), otherShape = ScoreNotation.shape(forBeats: other.events[beside].written.beats)
                let sharesHead = high == low && shape.isFilled == otherShape.isFilled && shape.isDotted == otherShape.isDotted && shape.hasStem == otherShape.hasStem
                if !sharesHead { shifts[index] = max(shifts[index], other.shifts[beside] + (shape.hasStem && otherShape.hasStem ? 1.25 : 1.7)) }
            }
        }
    }
}
