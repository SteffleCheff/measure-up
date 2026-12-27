import Foundation

/// The honest end of a run through a song: how many bars were clean, against the goal of the path, and which one or two
/// need the most work.
struct RunReport: Equatable {
    /// A bar is weak from this many mistakes on. A single one can be a note the microphone misheard.
    static let weakMistakes = 2
    /// Two weak bars are practised together when that takes at most this many bars.
    static let practiceLength = 4
    /// The same share of clean bars that passes a skill.
    static let goal = PathTuning.songCleanShare

    /// Bars with notes to play. The others say nothing about the run.
    let barCount: Int
    let cleanBars: Int
    /// The one or two bars that went wrong most, in the order of the song.
    /// Empty when the whole passage went wrong, because then no bar stands out.
    let weakBars: [Int]
    /// The part of the passage to practise next, around the weakest bar.
    let practiceBars: ClosedRange<Int>?
    /// The bars with a mistake, in the order of the song.
    let barsWithMistakes: [Int]
    /// nil at my pace, where timing does not count.
    let timing: BeatFollower.Summary?

    /// `mistakes` has every bar with notes, see `ScoreMoment.mistakes`.
    /// `worstSection` is the section the practice teacher picks for this run. It goes before the weakest bars of the whole passage.
    /// `declined` are the bars not to suggest today. The sentence still says how they went.
    init(bars: ClosedRange<Int>, mistakes: [Int: Int], timing: BeatFollower.Summary? = nil, worstSection: ClosedRange<Int>? = nil,
         declined: [ClosedRange<Int>] = []) {
        barCount = mistakes.count
        barsWithMistakes = mistakes.filter { $0.value > 0 }.keys.sorted()
        cleanBars = barCount - barsWithMistakes.count
        self.timing = timing

        // The first bar wins a tie.
        let ranked = mistakes.filter { $0.value >= Self.weakMistakes && worstSection?.contains($0.key) != false }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map(\.key)
        let worst = Array(ranked.prefix(2))
        let open = Array(ranked.filter { !PassageTeacher.isDeclined($0...$0, by: declined) }.prefix(2))
        if let worstSection {
            weakBars = worst.sorted()
            let practice = worstSection.clamped(to: bars)
            practiceBars = practice == bars ? nil : practice
            return
        }
        let isAllThrough = timing != nil && cleanBars * 2 < barCount
        guard !worst.isEmpty, worst.count < barCount, !isAllThrough else {
            weakBars = []
            practiceBars = nil
            return
        }
        weakBars = worst.sorted()
        guard let weakest = open.first else {
            practiceBars = nil
            return
        }
        let both = open.min()!...open.max()!
        // One bar alone is hard to join to the rest again, so the next one comes with it.
        let practice = if open.count == 2 && both.count <= Self.practiceLength {
            both
        } else if weakest < bars.upperBound {
            weakest...(weakest + 1)
        } else {
            max(weakest - 1, bars.lowerBound)...weakest
        }
        practiceBars = practice == bars || PassageTeacher.isDeclined(practice, by: declined) ? nil : practice
    }

    var share: Double { barCount == 0 ? 0 : Double(cleanBars) / Double(barCount) }
    /// The same rule that passes a skill.
    var reachesGoal: Bool { share >= Self.goal }

    var title: String { "\(cleanBars) of \(barCount) \(barCount == 1 ? "bar" : "bars") clean" }
    var goalText: String { reachesGoal ? "Well played" : "The goal is \(Int((Self.goal * 100).rounded()))%" }

    /// What went wrong most, and in time whether the learner rushes or drags.
    var sentence: String {
        [barsSentence, timing?.tendency].compactMap { $0 }.joined(separator: " ")
    }

    private var barsSentence: String {
        if let timing, timing.closeFraction == 0, timing.wrongNotes == 0 { return "No notes were heard." }
        if weakBars.count == 2 { return "Bars \(weakBars[0]) and \(weakBars[1]) went wrong most." }
        if let bar = weakBars.first { return "Bar \(bar) went wrong most." }
        switch barsWithMistakes.count {
        case 0: return barCount == 1 ? "No mistakes." : "No mistakes in any bar."
        case barCount where barCount > 1: return "There were mistakes in every bar."
        case 1: return "There was a mistake in bar \(barsWithMistakes[0])."
        case 2: return "There were mistakes in bars \(barsWithMistakes[0]) and \(barsWithMistakes[1])."
        default: return "There were mistakes in \(barsWithMistakes.count) bars."
        }
    }
}
