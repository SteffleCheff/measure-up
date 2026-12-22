import Foundation

/// Finds each thing of the learning map in a song. A thing without a rule here has no `found` in the map.
nonisolated struct DemandFinder {
    let reader: SongReader
    private(set) var found: [Thing.ID: Set<Int>] = [:]

    private var score: Score { reader.score }

    init(score: Score) {
        reader = SongReader(score: score)
        findNoteValues()
        findMetre()
        findKeys()
        findReading()
        findHands()
        findRuns()
        findChords()
        findHarmony()
        findCrossRhythms()
        findTheme()
        findSigns()
        // Once or twice in a long piece is a passing colour, not something to learn first.
        for thing in Self.passing where found[thing]?.count ?? 0 < max(2, reader.barCount / 20) { found[thing] = nil }
    }

    /// Things that a few notes can look like by chance.
    private static let passing = ["chromatic-harmony", "relative-minor", "seventh-chords", "colour-chords", "rich-chords", "voicing", "syncopation", "leaps"]

    private mutating func add(_ thing: Thing.ID, _ bars: some Sequence<Int>) {
        found[thing, default: []].formUnion(bars.lazy.filter { [count = reader.barCount] in (1...count).contains($0) })
    }

    private mutating func add(_ thing: Thing.ID, _ bar: Int) { add(thing, CollectionOfOne(bar)) }

    private mutating func add(_ thing: Thing.ID, _ run: SongReader.Run) { add(thing, reader.bars(from: run.start, to: run.end)) }

    private var allBars: ClosedRange<Int> { 1...reader.barCount }

    // MARK: Rhythm

    private mutating func findNoteValues() {
        for note in reader.notes {
            let written = note.written, bar = reader.bar(at: note.start)
            switch (written.tuplet?.first, written.beats) {
            case (3, _), (6, _): add("triplets", bar)
            case (nil, 1), (nil, 2), (nil, 4): add("quarters", bar)
            case (nil, 0.5): add("eighths", bar)
            case (nil, 1.5), (nil, 3), (nil, 6): add("dotted-notes", bar)
            case (nil, 0.75): add("dotted-eighths", bar)
            case (nil, ...0.25): add("sixteenths-groups", bar)
            default: break
            }
            // More notes in a beat than anyone counts one by one: ten and more, or an uneven group like 7 or 11.
            if let count = written.tuplet?.first, count >= 7, count != 8 { add("free-passages", bar) }
        }
        for event in score.events where event.isTied { add("rests-ties", reader.bar(at: event.start)) }
        // A rest: nobody plays for half a beat or more, or one hand has a gap inside a bar.
        for (_, moments) in reader.moments {
            var end = moments.first?.start ?? 0
            for moment in moments {
                if moment.start - end >= 0.25, reader.bar(at: end) == moment.bar { add("rests-ties", moment.bar) }
                end = max(end, moment.end)
            }
        }
        // An upbeat: the first note of the song comes before the first full bar.
        if let first = reader.notes.first, first.start > 0, first.start < score.beatsPerBar { add("upbeats", 1) }

        for (index, note) in reader.notes.enumerated() where note.written.tuplet == nil {
            let beat = reader.beat(at: note.start)
            // Between two beats, and still sounding on the next one for as long as it did before it.
            if beat.offset > 0, reader.sounding[index] >= (beat.length - beat.offset) * 2 - BeatGrid.tolerance,
               !reader.hasNote(at: note.start + beat.length - beat.offset, hand: note.hand) {
                add("syncopation", reader.bar(at: note.start))
            }
        }
        for run in reader.runs(steps: 1...12, count: 10) where run.notesPerSecond > 6 {
            // One gesture over a slow beat.
            let beats = run.end - run.start
            if Double(run.notes.count - 1) / max(beats, 0.01) >= 7.5 { add("free-passages", run) }
        }
    }

    private mutating func findMetre() {
        for bar in allBars {
            let signature = reader.timeSignature(ofBar: bar)
            if Score.isCompound(signature) || signature == [6, 4] || signature == [9, 4] {
                add("six-eight", bar)
            } else if [5, 7, 11].contains(signature[0]) || signature[1] >= 8 && signature[0] % 3 != 0 && signature[0] > 4 {
                add("odd-metres", bar)
            } else {
                add("three-four", bar)
            }
        }
    }

    /// Two notes in one hand against three in the other, and three against four, in the same beat.
    private mutating func findCrossRhythms() {
        var offsets: [Double: [ScoreEvent.Hand: Set<Int>]] = [:]
        for (hand, moments) in reader.moments {
            for moment in moments {
                let beat = reader.beat(at: moment.start)
                // In twelfths of the beat: a third is 4, a quarter is 3.
                let part = beat.offset / beat.length * 12
                offsets[BeatGrid.snap(moment.start - beat.offset), default: [:]][hand, default: []].insert(abs(part - part.rounded()) < 0.02 ? Int(part.rounded()) : -1)
            }
        }
        for (start, hands) in offsets {
            guard let right = hands[.right], let left = hands[.left] else { continue }
            for (one, other) in [(right, left), (left, right)] where one.isSuperset(of: [4, 8]) && one.isDisjoint(with: [2, 6, 10]) {
                if other.isDisjoint(with: [4, 8]), other.contains(6) {
                    add(other.isSuperset(of: [3, 6, 9]) ? "three-against-four" : "two-against-three", reader.bar(at: start))
                }
            }
        }
    }

    // MARK: Keys and reading

    private mutating func findKeys() {
        for bar in allBars {
            switch SongAnalysis.accidentals(of: reader.key(ofBar: bar)) {
            case 0: break
            case 1: add("keys-one", bar)
            case 2, 3: add("keys-two-three", bar)
            case 4: add("scales-four", bar)
            default: add("keys-five-more", bar)
            }
        }
        for change in score.changes ?? [] where change.key != nil && change.start > 0 { add("key-changes", reader.bar(at: change.start)) }
        for clef in score.clefs ?? [] { add("clef-changes", reader.bar(at: clef.start)) }
    }

    private mutating func findReading() {
        for note in reader.notes {
            let bar = reader.bar(at: note.start), key = reader.key(ofBar: bar), scale = Set(key.scale)
            if note.midi.contains(where: { !scale.contains($0 % 12) || ScoreNotation.spelling(of: $0, in: key).alteration != 0 }) { add("sharps-flats", bar) }
            let clef = score.clef(of: note.writtenStaff, atBeat: note.start)
            // Middle C has its own small line too, but everyone learns it on the first day.
            if note.midi.contains(where: { $0 != Note.middleC && !(-1...9).contains(ScoreNotation.step(of: $0, clef: clef, in: key)) }) { add("ledger-lines", bar) }
        }
        for voice in reader.voices {
            for (from, to) in zip(voice, voice.dropFirst()) where from.midi.count == 1 && to.midi.count == 1 && (1...4).contains(abs(to.midi[0] - from.midi[0])) {
                add("steps-skips", reader.bar(at: to.start))
            }
        }
    }

    // MARK: Hands

    private mutating func findHands() {
        let right = reader.moments[.right] ?? [], left = reader.moments[.left] ?? []
        let leftByStart = Dictionary(uniqueKeysWithValues: left.enumerated().map { ($1.start, $0) })
        add("both-staves", Set(right.map(\.bar)).intersection(left.map(\.bar)))

        // Mirror motion: both hands step at the same moments, in opposite directions.
        var mirrored: [Int] = []
        for (index, moment) in right.enumerated() {
            guard index > 0, let other = leftByStart[moment.start], other > 0, left[other - 1].start == right[index - 1].start,
                  let up = Self.step(from: right[index - 1], to: moment), let down = Self.step(from: left[other - 1], to: left[other]),
                  up * down < 0, abs(up) <= 4, abs(down) <= 4 else {
                mirrored = []
                continue
            }
            mirrored.append(moment.bar)
            if mirrored.count >= 3 { add("mirror-hands", mirrored) }
        }

        for (hand, moments) in reader.moments {
            var isStill: [Int: Bool] = [:]
            var position: ClosedRange<Int>?
            for moment in moments {
                let reach = moment.midi.first!...moment.midi.last!
                // The hand stays while all it plays fits under five fingers, with one of them stretched to a sixth.
                if let held = position {
                    let whole = min(held.lowerBound, reach.lowerBound)...max(held.upperBound, reach.upperBound)
                    if whole.count <= 10 {
                        position = whole
                        isStill[moment.bar] = isStill[moment.bar] ?? true
                    } else {
                        position = reach
                        isStill[moment.bar] = false
                    }
                } else {
                    (position, isStill[moment.bar]) = (reach, reach.count <= 10)
                }
                // An octave in one hand.
                if zip(moment.midi, moment.midi.dropFirst(1)).contains(where: { $1 - $0 == 12 }) || moment.midi.last! - moment.midi.first! == 12 { add("octaves", moment.bar) }
            }
            for (bar, isStill) in isStill { add(isStill ? "five-fingers" : "moving-position", bar) }
            for (from, to) in zip(moments, moments.dropFirst()) where to.wait < 1.5 {
                // How far the whole hand moves: nothing of the first note group is near the second.
                let distance = max(to.midi.first! - from.midi.last!, from.midi.first! - to.midi.last!)
                let middle = abs(to.midi.first! + to.midi.last! - from.midi.first! - from.midi.last!) / 2
                if distance > 12 || middle > 12 && distance > 7 { add("leaps", to.bar) }
            }
            findVoices(of: hand, moments: moments)
        }
    }

    /// The step of a hand that plays one note, then another.
    private static func step(from: SongReader.Moment, to: SongReader.Moment) -> Int? {
        from.midi.count == 1 && to.midi.count == 1 ? to.midi[0] - from.midi[0] : nil
    }

    private mutating func findVoices(of hand: ScoreEvent.Hand, moments: [SongReader.Moment]) {
        // Two voices in one hand: a note is held while another one of the same hand starts.
        var held: [Int: Int] = [:]
        let events = zip(reader.notes, reader.sounding).filter { $0.0.hand == hand }
        for (index, (note, sounding)) in events.enumerated() {
            for (later, _) in events[(index + 1)...] {
                guard later.start < note.start + sounding - BeatGrid.tolerance else { break }
                if later.start > note.start, !later.isInVoice(of: note) || later.midi != note.midi { held[reader.bar(at: later.start), default: 0] += 1 }
            }
        }
        let bars = held.filter { $0.value >= 2 }.map(\.key)
        add("two-voices", bars)
        // Three lines or more at once: two in this hand, and a line in the other one.
        let others = Dictionary(grouping: reader.moments[hand == .right ? .left : .right] ?? [], by: \.bar)
        add("voicing", bars.filter { held[$0]! >= 3 && others[$0]?.count ?? 0 >= 2 })
        // The top note sings over the rest of the chord: a tune in chords.
        let melody = Dictionary(grouping: moments, by: \.bar).filter { _, moments in
            moments.count >= 3 && moments.allSatisfy { $0.midi.count >= 3 } && Set(moments.map { $0.midi.last! }).count >= 3
        }
        add("voicing", melody.keys)
    }

    // MARK: Runs

    private mutating func findRuns() {
        let scales = reader.runs(steps: 1...2, count: 6).filter { run in !run.isChromatic }
        for run in scales {
            // Five fingers cover five notes of a scale. For a sixth, the thumb goes under or the hand crosses.
            add("thumb-under", run)
            if run.notes.count >= 8 { add("one-octave-scale", run) }
            if run.notes.count >= 14 { add("two-octave-scales", run) }
            if run.notes.count >= 22 { add("four-octave-scales", run) }
            if reader.isMinor(at: run.start) { add("minor-scales", run) }
        }
        for run in reader.runs(steps: 1...1, count: 5) { add("chromatic", run) }

        let chords = reader.runs(steps: 3...9, count: 3)
        for run in chords where Set(run.notes.map { $0.midi[0] % 12 }).count >= 3 {
            add("broken-chords", run)
            // Farther than the hand reaches, always the same way.
            if run.span > 14, run.notes.count >= 5 { add("arpeggios", run) }
            if Self.seventh(Set(run.notes.map { $0.midi[0] % 12 })) == true { add("sevenths-technique", run) }
        }
        // An accompaniment goes up and down in the notes of one chord, like C G E G.
        for voice in reader.voices {
            for start in stride(from: 0, to: max(0, voice.count - 3), by: 1) {
                let four = voice[start..<start + 4]
                guard four.allSatisfy({ $0.midi.count == 1 && $0.beats <= 1 }), four.last!.start - four.first!.start <= 3 else { continue }
                let steps = zip(four, four.dropFirst()).map { abs($1.midi[0] - $0.midi[0]) }
                if steps.allSatisfy({ (3...12).contains($0) }), Set(four.map { $0.midi[0] % 12 }).count == 3 { add("broken-chords", reader.bar(at: four.first!.start)) }
            }
        }

        for right in scales where right.hand == .right {
            for left in scales where reader.together(right, left, count: 5) {
                let bars = reader.bars(from: max(right.start, left.start), to: min(right.end, left.end))
                add("scales-both-hands", bars)
                let distances = Set(right.notes.compactMap { note in left.notes.first { $0.start == note.start }.map { abs(note.midi[0] - $0.midi[0]) % 12 } })
                if right.direction == left.direction, distances.isSubset(of: [3, 4]) || distances.isSubset(of: [8, 9]) { add("scales-thirds-sixths", bars) }
            }
        }
        let arpeggios = chords.filter { $0.span > 14 && $0.notes.count >= 5 }
        for right in arpeggios where right.hand == .right {
            for left in arpeggios where reader.together(right, left, count: 4) {
                add("arpeggios-both", reader.bars(from: max(right.start, left.start), to: min(right.end, left.end)))
            }
        }
        for run in scales + arpeggios where run.notes.count >= 8 && run.notesPerSecond >= 9 { add("all-keys-speed", run) }

        // Thirds and octaves one after the other in one hand.
        for run in reader.runs(steps: 1...2, count: 4, note: { $0.midi.count == 2 && [3, 4].contains($0.midi.max()! - $0.midi.min()!) ? $0.midi.min()! : nil })
            where run.notesPerSecond >= 3 { add("double-thirds", run) }
        for run in reader.runs(steps: 1...2, count: 5, note: { $0.midi.count == 2 && $0.midi.max()! - $0.midi.min()! == 12 ? $0.midi.min()! : nil })
            where run.notesPerSecond >= 3 { add("octave-scales", run) }
    }

    /// Whether four notes make a dominant or a diminished seventh.
    private static func seventh(_ notes: Set<Int>) -> Bool? {
        guard notes.count == 4 else { return nil }
        return notes.contains { root in
            [[0, 4, 7, 10], [0, 3, 6, 9]].contains { Set($0.map { (root + $0) % 12 }) == notes }
        }
    }

    // MARK: Chords

    private mutating func findChords() {
        for (_, moments) in reader.moments {
            var last: (chord: Chord, lowest: Int, start: Double)?
            for moment in moments where moment.midi.count >= 3 {
                add("first-chords", moment.bar)
                let notes = Set(moment.midi.map { $0 % 12 })
                if Self.seventh(notes) == true { add("sevenths-technique", moment.bar) }
                guard let chord = Chord.recognize(Set(moment.midi)), [.major, .minor].contains(chord.quality) else { continue }
                add("major-minor-chords", moment.bar)
                let isInverted = chord.bass != nil && chord.bass != chord.root
                if isInverted { add("inversions", moment.bar) }
                if let last, last.chord.root != chord.root, moment.start - last.start <= 4, abs(moment.midi[0] - last.lowest) <= 4,
                   isInverted || last.chord.bass != last.chord.root {
                    add("inversions-accompany", moment.bar)
                }
                last = (chord, moment.midi[0], moment.start)
            }
        }
    }

    private mutating func findHarmony() {
        let harmonies = reader.harmonies
        // A tune over a few chords tells nothing about harmony. One, four and five have to be there.
        let degrees = Set(harmonies.filter { $0.isOne || $0.isFive || $0.degree == 5 }.map(\.degree))
        for (index, harmony) in harmonies.enumerated() {
            let isMinor = harmony.key.mode == .minor
            if degrees.isSuperset(of: [0, 7]), harmony.isOne || harmony.isFive || harmony.degree == 5 && !harmony.quality.isSeventh { add("one-four-five", harmony.bar) }
            if harmony.isFive, harmony.quality == .dominant7 { add("five-seven", harmony.bar) }
            if !isMinor, harmony.degree == 9, [.minor, .minor7].contains(harmony.quality) { add("relative-minor", harmony.bar) }
            if isMinor, harmony.isFive { add("minor-harmony", harmony.bar) }
            if harmony.quality.isSeventh, harmony.quality != .dominant7 { add("seventh-chords", harmony.bar) }
            // A diminished chord of three notes is most often a V7 without its root.
            if [.diminished7, .halfDiminished, .augmented].contains(harmony.quality) || score.chords != nil && harmony.quality == .diminished { add("colour-chords", harmony.bar) }
            // Home after the fifth, where a phrase of four bars ends or the song does. Every tune ends like this, so it counts
            // only when both hands play chords.
            if index > 0, harmonies[index - 1].isFive, harmony.isOne, harmony.bar % 4 == 0 || harmony.bar == reader.barCount,
               [harmonies[index - 1].start, harmony.start].allSatisfy(reader.hasChordsInBothHands(at:)) { add("cadences", harmony.bar) }
            // The root itself is no note of the key: chords borrowed from far away.
            let scale = Set(harmony.key.scale + (isMinor ? [Note.pitchClass(harmony.key.tonic + 9), Note.pitchClass(harmony.key.tonic + 11)] : []))
            if !scale.contains(harmony.root), ![.diminished, .diminished7, .halfDiminished].contains(harmony.quality) { add("chromatic-harmony", harmony.bar) }
        }
        if score.chords != nil { return }
        // A ninth on top of a full seventh chord in the hands together.
        for (start, notes) in Dictionary(grouping: reader.notes, by: \.start) {
            let all = Set(notes.flatMap(\.midi)), classes = Set(all.map { $0 % 12 }), root = (all.min() ?? 0) % 12
            let steps = Set(classes.map { Note.pitchClass($0 - root) })
            if steps.contains(2), !steps.isDisjoint(with: [10, 11]), !steps.isDisjoint(with: [3, 4]), all.count >= 4 { add("rich-chords", reader.bar(at: start)) }
        }
    }

    // MARK: Voices of a fugue

    /// The theme opens the piece alone. Later it comes back in the other hand, higher or lower, while the first voice goes on.
    private mutating func findTheme() {
        guard let first = reader.notes.first, let voice = reader.voices.first(where: { $0.first == first }) else { return }
        let theme = voice.prefix(7)
        guard theme.count == 7, theme.allSatisfy({ $0.midi.count == 1 }) else { return }
        let end = theme.last!.start
        guard reader.notes.filter({ $0.start <= end }).count == 7 else { return }
        let rhythm = theme.map { BeatGrid.snap($0.start - first.start) }, shape = theme.map { $0.midi[0] - first.midi[0] }
        var entries: [ClosedRange<Int>] = []
        for voice in reader.voices {
            for index in voice.indices.dropLast(6) {
                let part = voice[index..<index + 7], start = part.first!.start
                guard start > first.start, part.allSatisfy({ $0.midi.count == 1 }) else { continue }
                let own = part.map { $0.midi[0] - part.first!.midi[0] }
                // An answer can change a step by one or two.
                if zip(part, rhythm).allSatisfy({ abs($0.start - start - $1) < BeatGrid.tolerance }), zip(own, shape).allSatisfy({ abs($0 - $1) <= 2 }) {
                    entries.append(reader.bars(from: start, to: part.last!.start))
                }
            }
        }
        let isInVoices = found["two-voices"]?.count ?? 0 >= reader.barCount / 4
        guard entries.count >= 3, isInVoices else { return }
        for bars in entries { add("fugue-voice", bars) }
    }

    // MARK: Signs

    private mutating func findSigns() {
        let marks = score.marks ?? [], pedals = marks.filter { $0.kind == .pedal }.sorted { $0.start < $1.start }
        let swells = marks.filter { [.crescendo, .diminuendo].contains($0.kind) }
        for mark in marks {
            let bars = reader.bars(from: mark.start, to: max(mark.start, (mark.end ?? mark.start) - BeatGrid.tolerance * 2))
            if mark.kind.isDynamic { add("loud-soft", bars) }
            if mark.kind.isOrnament { add("ornaments", bars) }
            switch mark.kind {
            case .slur:
                add("joined-short", bars)
                let length = (mark.end ?? mark.start) - mark.start
                if length >= 3 { add("phrases", bars) }
                if length >= 3, swells.contains(where: { $0.start < mark.end! && $0.end ?? $0.start > mark.start }) { add("shape-phrase", bars) }
            case .staccato: add("joined-short", bars)
            case .crescendo, .diminuendo: add("crescendo", bars)
            case .pedal: add("first-pedal", bars)
            default: break
            }
        }
        // A new pedal right where the last one ends.
        for (last, next) in zip(pedals, pedals.dropFirst()) where abs(next.start - (last.end ?? last.start)) <= 1 { add("pedal-harmony", reader.bar(at: next.start)) }
    }
}

nonisolated extension SongReader.Run {
    var isChromatic: Bool { zip(notes, notes.dropFirst()).allSatisfy { abs($1.midi[0] - $0.midi[0]) == 1 } }
}
