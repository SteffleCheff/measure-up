import Foundation

/// What the page of a thing offers: its phrase, its practice, the piece to use it in and the one thing to do now.
/// The page only draws this, so its look can change without touching the rules.
struct ThingGuide {
    enum Action: Equatable {
        /// Play the phrase.
        case hear
        /// Play the phrase yourself, for this step. After the first try it has to be nearly clean.
        case play(LearningStep)
        case practise(Practice)
        case use(Score.ID, bars: ClosedRange<Int>)
        /// Nothing the app can hear: the learner says that it is done.
        case confirm(LearningStep)
        case wait(until: Date)
        /// Learned, and not due.
        case nothing
    }

    let thing: Thing
    let how: String
    /// nil for a thing that is not a phrase, like playing for people.
    let demo: Score?
    let practices: [Practice]
    /// The practices already passed.
    let passed: Set<Practice.ID>
    /// The piece to use it in, and the bars that count towards the timed check.
    let piece: (score: Score, bars: [Int])?
    /// A teaching example can be useful even when the score analysis has no rule for this skill.
    let goalPassage: (piece: PilotPiece, bars: ClosedRange<Int>, cue: String?)?
    let progress: ThingProgress

    init(thing: Thing, plays: [PlayRecord], songs: [MapProgress.DemandingSong], states: [Thing.ID: ThingProgress], preferredSong: Score.ID? = nil) {
        let steps = LearningSteps.steps(for: thing.id)
        self.thing = thing
        how = steps?.how ?? thing.why
        demo = steps?.demo?.score(id: "thing-\(thing.id)", title: thing.title)
        practices = (steps?.practice ?? []).compactMap(Practice.init(key:))
        passed = Set(practices.filter { practice in plays.contains { practice.isPassed(by: $0) } }.map(\.id))
        let goal = songs.first { $0.score.id == preferredSong }
        let goalBars = goal?.demands.bars(for: thing.id) ?? []
        if let goal, let pilot = PilotPiece(score: goal.score) {
            if let phrase = pilot.phrases.first(where: { $0.skill == thing.id }) {
                goalPassage = (pilot, phrase.bars, phrase.cue)
            } else if let first = goalBars.first {
                goalPassage = (pilot, first...first, nil)
            } else {
                goalPassage = nil
            }
        } else {
            goalPassage = nil
        }
        // An explicit goal takes priority. Otherwise choose a nearby piece with few other things missing.
        let ranked = songs.filter { $0.demands.stage <= thing.stage + 1 && $0.demands.things.contains(thing.id) }
            .map { (song: $0, missing: SongDistance(demands: $0.demands, states: states).missing.count) }
        let nearest = ranked.min { ($0.missing, $0.song.demands.stage) < ($1.missing, $1.song.demands.stage) }?.song
        let selected = goalBars.isEmpty ? nearest : goal
        piece = selected.map { ($0.score, $0.demands.bars(for: thing.id)) }
        progress = states[thing.id] ?? ThingProgress()
    }

    /// The one thing to do now.
    func action(now: Date = .now) -> Action {
        switch progress.state {
        case .learned: .nothing
        case .due: showAgain
        case .resting(let until):
            // It counts only with a clean day in a piece, and without a game or exercise only a piece gives one.
            if !progress.hasCleanPiece, let use { use }
            else if until > now { .wait(until: until) }
            else if practices.isEmpty, let use { use }
            else { showAgain }
        case .new, .started:
            if !progress.done.contains(.see) {
                demo == nil ? .confirm(.see) : .hear
            } else if !progress.done.contains(.attempt) {
                demo == nil ? .confirm(.attempt) : .play(.attempt)
            } else {
                practise
            }
        }
    }

    /// Nothing to do now: learned, or waiting for the day to show it again.
    var isAtRest: Bool {
        switch action() {
        case .wait, .nothing: true
        default: false
        }
    }

    /// Practising, also right away for a learner who knows it already.
    var practise: Action {
        if let practice = practices.first(where: { !passed.contains($0.id) }) ?? practices.last { return .practise(practice) }
        return demo == nil ? .confirm(.practise) : .play(.practise)
    }

    /// The last practice is the hardest one.
    var showAgain: Action {
        if let practice = practices.last { return .practise(practice) }
        return demo == nil ? .confirm(.show) : .play(.show)
    }

    /// The first bars that need it, enough of them to count.
    var use: Action? {
        guard let piece, let first = piece.bars.first else { return nil }
        return .use(piece.score.id, bars: first...piece.bars[min(piece.bars.count, PathTuning.demandBars) - 1])
    }

    /// Whether a run through the phrase is good enough for `step`. The first try always is.
    static func isGoodEnough(_ wrongNotesByMoment: [Int], for step: LearningStep) -> Bool {
        guard step != .attempt, !wrongNotesByMoment.isEmpty else { return true }
        return Double(wrongNotesByMoment.filter { $0 == 0 }.count) / Double(wrongNotesByMoment.count) >= PathTuning.gameAccuracy
    }
}

extension SongDistance {
    /// The longest run of bars that need nothing new, nil when there is none or when nothing is missing.
    func knownBars(of barCount: Int) -> ClosedRange<Int>? {
        let new = newBars
        guard !new.isEmpty else { return nil }
        var best: ClosedRange<Int>?
        var start = 1
        for bar in 1...max(barCount, 1) + 1 where new.contains(bar) || bar > barCount {
            if bar > start, bar - start > best?.count ?? 0 { best = start...(bar - 1) }
            start = bar + 1
        }
        return best
    }

    /// "Bar 21", "Bars 3 to 8", "12 bars", or "Every bar".
    static func text(for bars: [Int], of barCount: Int) -> String {
        guard let first = bars.first, let last = bars.last else { return "" }
        if bars.count == 1 { return "Bar \(first)" }
        if bars.count >= barCount { return "Every bar" }
        return last - first + 1 == bars.count ? "Bars \(first) to \(last)" : "\(bars.count) bars"
    }
}
