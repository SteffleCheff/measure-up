import Foundation

/// Sheet music for one piece: `Content/Scores/<id>.json`.
nonisolated struct Score: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var composer: String
    let arranger: String?
    let source: String
    /// Set when the edition the notes come from asks for credit, like "CC BY-SA 4.0". Shown in Settings under Song credits.
    var license: String? = nil
    /// A key name like "C", "G", "Bb" or "Am". See `Key(name:)`. The key at the start, see `key(ofBar:)`.
    let key: String
    /// [beats per bar, beat unit], e.g. [4, 4] or [3, 4]. The time signature at the start, see `timeSignature(ofBar:)`.
    let timeSignature: [Int]
    /// Quarter notes per minute at the start, see `tempo(atBeat:)`.
    let tempo: Int
    /// Chord names shown above the staff, each from its `start` until the next one.
    var chords: [ScoreChord]? = nil
    /// Where the key, time signature or tempo changes, in order.
    var changes: [ScoreChange]? = nil
    var events: [ScoreEvent]
    /// Only set on songs the learner imported.
    var importedAt: Date? = nil
    /// Imported songs only: true when the sheet music printed no tempo, so `tempo` is a guess.
    var guessedTempo: Bool? = nil
    /// Imported songs only: true when the sheet music had only a melody with chord names, and the app wrote the left hand.
    var generatedLeftHand: Bool? = nil
    /// Overrides the computed difficulty (1 to 4) of a song the formula gets wrong. See `SongAnalysis`.
    var difficulty: Double? = nil
    /// The stage of the learning map, 1 to 8: from a published list for a song of the app, set by the learner for an imported one.
    /// nil when the app has to estimate it. See `SongDemands`.
    var stage: Int? = nil
    /// Where a hand moves to the other clef, in order. Without one the right hand reads treble and the left hand bass.
    var clefs: [ScoreClef]? = nil
    /// Signs like loudness, slurs, dots, pedal and ornaments. They tell what a song teaches; playing ignores them.
    var marks: [ScoreMark]? = nil
    /// Where the phrases begin, read from the score by hand. nil when the app has to find them. See `phraseStarts()`.
    var phrases: [PhraseStart]? = nil
    /// Imported songs only: what the learner changed about the phrase starts. See `finalPhraseStarts()`.
    var phraseEdits: [PhraseEdit]? = nil

    /// By id only: a sonata movement has thousands of notes, and `PathProgress` looks up every song each time home appears.
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// In quarter-note beats, so 6/8 is 3. Of the first bar, see `beatsPerBar(ofBar:)`.
    var beatsPerBar: Double { Self.beats(in: timeSignature) }

    /// The song as if the other hand were not there. Chord names go too: a melody does not play the chords over it.
    func part(of hand: ScoreEvent.Hand) -> Score {
        var part = self
        part.events = events.filter { $0.hand == hand }
        part.clefs = clefs?.filter { $0.hand == hand }
        part.chords = nil
        return part
    }

    static func beats(in timeSignature: [Int]) -> Double { Double(timeSignature[0]) * 4 / Double(timeSignature[1]) }

    var barCount: Int { bar(atBeat: (events.map(\.end).max() ?? 0) - 0.001) }

    /// Each time signature with the beat and bar it starts at.
    private var meters: [(start: Double, bar: Int, timeSignature: [Int])] {
        (changes ?? []).reduce(into: [(0, 1, timeSignature)]) { meters, change in
            guard let signature = change.timeSignature, let last = meters.last else { return }
            meters.append((change.start, last.bar + Int(((change.start - last.start) / Self.beats(in: last.timeSignature)).rounded()), signature))
        }
    }

    /// 1-based, as in the contract: floor(start / beatsPerBar) + 1, counted on from each time signature change.
    func bar(atBeat beat: Double) -> Int {
        let meters = meters, meter = meters.last { $0.start <= beat } ?? meters[0]
        return meter.bar + Int(((beat - meter.start) / Self.beats(in: meter.timeSignature)).rounded(.down))
    }

    func startBeat(ofBar bar: Int) -> Double {
        let meters = meters, meter = meters.last { $0.bar <= bar } ?? meters[0]
        return meter.start + Double(bar - meter.bar) * Self.beats(in: meter.timeSignature)
    }

    func timeSignature(ofBar bar: Int) -> [Int] { meters.last { $0.bar <= bar }?.timeSignature ?? timeSignature }

    func beatsPerBar(ofBar bar: Int) -> Double { Self.beats(in: timeSignature(ofBar: bar)) }

    /// The clef on the staff of `hand` at `beat`.
    func clef(of hand: ScoreEvent.Hand, atBeat beat: Double) -> Clef {
        clefs?.last { $0.hand == hand && $0.start <= beat }?.clef ?? Clef(hand)
    }

    /// 6/8, 9/8, 12/8 and 9/16, where a beat is three eighths or three sixteenths.
    static func isCompound(_ timeSignature: [Int]) -> Bool { timeSignature[1] >= 8 && timeSignature[0] > 3 && timeSignature[0] % 3 == 0 }

    /// How far apart the metronome clicks in a bar, in quarter beats: on each beat, and on each eighth where the beat of a
    /// 6/8 is too slow to follow.
    func clickLength(ofBar bar: Int, tempo: TempoMap) -> Double {
        let signature = timeSignature(ofBar: bar)
        let unit = 4 / Double(signature[1])
        guard Self.isCompound(signature) else { return min(unit, 1) }
        return tempo.secondsPerBeat(at: startBeat(ofBar: bar)) * unit * 3 > 1.2 ? unit : unit * 3
    }

    func key(ofBar bar: Int) -> String {
        let start = startBeat(ofBar: bar)
        return changes?.last { $0.key != nil && $0.start <= start }?.key ?? key
    }

    /// C major when the name is unknown.
    func keySignature(ofBar bar: Int) -> Key { Key(name: key(ofBar: bar)) ?? Key(tonic: 0, mode: .major) }

    /// The bars that start with a new key or time signature. A new tempo alone starts no new line.
    var changeBars: Set<Int> { Set((changes ?? []).filter { $0.key != nil || $0.timeSignature != nil }.map { bar(atBeat: $0.start) }) }

    func events(inBars bars: ClosedRange<Int>, hands: Hands) -> [ScoreEvent] {
        events.filter { bars.contains(bar(atBeat: $0.start)) && hands.includes($0.hand) }
    }

    /// Whether `hands` have a note to play in `bars`. A tied note is held, not played.
    func hasNotes(inBars bars: ClosedRange<Int>, hands: Hands) -> Bool {
        events(inBars: bars, hands: hands).contains { !$0.isTied }
    }

    /// `hands` if they have notes in `bars`, otherwise both, which plays the notes that are there.
    func playableHands(_ hands: Hands, inBars bars: ClosedRange<Int>) -> Hands {
        hasNotes(inBars: bars, hands: hands) ? hands : .both
    }

    /// How long an event sounds, with the tied notes that continue it. Of a chord, its longest note.
    func soundingBeats(of event: ScoreEvent) -> Double { event.midi.map { soundingBeats(of: $0, in: event) }.max() ?? event.beats }

    /// How long one note of an event sounds: a tie can hold only some notes of a chord, and go on in another voice.
    func soundingBeats(of note: Int, in event: ScoreEvent) -> Double {
        guard let next = events.first(where: { $0.isTied && $0.start == event.end && $0.hand == event.hand && $0.midi.contains(note) }) else { return event.beats }
        return event.beats + soundingBeats(of: note, in: next)
    }
}

