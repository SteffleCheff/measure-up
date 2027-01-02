import Foundation

/// How the learner got into a phrase in one take. Calculated from the take, and again
/// when `PassageTeacher.rules` changes, so a better rule also improves old takes.
nonisolated struct Attempt: Codable, Equatable {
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
    /// See `Place`.
    var beat: Double?
    var last: Int?
    /// The first place in the piece with the same music, when this is a later one.
    var repeats: Place?
    /// true when a wide left hand broke it, by a note written for the left hand. See `TeacherMemory`.
    var leftSlip: Bool?

    /// Where the phrase starts, in quarter notes from the start of the piece.
    func start(in score: Score) -> Double { beat ?? score.startBeat(ofBar: bar) }

    /// The place this counts for. The same music is one place.
    var place: Place { repeats ?? Place(bar: bar, entry: entry, beat: beat, last: last) }
}

/// A passage and how the learner got into it: what an offer is about.
nonisolated struct Place: Codable, Equatable {
    let bar: Int
    let entry: Attempt.Entry
    /// Where the phrase starts, in quarter notes from the start of the piece like `PhraseStart.beat`. None: on the bar line.
    var beat: Double?
    /// The last bar of the exercise, when it is not the bar after the one where the phrase starts.
    var last: Int?

    /// The exercise. A join needs the bar before it too.
    var bars: ClosedRange<Int> { (entry == .join ? bar - 1 : bar)...(last ?? bar + 1) }

    /// Where Home starts on a later day: at the passage for a start, earlier for a join.
    func visitBar(in score: Score) -> Int {
        guard entry == .join else { return bar }
        return score.id == PilotPiece.starter ? bar - 4 : bar - 1
    }

    func message(in score: Score) -> String {
        if score.id == PilotPiece.starter {
            return switch (bar, entry) {
            case (9, .start): "Start bar 9 on D with your left thumb. Keep going."
            case (9, .join): "Hold the long C. Get your left thumb ready over D for bar 9."
            case (_, .start): "Hear the tune return. Start bar 13 on middle C."
            case (_, .join): "Hold the long G. Get your right thumb ready over middle C for bar 13."
            }
        }
        let opening = ScoreMoment.moments(in: score, bars: bar...bar, hands: .both).first { $0.start >= beat ?? 0 }
        if opening?.notes.count ?? 0 > 1 {
            return entry == .start ? "Play the chord together. Keep going." : "Play into the chord without stopping."
        }
        if beat != nil { return entry == .start ? "Play the lead-in notes and keep going." : "Keep going through the lead-in notes." }
        return entry == .start ? "Get ready for the first note. Keep going." : "Play through the change without stopping."
    }

    /// "Bar 15, beat 3", over the message.
    func caption(in score: Score) -> String { score.location(ofBeat: beat ?? score.startBeat(ofBar: bar)) }
}

