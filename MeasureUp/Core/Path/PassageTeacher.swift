import Foundation

/// How the learner got into a phrase in one take, in the app only into bar 9 or 13. Calculated from the take, and again
/// when `PassageTeacher.rules` changes, so a better rule also improves old takes.
struct Attempt: Codable, Equatable {
    /// `start`: the take begins in the bar where the phrase starts. `join`: the learner plays into it from an earlier bar.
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
        case wrongKeyBeforeStart, interrupted, unclearApproach, gapTooLong, unknownPace, microphone, repeatedNoteSkipped, chordIncomplete, laterSlip
    }

    let bar: Int
    let entry: Entry
    let result: Result
    let reason: Reason
    /// See `Place.beat`.
    var beat: Double?
    /// The first place in the piece with the same music, when this is a later one.
    var repeats: Place?

    /// Where the phrase starts, in quarter notes from the start of the piece.
    func start(in score: Score) -> Double { beat ?? score.startBeat(ofBar: bar) }

    /// The place this counts for. The same music is one place.
    var place: Place { repeats ?? Place(bar: bar, entry: entry, beat: beat) }
}

/// A passage and how the learner got into it: what an offer is about.
struct Place: Codable, Equatable {
    let bar: Int
    let entry: Attempt.Entry
    /// Where the phrase starts, in quarter notes from the start of the piece like `PhraseStart.beat`. None: on the bar line.
    var beat: Double?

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
    /// Count this up with every change of the rules, a value below, `bars` or the score of Au clair de la lune, so the saved
    /// takes are judged again. `PassageRulesTests` fails when a result changes.
    static let rules = 1

    // Guesses, to change after the piano test. `TakeRecorder.leadIn` is one too.
    static let brokenForOffer = 2
    /// Keys written together are one step.
    static let stepsAfter = 3
    static let wrongKeysBeforeStop = 2
    static let approachMatched = 0.8
    static let notesForPace = 4
    static let longGapFactor = 1.5
    /// How much longer than expected a gap is, in milliseconds.
    static let longGap = 2500.0
    static let gapTooLong = 15_000.0
    /// A key of a chord struck again this soon after another key of it is no mistake, in milliseconds.
    static let repeatWindow = 300
    /// Keys this soon after the last press of the take before still belong to that take, like a bouncing last note.
    static let leftover: TimeInterval = 1

    /// The passage and entry to offer an exercise for. `attempts` are in the order they were played.
    static func dueOffer(after attempts: [Attempt]) -> Place? {
        let due = attempts.map(\.place).filter { place in
            let sinceClean = attempts.reversed().filter { $0.place == place }.prefix { $0.result != .clean }
            return sinceClean.count { $0.result == .broken } >= brokenForOffer
        }
        // The first place in the piece, and its start before its join.
        return due.min { ($0.bar, $0.beat ?? 0, $0.entry == .start ? 0 : 1) < ($1.bar, $1.beat ?? 0, $1.entry == .start ? 0 : 1) }
    }

    /// The offer due at `now`, from the saved takes and what the learner answered before.
    static func due(after takes: [(date: Date, attempts: [Attempt])], offers: [PassageOffer], at now: Date) -> Place? {
        dueOffer(after: takes.flatMap { take in take.attempts.filter { counts($0, on: take.date, offers: offers, at: now) } })
    }

