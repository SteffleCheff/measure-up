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
    static let ids: [String] = [
        starter, "ode-to-joy", "beethoven-symphony-7-allegretto",
        "mozart-twinkle-theme", "mary-had-a-little-lamb"
    ]
    let score: Score
    let phrases: [PilotPhrase]
    let reason: String
    var melodyFirst: Bool {
        switch score.id {
        case "ode-to-joy", "mozart-twinkle-theme", "mary-had-a-little-lamb": true
        default: false
        }
    }

    var addHandCue: String {
        switch score.id {
        case "ode-to-joy":
            "Prepare the chord before you start the melody. Change it on the first beat."
        case "mozart-twinkle-theme":
            "Start with both Cs together. On beat two, move your left hand up an octave to middle C."
        case "mary-had-a-little-lamb":
            "Play C, E and G together with your left hand. Hold the chord for four beats while your right hand plays the tune."
        default:
            phrases[0].cue
        }
    }

    init?(score: Score) {
        guard score.importedAt == nil else { return nil }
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
        case "beethoven-symphony-7-allegretto":
            reason = "Both hands play the same rhythm. Split beat two into two short notes every other bar."
            phrases = [
                .init(title: "Count the pattern", bars: 1...4, cue: "Count “one, two and” in the first bar, then “one, two” in the next. Play each note with both hands together.", skill: "eighths"),
                .init(title: "Leave a beat silent", bars: 5...8, cue: "Step from E to F sharp on the “and” of beat two in bar 5. In bar 8, lift both hands for beat two.", skill: "rests-ties"),
                .init(title: "Keep the rhythm as you move", bars: 9...12, cue: "Play G, G, A in the right hand while the left repeats C. Keep the two short notes even.", skill: "eighths"),
                .init(title: "Climb to A", bars: 13...16, cue: "In bar 15, play E, F sharp, G sharp. Land on A together, then count the silent beat.", skill: "rests-ties"),
                .init(title: "Repeat the high phrase", bars: 17...20, cue: "Listen for the same rhythm as bar 9. On beat two of bar 19, play F sharp and G sharp over two Bs.", skill: "eighths"),
                .init(title: "Finish together", bars: 21...24, cue: "Keep the pulse through the last climb. Release both As after one beat and count the final rest.", skill: "rests-ties")
            ]
        case "mozart-twinkle-theme":
            reason = "Move your right hand from high C to G and A, then walk back down to C."
            phrases = [
                .init(title: "Reach up to A", bars: 1...4, cue: "Start on the C an octave above middle C. Move your hand to G so your little finger can reach A.", skill: "moving-position"),
                .init(title: "Walk back to C", bars: 5...8, cue: "Step down from F to D. In bar 7, squeeze a short E in just before the long C.", skill: "dotted-eighths"),
                .init(title: "Shift back to G", bars: 9...12, cue: "Move up from C to G. Play each note twice as you step down to D.", skill: "moving-position"),
                .init(title: "Change the ending", bars: 13...16, cue: "Repeat the descent. In bar 15, play a quick F just before the next bar, then step down through E to D.", skill: "dotted-eighths"),
                .init(title: "Find the opening again", bars: 17...20, cue: "Return to high C. Look ahead to G while you play the second C.", skill: "moving-position"),
                .init(title: "Settle on C", bars: 21...24, cue: "Play the quick E at the end of bar 23. Let the final C ring for two beats.", skill: "dotted-eighths")
            ]
        case "mary-had-a-little-lamb":
            reason = "Learn the tune first, then hold one left-hand chord under each bar."
            phrases = [
                .init(title: "Find the tune", bars: 1...2, cue: "Start on E with your right middle finger. Play E, D, C, D, then repeat E three times.", skill: "five-fingers"),
                .init(title: "Move from D to G", bars: 3...4, cue: "Play D three times. Then play E and reach G with your little finger.", skill: "steps-skips"),
                .init(title: "Keep the E steady", bars: 5...6, cue: "Repeat the opening. This time play four even Es in bar 6.", skill: "quarters"),
                .init(title: "Finish on middle C", bars: 7...8, cue: "Play D, D, E, D, then hold middle C for four beats. With both hands, change chords as you land on C.", skill: "chords-under-tune")
            ]
        default: return nil
        }
        guard phrases.last?.bars.upperBound == score.barCount else { return nil }
    }

    func phrase(at bar: Int) -> PilotPhrase {
        phrases.first { $0.bars.contains(bar) } ?? phrases[0]
    }

    func memory(in defaults: UserDefaults = .standard) -> PhraseMemory {
        guard let data = defaults.data(forKey: "phrase.1." + score.id),
              var value = try? JSONDecoder().decode(PhraseMemory.self, from: data),
              (1...score.barCount).contains(value.start) else { return PhraseMemory() }
        value.melodyBarCount = score.barCount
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
    // Older bookmarks only store the bars played. The score supplies the total on load.
    var melodyBarCount: Int?
    var melodyPlayed: Bool { melodyBars.count == melodyBarCount }
    var lastVisit: Date?
    var previousTempo: Int?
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
            melodyBarCount = score.barCount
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