/// A new key, time signature or tempo from `start` on. `start` is on a bar line.
nonisolated struct ScoreChange: Codable, Hashable, Sendable {
    let start: Double
    var key: String? = nil
    var timeSignature: [Int]? = nil
    /// Quarter notes per minute.
    var tempo: Int? = nil
}

nonisolated enum Clef: String, Codable, Sendable {
    case treble, bass

    init(_ hand: ScoreEvent.Hand) { self = hand == .right ? .treble : .bass }
}

/// From `start` on, the staff of `hand` has `clef`.
nonisolated struct ScoreClef: Codable, Hashable, Sendable {
    let start: Double
    let hand: ScoreEvent.Hand
    let clef: Clef
}

/// A sign over, under or between the staves.
nonisolated struct ScoreMark: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case ppp, pp, p, mp, mf, f, ff, fff, sf, fp
        /// From `start` to `end`.
        case crescendo, diminuendo, slur, pedal
        case staccato, tenuto, accent, fermata
        case trill, mordent, turn, grace, arpeggio

        var isDynamic: Bool { [.ppp, .pp, .p, .mp, .mf, .f, .ff, .fff, .sf, .fp].contains(self) }
        var isOrnament: Bool { [.trill, .mordent, .turn, .grace, .arpeggio].contains(self) }
    }

    let kind: Kind
    let start: Double
    var end: Double? = nil
    /// nil for a sign that holds for both hands, like the loudness between the staves.
    var hand: ScoreEvent.Hand? = nil
    /// Only for `grace`: the small notes before the note at `start`, in order.
    var midi: [Int]? = nil
}

/// Beats are kept on a fine grid, so the third note of a triplet ends exactly where the next beat starts.
/// The grid holds 64th notes and groups of 3, 5, 7 and 9, also one inside the other.
nonisolated enum BeatGrid {
    static let ticksPerBeat = 10080.0
    /// Beats closer than this are the same: a group the grid does not hold, like 11 notes in a beat, is off by less.
    static let tolerance = 0.001

    static func snap(_ beat: Double) -> Double { (beat * ticksPerBeat).rounded() / ticksPerBeat }
}

nonisolated struct ScoreChord: Codable, Hashable, Sendable {
    let start: Double
    let name: String

    init(start: Double, name: String) {
        self.start = BeatGrid.snap(start)
        self.name = name
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(start: try values.decode(Double.self, forKey: .start), name: try values.decode(String.self, forKey: .name))
    }
}

