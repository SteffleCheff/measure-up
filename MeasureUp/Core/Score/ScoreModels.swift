import Foundation

/// Sheet music for one piece: `Content/Scores/<id>.json`.
nonisolated struct Score: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var composer: String
    let arranger: String?
    let source: String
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
    let events: [ScoreEvent]
    /// Only set on songs the learner imported.
    var importedAt: Date? = nil
    /// Imported songs only: true when the sheet music printed no tempo, so `tempo` is a guess.
    var guessedTempo: Bool? = nil
    /// Imported songs only: true when the sheet music had only a melody with chord names, and the app wrote the left hand.
    var generatedLeftHand: Bool? = nil
    /// Overrides the computed difficulty (1 to 4) of a song the formula gets wrong. See `SongAnalysis`.
    var difficulty: Double? = nil

    /// In quarter-note beats, so 6/8 is 3. Of the first bar, see `beatsPerBar(ofBar:)`.
    var beatsPerBar: Double { Self.beats(in: timeSignature) }

    static func beats(in timeSignature: [Int]) -> Double { Double(timeSignature[0]) * 4 / Double(timeSignature[1]) }

    var barCount: Int { bar(atBeat: (events.map { $0.start + $0.beats }.max() ?? 0) - 0.001) }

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

    /// From one metronome click to the next, in quarter notes: a dotted quarter in 6/8, 9/8 and 12/8, which are counted in groups of three.
    func clickBeats(ofBar bar: Int) -> Double {
        let signature = timeSignature(ofBar: bar)
        return signature[1] == 8 && [6, 9, 12].contains(signature[0]) ? 1.5 : 1
    }

    /// Only these bars and hands, starting at beat 0, to see what a passage asks for by itself.
    func passage(bars: ClosedRange<Int>, hands: Hands) -> Score {
        let first = startBeat(ofBar: bars.lowerBound)
        return Score(id: id, title: title, composer: composer, arranger: arranger, source: source, key: key(ofBar: bars.lowerBound),
                     timeSignature: timeSignature(ofBar: bars.lowerBound), tempo: tempo(atBeat: first),
                     events: events(inBars: bars, hands: hands).map {
                         ScoreEvent(start: $0.start - first, beats: $0.beats, midi: $0.midi, hand: $0.hand, finger: $0.finger, tie: $0.tie)
                     })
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

    /// How long an event sounds, with the tied notes that continue it.
    func soundingBeats(of event: ScoreEvent) -> Double {
        guard let next = events.first(where: { $0.isTied && $0.hand == event.hand && $0.midi == event.midi && $0.start == event.start + event.beats })
        else { return event.beats }
        return event.beats + soundingBeats(of: next)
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

nonisolated struct ScoreChord: Codable, Hashable, Sendable {
    let start: Double
    let name: String
}

nonisolated struct ScoreEvent: Codable, Hashable, Sendable {
    enum Hand: String, Codable, Sendable {
        case right = "R"
        case left = "L"
    }

    /// In quarter-note beats from the start of the piece.
    let start: Double
    let beats: Double
    /// One note, or several for a chord that starts together.
    let midi: [Int]
    let hand: Hand
    let finger: Int?
    /// true when this note continues the one before it over a bar line. It is drawn with a tie and not played again.
    var tie: Bool? = nil

    var isTied: Bool { tie == true }
}

/// Which hands play: the notes of one hand, or of both.
nonisolated enum Hands: String, Sendable {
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
