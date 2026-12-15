import Foundation

/// How far the learner is with a song, from 0 to 1: in total and for each part.
/// A part is nil when the song has no notes for it. Both hands is nil when the song has notes in only one hand.
struct SongProgress: Equatable {
    var total: Double
    var right: Double?
    var left: Double?
    var both: Double?

    /// What a bar is worth when played clean at my pace. Played clean in time it is worth this plus the rest times the tempo.
    static let atMyPaceWeight = 0.2
    /// The share of both hands in the total. The single hands share the rest.
    static let bothHandsWeight = 0.5

    /// Each part is the average over the bars that have notes for it. A result with both hands also counts for each single hand.
    init(score: Score, bests: [SongBarBest]) {
        func value(_ bar: Int, _ hands: Hands) -> Double {
            guard let best = bests.first(where: { $0.bar == bar && $0.hands == hands.rawValue }) else { return 0 }
            if best.bestTempo > 0 { return Self.atMyPaceWeight + (1 - Self.atMyPaceWeight) * min(best.bestTempo, 1) }
            return best.cleanAtMyPace ? Self.atMyPaceWeight : 0
        }
        func average(_ hands: Hands) -> Double? {
            let bars = Set(ScoreMoment.moments(in: score, bars: 1...score.barCount, hands: hands).map { score.bar(atBeat: $0.start) })
            guard !bars.isEmpty else { return nil }
            return bars.map { hands == .both ? value($0, .both) : max(value($0, hands), value($0, .both)) }.reduce(0, +) / Double(bars.count)
        }
        right = average(.right)
        left = average(.left)
        both = right != nil && left != nil ? average(.both) : nil
        if let right, let left, let both {
            total = (1 - Self.bothHandsWeight) / 2 * (right + left) + Self.bothHandsWeight * both
        } else {
            total = right ?? left ?? 0
        }
    }
}