nonisolated struct ScoreEvent: Codable, Hashable, Sendable {
    enum Hand: String, Codable, Sendable {
        case right = "R"
        case left = "L"
    }

    /// In quarter-note beats from the start of the piece, on the `BeatGrid`.
    let start: Double
    let beats: Double
    /// One note, or several for a chord that starts together.
    let midi: [Int]
    let hand: Hand
    let finger: Int?
    /// true when these notes go on from the ones before them, over a bar line or inside a bar. They are drawn with a tie and not played again.
    var tie: Bool? = nil
    /// Where one hand plays two or three voices at once: 1 or nil is the upper one, 2 the lower one, 3 one more in between.
    var voice: Int? = nil
    /// [3, 2] for a note of a triplet: three in the time of two. Left out, it is worked out from `beats`, see `written`.
    var tuplet: [Int]? = nil
    /// The staff the notes are written on, where a hand reaches over to the other one. nil for the staff of `hand`.
    var staff: Hand? = nil
    /// The name of each note of `midi`, like "Eb" or "F##", where the key and the chord would spell it wrong. See `ScoreNotation.spelling`.
    var names: [String]? = nil

    init(start: Double, beats: Double, midi: [Int], hand: Hand, finger: Int?, tie: Bool? = nil, voice: Int? = nil, tuplet: [Int]? = nil,
         staff: Hand? = nil, names: [String]? = nil) {
        self.start = BeatGrid.snap(start)
        self.beats = BeatGrid.snap(beats)
        self.midi = midi
        self.hand = hand
        self.finger = finger
        self.tie = tie
        self.voice = voice
        self.tuplet = tuplet
        self.staff = staff
        self.names = names
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(start: try values.decode(Double.self, forKey: .start), beats: try values.decode(Double.self, forKey: .beats),
                  midi: try values.decode([Int].self, forKey: .midi), hand: try values.decode(Hand.self, forKey: .hand),
                  finger: try values.decodeIfPresent(Int.self, forKey: .finger), tie: try values.decodeIfPresent(Bool.self, forKey: .tie),
                  voice: try values.decodeIfPresent(Int.self, forKey: .voice), tuplet: try values.decodeIfPresent([Int].self, forKey: .tuplet),
                  staff: try values.decodeIfPresent(Hand.self, forKey: .staff), names: try values.decodeIfPresent([String].self, forKey: .names))
    }

    var isTied: Bool { tie == true }
    var voiceNumber: Int { voice ?? 1 }
    var writtenStaff: Hand { staff ?? hand }
    /// Equal to the start of a note that follows without a gap.
    var end: Double { BeatGrid.snap(start + beats) }

    func isInVoice(of other: ScoreEvent) -> Bool { hand == other.hand && voiceNumber == other.voiceNumber }

    /// How the note is written.
    var written: WrittenLength { WrittenLength(beats: beats, tuplet: tuplet) }
}

/// The length of a note or rest as it is written: a triplet eighth sounds for a third of a beat, but looks like an eighth.
nonisolated struct WrittenLength: Hashable, Sendable {
    /// The length without the tuplet, in quarter beats, one of `lengths`.
    let beats: Double
    /// [3, 2] for three in the time of two, nil outside a group.
    let tuplet: [Int]?

    /// Whole to 64th notes with no dot, one dot or two.
    static let lengths: [Double] = [4, 2, 1, 0.5, 0.25, 0.125, 0.0625].flatMap { [$0, $0 * 1.5, $0 * 1.75] }.sorted(by: >)
    private static let undotted: Set<Double> = [4, 2, 1, 0.5, 0.25, 0.125, 0.0625]
    /// The groups found from the length alone, the most common first.
    private static let commonTuplets = [[3, 2], [5, 4], [7, 4], [9, 8]]

    init(beats: Double, tuplet: [Int]? = nil) {
        let length = { (beats: Double) in Self.lengths.first { abs($0 - beats) < BeatGrid.tolerance } }
        let ratio = { (tuplet: [Int]) in Double(tuplet[0]) / Double(tuplet[1]) }
        if let tuplet, tuplet.count == 2, tuplet[0] > 0, tuplet[1] > 0, let written = length(beats * ratio(tuplet)) {
            (self.beats, self.tuplet) = (written, tuplet)
        } else if let written = length(beats) {
            (self.beats, self.tuplet) = (written, nil)
        } else if let group = Self.commonTuplets.first(where: { length(beats * ratio($0)).map(Self.undotted.contains) == true }) {
            (self.beats, self.tuplet) = (length(beats * ratio(group))!, group)
        } else {
            // No single note is this long: draw the longest one that fits.
            (self.beats, self.tuplet) = (Self.lengths.first { $0 <= beats } ?? Self.lengths.last!, nil)
        }
    }
}

/// Which hands play: the notes of one hand, or of both.
nonisolated enum Hands: String, Sendable, Codable {
    case right = "R"
    case left = "L"
    case both

    func includes(_ hand: ScoreEvent.Hand) -> Bool {
        switch self {
        case .both: true
        case .right: hand == .right
        case .left: hand == .left
        }
    }
}
