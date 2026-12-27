import Foundation

/// How each thing of the learning map is learned: a short text, a phrase to see and try, and what to practise.
/// Read from `Content/learning-steps.json`, which has one entry for each thing.
nonisolated struct LearningSteps: Codable, Sendable {
    let things: [Steps]

    struct Steps: Codable, Identifiable, Sendable {
        let id: Thing.ID
        /// Two or three sentences for a learner who meets it for the first time.
        let how: String
        /// The keys of the games and exercises that train it, as `TodayItem.key` writes them. All of them must be passed.
        /// A key the app does not know yet is a game still to be made: see `Practice`.
        var practice: [String]? = nil
        /// nil for things that are not a phrase, like playing for people.
        var demo: Phrase? = nil
    }

    static let bundled: LearningSteps = {
        guard let url = Bundle.main.url(forResource: "learning-steps", withExtension: "json", subdirectory: "Content"),
              let steps = try? JSONDecoder().decode(LearningSteps.self, from: Data(contentsOf: url)) else {
            assertionFailure("learning-steps.json is missing or broken")
            return LearningSteps(things: [])
        }
        return steps
    }()

    private static let byID = Dictionary(bundled.things.map { ($0.id, $0) }) { first, _ in first }

    static func steps(for thing: Thing.ID) -> Steps? { byID[thing] }
}

/// A few bars in a short notation, easy to write by hand: "C4e:1 D4e:2 C4+E4+G4h -q".
/// Each word is a note, a chord joined by + or a rest (-), then a length (w h q e s, or t for a third of a beat; none is
/// a quarter), a dot, and a finger after a colon.
nonisolated struct Phrase: Codable, Hashable, Sendable {
    let key: String
    let timeSignature: [Int]
    let tempo: Int
    let right: String
    var left: String? = nil

    func score(id: String, title: String) -> Score {
        Score(id: id, title: title, composer: "MeasureUp", arranger: nil, source: "MeasureUp exercise", key: key,
              timeSignature: timeSignature, tempo: tempo,
              events: (Self.events(right, hand: .right) + Self.events(left ?? "", hand: .left)).sorted { $0.start < $1.start })
    }

    static func events(_ text: String, hand: ScoreEvent.Hand) -> [ScoreEvent] {
        var beat = 0.0
        return text.split(separator: " ").compactMap { word in
            guard let match = word.wholeMatch(of: #/(-|[A-G][#b]?\d(?:\+[A-G][#b]?\d)*)([whqest]?)(\.?)(?::([1-5]))?/#) else { return nil }
            let lengths: [Substring: Double] = ["w": 4, "h": 2, "e": 0.5, "s": 0.25, "t": 1.0 / 3]
            let beats = (lengths[match.2] ?? 1) * (match.3.isEmpty ? 1 : 1.5)
            defer { beat += beats }
            let midi = match.1.split(separator: "+").compactMap(Self.pitch(named:))
            guard !midi.isEmpty else { return nil }
            // Three thirds of a beat do not add up to exactly one, so the beat snaps back.
            let start = abs(beat - beat.rounded()) < 0.001 ? beat.rounded() : beat
            return ScoreEvent(start: start, beats: beats, midi: midi, hand: hand, finger: match.4.flatMap { Int($0) })
        }
    }

    /// 60 for "C4". nil for a rest.
    private static func pitch(named name: Substring) -> Int? {
        guard let octave = name.last?.wholeNumberValue, let letter = Note.pitchClass(named: name.prefix(1)) else { return nil }
        let sign = name.dropFirst().first == "#" ? 1 : name.dropFirst().first == "b" ? -1 : 0
        return (octave + 1) * 12 + letter + sign
    }
}
