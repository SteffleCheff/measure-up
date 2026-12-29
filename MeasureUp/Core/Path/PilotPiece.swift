import Foundation

struct PilotPhrase: Equatable {
    let title: String
    let bars: ClosedRange<Int>
    let cue: String
    let skill: String
}

struct SectionTrouble {
    let phrase: PilotPhrase
    let count: Int
    let total: Int
    var share: Double { Double(count) / Double(max(total, 1)) }
}

/// A place to start. Playing can carry on through the whole score.
struct PilotPiece {
    nonisolated static let starter = "au-clair-de-la-lune"
    static let ids: [String] = [
        starter, "ode-to-joy", "beethoven-symphony-7-allegretto",
        "mozart-twinkle-theme", "mary-had-a-little-lamb"
    ]
    let score: Score
    let phrases: [PilotPhrase]
    let reason: String
    var isFeatured: Bool { Self.ids.contains(score.id) }

    // Bundled scores are immutable. Reuse their sections when the practice view updates on each note.
    private static let bundledIDs = Set((Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "Content/Scores") ?? [])
        .map { $0.deletingPathExtension().lastPathComponent })
    private static var guides: [String: SectionGuide] = [:]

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
            Self.guides[score.id]?.leftHandCue ?? phrases[0].cue
        }
    }

    init?(score: Score) {
        guard score.importedAt == nil, Self.bundledIDs.contains(score.id) else { return nil }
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
        default:
            if Self.guides[score.id] == nil {
                Self.guides[score.id] = SectionGuide(score: score)
            }
            guard let guide = Self.guides[score.id] else { return nil }
            phrases = guide.sections
            reason = guide.reason
            return
        }
        guard phrases.last?.bars.upperBound == score.barCount else { return nil }
    }

    func phrase(at bar: Int) -> PilotPhrase {
        phrases.first { $0.bars.contains(bar) } ?? phrases[0]
    }

    /// Every section with how many of its notes and chords are among `trouble`, the largest share first.
    func sections(byTrouble trouble: Set<Double>, hands: Hands) -> [SectionTrouble] {
        let beats = ScoreMoment.moments(in: score, bars: 1...score.barCount, hands: hands).map(\.start)
        return phrases.map { phrase in
            let span = score.startBeat(ofBar: phrase.bars.lowerBound)..<score.startBeat(ofBar: phrase.bars.upperBound + 1)
            let own = beats.filter(span.contains)
            return SectionTrouble(phrase: phrase, count: own.filter(trouble.contains).count, total: own.count)
        }
        // The earlier section wins a tie.
        .sorted { ($1.share, $0.phrase.bars.lowerBound) < ($0.share, $1.phrase.bars.lowerBound) }
    }

    /// Of the repeated problems, the first one in the section with the most trouble.
    func worst(of repeated: Set<Double>, trouble: Set<Double>, hands: Hands) -> Double? {
        guard !repeated.isEmpty else { return nil }
        return sections(byTrouble: trouble, hands: hands).lazy
            .compactMap { section in repeated.filter { section.phrase.bars.contains(score.bar(atBeat: $0)) }.min() }.first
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

/// Practice sections for scores without editorial phrase markings.
private struct SectionGuide {
    let sections: [PilotPhrase]
    let reason: String
    let leftHandCue: String?

    init?(score: Score) {
        let count = score.barCount
        guard count >= 2 else { return nil }
        let bars = Dictionary(grouping: score.events) { score.bar(atBeat: $0.start) }
        let attacks = score.events.filter { !$0.isTied }
        guard let opening = attacks.first, score.bar(atBeat: opening.start) == 1 else { return nil }
        let left = attacks.first { $0.hand == .left }
        let right = attacks.first { $0.hand == .right }
        let first = Self.keys(opening, in: score)
        if let left {
            leftHandCue = "Bring in the left hand on \(Self.keys(left, in: score)) in bar \(score.bar(atBeat: left.start))."
        } else {
            leftHandCue = nil
        }
        if let left, let right, left.start == right.start {
            reason = "Start both hands together. Play \(Self.keys(left, in: score)) on the left and \(Self.keys(right, in: score)) on the right."
        } else if let other = opening.hand == .left ? right : left {
            let entry = score.bar(atBeat: other.start)
            let when = entry == 1 ? "later in the first bar" : "in bar \(entry)"
            reason = "Start on \(first) with your \(Self.hand(opening)). Bring in the \(Self.hand(other)) \(when)."
        } else {
            reason = "Play the tune with your \(Self.hand(opening)). Start on \(first) and listen for the opening to return."
        }

        let changes = Dictionary(grouping: score.changes ?? []) { score.bar(atBeat: $0.start) }
        let repeats = Self.repeats(in: score, bars: bars, count: count)
        var result: [PilotPhrase] = []
        var start = 1
        while start <= count {
            // A dense passage needs less music per task. Prefer a natural break near the target.
            let target = (bars[start]?.count ?? 0) > 16 ? 3 : 4
            var best = count + 1
            var bestWeight = Int.min
            for next in (start + 2)...min(count + 1, start + target + 2) {
                if next == count + 1 {
                    if next - start <= target + 1 || bestWeight < 0 { best = next }
                    break
                }
                guard next < count, let events = bars[next], events.contains(where: { !$0.isTied }) else { continue }
                let boundary = score.startBeat(ofBar: next)
                let previous = bars[next - 1] ?? []
                var weight = -abs(next - start - target)
                if changes[next] != nil { weight += 6 }
                if repeats[next] != nil { weight += 3 }
                if previous.allSatisfy({ $0.end < boundary }) || events[0].start > boundary { weight += 4 }
                if events.contains(where: { $0.isTied && $0.start == boundary }) { weight -= 6 }
                if weight > bestWeight {
                    best = next
                    bestWeight = weight
                }
            }
            let range = start...(best - 1)
            let passage = range.flatMap { bars[$0] ?? [] }
            let changesHere = range.flatMap { changes[$0] ?? [] }
            result.append(Self.section(range, events: passage, score: score, changes: changesHere, repeatOf: repeats[start]))
            start = best
        }
        sections = result
    }

    /// Match two complete bars in both hands, comparing beat offsets from the start of the pair.
    private static func repeats(in score: Score, bars: [Int: [ScoreEvent]], count: Int) -> [Int: Int] {
        var first: [[ScoreEvent]: Int] = [:]
        var repeats: [Int: Int] = [:]
        for bar in 1..<count {
            let offset = score.startBeat(ofBar: bar)
            let pattern = (bar...bar + 1).flatMap { bars[$0] ?? [] }.map {
                ScoreEvent(start: $0.start - offset, beats: $0.beats, midi: $0.midi, hand: $0.hand, finger: nil, tie: $0.tie)
            }
            if let earlier = first[pattern] {
                if earlier + 1 < bar { repeats[bar] = earlier }
            } else {
                first[pattern] = bar
            }
        }
        return repeats
    }

    private static func hand(_ event: ScoreEvent) -> String {
        event.hand == .left ? "left hand" : "right hand"
    }

    private static func keys(_ event: ScoreEvent, in score: Score) -> String {
        let key = score.keySignature(ofBar: score.bar(atBeat: event.start))
        let names = event.names ?? event.midi.map { Note.name(pitchClass: $0, flats: key.usesFlats) }
        if names.count == 2, names[0] == names[1], abs(event.midi[0] - event.midi[1]) == 12 {
            return "two \(names[0])s an octave apart"
        }
        let distinct = names.enumerated().map { index, name in
            names.filter { $0 == name }.count > 1 ? name + String(event.midi[index] / 12 - 1) : name
        }
        return distinct.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
    }

    private static func section(_ bars: ClosedRange<Int>, events: [ScoreEvent], score: Score,
                                changes: [ScoreChange], repeatOf: Int?) -> PilotPhrase {
        let start = bars.lowerBound
        let meters = changes.compactMap(\.timeSignature)
        if meters.count > 1 {
            let counts = bars.map { String(score.timeSignature(ofBar: $0)[0]) }.joined(separator: ", ")
            return .init(title: "Count the changing meter", bars: bars, cue: "Count each bar aloud. The beat counts here are \(counts).", skill: "odd-metres")
        }
        if let change = changes.first(where: { $0.timeSignature != nil }), let meter = change.timeSignature {
            let bar = score.bar(atBeat: change.start)
            let signature = "\(meter[0])/\(meter[1])"
            return .init(title: "Count in \(signature)", bars: bars, cue: "Count the new \(signature) meter aloud from bar \(bar).",
                         skill: meter[0] == 5 ? "odd-metres" : "steady-beat")
        }
        if let change = changes.first(where: { $0.key != nil }) {
            let bar = score.bar(atBeat: change.start)
            return .init(title: "Read the new key", bars: bars, cue: "Compare the key signatures in bars \(bar - 1) and \(bar). Check which notes change.", skill: "key-changes")
        }
        if let change = changes.first(where: { $0.tempo != nil }), let tempo = change.tempo {
            let bar = score.bar(atBeat: change.start)
            return .init(title: "Find the new pulse", bars: bars, cue: "Listen for the change to \(tempo) beats per minute in bar \(bar).", skill: "steady-beat")
        }
        if let repeatOf {
            return .init(title: "Hear the return", bars: bars, cue: "The first two bars repeat bars \(repeatOf)–\(repeatOf + 1). Try them from memory.", skill: "short-memory")
        }
        let attacks = events.filter { !$0.isTied }
        if let tied = events.first(where: { $0.isTied && score.bar(atBeat: $0.start) > start }) {
            let bar = score.bar(atBeat: tied.start)
            return .init(title: "Hold the tie", bars: bars, cue: "Keep \(keys(tied, in: score)) held in the \(hand(tied)) at the tie in bar \(bar).", skill: "rests-ties")
        }
        for event in attacks {
            let bar = score.bar(atBeat: event.start)
            if event.midi.count >= 3 {
                return .init(title: "Play the chord together", bars: bars, cue: "In bar \(bar), prepare \(keys(event, in: score)) in the \(hand(event)). Play them together.", skill: "first-chords")
            }
            if event.written.tuplet == [3, 2] {
                return .init(title: "Count the triplets", bars: bars, cue: "Keep the \(hand(event)) triplet evenly spaced in bar \(bar).", skill: "triplets")
            }
            if event.beats == 0.25 {
                return .init(title: "Count the sixteenths", bars: bars, cue: "In bar \(bar), count the short \(keys(event, in: score)) in the \(hand(event)) as one sixteenth note.", skill: "sixteenths-groups")
            }
        }
        let first = attacks[0]
        let line = attacks.filter { $0.hand == first.hand && $0.voiceNumber == first.voiceNumber }
        if let next = line.dropFirst().first, first.midi.count == 1, next.midi.count == 1, first.beats == 0.5, next.beats == 0.5, first.end == next.start {
            return .init(title: "Count the eighths", bars: bars, cue: "Play \(keys(first, in: score)) and \(keys(next, in: score)) evenly in the \(hand(first)) in bar \(start).", skill: "eighths")
        }
        for (a, b) in zip(line, line.dropFirst()) {
            let bar = score.bar(atBeat: b.start)
            if a.end < b.start && !events.contains(where: { $0.hand == a.hand && $0.start < b.start && $0.end > a.end }) {
                return .init(title: "Count the rest", bars: bars, cue: "Leave space before \(keys(b, in: score)) in the \(hand(b)) in bar \(bar). Keep counting.", skill: "rests-ties")
            }
            if a.midi.count == 1, b.midi.count == 1, abs(a.midi[0] - b.midi[0]) >= 7 {
                let direction = b.midi[0] > a.midi[0] ? "up" : "down"
                return .init(title: "Prepare the leap", bars: bars, cue: "Look ahead to \(keys(b, in: score)) in bar \(bar). Move your \(hand(b)) \(direction) from \(keys(a, in: score)).", skill: "leaps")
            }
        }
        let pitch = keys(first, in: score)
        let title = start == 1 ? "Find the opening" : "Start on \(pitch)"
        return .init(title: title, bars: bars, cue: "Find \(pitch) in the \(hand(first)) in bar \(start). Count through the next bar.", skill: "steady-beat")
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
        let replaced = PassageTeacher.replacedBeats(in: score, hands: hands, inTime: inTime)
        let again = misses.intersection(previousMisses).subtracting(replaced)
        let repeated = comparable ? piece.worst(of: again, trouble: misses, hands: hands) : nil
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
