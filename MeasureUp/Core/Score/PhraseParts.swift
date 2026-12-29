import Foundation

/// The whole bars to practise one phrase. Starts that give the same bars share a part.
nonisolated struct PhrasePart: Equatable, Sendable {
    let bars: ClosedRange<Int>
    var starts: [PhraseStart]
}

nonisolated extension Score {
    /// One part for each of `finalPhraseStarts()`: from the bar of the start, so with the notes leading into it, to the last
    /// bar before the next start. A next start in the middle of a bar keeps that bar in both.
    func phraseParts() -> [PhrasePart] {
        let starts = finalPhraseStarts()
        return starts.indices.reduce(into: []) { parts, index in
            let first = bar(atBeat: starts[index].beat)
            let last = index + 1 < starts.count ? bar(atBeat: starts[index + 1].beat - BeatGrid.tolerance) : barCount
            if parts.last?.bars == first...last {
                parts[parts.count - 1].starts.append(starts[index])
            } else {
                parts.append(PhrasePart(bars: first...last, starts: [starts[index]]))
            }
        }
    }
}
