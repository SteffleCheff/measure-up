import Foundation

/// A MIDI player can find every key yet repeatedly stop at the same transition.
/// Compare with their own recent pace, including written rests. This never changes
/// the score, interrupts a take or judges the timing of free practice.
struct PhraseFlow {
    private var prior: (beat: Double, time: Date)?
    private var rates: [Double] = []
    private(set) var gaps = Set<Double>()

    mutating func interrupt() { prior = nil }

    mutating func match(beat: Double, at time: Date, tempo: TempoMap) {
        defer { prior = (beat, time) }
        guard let prior, beat > prior.beat else { return }
        let interval = time.timeIntervalSince(prior.time)
        let written = tempo.seconds(from: prior.beat, to: beat)
        guard interval > 0, interval < 15, written > 0 else { return }
        if rates.count >= 4 {
            let expected = written * rates.sorted()[rates.count / 2]
            if interval > max(expected * 3, expected + 2.5) {
                gaps.insert(beat)
                return
            }
        }
        rates.append(interval / written)
        if rates.count > 9 { rates.removeFirst() }
    }
}

/// The clean takes of each phrase of a piece, counted for each choice of hands.
struct PhraseHelp {
    private let key: String
    private let defaults: UserDefaults
    private var takes: [String: Int]

    init(songID: String, in defaults: UserDefaults = .standard) {
        key = "teacher.phraseHelp." + songID
        self.defaults = defaults
        takes = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    func isHidden(_ phrase: ClosedRange<Int>, hands: Hands) -> Bool {
        takes[name(phrase, hands), default: 0] >= PathTuning.cleanTakesToHideHelp
    }

    /// The phrase was played through with no wrong key.
    mutating func addCleanTake(_ phrase: ClosedRange<Int>, hands: Hands) {
        takes = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        takes[name(phrase, hands), default: 0] += 1
        defaults.set(takes, forKey: key)
    }

    /// The learner got stuck, so the next take of the phrase shows help again. This value does not change:
    /// the take being played gets back only the note it is stuck on.
    func bringBack(_ phrase: ClosedRange<Int>, hands: Hands) {
        var stored = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        stored[name(phrase, hands)] = nil
        defaults.set(stored, forKey: key)
    }

    private func name(_ phrase: ClosedRange<Int>, _ hands: Hands) -> String { "\(hands.rawValue).\(phrase.lowerBound)" }
}

/// A reversible starting preference. Only complete, clean, two-hand takes with
/// the on-screen keys available tell us anything about choosing to hide hints.
struct HintPreference: Codable {
    var independentPieces: [String] = []
    var prefersScore: Bool { independentPieces.count >= 2 }

    mutating func observe(scoreID: String, hintsVisible: Bool) {
        if hintsVisible {
            independentPieces = []
        } else if !independentPieces.contains(scoreID) {
            independentPieces = Array((independentPieces + [scoreID]).suffix(2))
        }
    }

    static func read(in defaults: UserDefaults = .standard) -> Self {
        Self(independentPieces: defaults.stringArray(forKey: "teacher.scoreOnly") ?? [])
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(independentPieces, forKey: "teacher.scoreOnly")
    }
}
