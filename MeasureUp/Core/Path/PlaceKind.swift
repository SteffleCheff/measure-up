import Foundation

/// A kind of place that the teacher follows across songs, see `TeacherMemory`. Each is about the bar where a phrase
/// begins. Where the notes leave it open, the bar is not of the kind.
nonisolated enum PlaceKind: String, Codable, CaseIterable, Sendable {
    /// The left hand covers more than an octave.
    case wideLeft
    /// The left hand starts a new, busier rhythm under a tune.
    case newLeft
    /// The tune goes over to the other hand, or the hands take turns with it.
    case handChange

    /// Only trouble with a note written for the left hand counts. The others are about the tune, whichever hand has it.
    var isLeftHand: Bool { self != .handChange }

    /// Whether practising `hands` plays the place.
    func fits(_ hands: Hands) -> Bool { self == .handChange ? hands == .both : hands.includes(.left) }

    /// What the learner reads about a place, after the bar.
    var warning: String {
        switch self {
        case .wideLeft: "the left hand travels far"
        case .newLeft: "the left hand starts a new movement under the tune"
        case .handChange: "the tune changes hands"
        }
    }

    /// The kind as the inspector calls it.
    var name: String {
        switch self {
        case .wideLeft: "A wide left hand"
        case .newLeft: "A new left-hand movement under a tune"
        case .handChange: "The tune changing hands"
        }
    }
}

nonisolated extension Score {
    func has(_ kind: PlaceKind, inBar bar: Int) -> Bool {
        switch kind {
        case .wideLeft: hasWideLeftHand(inBar: bar)
        case .newLeft: hasNewLeftMovement(inBar: bar)
        case .handChange: hasHandChange(inBar: bar)
        }
    }

    /// The left hand covers more than an octave in this bar.
    func hasWideLeftHand(inBar bar: Int) -> Bool {
        let notes = events(inBars: bar...bar, hands: .left).filter { !$0.isTied }.flatMap(\.midi)
        return (notes.max() ?? 0) - (notes.min() ?? 0) > 12
    }

    /// Under a tune in the right hand, the left hand strikes at least three times, more often than in the bar before, mostly at other times, and goes on like that
    /// in the next bar.
    private func hasNewLeftMovement(inBar bar: Int) -> Bool {
        guard bar > 1, bar < barCount else { return false }
        func struck(_ bar: Int, _ hands: Hands) -> [ScoreEvent] { events(inBars: bar...bar, hands: hands).filter { !$0.isTied } }
        func rhythm(_ bar: Int, _ hands: Hands = .left) -> Set<Double> {
            Set(struck(bar, hands).map { BeatGrid.snap($0.start - startBeat(ofBar: bar)) })
        }
        // The right hand has the tune: at least three strikes, not all with the same top note, and not in the left hand's rhythm.
        let top = Dictionary(grouping: struck(bar, .right), by: \.start).values.compactMap { $0.flatMap(\.midi).max() }
        guard top.count >= 3, Set(top).count >= 2, rhythm(bar, .right) != rhythm(bar) else { return false }
        let before = rhythm(bar - 1), now = rhythm(bar), next = rhythm(bar + 1)
        /// The share of the times struck in either bar that both have.
        func likeness(_ a: Set<Double>, _ b: Set<Double>) -> Double { Double(a.intersection(b).count) / Double(a.union(b).count) }
        return !before.isEmpty && now.count >= 3 && now.count > before.count && likeness(before, now) <= 0.5 && likeness(now, next) >= 0.7
    }

    /// Only single notes count, as a tune. Either one hand plays the bar before and only the other this one, or both play
    /// this one in the same register, never at the same time, going over and back.
    private func hasHandChange(inBar bar: Int) -> Bool {
        guard bar > 1 else { return false }
        let before = events(inBars: bar - 1...bar - 1, hands: .both), now = events(inBars: bar...bar, hands: .both)
        guard now.allSatisfy({ $0.midi.count == 1 }) else { return false }
        let hands = Set(now.map(\.hand))
        if hands.count == 1 {
            let others = Set(before.map(\.hand))
            return others.count == 1 && others != hands && before.allSatisfy { $0.midi.count == 1 }
        }
        let struck = now.filter { !$0.isTied }.sorted { $0.start < $1.start }
        let switches = zip(struck, struck.dropFirst()).count { $0.hand != $1.hand }
        let left = struck.filter { $0.hand == .left }.flatMap(\.midi), right = struck.filter { $0.hand == .right }.flatMap(\.midi)
        guard let low = left.min(), let high = left.max(), let from = right.min(), let to = right.max() else { return false }
        return Set(struck.map(\.start)).count == struck.count && switches >= 2 && low <= to && from <= high
    }
}