/// One offered exercise and what became of it, saved next to the takes. New fields must be optional.
nonisolated struct PassageOffer: Codable, Equatable {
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

/// The rules for getting into a phrase, and which songs and phrases they are for.
/// See docs/teacher-first-milestone.md, section 3.
nonisolated enum PassageTeacher {
    /// The bars where the sections of the hand-written guides in `PilotPiece` start. In Au clair de la lune only those where
    /// the other thumb takes over.
    static let guideBars = [
        PilotPiece.starter: [9, 13], "ode-to-joy": [1, 5, 9, 13], "beethoven-symphony-7-allegretto": [1, 5, 9, 13, 17, 21],
        "mozart-twinkle-theme": [1, 5, 9, 13, 17, 21], "mary-had-a-little-lamb": [1, 3, 5, 7]
    ]
    /// Count this up with every change of the rules, a value below or the notes of a song, so the saved takes are judged
    /// again. A changed phrase start does that by itself. `PassageRulesTests` fails when a result changes.
    static let rules = 2
    /// A longer take is not judged. It takes too much time and memory.
    static let longestTake = 10_000
    /// The same for the keys of a take times the notes and chords in its bars: the table to judge it stays below 160 MB.
    static let largestTable = 40_000_000

    static func isTooLong(_ take: Take, in score: Score) -> Bool {
        let beats = score.startBeat(ofBar: take.bars.lowerBound)..<score.startBeat(ofBar: take.bars.upperBound + 1)
        return take.presses.count >= longestTake || take.presses.count * score.events.count { beats.contains($0.start) } > largestTable
    }

    /// Whether takes of this score are recorded and judged: every song, but not the exercises of the learning map.
    @MainActor static func teaches(_ score: Score) -> Bool { Practice.exercises[score.id] == nil }

    /// Where the phrases start that the rules look at, in quarter notes from the start of the piece. Only the sure ones, the
    /// others stay silent: from the guide, from the list in the song's file or else the first note. In an imported song those
    /// that the learner set or confirmed.
    static func starts(in score: Score) -> [Double] {
        if score.importedAt != nil { return Set((score.phraseEdits ?? []).compactMap(\.beat)).sorted() }
        if let bars = guideBars[score.id] { return bars.map(score.startBeat(ofBar:)) }
        if let phrases = score.phrases { return phrases.filter(\.isSure).map(\.beat) }
        return score.events.first { !$0.isTied }.map { [$0.start] } ?? []
    }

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
        var places: [Place] = []
        for attempt in attempts where !places.contains(attempt.place) { places.append(attempt.place) }
        let due = places.filter { place in
            let sinceClean = attempts.reversed().filter { $0.place == place }.prefix { $0.result != .clean }
            return sinceClean.count { $0.result == .broken } >= brokenForOffer
        }
        // The first place in the piece, and its start before its join.
        return due.min { ($0.bar, $0.beat ?? 0, $0.entry == .start ? 0 : 1) < ($1.bar, $1.beat ?? 0, $1.entry == .start ? 0 : 1) }
    }

    /// The offer due at `now`, from the saved takes and what the learner answered before.
    static func due(after takes: [JudgedTake], offers: [PassageOffer], at now: Date) -> Place? {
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

    /// The first beats of the phrases, where these rules replace the older ones: in free practice with both hands.
    static func replacedBeats(in score: Score, hands: Hands, inTime: Bool) -> Set<Double> {
        hands == .both && !inTime ? Set(starts(in: score)) : []
    }

    /// One attempt for each passage the take reached. None for exercises, practice in time and one hand.
    /// `previous` is the take before this one.
    static func attempts(in take: Take, after previous: Take? = nil, score: Score) -> [Attempt] {
        guard score.id == take.scoreID, !take.isExercise, take.tempo == nil, take.hands == .both,
              !isTooLong(take, in: score) else { return [] }
        return attempts(at: starts(in: score), in: take, after: previous, score: score)
    }

    /// The rules for the phrases that start at `beats`, in any song. A phrase without enough music for an exercise is left out.
    static func attempts(at beats: [Double], in take: Take, after previous: Take? = nil, score: Score) -> [Attempt] {
        guard !beats.isEmpty else { return [] }
        let hasMIDI = take.presses.contains { $0.source == .midi }
        let presses = take.presses.filter { !hasMIDI || $0.source != .microphone }
        let piece = moments(in: score, hands: take.hands)
        let moments = piece.filter { take.bars.contains($0.bar) }
        let played = presses.filter { $0.time >= 0 }
        let lineup = Lineup(played, with: moments)
        let steps = lineup.steps(from: (0, 0))
        let early = presses.filter { $0.time < 0 && !isLeftover($0, of: take, after: previous) }

        let bars = Dictionary(grouping: piece, by: \.bar)
        let places = Attempt.Entry.allCases.reduce(into: [:]) { places, entry in
            places[entry] = beats.sorted().compactMap { place(at: $0, entry, in: piece, of: score) }
        }

        return beats.compactMap { beat in
            let bar = score.bar(atBeat: beat)
            guard let first = moments.firstIndex(where: { $0.bar == bar && $0.start >= beat }),
                  first == 0 ? !steps.isEmpty : steps.contains(where: { $0.moment == first - 1 && $0.kind != .extra }) else { return nil }
            // A take begins at a bar line, so a start can have keys of the phrase before it.
            let isStart = moments[0].bar == bar
            let entry = isStart ? Attempt.Entry.start : .join
            guard let here = place(at: beat, entry, in: piece, of: score) else { return nil }
            var isLeftSlip = false
            var (result, reason) = isStart && early.contains { !moments[0].notes.contains($0.note) }
                ? (.notSure, .wrongKeyBeforeStart)
                : judgeLastPass(into: first, in: lineup, steps: steps, interruptions: take.interruptions, isLeftSlip: &isLeftSlip)
            if isStart, result != .clean {
                // The learner may have played from an earlier bar than the take begins with.
                let start = piece.count { $0.bar < take.bars.lowerBound }
                if let place = place(of: played[...], in: piece.prefix(start + moments.count),
                                     barStarts: piece.indices.filter { piece[$0].opensBar }, upTo: start), place.index < start, place.steps > stepsAfter { (result, reason) = (.notSure, .unclearApproach) }
            }
            if result == .broken, let arrival = steps.first(where: { $0.moment >= first && $0.press != nil })?.press,
               let index = played.firstIndex(of: arrival),
               isReplay(played[index...], of: first, in: lineup) || isReplay(played[...], of: first, in: lineup) {
                (result, reason) = (.notSure, .stopped)
            }
            return Attempt(bar: bar, entry: entry, result: result, reason: reason, beat: here.beat, last: here.last,
                           repeats: places[entry]?.prefix { ($0.bar, $0.beat ?? 0) < (here.bar, here.beat ?? 0) }
                               .first { isSameMusic($0, here, in: bars, of: score) },
                           leftSlip: result == .broken && isLeftSlip
                               && PlaceKind.allCases.contains { $0.isLeftHand && score.has($0, inBar: bar) } ? true : nil)
        }
    }

    /// None when there is no music before a join, or too little after the start to hear whether it went well.
    private static func place(at beat: Double, _ entry: Attempt.Entry, in piece: [Moment], of score: Score) -> Place? {
        let bar = score.bar(atBeat: beat)
        guard let first = piece.firstIndex(where: { $0.bar == bar && $0.start >= beat }),
              entry == .start || first > 0 && piece[first - 1].bar >= bar - 1 else { return nil }
        let end = end(of: opening(of: first, in: piece[...]).upperBound, in: piece[...])
        guard end <= piece.count else { return nil }
        let last = min(max(bar + 1, piece[end - 1].bar), score.barCount)
        return Place(bar: bar, entry: entry, beat: beat == score.startBeat(ofBar: bar) ? nil : beat, last: last == bar + 1 ? nil : last)
    }

    /// Whether the learner only stopped and began again, at the phrase or at a bar line before it, without one wrong key.
    private static func isReplay(_ presses: ArraySlice<Take.Press>, of first: Int, in lineup: Lineup) -> Bool {
        let moments = lineup.moments
        // A pass can stop after any key, and the next one begins there.
        var begins: Set = [presses.startIndex]
        for index in presses.indices where begins.contains(index) {
            for place in Set(lineup.barStarts.filter { $0 < first } + [first]) {
                let (matched, steps) = follow(presses[index...], in: moments[place...])
                // From an earlier bar it must reach the phrase or have two keys. One wrong key can be the first key of any bar.
                guard moments[place].bar == moments[first].bar || place + steps >= first || matched > 1 else { continue }
                if index + matched == presses.endIndex { return true }
                begins.formUnion(index..<index + matched + 1)
            }
        }
        return false
    }

    /// Whether two places have the same notes in the same rhythm, from the start of the phrase to the end of the bar after it.
    /// For a join the way in must be the same too, from the bar before on.
    private static func isSameMusic(_ a: Place, _ b: Place, in bars: [Int: [Moment]], of score: Score) -> Bool {
        func music(_ place: Place) -> [(beat: Double, notes: Set<Int>)] {
            let start = place.beat ?? score.startBeat(ofBar: place.bar)
            return ((place.entry == .join ? place.bar - 1 : place.bar)...place.bar + 1).flatMap { bars[$0] ?? [] }
                .filter { place.entry == .join || $0.start >= start }.map { ($0.start - start, $0.notes) }
        }
        let a = music(a), b = music(b)
        return a.count == b.count && zip(a, b).allSatisfy { $0.notes == $1.notes && abs($0.beat - $1.beat) < BeatGrid.tolerance }
    }

    /// Keys written together: one step, played in any order.
    private struct Moment {
        let start: Double
        let notes: Set<Int>
        /// The same as `notes`, one bit for each: a long take asks for them millions of times.
        let keys: UInt128
        /// The notes of `notes` written for the left hand only.
        let left: Set<Int>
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

    private static func key(_ note: Int) -> UInt128 { 1 << note }

    private static func moments(in score: Score, hands: Hands) -> [Moment] {
        var last = 0
        return ScoreMoment.moments(in: score, bars: 1...score.barCount, hands: hands).map {
            let bar = score.bar(atBeat: $0.start)
            defer { last = bar }
            let notes = $0.notes
            let left = notes.subtracting($0.events.filter { $0.hand == .right }.flatMap(\.midi))
            return Moment(start: $0.start, notes: notes, keys: notes.reduce(0) { $0 | key($1) }, left: left, bar: bar, opensBar: bar != last,
                          isOnBarLine: $0.start == score.startBeat(ofBar: bar), beat: 4 / Double(score.timeSignature(ofBar: bar)[1]))
        }
    }

    /// The first step of a phrase. When it starts inside a bar, all steps up to the next bar line: they lead into the phrase,
    /// so a slip there is trouble at its start.
    private static func opening(of first: Int, in moments: ArraySlice<Moment>) -> Range<Int> {
        guard !moments[first].isOnBarLine else { return first..<first + 1 }
        return first..<(moments[(first + 1)...].firstIndex { $0.opensBar } ?? moments.endIndex)
    }

    /// Where the look at a phrase ends, when its opening ends before `next`: after 3 more steps, or after the rest of the beat
    /// when that has more.
    private static func end(of next: Int, in moments: ArraySlice<Moment>) -> Int {
        let beatEnd = moments[next - 1].start + moments[next - 1].beat - 0.001
        return max(next + stepsAfter, moments.firstIndex { $0.start >= beatEnd } ?? moments.endIndex)
    }

    private static func isLeftover(_ press: Take.Press, of take: Take, after previous: Take?) -> Bool {
        guard let previous, let last = previous.presses.last else { return false }
        let wait = take.date.timeIntervalSince(previous.date) + Double(press.time - last.time) / 1000
        return (0...leftover).contains(wait)
    }

    /// Going back to an earlier bar is not a mistake: when the wrong keys at the passage are the notes from
    /// an earlier bar on, only the presses from there on are judged. Going back to the bar line of the same bar is
    /// starting the phrase over, so that is never clean.
    /// The pass begins with the press and the moment at `begin`.
    private static func judgeLastPass(into first: Int, in lineup: Lineup, steps: [Step],
                                      from begin: (press: Int, moment: Int) = (0, 0), interruptions: [Int],
                                      isLeftSlip: inout Bool) -> (Attempt.Result, Attempt.Reason) {
        let (presses, moments) = (lineup.presses, lineup.moments)
        let played = steps.filter { $0.press != nil }
        let opening = opening(of: first, in: moments[...])
        if let wrong = played.firstIndex(where: { opening.contains($0.moment) && $0.kind != .right && $0.kind != .repeated }), wrong > 0 {
            // The first notes after going back can also fit the line-up, so the way back can be before the first wrong key.
            // It never starts between the keys of a chord.
            let passes = (1...wrong).filter { index in
                let pair = played[(index - 1)...index]
                return !(pair.allSatisfy { $0.kind == .right } && pair.first?.moment == pair.last?.moment)
            }.compactMap { index in
                place(of: presses[(begin.press + index)...], in: moments[begin.moment...], barStarts: lineup.barStarts, upTo: first)
                    .map { (press: begin.press + index, moment: $0.index, matched: $0.matched) }
            }.filter { $0.moment < first && $0.press + $0.matched >= min(begin.press + wrong + stepsAfter + 1, presses.count) }
            if let last = passes.max(by: { $0.matched < $1.matched }) {
                let judged = judgeLastPass(into: first, in: lineup, steps: lineup.steps(from: (last.press, last.moment)),
                                           from: (last.press, last.moment), interruptions: interruptions, isLeftSlip: &isLeftSlip)
                let isSameBar = moments[last.moment].bar == moments[first].bar
                return isSameBar && judged.0 == .clean ? (.recovered, .startedOver) : judged
            }
        }
        let judged = judge(first, in: moments[begin.moment...], steps: steps, interruptions: interruptions, isLeftSlip: &isLeftSlip)
        guard judged.0 == .broken, let arrival = played.firstIndex(where: { $0.moment >= first }) else { return judged }
        // The learner got going alone when a later pass, from here or from an earlier bar, is clean.
        let startedOver = presses.indices.dropFirst(begin.press + arrival + 1).contains { index in
            guard presses.count - index > stepsAfter,
                  let place = place(of: presses[index...], in: moments[begin.moment...], barStarts: lineup.barStarts, upTo: first)?.index else { return false }
            var unused = false
            return judge(first, in: moments[place...], steps: lineup.steps(from: (index, place)),
                         interruptions: interruptions.filter { $0 > presses[index].time }, isLeftSlip: &unused).0 == .clean
        }
        return startedOver ? (.recovered, .startedOver) : judged
    }

    /// The start of a bar before `first`, or `first` itself, that the presses follow the longest without a mistake.
    /// Of equally long ones, the last. They must follow it for the first step and the next 3, or until the learner stopped.
    /// `barStarts` are the first steps of the bars in `moments`.
    private static func place(of presses: ArraySlice<Take.Press>, in moments: ArraySlice<Moment>, barStarts: [Int],
                              upTo first: Int) -> (index: Int, matched: Int, steps: Int)? {
        guard let begin = presses.first.map({ key($0.note) }) else { return nil }
        var best: (index: Int, matched: Int, steps: Int)?
        for place in barStarts + [first] where moments.startIndex...first ~= place && moments[place].keys & begin != 0 {
            let (matched, steps) = follow(presses, in: moments[place...])
            if matched >= best?.matched ?? 0 { best = (place, matched, steps) }
        }
        return best.flatMap { $0.matched == presses.count || $0.steps > stepsAfter ? $0 : nil }
    }

    /// How many presses follow the score without a mistake, and how many steps they complete.
    private static func follow(_ presses: ArraySlice<Take.Press>, in moments: ArraySlice<Moment>) -> (matched: Int, steps: Int) {
        var matched = 0, steps = 0
        var last: Moment?
        for moment in moments {
            var due = moment.keys
            while due != 0 {
                guard matched < presses.count else { return (matched, steps) }
                let index = presses.startIndex + matched
                let isRepeated = matched > 0 && [last, moment].contains { $0?.isRepeated(presses[index], after: presses[index - 1]) == true }
                guard due & key(presses[index].note) != 0 || isRepeated else { return (matched, steps) }
                due &= ~key(presses[index].note)
                matched += 1
            }
            steps += 1
            last = moment
        }
        return (matched, steps)
    }

    /// `first` is the index of the first step of the phrase in `moments`, which begin where the pass begins.
    private static func judge(_ first: Int, in moments: ArraySlice<Moment>, steps: [Step],
                              interruptions: [Int], isLeftSlip: inout Bool) -> (Attempt.Result, Attempt.Reason) {
        let before = steps.filter { $0.moment < first }
        guard let arrival = steps.first(where: { $0.moment >= first && $0.press != nil }) else { return (.notSure, .stopped) }

        let repeats = first..<(moments[first...].firstIndex { $0.notes != moments[first].notes } ?? moments.endIndex)
        let groupSkipped = steps.count { repeats.contains($0.moment) && $0.kind == .missing } == repeats.count
        let opening = opening(of: first, in: moments)
        let next = max(groupSkipped ? repeats.upperBound : first + 1, opening.upperBound)
        let end = end(of: next, in: moments)
        let following = steps.filter { (next..<end).contains($0.moment) }
        let wrongKeys = steps.count { opening.contains($0.moment) && ($0.kind == .extra || $0.kind == .wrong) }

        let left = before.last { $0.press != nil }
        let last = steps.last { $0.moment < end && $0.press != nil }?.press
        if let last, interruptions.contains(where: { $0 > left?.press?.time ?? .min && $0 <= last.time }) { return (.notSure, .interrupted) }

        var hasLongGap = false
        var knowsPace = true
        if let left, let from = left.press, let to = arrival.press {
            // The keys before a start are few and belong to the phrase before. They say nothing about this one.
            let isStart = moments.first?.bar == moments[first].bar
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
        isLeftSlip = isLeftHand(steps.filter { opening.contains($0.moment) || (next..<end).contains($0.moment) }, in: moments)
        return (.broken, playedOn ? .moreMistakes : .stopped)
    }

    /// Whether a wrong key was clearly meant for a left note: within an octave of one that is due, and at least twice as
    /// far from the right hand. Anything else is unclear and does not count.
    private static func isLeftHand(_ steps: [Step], in moments: ArraySlice<Moment>) -> Bool {
        func right(_ moment: Moment) -> Set<Int> { moment.notes.subtracting(moment.left) }
        return steps.contains { step in
            guard step.kind == .wrong || step.kind == .extra, let note = step.press?.note,
                  let left = moments[step.moment].left.map({ abs($0 - note) }).min(), left <= 12 else { return false }
            let due = right(moments[step.moment])
            // With nothing due for the right hand, it is about where it played last and plays next.
            let near = !due.isEmpty ? Array(due) : [moments[..<step.moment].last { !right($0).isEmpty },
                                                    moments[step.moment...].first { !right($0).isEmpty }]
                .compactMap { $0 }.flatMap { Array(right($0)) }
            return near.allSatisfy { abs($0 - note) >= 2 * left }
        }
    }

    /// The learner's median milliseconds per beat, leaving out the way into the step `first`.
    private static func pace(of steps: [Step], in moments: ArraySlice<Moment>, without first: Int) -> Double? {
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

    /// Lines up the presses of a take with the score with the fewest differences. One table of costs serves every phrase and
    /// every pass, because the cost from a press and a moment on does not depend on what came before.
    private struct Lineup {
        let presses: [Take.Press]
        let moments: [Moment]
        /// The first step of each bar.
        let barStarts: [Int]
        private let keys: [UInt128]
        /// The fewest differences from a press and a moment on: a row for each press, and one after the last.
        private var costs: [Int32]

        init(_ presses: [Take.Press], with moments: [Moment]) {
            self.presses = presses
            self.moments = moments
            barStarts = moments.indices.filter { moments[$0].opensBar }
            keys = presses.map { key($0.note) }
            costs = Array(repeating: 0, count: (presses.count + 1) * (moments.count + 1))
            let width = moments.count + 1
            for p in presses.indices.reversed() {
                costs[p * width + moments.count] = Int32(presses.count - p)
                for m in moments.indices.reversed() {
                    let missing = costs[p * width + m + 1] + Int32(moments[m].notes.count)
                    costs[p * width + m] = min(group(p, m).cost, costs[(p + 1) * width + m] + 1, missing)
                }
            }
        }

        private func cost(_ p: Int, _ m: Int) -> Int32 { costs[p * (moments.count + 1) + m] }

        /// The best number of presses to play a moment with, from press `p` on, and the differences from there on.
        private func group(_ p: Int, _ m: Int) -> (count: Int, cost: Int32) {
            let size = moments[m].notes.count
            var due = moments[m].keys
            var missing = size
            // Wrong keys, and keys of the chord struck again.
            var surplus = 0
            var best = (count: 0, cost: Int32.max)
            // More of them than the chord has notes never belong to it.
            for end in p + 1...presses.count {
                guard missing > 0, surplus <= size else { break }
                if due & keys[end - 1] != 0 {
                    due &= ~keys[end - 1]
                    missing -= 1
                } else {
                    surplus += 1
                }
                // A wrong key can take the place of a missing one. The end of the take leaves nothing missing.
                let differences = Int32(end == presses.count ? surplus : max(surplus, missing)) + cost(end, m + 1)
                if differences < best.cost { best = (end - p, differences) }
            }
            return best
        }

        /// The line-up of one pass, which begins with the press and the moment at `begin`. Notes after the last press are left out.
        func steps(from begin: (press: Int, moment: Int)) -> [Step] {
            var steps: [Step] = []
            var (p, m) = begin
            // Of equally good ways, take the one where wrong keys come before the note they were meant for.
            while p < presses.count {
                let group = m < moments.count ? group(p, m) : nil
                if let group, group.cost == cost(p, m), moments[m].notes.contains(presses[p].note) || cost(p, m) != cost(p + 1, m) + 1 {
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
                } else if cost(p, m) == cost(p + 1, m) + 1 {
                    // When a single note after a chord is one of its keys, a repeat of the chord lines up after that note.
                    let chord = m > begin.moment + 1 && moments[m - 1].notes.count == 1
                        && moments[m - 1].notes.isSubset(of: moments[m - 2].notes) ? m - 2 : m - 1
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
}