    /// Whether an attempt still counts towards an offer. "Not now" silences every offer whose exercise overlaps the
    /// declined one, the start and the join alike, for the rest of that day. From the next day on only the attempts
    /// made after it count. A clean exercise starts the count of its own place again.
    static func counts(_ attempt: Attempt, on date: Date, offers: [PassageOffer], at now: Date) -> Bool {
        !offers.contains { offer in
            if let declined = offer.declined, declined <= now, isDeclined(attempt.place.bars, by: [offer.place.bars]),
               date <= declined || Calendar.current.isDate(date, inSameDayAs: declined) { return true }
            if offer.place == attempt.place, let exercised = offer.exercised, exercised <= now, date <= exercised { return true }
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
        return attempts(at: bars.map(score.startBeat(ofBar:)), in: take, after: previous, score: score)
    }

    /// The rules for the phrases that start at `beats`, in any song. Only the tests use it outside Au clair de la lune.
    static func attempts(at beats: [Double], in take: Take, after previous: Take? = nil, score: Score) -> [Attempt] {
        let hasMIDI = take.presses.contains { $0.source == .midi }
        let presses = take.presses.filter { !hasMIDI || $0.source != .microphone }
        let moments = moments(in: score, bars: take.bars, hands: take.hands)
        let played = presses.filter { $0.time >= 0 }
        let steps = align(played, with: moments)
        let early = presses.filter { $0.time < 0 && !isLeftover($0, of: take, after: previous) }

        return beats.compactMap { beat in
            let bar = score.bar(atBeat: beat)
            guard let first = moments.firstIndex(where: { $0.bar == bar && $0.start >= beat }),
                  first == 0 ? !steps.isEmpty : steps.contains(where: { $0.moment == first - 1 && $0.kind != .extra }) else { return nil }
            // A take begins at a bar line, so a start can have keys of the phrase before it.
            let isStart = moments[0].bar == bar
            var (result, reason) = isStart && early.contains { !moments[0].notes.contains($0.note) }
                ? (.notSure, .wrongKeyBeforeStart)
                : judgeLastPass(into: first, in: moments, presses: played, interruptions: take.interruptions)
            if isStart, result != .clean {
                // The learner may have played from an earlier bar than the take begins with.
                let upToHere = self.moments(in: score, bars: 1...take.bars.upperBound, hands: take.hands)
                let start = upToHere.count - moments.count
                if let place = place(of: played[...], in: upToHere, upTo: start), place.index < start, place.steps > stepsAfter { (result, reason) = (.notSure, .unclearApproach) }
            }
            let entry = isStart ? Attempt.Entry.start : .join
            let here = place(at: beat, entry, in: score)
            return Attempt(bar: bar, entry: entry, result: result, reason: reason, beat: here.beat,
                           repeats: beats.filter { $0 < beat }.sorted().map { place(at: $0, entry, in: score) }
                               .first { isSameMusic($0, here, in: score) })
        }
    }

    private static func place(at beat: Double, _ entry: Attempt.Entry, in score: Score) -> Place {
        let bar = score.bar(atBeat: beat)
        return Place(bar: bar, entry: entry, beat: beat == score.startBeat(ofBar: bar) ? nil : beat)
    }

    /// Whether two places have the same notes in the same rhythm, from the start of the phrase to the end of the bar after it.
    /// For a join the way in must be the same too, from the bar before on.
    private static func isSameMusic(_ a: Place, _ b: Place, in score: Score) -> Bool {
        func music(_ place: Place) -> [(beat: Double, notes: Set<Int>)] {
            let start = place.beat ?? score.startBeat(ofBar: place.bar)
            return ScoreMoment.moments(in: score, bars: place.bars, hands: .both)
                .filter { place.entry == .join || $0.start >= start }.map { ($0.start - start, $0.notes) }
        }
        let a = music(a), b = music(b)
        return a.count == b.count && zip(a, b).allSatisfy { $0.notes == $1.notes && abs($0.beat - $1.beat) < BeatGrid.tolerance }
    }

    /// Keys written together: one step, played in any order.
    private struct Moment {
        let start: Double
        let notes: Set<Int>
        let bar: Int
        /// The first step of its bar.
        let opensBar: Bool
        let isOnBarLine: Bool
        /// The length of a beat here, in quarter notes like `start`.
        let beat: Double

        /// Whether `press` strikes a key of this chord again, right after `before` played another one. That is no mistake.
        func isRepeated(_ press: Take.Press, after before: Take.Press) -> Bool {
            notes.count > 1 && notes.contains(press.note) && notes.contains(before.note)
                && press.time - before.time <= PassageTeacher.repeatWindow
        }
    }

    private static func moments(in score: Score, bars: ClosedRange<Int>, hands: Hands) -> [Moment] {
        var last = 0
        return ScoreMoment.moments(in: score, bars: bars, hands: hands).map {
            let bar = score.bar(atBeat: $0.start)
            defer { last = bar }
            return Moment(start: $0.start, notes: $0.notes, bar: bar, opensBar: bar != last,
                          isOnBarLine: $0.start == score.startBeat(ofBar: bar), beat: 4 / Double(score.timeSignature(ofBar: bar)[1]))
        }
    }

    /// The first step of a phrase. When it starts inside a bar, all steps up to the next bar line: they lead into the phrase,
    /// so a slip there is trouble at its start.
    private static func opening(of first: Int, in moments: [Moment]) -> Range<Int> {
        guard !moments[first].isOnBarLine else { return first..<first + 1 }
        return first..<(moments[(first + 1)...].firstIndex { $0.opensBar } ?? moments.count)
    }

    private static func isLeftover(_ press: Take.Press, of take: Take, after previous: Take?) -> Bool {
        guard let previous, let last = previous.presses.last else { return false }
        let wait = take.date.timeIntervalSince(previous.date) + Double(press.time - last.time) / 1000
        return (0...leftover).contains(wait)
    }

    /// Going back to an earlier bar is not a mistake: when the wrong keys at the passage are the notes from
    /// an earlier bar on, only the presses from there on are judged. Going back to the bar line of the same bar is
    /// starting the phrase over, so that is never clean.
    private static func judgeLastPass(into first: Int, in moments: [Moment], presses: [Take.Press],
                                      interruptions: [Int]) -> (Attempt.Result, Attempt.Reason) {
        let steps = align(presses, with: moments)
        let played = steps.filter { $0.press != nil }
        let opening = opening(of: first, in: moments)
        if let wrong = played.firstIndex(where: { opening.contains($0.moment) && $0.kind != .right && $0.kind != .repeated }), wrong > 0 {
            // The first notes after going back can also fit the line-up, so the way back can be before the first wrong key.
            // It never starts between the keys of a chord.
            let passes = (1...wrong).filter { index in
                let pair = played[(index - 1)...index]
                return !(pair.allSatisfy { $0.kind == .right } && pair.first?.moment == pair.last?.moment)
            }.compactMap { index in
                place(of: presses[index...], in: moments, upTo: first).map { (index: index, place: $0.index, end: index + $0.matched) }
            }.filter { $0.place < first && $0.end >= min(wrong + stepsAfter + 1, presses.count) }
            if let last = passes.max(by: { $0.end - $0.index < $1.end - $1.index }) {
                let judged = judgeLastPass(into: first - last.place, in: Array(moments[last.place...]), presses: Array(presses[last.index...]),
                                           interruptions: interruptions)
                let isSameBar = moments[last.place].bar == moments[first].bar
                return isSameBar && judged.0 == .clean ? (.recovered, .startedOver) : judged
            }
        }
        let judged = judge(first, in: moments, steps: steps, interruptions: interruptions)
        guard judged.0 == .broken, let arrival = played.firstIndex(where: { $0.moment >= first }) else { return judged }
        // The learner got going alone when a later pass, from here or from an earlier bar, is clean.
        let startedOver = presses.indices.dropFirst(arrival + 1).contains { index in
            guard presses.count - index > stepsAfter, let place = place(of: presses[index...], in: moments, upTo: first)?.index else { return false }
            let pass = Array(moments[place...])
            return judge(first - place, in: pass, steps: align(Array(presses[index...]), with: pass),
                         interruptions: interruptions.filter { $0 > presses[index].time }).0 == .clean
        }
        return startedOver ? (.recovered, .startedOver) : judged
    }

    /// The start of a bar before `first`, or `first` itself, that the presses follow the longest without a mistake.
    /// Of equally long ones, the last. They must follow it for the first step and the next 3, or until the learner stopped.
    private static func place(of presses: ArraySlice<Take.Press>, in moments: [Moment], upTo first: Int) -> (index: Int, matched: Int, steps: Int)? {
        let best = (0...first).filter { moments[$0].opensBar || $0 == first }
            .map { place in
                let (matched, steps) = follow(presses, in: moments[place...])
                return (index: place, matched: matched, steps: steps)
            }
            .reversed().max { $0.matched < $1.matched }
        return best.flatMap { $0.matched == presses.count || $0.steps > stepsAfter ? $0 : nil }
    }

    /// How many presses follow the score without a mistake, and how many steps they complete.
    private static func follow(_ presses: ArraySlice<Take.Press>, in moments: ArraySlice<Moment>) -> (matched: Int, steps: Int) {
        var matched = 0, steps = 0
        var last: Moment?
        for moment in moments {
            var due = moment.notes
            while !due.isEmpty {
                guard matched < presses.count else { return (matched, steps) }
                let index = presses.startIndex + matched
                let isRepeated = matched > 0 && [last, moment].contains { $0?.isRepeated(presses[index], after: presses[index - 1]) == true }
                guard due.remove(presses[index].note) != nil || isRepeated else { return (matched, steps) }
                matched += 1
            }
            steps += 1
            last = moment
        }
        return (matched, steps)
    }

    /// `first` is the index of the first step of the phrase in `moments`.
    private static func judge(_ first: Int, in moments: [Moment], steps: [Step],
                              interruptions: [Int]) -> (Attempt.Result, Attempt.Reason) {
        let before = steps.filter { $0.moment < first }
        guard let arrival = steps.first(where: { $0.moment >= first && $0.press != nil }) else { return (.notSure, .stopped) }

        let repeats = first..<(moments[first...].firstIndex { $0.notes != moments[first].notes } ?? moments.count)
        let groupSkipped = steps.count { repeats.contains($0.moment) && $0.kind == .missing } == repeats.count
        let opening = opening(of: first, in: moments)
        let next = max(groupSkipped ? repeats.upperBound : first + 1, opening.upperBound)
        // The next 3 steps, or the rest of the beat when it has more.
        let beatEnd = moments[next - 1].start + moments[next - 1].beat - 0.001
        let end = max(next + stepsAfter, moments.firstIndex { $0.start >= beatEnd } ?? moments.count)
        let following = steps.filter { (next..<end).contains($0.moment) }
        let wrongKeys = steps.count { opening.contains($0.moment) && ($0.kind == .extra || $0.kind == .wrong) }

        let left = before.last { $0.press != nil }
        let last = steps.last { $0.moment < end && $0.press != nil }?.press
        if let last, interruptions.contains(where: { $0 > left?.press?.time ?? .min && $0 <= last.time }) { return (.notSure, .interrupted) }

        var hasLongGap = false
        var knowsPace = true
        if let left, let from = left.press, let to = arrival.press {
            // The keys before a start are few and belong to the phrase before. They say nothing about this one.
            let isStart = moments[0].bar == moments[first].bar
            guard isStart || Double(before.count { $0.kind == .right }) >= Double(moments[..<first].reduce(0) { $0 + $1.notes.count }) * approachMatched else { return (.notSure, .unclearApproach) }
            if let pace = pace(of: steps, in: moments, without: first) {
                let expected = pace * (moments[arrival.moment].start - moments[left.moment].start)
                let gap = Double(to.time - from.time)
                if gap > expected + gapTooLong { return (.notSure, .gapTooLong) }
                hasLongGap = gap > expected * longGapFactor && gap >= expected + longGap
            } else {
                knowsPace = isStart
            }
        }

        // A stop between the keys of the first chord. They are written together, so no wait is expected.
        let keys = steps.compactMap { $0.moment == first && $0.kind == .right ? $0.press : nil }
        let stop = zip(keys, keys.dropFirst()).map { Double($1.time - $0.time) }.max() ?? 0
        if stop > gapTooLong { return (.notSure, .gapTooLong) }
        hasLongGap = hasLongGap || stop >= longGap

        // Playing on without the notes that lead into the phrase is one slip, not several.
        let skipped = groupSkipped ? [] : steps.filter { opening.dropFirst().contains($0.moment) && $0.kind == .missing }
        let slips = skipped + following.filter { [.wrong, .extra, .missing].contains($0.kind) }
        let isThrough = Set(following.map(\.moment)).count == end - next && !following.contains { $0.kind == .unfinished }
        // A chord without all its keys is neither clean nor trouble.
        let isIncomplete = steps.contains { $0.kind == .incomplete && (first..<end).contains($0.moment) }
        let isClean = slips.isEmpty && isThrough && !isIncomplete
        // Nobody can tell which of the repeated notes was skipped, so this never counts as breaking down.
        let onlySkipsRepeats = !slips.isEmpty && slips.allSatisfy { $0.kind == .missing && repeats.contains($0.moment) }
        let trouble: Attempt.Reason? = wrongKeys > 0 ? .wrongKey : groupSkipped ? .groupSkipped : hasLongGap ? .longGap : nil

        guard let trouble else {
            if isClean { return knowsPace ? (.clean, .firstTry) : (.notSure, .unknownPace) }
            return (.notSure, onlySkipsRepeats ? .repeatedNoteSkipped : !slips.isEmpty ? .laterSlip : isIncomplete ? .chordIncomplete : .stopped)
        }
        if steps.contains(where: { $0.press?.source == .microphone }) { return (.notSure, .microphone) }
        if isClean { return (.recovered, trouble) }
        if onlySkipsRepeats { return (.notSure, .repeatedNoteSkipped) }
        if slips.isEmpty && isThrough { return (.notSure, .chordIncomplete) }
        if slips.isEmpty && wrongKeys < wrongKeysBeforeStop { return (.notSure, .stopped) }
        let playedOn = steps.contains { $0.moment >= end && $0.kind == .right }
        return (.broken, playedOn ? .moreMistakes : .stopped)
    }

    /// The learner's median milliseconds per beat, leaving out the way into the step `first`.
    private static func pace(of steps: [Step], in moments: [Moment], without first: Int) -> Double? {
        // A step is played when its first key goes down.
        var begun: Set<Int> = []
        let steps = steps.filter { $0.kind != .repeated && ($0.kind != .right || begun.insert($0.moment).inserted) }
        let rates = zip(steps, steps.dropFirst()).compactMap { a, b -> Double? in
            guard a.kind == .right, b.kind == .right, b.moment != first, let from = a.press, let to = b.press else { return nil }
            return Double(to.time - from.time) / (moments[b.moment].start - moments[a.moment].start)
        }.sorted()
        return rates.count >= notesForPace ? rates[rates.count / 2] : nil
    }

    /// One press lined up with the score, or keys of the score without a press.
    private struct Step {
        enum Kind {
            case right, wrong, extra
            /// A key of the chord just played, struck again.
            case repeated
            /// No key of the moment was played.
            case missing
            /// Only some keys of a chord were played: the learner played on, or the take ended there.
            case incomplete, unfinished
        }
        let kind: Kind
        /// The index of the moment. For an extra press, the moment that was due.
        let moment: Int
        let press: Take.Press?
    }

    /// Lines up the presses with the score with the fewest differences. Notes after the last press are left out.
    private static func align(_ presses: [Take.Press], with moments: [Moment]) -> [Step] {
        /// The fewest differences from a press and a moment on.
        var cost = Array(repeating: Array(repeating: 0, count: moments.count + 1), count: presses.count + 1)

        /// The best number of presses to play a moment with, from press `p` on, and the differences from there on.
        func group(_ p: Int, _ m: Int) -> (count: Int, cost: Int) {
            let notes = moments[m].notes
            var due = notes
            // Wrong keys, and keys of the chord struck again.
            var surplus = 0
            var best = (count: 0, cost: Int.max)
            // More of them than the chord has notes never belong to it.
            for end in p + 1...presses.count {
                guard !due.isEmpty, surplus <= notes.count else { break }
                if due.remove(presses[end - 1].note) == nil { surplus += 1 }
                // A wrong key can take the place of a missing one. The end of the take leaves nothing missing.
                let differences = (end == presses.count ? surplus : max(surplus, due.count)) + cost[end][m + 1]
                if differences < best.cost { best = (end - p, differences) }
            }
            return best
        }

        for p in presses.indices.reversed() {
            cost[p][moments.count] = presses.count - p
            for m in moments.indices.reversed() {
                cost[p][m] = min(group(p, m).cost, cost[p + 1][m] + 1, cost[p][m + 1] + moments[m].notes.count)
            }
        }
        var steps: [Step] = []
        var p = 0, m = 0
        // Of equally good ways, take the one where wrong keys come before the note they were meant for.
        while p < presses.count {
            let group = m < moments.count ? group(p, m) : nil
            if let group, group.cost == cost[p][m], moments[m].notes.contains(presses[p].note) || cost[p][m] != cost[p + 1][m] + 1 {
                let notes = moments[m].notes
                let played = presses[p..<p + group.count]
                steps += played.map { Step(kind: notes.contains($0.note) ? .right : .wrong, moment: m, press: $0) }
                p += group.count
                let due = notes.subtracting(played.map(\.note)).count
                if due > 0, p == presses.count {
                    if due < notes.count { steps.append(Step(kind: .unfinished, moment: m, press: nil)) }
                } else if due > 0, played.count < notes.count {
                    steps.append(Step(kind: .incomplete, moment: m, press: nil))
                }
                m += 1
            } else if cost[p][m] == cost[p + 1][m] + 1 {
                // When a single note after a chord is one of its keys, a repeat of the chord lines up after that note.
                let chord = m > 1 && moments[m - 1].notes.count == 1 && moments[m - 1].notes.isSubset(of: moments[m - 2].notes) ? m - 2 : m - 1
                let before = steps.last { $0.kind == .repeated || $0.kind == .right && $0.moment == chord }?.press
                // If the same key was struck twice, the first one was the repeat and this one is the single note.
                let single = steps.last { $0.kind == .right && $0.moment == m - 1 && chord < m - 1 && $0.press?.note == presses[p].note }?.press
                let isRepeated = before.map { moments[chord].isRepeated(single ?? presses[p], after: $0) } ?? false
                steps.append(Step(kind: isRepeated ? .repeated : .extra, moment: isRepeated ? m - 1 : m, press: presses[p]))
                p += 1
            } else {
                steps.append(Step(kind: .missing, moment: m, press: nil))
                m += 1
            }
        }
        return steps
    }
}
