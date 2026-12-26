import Foundation

struct PilotPhrase: Equatable {
    let title: String
    let bars: ClosedRange<Int>
    let cue: String
    let skill: String
}

/// Hand-authored teaching notes for these particular arrangements. A phrase is a place to start,
/// not a limit on how far someone can play.
struct PilotPiece {
    static let starter = "au-clair-de-la-lune"
    let score: Score
    let phrases: [PilotPhrase]
    let reason: String
    var melodyFirst: Bool { score.id == "ode-to-joy" }

    init?(score: Score) {
        guard score.importedAt == nil, score.barCount == 16 else { return nil }
        self.score = score
        switch score.id {
        case Self.starter:
            reason = "The opening comes back three times. Start with just three keys."
            phrases = [
                .init(title: "Find the melody", bars: 1...4, cue: "Rest your right thumb on middle C. Play it three times, then step up to D.", skill: "five-fingers"),
                .init(title: "Play the echo", bars: 5...8, cue: "The melody repeats. Try the echo without looking at the highlighted keys.", skill: "quarters"),
                .init(title: "Change hands", bars: 9...12, cue: "Let your left thumb take D above middle C. Keep the pulse as you change hands.", skill: "quarters"),
                .init(title: "Bring back the melody", bars: 13...16, cue: "Return to middle C with your right thumb. Let the last note ring for four beats.", skill: "quarters")
            ]
        case "ode-to-joy":
            reason = "Learn the tune in one hand position, then add the left-hand chords."
            phrases = [
                .init(title: "Find the melody", bars: 1...4, cue: "Start on E with your right middle finger. Move up to F and G without shifting your hand.", skill: "five-fingers"),
                .init(title: "Hear the new ending", bars: 5...8, cue: "The opening returns. Listen for the ending on C this time.", skill: "quarters"),
                .init(title: "Keep the pulse", bars: 9...12, cue: "Listen to the quicker notes. Keep the beat steady as you play two notes in one beat.", skill: "quarters"),
                .init(title: "Join the last line", bars: 13...16, cue: "Hold the E across the bar line. Wait for the next E before striking again.", skill: "quarters")
            ]
        default: return nil
        }
    }

    func phrase(at bar: Int) -> PilotPhrase {
        phrases.first { $0.bars.contains(bar) } ?? phrases[0]
    }

    func memory(in defaults: UserDefaults = .standard) -> PhraseMemory {
        guard let data = defaults.data(forKey: "phrase.1." + score.id),
              let value = try? JSONDecoder().decode(PhraseMemory.self, from: data),
              (1...score.barCount).contains(value.start) else { return PhraseMemory() }
        return value
    }

    func save(_ memory: PhraseMemory, in defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(memory) {
            defaults.set(data, forKey: "phrase.1." + score.id)
        }
    }
}

/// A bookmark for guided practice, independent of formal assessments and best scores.
struct PhraseMemory: Codable, Equatable {
    var start = 1
    var melodyBars: Set<Int> = []
    var melodyPlayed: Bool { melodyBars.count == 16 }
    var lastVisit: Date?
    var previousHands: String?
    var previousInTime: Bool?
    var previousMisses: Set<Double> = []
    var revisit: Int?
    var completed = false

    mutating func record(piece: PilotPiece, through bar: Int, hands: Hands, misses: Set<Double>,
                         from firstBar: Int, nextBar: Int? = nil, inTime: Bool = false, now: Date = .now) {
        lastVisit = now
        let score = piece.score
        let comparable = previousHands == hands.rawValue && previousInTime == inTime
        let repeated = comparable ? misses.intersection(previousMisses).min() : nil
        previousHands = hands.rawValue
        previousInTime = inTime
        previousMisses = misses
        if let repeated {
            revisit = score.bar(atBeat: repeated)
        } else if let revisit, (nextBar.map { $0 > revisit } ?? (bar >= revisit)), firstBar <= revisit, !misses.contains(where: { score.bar(atBeat: $0) == revisit }) {
            self.revisit = nil
        }
        let finishedThrough = nextBar.map { $0 - 1 } ?? bar
        if piece.melodyFirst, hands == .right, firstBar <= finishedThrough {
            melodyBars.formUnion(firstBar...finishedThrough)
        }
        if let revisit {
            start = max(1, revisit - 1)
        } else if let nextBar {
            start = piece.phrase(at: nextBar).bars.lowerBound
        } else if bar == score.barCount {
            start = 1
            if hands == .both && firstBar == 1 { completed = true }
        } else {
            start = piece.phrase(at: bar + 1).bars.lowerBound
        }
    }
}
