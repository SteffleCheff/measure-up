import Foundation

/// Listens to one try of a phrase like a teacher: finds the one spot that needs work most, says what happened there,
/// and makes a small drill of just those notes.
enum LessonCoach {
    struct Attempt {
        let moments: [ScoreMoment]
        /// The first wrong key played at each moment.
        var wrongKeys: [Int: Int] = [:]
        /// In time only: the mark of each moment.
        var marks: [BeatFollower.Mark?]? = nil
        /// At the learner's pace only: when each moment was done.
        var times: [Date] = []
        /// In time only: long notes let go before their time was over.
        var letGo: Set<Int> = []

        /// The share of the moments right the first time.
        var share: Double {
            guard !moments.isEmpty else { return 0 }
            let right = moments.indices.filter { index in
                wrongKeys[index] == nil && marks.map { index < $0.count && $0[index] != nil && $0[index] != .missed } ?? (index < times.count)
            }
            return Double(right.count) / Double(moments.count)
        }
    }

    /// `index` is the moment to work on, `times` how often the same move went wrong.
    enum Advice: Equatable {
        case clean
        case wrongKey(index: Int, played: Int, times: Int)
        case offTheBeat(index: Int, times: Int)
        case letsGo(index: Int, times: Int)
        case hesitates(index: Int, times: Int)
        case rushes, drags
    }

    /// A pause this many times longer than the usual one is a hesitation, and at least `pauseSeconds` longer.
    static let pauseFactor = 2.0
    static let pauseSeconds = 0.8
    /// This share of the notes early (or late) is a habit, not a slip.
    static let habitShare = 0.3

    static func advice(for attempt: Attempt) -> Advice {
        let moments = attempt.moments
        // Right key, wrong time is about the beat, not about the key.
        let wrong = attempt.wrongKeys.filter { !moments[$0.key].notes.contains($0.value) }
        if let spot = mostTrouble(at: Array(wrong.keys), in: moments), let played = wrong[spot.index] {
            return .wrongKey(index: spot.index, played: played, times: spot.times)
        }
        if let marks = attempt.marks {
            if let spot = mostTrouble(at: Array(attempt.letGo), in: moments) { return .letsGo(index: spot.index, times: spot.times) }
            let missed = marks.indices.filter { marks[$0] == .missed || marks[$0] == nil }
            if let spot = mostTrouble(at: missed, in: moments) { return .offTheBeat(index: spot.index, times: spot.times) }
            let habit = max(2, Int((Double(marks.count) * habitShare).rounded(.up)))
            if marks.filter({ $0 == .early }).count >= habit { return .rushes }
            if marks.filter({ $0 == .late }).count >= habit { return .drags }
            return .clean
        }
        if let spot = mostTrouble(at: hesitations(attempt), in: moments) { return .hesitates(index: spot.index, times: spot.times) }
        return .clean
    }

    /// The moments the learner reached after a pause much longer than their usual one, measured in beats of the music.
    private static func hesitations(_ attempt: Attempt) -> [Int] {
        let count = min(attempt.moments.count, attempt.times.count)
        guard count >= 4 else { return [] }
        let gaps = (1..<count).map { index in
            attempt.times[index].timeIntervalSince(attempt.times[index - 1]) / (attempt.moments[index].start - attempt.moments[index - 1].start)
        }
        let usual = gaps.sorted()[gaps.count / 2]
        return gaps.indices.filter { gaps[$0] > usual * pauseFactor && gaps[$0] > usual + pauseSeconds }.map { $0 + 1 }
    }

    /// The move (from one note to the next) that goes wrong most often, the first one when several do.
    private static func mostTrouble(at indices: [Int], in moments: [ScoreMoment]) -> (index: Int, times: Int)? {
        struct Move: Hashable { let from: Set<Int>?, to: Set<Int> }
        let groups = Dictionary(grouping: indices.sorted()) { Move(from: $0 > 0 ? moments[$0 - 1].notes : nil, to: moments[$0].notes) }.values
        guard let worst = groups.min(by: { ($1.count, $0[0]) < ($0.count, $1[0]) }) else { return nil }
        return (worst[0], worst.count)
    }

    // MARK: Words

    static func text(for advice: Advice, in moments: [ScoreMoment]) -> String {
        switch advice {
        case .clean:
            return "Every note right."
        case .wrongKey(let index, let played, let times):
            let note = moments[index].notes.min() ?? 0
            let side = played > note ? "too far right" : "too far left"
            let finger = moments[index].events.first?.finger.map { " \(name(note)) is under finger \($0)." } ?? ""
            return "\(times > 1 ? "Each time after \(from(index, moments)) you" : "You") went \(side): \(name(played)) in place of \(name(note)).\(finger)"
        case .offTheBeat(let index, let times):
            guard index > 0 else { return "The first \(name(of: moments[0])) did not come on the click. Count the four clicks out loud, then start." }
            return "\(times > 1 ? "Each time after \(from(index, moments)), the" : "The") \(name(of: moments[index])) did not come on the click."
        case .letsGo(let index, _):
            return "You let go of the \(name(of: moments[index])) too early. Keep the key down until its last beat is over."
        case .hesitates(let index, let times):
            return "You slow down \(times > 1 ? "each time " : "")from \(from(index, moments)) to \(name(of: moments[index]))."
        case .rushes:
            return "You run ahead of the click. Wait until you hear it, then play."
        case .drags:
            return "You come a little after the click. Get the next finger ready early."
        }
    }

    /// The letter alone: the first lessons have not named the octaves yet.
    static func name(_ note: Int) -> String { Note.name(pitchClass: note) }

    private static func name(of moment: ScoreMoment) -> String { name(moment.notes.min() ?? 0) }

    private static func from(_ index: Int, _ moments: [ScoreMoment]) -> String { index > 0 ? name(of: moments[index - 1]) : "the start" }

    // MARK: Drills

    /// How often a drill plays its notes.
    static let drillRounds = 3
    /// The phrase again, this much slower, for a learner who runs ahead, falls behind or lets go too early.
    static let slowerShare = 0.8

    /// Only the notes of the weak spot, three times, at the learner's pace. For the beat: the whole phrase, slower.
    static func drill(for advice: Advice, of score: Score, moments: [ScoreMoment], pace: LessonStep.Pace) -> (score: Score, pace: LessonStep.Pace)? {
        switch advice {
        case .clean:
            return nil
        case .rushes, .drags, .letsGo:
            guard case .inTime(let share) = pace else { return nil }
            return (score, .inTime(share * slowerShare))
        case .wrongKey(let index, _, _), .offTheBeat(let index, _), .hesitates(let index, _):
            return (drill(at: index, of: score, moments: moments), .waits)
        }
    }

    private static func drill(at index: Int, of score: Score, moments: [ScoreMoment]) -> Score {
        // Back to a different note, so the drill is a move and not one key; from the first note, on to the second.
        var first = index - 1
        while first > 0, moments[first].notes == moments[index].notes { first -= 1 }
        let range = index == 0 ? 0...min(1, moments.count - 1) : max(first, index - 2)...index
        let notes = range.compactMap { moments[$0].events.first }
        var events: [ScoreEvent] = []
        for round in 0..<drillRounds {
            for (offset, note) in notes.enumerated() {
                events.append(ScoreEvent(start: Double(round * notes.count + offset), beats: 1, midi: note.midi, hand: note.hand, finger: note.finger))
            }
        }
        return Score(id: "\(score.id)-drill", title: score.title, composer: "", arranger: nil, source: score.source, key: score.key,
                     timeSignature: [4, 4], tempo: 60, events: events)
    }
}
