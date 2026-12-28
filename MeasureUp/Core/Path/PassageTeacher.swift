import Foundation

/// How the learner got into bar 9 or 13 in one take. Calculated from the take, and again when `PassageTeacher.rules`
/// changes, so a better rule also improves old takes.
struct Attempt: Codable, Equatable {
    /// `start`: the take begins at the bar. `join`: the learner plays into it from an earlier bar.
    enum Entry: String, CaseIterable, Codable { case start, join }
    enum Result: String, Codable { case clean, recovered, broken, notSure }
    enum Reason: String, Codable {
        case firstTry
        // The trouble the learner recovered from.
        case wrongKey, longGap, groupSkipped
        // Stuck first, then a clean pass in the same take.
        case startedOver
        // How it broke down: the take ended there, or the learner made more mistakes and played on.
        // An attempt that is not sure can also have stopped.
        case stopped, moreMistakes
        // Why it is not sure.
        case wrongKeyBeforeStart, interrupted, unclearApproach, gapTooLong, unknownPace, microphone, repeatedNoteSkipped, laterSlip
    }

    let bar: Int
    let entry: Entry
    let result: Result
    let reason: Reason
}

/// A passage and how the learner got into it: what an offer is about.
struct Place: Codable, Equatable {
    let bar: Int
    let entry: Attempt.Entry

    /// The exercise. A join needs the bar before it too.
    var bars: ClosedRange<Int> { (entry == .join ? bar - 1 : bar)...bar + 1 }
    /// Where Home starts on a later day: at the passage for a start, one phrase earlier for a join.
    var visitBar: Int { entry == .join ? bar - 4 : bar }

    var message: String {
        switch (bar, entry) {
        case (9, .start): "Start bar 9 on D with your left thumb. Keep going."
        case (9, .join): "Hold the long C. Get your left thumb ready over D for bar 9."
        case (_, .start): "Hear the tune return. Start bar 13 on middle C."
        case (_, .join): "Hold the long G. Get your right thumb ready over middle C for bar 13."
        }
    }
}

/// One offered exercise and what became of it, saved next to the takes. New fields must be optional.
struct PassageOffer: Codable, Equatable {
    let place: Place
    let offered: Date
    var declined: Date?
    /// When the exercise was played cleanly.
    var exercised: Date?
    /// When Home's visit on a later day was started.
    var returned: Date?
    /// Whether the first attempt in the piece after the exercise was clean. None until there is one.
    var improved: Bool?
    /// The same for the first attempt on a later day.
    var held: Bool?

    /// Neither answered with "Not now" nor practised.
    var isOpen: Bool { declined == nil && exercised == nil }
}

/// The rules for the two places in Au clair de la lune where the other hand takes over.
/// See docs/teacher-first-milestone.md, section 3.
enum PassageTeacher {
    /// The left thumb takes over in bar 9, the right thumb in bar 13. The first one goes first when both are due.
    static let bars = [9, 13]
    /// Count this up with every change of the rules or of `bars`, so the saved takes are judged again.
    static let rules = 1

    // Guesses, to change after the piano test. `TakeRecorder.leadIn` is one too.
    static let brokenForOffer = 2
    static let notesAfter = 3
    static let wrongKeysBeforeStop = 2
    static let approachMatched = 0.8
    static let notesForPace = 4
    static let longGapFactor = 1.5
    /// How much longer than expected a gap is, in milliseconds.
    static let longGap = 2500.0
    static let gapTooLong = 15_000.0
    /// Keys this soon after the last press of the take before still belong to that take, like a bouncing last note.
    static let leftover: TimeInterval = 1

    /// The passage and entry to offer an exercise for. `attempts` are in the order they were played.
    static func dueOffer(after attempts: [Attempt]) -> Place? {
        for bar in bars {
            for entry in Attempt.Entry.allCases {
                let sinceClean = attempts.reversed().filter { $0.bar == bar && $0.entry == entry }.prefix { $0.result != .clean }
                if sinceClean.count(where: { $0.result == .broken }) >= brokenForOffer { return Place(bar: bar, entry: entry) }
            }
        }
        return nil
    }

