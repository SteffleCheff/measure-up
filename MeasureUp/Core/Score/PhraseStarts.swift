import Foundation

/// Where a phrase begins, at any beat, with the notes that lead into it.
nonisolated struct PhraseStart: Codable, Hashable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case beat = "start", isSure = "sure"
    }

    /// In quarter-note beats from the start of the piece, like `ScoreEvent.start`.
    let beat: Double
    /// false when the notes only suggest a start here, or when it is a matter of taste.
    let isSure: Bool
}

nonisolated extension Score {
    /// The phrases read from the score by hand where the song has them, otherwise found by general rules from the notes and signs.
    /// A rule is dropped when its place is closer than one short phrase to a start that is already there, so the clearest come first.
    /// shortcut: the tune is the top note of the right hand, upgrade when songs with the tune in the left hand need more starts.
    func phraseStarts() -> [PhraseStart] {
        if let phrases { return phrases }
        let played = events.filter { !$0.isTied }
        let onsets = Set(played.map(\.start)).sorted()
        guard let opening = onsets.first, let end = events.map(\.end).max() else { return [] }
        let held = Set(events.filter(\.isTied).map(\.start))
        let tune = Dictionary(grouping: played.filter { $0.hand == .right }, by: \.start)
            .map { TuneNote(beat: $0.key, pitch: $0.value.flatMap(\.midi).max()!) }
            .sorted { $0.beat < $1.beat }
        let repeats = repeats(in: tune)
        var found: [PhraseStart] = []
        var copied = 0

        func add(_ beat: Double, isSure: Bool) {
            guard let start = onsets.first(where: { $0 >= beat }), start == opening || start <= end - shortPhrase(at: start),
                  !found.contains(where: { abs($0.beat - start) < shortPhrase(at: min($0.beat, start)) }) else { return }
            found.append(PhraseStart(beat: start, isSure: isSure && (start == opening || !held.contains(start))))
        }
        /// Adds the first note from each beat on, then the same places wherever the music comes again.
        func add(_ beats: [Double], isSure: Bool) {
            for beat in beats { add(beat, isSure: isSure) }
            while copied < found.count {
                let start = found[copied]
                for passage in repeats where passage.start <= start.beat && start.beat <= passage.end - Self.shortestPhrase {
                    // A repeat within four bars can be a short figure inside one phrase.
                    add(start.beat + passage.shift, isSure: start.isSure && passage.shift >= 4 * barLength(at: start.beat))
                }
                copied += 1
            }
        }

        let newKeysAndMeters = (changes ?? []).filter { $0.key != nil || $0.timeSignature != nil }.map(\.start)
        // Both hands stop.
        let pauses = zip(onsets, onsets.dropFirst()).filter { $1 - $0 >= max(2, barLength(at: $0) * 0.75) }.map(\.1)
        let slurs = (marks ?? []).filter { $0.kind == .slur && $0.hand != .left && $0.end ?? 0 >= $0.start + shortPhrase(at: $0.start) }.map(\.start)
        let patterns = patternChanges(in: played)
        let returns = repeats.flatMap { [$0.start, $0.start + $0.shift] }
        // The music goes on in another way after a repeat, so something new begins there.
        let endings = repeats.flatMap(\.next)
        // A long slur can begin inside a phrase, so it is sure only where the notes agree.
        let agreed = Set(patterns + returns + endings)

        add([opening] + newKeysAndMeters + pauses + slurs.filter(agreed.contains), isSure: true)
        add(slurs, isSure: false)
        add(patterns, isSure: false)
        add(repeats.flatMap { passage -> [Double] in
            // Where the tune rests on the bar line, the other hand begins the phrase.
            let line = startBeat(ofBar: bar(atBeat: passage.start))
            let tuneRests = passage.start - line <= 1 && (passage.before ?? line) < line
            return [passage.start, passage.start + passage.shift].compactMap { beat in
                let line = startBeat(ofBar: bar(atBeat: beat))
                return beat == line || tuneRests && onsets.contains(line) ? line : nil
            }
        }, isSure: false)
        add(endings, isSure: false)
        return found.sorted { $0.beat < $1.beat }
    }

    private static var shortestPhrase: Double { 8 }

    /// Two bars, or eight beats where the bars are short.
    private func shortPhrase(at beat: Double) -> Double { max(Self.shortestPhrase, 2 * barLength(at: beat)) }

    private func barLength(at beat: Double) -> Double { beatsPerBar(ofBar: bar(atBeat: beat)) }

    /// The bars where one hand leaves a rhythm it kept for a short phrase, and keeps a new one as long.
    private func patternChanges(in played: [ScoreEvent]) -> [Double] {
        [ScoreEvent.Hand.left, .right].flatMap { hand in
            let notes = Dictionary(grouping: played.filter { $0.hand == hand }) { bar(atBeat: $0.start) }
            let rhythms = (1...barCount).map { bar in Set((notes[bar] ?? []).map { $0.start - startBeat(ofBar: bar) }) }
            /// The share of notes at the same beat in both bars, counted from 0.
            func likeness(_ a: Int, _ b: Int) -> Double {
                let all = rhythms[a].union(rhythms[b])
                return all.isEmpty ? 1 : Double(rhythms[a].intersection(rhythms[b]).count) / Double(all.count)
            }
            return rhythms.indices.dropFirst().compactMap { index -> Double? in
                let start = startBeat(ofBar: index + 1)
                let bars = Int((shortPhrase(at: start) / barLength(at: start)).rounded(.up))
                guard index >= bars, index + bars <= rhythms.count, likeness(index - 1, index) <= 0.5,
                      (index - bars..<index - 1).allSatisfy({ likeness($0, $0 + 1) >= 0.7 }),
                      (index..<index + bars - 1).allSatisfy({ likeness($0, $0 + 1) >= 0.7 }) else { return nil }
                return start
            }
        }
    }

    /// Every stretch of the tune that comes again at the same beat of the bar, also octaves higher or lower. The longest first.
    private func repeats(in tune: [TuneNote]) -> [TuneRepeat] {
        let offsets = tune.map { $0.beat - startBeat(ofBar: bar(atBeat: $0.beat)) }
        var repeats: [TuneRepeat] = []
        for distance in tune.indices.dropFirst() {
            var first = 0
            while first + distance < tune.count {
                let shift = tune[first + distance].beat - tune[first].beat
                let interval = tune[first + distance].pitch - tune[first].pitch
                func matches(_ index: Int) -> Bool {
                    guard index + distance < tune.count, abs(tune[index + distance].beat - tune[index].beat - shift) < BeatGrid.tolerance else { return false }
                    return tune[index + distance].pitch - tune[index].pitch == interval
                }
                var next = first
                if interval % 12 == 0, abs(offsets[first] - offsets[first + distance]) < BeatGrid.tolerance {
                    while matches(next) { next += 1 }
                }
                if next > first, shift >= Self.shortestPhrase, tune[next - 1].beat - tune[first].beat >= Self.shortestPhrase {
                    repeats.append(TuneRepeat(start: tune[first].beat, end: tune[next - 1].beat, shift: shift,
                                              before: first > 0 ? tune[first - 1].beat : nil,
                                              next: [next, next + distance].filter(tune.indices.contains).map { tune[$0].beat }))
                }
                first = max(next, first + 1)
            }
        }
        return repeats.sorted { ($1.end - $1.start, $0.start, $0.shift) < ($0.end - $0.start, $1.start, $1.shift) }
    }
}

private nonisolated struct TuneNote {
    let beat: Double
    let pitch: Int
}

/// The tune from `start` to the note at `end` comes again `shift` beats later.
private nonisolated struct TuneRepeat {
    let start: Double
    let end: Double
    let shift: Double
    /// The tune note before `start`.
    let before: Double?
    /// The first tune note after each of the two places.
    let next: [Double]
}
