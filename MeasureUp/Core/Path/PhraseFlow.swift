import Foundation

/// A MIDI player can find every key yet repeatedly stop at the same transition.
/// Compare with their own recent pace, including written rests. This never changes
/// the score, interrupts a take or judges the timing of free practice.
struct PhraseFlow {
    private var prior: (beat: Double, time: Date)?
    private var rates: [Double] = []
    private(set) var gaps = Set<Double>()
    /// Stops too long to compare with the pace. The teacher does not read them, a skill proof does.
    private(set) var breaks = Set<Double>()
    static let longBreak: TimeInterval = 15

    mutating func interrupt() { prior = nil }

    mutating func match(beat: Double, at time: Date, tempo: TempoMap) {
        defer { prior = (beat, time) }
        guard let prior, beat > prior.beat else { return }
        let interval = time.timeIntervalSince(prior.time)
        let written = tempo.seconds(from: prior.beat, to: beat)
        if interval >= Self.longBreak { breaks.insert(beat) }
        guard interval > 0, interval < Self.longBreak, written > 0 else { return }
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