    /// The offer due at `now`, from the saved takes and what the learner answered before.
    static func due(after takes: [(date: Date, attempts: [Attempt])], offers: [PassageOffer], at now: Date) -> Place? {
        dueOffer(after: takes.flatMap { take in take.attempts.filter { counts($0, on: take.date, offers: offers, at: now) } })
    }

    /// Whether an attempt still counts towards an offer. "Not now" silences every offer whose exercise overlaps the
    /// declined one, the start and the join alike, for the rest of that day. From the next day on only the attempts
    /// made after it count. A clean exercise starts the count of its own place again.
    static func counts(_ attempt: Attempt, on date: Date, offers: [PassageOffer], at now: Date) -> Bool {
        let place = Place(bar: attempt.bar, entry: attempt.entry)
        return !offers.contains { offer in
            if let declined = offer.declined, declined <= now, isDeclined(place.bars, by: [offer.place.bars]),
               date <= declined || Calendar.current.isDate(date, inSameDayAs: declined) { return true }
            if offer.place == place, let exercised = offer.exercised, exercised <= now, date <= exercised { return true }
            return false
        }
    }

    /// The one check behind "Not now": bars that overlap a declined exercise are not suggested that day.
    static func isDeclined(_ bars: ClosedRange<Int>, by declined: [ClosedRange<Int>]) -> Bool {
        declined.contains { $0.overlaps(bars) }
    }

    /// The first beats of bars 9 and 13, where these rules replace the older ones: the piece in free practice with both hands.
    static func replacedBeats(in score: Score, hands: Hands, inTime: Bool) -> Set<Double> {
        guard score.id == PilotPiece.starter, hands == .both, !inTime else { return [] }
        return Set(bars.map(score.startBeat(ofBar:)))
    }

    /// One attempt for each passage the take reached. None for exercises, practice in time and one hand.
    /// `previous` is the take before this one.
    static func attempts(in take: Take, after previous: Take? = nil, score: Score) -> [Attempt] {
        guard take.scoreID == PilotPiece.starter, score.id == take.scoreID,
              !take.isExercise, take.tempo == nil, take.hands == .both else { return [] }
        let hasMIDI = take.presses.contains { $0.source == .midi }
        let presses = take.presses.filter { !hasMIDI || $0.source != .microphone }
        let moments = ScoreMoment.moments(in: score, bars: take.bars, hands: take.hands)
        let played = presses.filter { $0.time >= 0 }
        let steps = align(played, with: moments)
        let early = presses.filter { $0.time < 0 && !isLeftover($0, of: take, after: previous) }

        return bars.compactMap { bar in
            guard let first = moments.firstIndex(where: { score.bar(atBeat: $0.start) == bar }),
                  first == 0 ? !steps.isEmpty : steps.contains(where: { $0.moment == first - 1 && $0.kind != .extra }) else { return nil }
            var (result, reason) = first == 0 && early.contains { !moments[0].notes.contains($0.note) }
                ? (.notSure, .wrongKeyBeforeStart)
                : judgeLastPass(into: first, in: moments, presses: played, interruptions: take.interruptions)
            if first == 0, result != .clean, played.count > notesAfter {
                // The learner may have played from an earlier bar than the take begins with.
                let upToHere = ScoreMoment.moments(in: score, bars: 1...take.bars.upperBound, hands: take.hands)
                let start = upToHere.count - moments.count
                if let place = place(of: played[...], in: upToHere, upTo: start)?.index, place < start { (result, reason) = (.notSure, .unclearApproach) }
            }
            return Attempt(bar: bar, entry: first == 0 ? .start : .join, result: result, reason: reason)
        }
    }

    private static func isLeftover(_ press: Take.Press, of take: Take, after previous: Take?) -> Bool {
        guard let previous, let last = previous.presses.last else { return false }
        let wait = take.date.timeIntervalSince(previous.date) + Double(press.time - last.time) / 1000
        return (0...leftover).contains(wait)
    }

