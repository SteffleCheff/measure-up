import Foundation

extension PracticeSettings {
    /// One pass at the learner's own pace, keeping their display and tempo for later.
    static func playThrough(_ score: Score, in defaults: UserDefaults = .standard) -> Self {
        let saved = Self.saved(for: score, in: defaults)
        return Self(bars: 1...score.barCount, hands: .both, tempo: saved.tempo, inTime: false,
                    click: false, view: saved.view, repeats: false, playsOtherHand: false)
    }
}
