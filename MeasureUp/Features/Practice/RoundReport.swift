import Foundation

/// What went wrong in a round. Like the score, it counts only the first answer to each question.
struct RoundMistakes: Equatable {
    private struct Slip: Equatable {
        /// What was asked, such as "A" or "Minor 3rd". nil when the question has no short name, such as a melody.
        let asked: String?
        /// The wrong answer, where it has a name.
        let played: String?
    }

    private var slips: [Slip] = []
    private var early = 0, late = 0, missed = 0, extra = 0
    /// "extra tap", or "wrong note" where the notes are written.
    private var extraName = "extra tap"

    mutating func add(asked: String?, played: String? = nil) {
        slips.append(Slip(asked: asked, played: played))
    }

    mutating func add(rhythm summary: BeatFollower.Summary, extra name: String = "extra tap") {
        extraName = name
        early += summary.early
        late += summary.late
        missed += summary.missed
        extra += summary.wrongNotes
    }

    /// One sentence on what went wrong most, or nil when nothing did.
    var sentence: String? {
        rhythmSentence ?? mixUp ?? hardest ?? missedOnce ?? unnamed
    }

    private var rhythmSentence: String? {
        let parts = [(early, "early"), (late, "late"), (missed, "missed"), (extra, extra == 1 ? extraName : extraName + "s")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        guard !parts.isEmpty else { return nil }
        let tendency = BeatFollower.Summary(early: early, late: late).tendency
        return [Self.list(parts) + ".", tendency].compactMap { $0 }.joined(separator: " ")
    }

    /// The two answers taken for each other most, when that happened more than once.
    private var mixUp: String? {
        let pairs = slips.compactMap { slip in
            slip.asked.flatMap { asked in slip.played.map { [asked, $0].sorted() } }
        }
        guard let (pair, _) = Self.mostRepeated(pairs) else { return nil }
        return pair[0] == pair[1] ? "You played \(pair[0]) in the wrong octave." : "You mixed up \(pair[0]) and \(pair[1])."
    }

    /// The question missed most, when that happened more than once.
    private var hardest: String? {
        Self.mostRepeated(slips.compactMap(\.asked)).map { "You missed \($0.0) \($0.1 == 2 ? "twice" : "\($0.1) times")." }
    }

    /// Up to three questions, each missed once.
    private var missedOnce: String? {
        let asked = slips.compactMap(\.asked)
        guard !asked.isEmpty else { return nil }
        return asked.count <= 3 ? "You missed \(Self.list(asked))." : "You missed \(asked.count) different ones, no one more than once."
    }

    private var unnamed: String? {
        slips.isEmpty ? nil : slips.count == 1 ? "One needed a second try." : "\(slips.count) needed a second try."
    }

    /// The element found most often, and how often, if more than once. The first to come wins a tie.
    private static func mostRepeated<Element: Hashable>(_ elements: [Element]) -> (Element, Int)? {
        let counts = Dictionary(elements.map { ($0, 1) }, uniquingKeysWith: +)
        guard let most = counts.values.max(), most > 1, let element = elements.first(where: { counts[$0] == most }) else { return nil }
        return (element, most)
    }

    /// "C", "C and E", "C, E and G".
    private static func list(_ parts: [String]) -> String {
        guard parts.count > 1, let last = parts.last else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + last
    }
}

/// The honest end of a round: how much was right first time, against the goal of the path.
struct RoundReport: Equatable {
    let game: PracticeGame
    let score: GameScore
    let mistakes: RoundMistakes
    /// The best points before this round.
    let previousBest: Int

    static let goal = PathTuning.gameAccuracy

    var answers: Int { score.correct + score.wrong }
    /// Rounded down, so 89.9% never reads as the 90% it did not reach.
    var percent: Int { answers == 0 ? 0 : score.correct * 100 / answers }
    /// The same rule that passes a skill.
    var reachesGoal: Bool { PathProgress.roundPasses(score) }
    var isTooShort: Bool { answers < PathTuning.minimumAnswers }

    /// What the percentage counts.
    var measure: String { game.countsTiming ? "on time" : "right first time" }

    var goalText: String {
        if reachesGoal { return "Goal reached" }
        if isTooShort { return "Too short to count. The goal needs \(PathTuning.minimumAnswers) answers." }
        return "The goal is \(Int((Self.goal * 100).rounded()))%"
    }

    var mistakesText: String { mistakes.sentence ?? (game.countsTiming ? "Every note was on time." : "Everything was right first time.") }

    var pointsText: String {
        score.points > previousBest ? "\(score.points) points, your best so far" : "\(score.points) points, your best is \(previousBest)"
    }
}