    /// Going back to an earlier bar is not a mistake: when the wrong keys at the passage are the notes from
    /// an earlier bar on, only the presses from there on are judged.
    private static func judgeLastPass(into first: Int, in moments: [ScoreMoment], presses: [Take.Press],
                                      interruptions: [Int]) -> (Attempt.Result, Attempt.Reason) {
        let steps = align(presses, with: moments)
        let played = steps.filter { $0.press != nil }
        if let wrong = played.firstIndex(where: { $0.moment == first && $0.kind != .right }), wrong > 0 {
            // The first notes after going back can also fit the line-up, so the way back can be before the first wrong key.
            let passes = (1...wrong).compactMap { index in
                place(of: presses[index...], in: moments, upTo: first).map { (index: index, place: $0.index, end: index + $0.matched) }
            }.filter { $0.place < first && $0.end >= min(wrong + notesAfter + 1, presses.count) }
            if let last = passes.max(by: { $0.end - $0.index < $1.end - $1.index }) {
                return judgeLastPass(into: first - last.place, in: Array(moments[last.place...]), presses: Array(presses[last.index...]),
                                     interruptions: interruptions)
            }
        }
        let judged = judge(first, in: moments, steps: steps, interruptions: interruptions)
        guard judged.0 == .broken, let arrival = played.firstIndex(where: { $0.moment >= first }) else { return judged }
        // The learner got going alone when a later pass, from here or from an earlier bar, is clean.
        let startedOver = presses.indices.dropFirst(arrival + 1).contains { index in
            guard presses.count - index > notesAfter, let place = place(of: presses[index...], in: moments, upTo: first)?.index else { return false }
            let pass = Array(moments[place...])
            return judge(first - place, in: pass, steps: align(Array(presses[index...]), with: pass),
                         interruptions: interruptions.filter { $0 > presses[index].time }).0 == .clean
        }
        return startedOver ? (.recovered, .startedOver) : judged
    }

    /// The start of the bar, not after `first`, that the presses follow the longest without a mistake.
    /// Of equally long ones, the last. They must follow it for the first note and the next 3, or until the learner stopped.
    private static func place(of presses: ArraySlice<Take.Press>, in moments: [ScoreMoment], upTo first: Int) -> (index: Int, matched: Int)? {
        // Every bar of this piece begins with a note on a whole multiple of 4 beats.
        let best = (0...first).filter { moments[$0].start.truncatingRemainder(dividingBy: 4) == 0 }
            .map { place in (index: place, matched: zip(presses, moments[place...]).prefix { $1.notes.contains($0.note) }.count) }
            .reversed().max { $0.matched < $1.matched }
        return best.flatMap { $0.matched >= min(presses.count, notesAfter + 1) ? $0 : nil }
    }

    /// `first` is the index of the first note of the passage in `moments`.
    private static func judge(_ first: Int, in moments: [ScoreMoment], steps: [Step],
                              interruptions: [Int]) -> (Attempt.Result, Attempt.Reason) {
        let before = steps.filter { $0.moment < first }
        guard let arrival = steps.first(where: { $0.moment >= first && $0.press != nil }) else { return (.notSure, .stopped) }

        let repeats = first..<(moments[first...].firstIndex { $0.notes != moments[first].notes } ?? moments.count)
        let groupSkipped = steps.count { repeats.contains($0.moment) && $0.kind == .missing } == repeats.count
        let next = groupSkipped ? repeats.upperBound : first + 1
        let following = steps.filter { (next..<next + notesAfter).contains($0.moment) }
        let wrongKeys = steps.count { $0.moment == first && ($0.kind == .extra || $0.kind == .wrong) }

        let left = before.last { $0.press != nil }
        let end = steps.last { $0.moment < next + notesAfter && $0.press != nil }?.press
        if let end, interruptions.contains(where: { $0 > left?.press?.time ?? .min && $0 <= end.time }) { return (.notSure, .interrupted) }

        var hasLongGap = false
        var knowsPace = true
        if let left, let from = left.press, let to = arrival.press {
            guard Double(before.count { $0.kind == .right }) >= Double(first) * approachMatched else { return (.notSure, .unclearApproach) }
            if let pace = pace(of: steps, in: moments, without: first) {
                let expected = pace * (moments[arrival.moment].start - moments[left.moment].start)
                let gap = Double(to.time - from.time)
                if gap > expected + gapTooLong { return (.notSure, .gapTooLong) }
                hasLongGap = gap > expected * longGapFactor && gap >= expected + longGap
            } else {
                knowsPace = false
            }
        }

        let slips = following.filter { $0.kind != .right }
        let isClean = slips.isEmpty && following.count == notesAfter
        // Nobody can tell which of the repeated notes was skipped, so this never counts as breaking down.
        let onlySkipsRepeats = !slips.isEmpty && slips.allSatisfy { $0.kind == .missing && repeats.contains($0.moment) }
        let trouble: Attempt.Reason? = wrongKeys > 0 ? .wrongKey : groupSkipped ? .groupSkipped : hasLongGap ? .longGap : nil

        guard let trouble else {
            if isClean { return knowsPace ? (.clean, .firstTry) : (.notSure, .unknownPace) }
            return (.notSure, onlySkipsRepeats ? .repeatedNoteSkipped : slips.isEmpty ? .stopped : .laterSlip)
        }
        if steps.contains(where: { $0.press?.source == .microphone }) { return (.notSure, .microphone) }
        if isClean { return (.recovered, trouble) }
        if onlySkipsRepeats { return (.notSure, .repeatedNoteSkipped) }
        if slips.isEmpty && wrongKeys < wrongKeysBeforeStop { return (.notSure, .stopped) }
        let playedOn = steps.contains { $0.moment >= next + notesAfter && $0.kind == .right }
        return (.broken, playedOn ? .moreMistakes : .stopped)
    }

    /// The learner's median milliseconds per beat, leaving out the way into the note `first`.
    private static func pace(of steps: [Step], in moments: [ScoreMoment], without first: Int) -> Double? {
        let rates = zip(steps, steps.dropFirst()).compactMap { a, b -> Double? in
            guard a.kind == .right, b.kind == .right, b.moment != first, let from = a.press, let to = b.press else { return nil }
            return Double(to.time - from.time) / (moments[b.moment].start - moments[a.moment].start)
        }.sorted()
        return rates.count >= notesForPace ? rates[rates.count / 2] : nil
    }

    /// One press, one note of the score, or both.
    private struct Step {
        enum Kind { case right, wrong, extra, missing }
        let kind: Kind
        /// The index of the note. For an extra press, the note that was due.
        let moment: Int
        let press: Take.Press?
    }

    /// Lines up the presses with the score with the fewest differences. Notes after the last press are left out.
    private static func align(_ presses: [Take.Press], with moments: [ScoreMoment]) -> [Step] {
        let notes = moments.map(\.notes)
        /// The fewest differences from a press and a note on.
        var cost = Array(repeating: Array(repeating: 0, count: moments.count + 1), count: presses.count + 1)
        for p in presses.indices.reversed() {
            cost[p][moments.count] = presses.count - p
            for m in moments.indices.reversed() {
                let isRight = notes[m].contains(presses[p].note)
                cost[p][m] = min(cost[p + 1][m + 1] + (isRight ? 0 : 1), cost[p + 1][m] + 1, cost[p][m + 1] + 1)
            }
        }
        var steps: [Step] = []
        var p = 0, m = 0
        // Of equally good ways, take the one where wrong keys come before the note they were meant for.
        while p < presses.count {
            let press = presses[p]
            if m < moments.count, notes[m].contains(press.note), cost[p][m] == cost[p + 1][m + 1] {
                steps.append(Step(kind: .right, moment: m, press: press))
                p += 1
                m += 1
            } else if cost[p][m] == cost[p + 1][m] + 1 {
                steps.append(Step(kind: .extra, moment: m, press: press))
                p += 1
            } else if cost[p][m] == cost[p + 1][m + 1] + 1 {
                steps.append(Step(kind: .wrong, moment: m, press: press))
                p += 1
                m += 1
            } else {
                steps.append(Step(kind: .missing, moment: m, press: nil))
                m += 1
            }
        }
        return steps
    }
}
