import Foundation

/// Something the learner plays to practise a thing of the learning map.
enum Practice: Hashable, Identifiable {
    case game(PracticeGame, level: Int)
    /// An exercise on the song screen.
    case exercise(Score)

    /// nil for a key of a game or level that is not made yet.
    init?(key: String) {
        let parts = key.split(separator: ":").map(String.init)
        if parts.count == 3, parts[0] == "game", let game = PracticeGame(rawValue: parts[1]), let level = Int(parts[2]),
           game.levels.indices.contains(level) {
            self = .game(game, level: level)
        } else if parts.count == 2, parts[0] == "song", let score = Self.exercises[parts[1]] {
            self = .exercise(score)
        } else {
            return nil
        }
    }

    /// As the practice log writes it, see `TodayItem.key`.
    var id: String {
        switch self {
        case .game(let game, let level): "game:\(game.rawValue):\(level)"
        case .exercise(let score): "song:\(score.id)"
        }
    }

    var title: String {
        switch self {
        case .game(let game, let level): "\(game.title), \(game.levels[level])"
        case .exercise(let score): score.title
        }
    }

    /// Every exercise by its id.
    static let exercises: [Score.ID: Score] = Dictionary(uniqueKeysWithValues:
        (TechniqueExercise.allCases.map(\.score) + Drill.all.map(\.score)).map { ($0.id, $0) })

    /// Whether this round or run is good enough. An exercise counts only as a whole, with both of its parts, at my pace or in
    /// time at `songTempo` or faster. Before the clean days rule, only in time counted: `ownPace` false.
    func isPassed(by play: PlayRecord, ownPace: Bool = true) -> Bool {
        guard play.item == id else { return false }
        switch self {
        case .game:
            return play.result >= PathTuning.gameAccuracy
        case .exercise(let score):
            return play.result >= PathTuning.songCleanShare && (play.tempo.map { $0 >= PathTuning.songTempo - 0.001 } ?? ownPace)
                && play.hands == Hands.both.rawValue && play.firstBar == 1 && play.lastBar == score.barCount
        }
    }
}

/// Where the learner is with one thing of the map.
struct ThingProgress: Equatable {
    enum State: Equatable {
        case new
        /// At least one step is done.
        case started
        /// Practised. It is learned when the learner shows it again on this day or later.
        case resting(until: Date)
        case learned
        /// Learned, but long not played: play it once to keep it.
        case due
    }

    var state = State.new
    /// The steps the learner has done, in order.
    var done: Set<LearningStep> = []
    /// The last day the learner showed it.
    var lastShown: Date?
    /// The day it became good enough to meet it in a song.
    var knownSince: Date?
    /// A piece was played cleanly from `CleanRuns.since` on.
    var hasCleanPiece = false
    /// The two clean days that made it count. Empty for a skill earned before that rule, or not earned yet.
    var proof: [Proof] = []

    /// A day the thing was played cleanly.
    struct Proof: Equatable {
        let title: String
        let date: Date
        let isPiece: Bool
    }

    /// Learned, also when it is due again: nothing that was learned is ever taken away.
    var isLearned: Bool { state == .learned || state == .due }
    /// Learned or practised: good enough to meet it in a song.
    var isKnown: Bool { if case .resting = state { true } else { isLearned } }
    /// The step to do now. nil once learned.
    var next: LearningStep? { isLearned ? nil : LearningStep.allCases.first { !done.contains($0) } }
}

/// The five steps of every thing.
enum LearningStep: String, CaseIterable {
    case see, attempt, practise, use, show

    var title: String {
        switch self {
        case .see: "See it"
        case .attempt: "Try it"
        case .practise: "Practise it"
        case .use: "Use it in a piece"
        case .show: "Show it again"
        }
    }

    /// The practice log's key for a step done on the thing's own page.
    func key(for thing: Thing.ID) -> String { "thing:\(thing):\(rawValue)" }
}

/// Progress on the learning map. It is worked out from the practice log each time, so every round and run counts, wherever
/// it was started, and a new rule never loses a result. Pure: the views and the store feed it.
enum MapProgress {
    typealias DemandingSong = (score: Score, demands: SongDemands)

    /// What the learner did, as the store has it.
    struct History {
        /// Oldest first.
        var plays: [PlayRecord] = []
        /// The day each skill of the old path and each learned thing (`recordKey`) was last passed.
        var passed: [String: Date] = [:]
        var songs: [DemandingSong] = []
        /// Runs from then on count only for what the hands played. Earlier ones count for both hands.
        var handsCountFrom = Date.distantFuture
        /// From `cleanRuns.since` on a skill counts only after clean days.
        var cleanRuns = CleanRuns()
        /// false while some songs are not read yet: one of them may be the piece a thing needs.
        var allSongsRead = true
    }

    /// The day the app first started with that rule, saved then and never moved.
    static func handsCountFrom(in defaults: UserDefaults = .standard, now: Date = .now) -> Date {
        let key = "map.handsCountFrom"
        if let saved = defaults.object(forKey: key) as? Date { return saved }
        defaults.set(now, forKey: key)
        return now
    }

    /// The name a learned thing is saved under, next to the skills of the old path.
    static func recordKey(_ thing: Thing.ID) -> String { "map:\(thing)" }

    static func states(map: LearningMap = .bundled, history: History, now: Date = .now, calendar: Calendar = .current) -> [Thing.ID: ThingProgress] {
        let plays = Dictionary(grouping: history.plays, by: \.item)
        let cleanRuns = Dictionary(grouping: history.cleanRuns.runs.filter { $0.date >= history.cleanRuns.since }, by: \.item)
        var songUses: [Thing.ID: [Date]] = [:]
        var pieces: [Thing.ID: [ThingProgress.Proof]] = [:]
        for song in history.songs {
            let key = TodayItem.song(song.score).key
            let old = (plays[key] ?? []).filter { $0.date < history.cleanRuns.since }
            let clean = cleanRuns[key] ?? []
            guard !old.isEmpty || !clean.isEmpty else { continue }
            for demand in song.demands.demands {
                songUses[demand.thing, default: []] += old.filter { uses(demand, in: $0, handsCountFrom: history.handsCountFrom) }.map(\.date)
                guard let area = map.thing(demand.thing)?.area else { continue }
                pieces[demand.thing, default: []] += clean.filter { proves(demand, area: area, in: $0) }
                    .map { .init(title: song.score.title, date: $0.date, isPiece: true) }
            }
        }
        return Dictionary(uniqueKeysWithValues: map.things.map { thing in
            // The same reach as the piece the page of a thing offers.
            let needsPiece = !history.allSongsRead
                || history.songs.contains { $0.demands.stage <= thing.stage + 1 && $0.demands.things.contains(thing.id) }
            return (thing.id, progress(of: thing, plays: plays, uses: songUses[thing.id] ?? [], pieces: pieces[thing.id] ?? [],
                                       cleanRuns: cleanRuns, needsPiece: needsPiece, history: history, now: now, calendar: calendar))
        })
    }

    /// Clean in enough of the bars that need the thing, with the hand that plays it there. Rhythm needs the beat, and reading
    /// counts only without key hints.
    private static func proves(_ demand: SongDemands.Demand, area: Thing.Area, in run: CleanRuns.Run) -> Bool {
        if area == .rhythm, (run.tempo ?? 0) < PathTuning.songTempo - 0.001 { return false }
        if area == .reading, run.keyHints { return false }
        let played = switch Hands(rawValue: run.hands) {
        case .right: demand.right
        case .left: demand.left
        case .both, nil: demand.bars
        }
        return Set(played).intersection(run.cleanBars).count >= min(demand.bars.count, PathTuning.demandBars)
    }

    /// The first two days, far enough apart, that make a thing count. With `needsPiece` one of them is a piece.
    private static func proof(_ days: [ThingProgress.Proof], needsPiece: Bool, calendar: Calendar) -> [ThingProgress.Proof] {
        let days = days.sorted { $0.date < $1.date }
        for second in days {
            let limit = calendar.date(byAdding: .day, value: -PathTuning.showAgainDays, to: calendar.startOfDay(for: second.date))!
            let earlier = days.filter { calendar.startOfDay(for: $0.date) <= limit && (!needsPiece || $0.isPiece || second.isPiece) }
            if let first = earlier.first(where: \.isPiece) ?? earlier.first { return [first, second] }
        }
        return []
    }

    /// A clean run in time over the bars that need the thing, or over enough of them, with the hand that plays it there.
    private static func uses(_ demand: SongDemands.Demand, in play: PlayRecord, handsCountFrom: Date) -> Bool {
        guard play.result >= PathTuning.songCleanShare, (play.tempo ?? 0) >= PathTuning.songTempo - 0.001,
              let first = play.firstBar, let last = play.lastBar, first <= last else { return false }
        let played = switch play.date < handsCountFrom ? nil : play.hands.flatMap(Hands.init(rawValue:)) {
        case .right: demand.right
        case .left: demand.left
        case .both, nil: demand.bars
        }
        return played.filter { (first...last).contains($0) }.count >= min(demand.bars.count, PathTuning.demandBars)
    }

    private static func progress(of thing: Thing, plays: [String: [PlayRecord]], uses: [Date], pieces: [ThingProgress.Proof],
                                 cleanRuns: [String: [CleanRuns.Run]], needsPiece: Bool, history: History,
                                 now: Date, calendar: Calendar) -> ThingProgress {
        let passed = history.passed, since = history.cleanRuns.since
        func dates(_ step: LearningStep) -> [Date] { (plays[step.key(for: thing.id)] ?? []).map(\.date) }
        let practices = (LearningSteps.steps(for: thing.id)?.practice ?? []).compactMap(Practice.init(key:))
        let passes = practices.map { practice in (plays[practice.id] ?? []).filter { practice.isPassed(by: $0) }.map(\.date) }

        // The days of a game or exercise that can count. From `since` on, an exercise needs a clean run.
        let practiceDays = practices.flatMap { practice -> [ThingProgress.Proof] in
            var days = (plays[practice.id] ?? []).filter { practice.isPassed(by: $0, ownPace: false) }.map(\.date)
            if case .exercise(let score) = practice {
                days = days.filter { $0 < since } + (cleanRuns[practice.id] ?? []).filter { run in
                    run.hands == Hands.both.rawValue && (thing.area != .reading || !run.keyHints)
                        && Double(run.cleanBars.count) >= PathTuning.songCleanShare * Double(score.barCount)
                }.map(\.date)
            }
            return days.map { .init(title: practice.title, date: $0, isPiece: false) }
        }

        // Without a game or exercise the learner says so on the page, or proves it in a song.
        var practised: Date? = if practices.isEmpty {
            (dates(.practise) + uses).min()
        } else {
            passes.contains(where: \.isEmpty) ? nil : passes.compactMap { $0.min() }.max()
        }
        practised = [practised, pieces.map(\.date).min()].compactMap { $0 }.min()
        let shown = (passes.flatMap { $0 } + uses + pieces.map(\.date) + dates(.practise) + dates(.show)).sorted()

        // The clean days rule. Without a piece near the level, the game or exercise is enough, or the learner's word when
        // there is none.
        var days = pieces + practiceDays
        if !needsPiece {
            if practices.isEmpty {
                days += (dates(.practise) + dates(.show)).map { .init(title: "Your practice", date: $0, isPiece: false) }
            } else if passes.contains(where: \.isEmpty) {
                days = pieces
            }
        }
        let proof = proof(days, needsPiece: needsPiece, calendar: calendar)

        var progress = ThingProgress(lastShown: shown.last)
        if !dates(.see).isEmpty { progress.done.insert(.see) }
        if !dates(.attempt).isEmpty { progress.done.insert(.attempt) }
        if practised != nil { progress.done.formUnion([.see, .attempt, .practise]) }
        if !uses.isEmpty || !pieces.isEmpty { progress.done.insert(.use) }
        progress.hasCleanPiece = !pieces.isEmpty
        progress.proof = proof

        func showDay(after day: Date) -> Date { calendar.date(byAdding: .day, value: PathTuning.showAgainDays, to: calendar.startOfDay(for: day))! }
        let showFrom = practised.map(showDay(after:))
        // What the rule before `since` had earned: shown again some days after practising it, or the old skills passed.
        let oldPasses = practices.map { practice in
            (plays[practice.id] ?? []).filter { $0.date < since && practice.isPassed(by: $0, ownPace: false) }.map(\.date)
        }
        let oldShown = (oldPasses.flatMap { $0 } + uses + (dates(.practise) + dates(.show)).filter { $0 < since }).sorted()
        let oldPractised: Date? = if practices.isEmpty {
            (dates(.practise).filter { $0 < since } + uses).min()
        } else {
            oldPasses.contains(where: \.isEmpty) ? nil : oldPasses.compactMap { $0.min() }.max()
        }
        let learned = [
            passed[recordKey(thing.id)],
            earlierPass(of: thing, passed: passed.filter { $0.value < since }),
            oldPractised.map(showDay(after:)).flatMap { from in oldShown.first { $0 >= from } },
            proof.last?.date,
        ].compactMap { $0 }.min()
        progress.knownSince = [practised, learned].compactMap { $0 }.min()

        guard let learned else {
            if let showFrom {
                progress.state = .resting(until: showFrom)
            } else if !progress.done.isEmpty || !shown.isEmpty {
                progress.state = .started
            }
            return progress
        }
        progress.done = Set(LearningStep.allCases)
        let last = max(learned, shown.last ?? learned, passed[recordKey(thing.id)] ?? learned)
        progress.lastShown = last
        // Each day it is shown again, the next time comes later.
        let reviews = Set((shown.filter { $0 > learned }).map(calendar.startOfDay(for:))).count
        let gap = PathTuning.reviewDays[min(reviews, PathTuning.reviewDays.count - 1)]
        progress.state = calendar.date(byAdding: .day, value: gap, to: calendar.startOfDay(for: last))! <= now ? .due : .learned
        return progress
    }

    /// The day the learner passed all the old skills this thing takes the place of.
    private static func earlierPass(of thing: Thing, passed: [String: Date]) -> Date? {
        guard let old = thing.was, !old.isEmpty else { return nil }
        let dates = old.compactMap { passed[$0] }
        return dates.count == old.count ? dates.max() : nil
    }

    // MARK: Where the learner is

    /// The first stage with a thing of the main road that is neither learned nor resting. The side road never holds a stage back.
    static func currentStage(map: LearningMap = .bundled, states: [Thing.ID: ThingProgress]) -> Int {
        map.things.first { !$0.area.isSideRoad && states[$0.id]?.isKnown != true }?.stage ?? 7
    }

    /// What to learn next, best first: what is started, then what the current piece needs, then the next things of the stage,
    /// taking the area that is furthest behind first, so no area is left out.
    static func upNext(map: LearningMap = .bundled, states: [Thing.ID: ThingProgress], piece: SongDistance? = nil) -> [Thing] {
        let stage = currentStage(map: map, states: states)
        let open = map.things.filter { states[$0.id]?.isKnown != true }
        let started = open.filter { states[$0.id]?.state == .started && $0.stage <= stage }
        let needed = (piece?.missing ?? []).compactMap { map.thing($0.thing) }
        var rest: [Thing] = []
        let here = map.things(inStage: stage)
        var queues = Dictionary(grouping: open.filter { $0.stage == stage && !$0.area.isSideRoad }, by: \.area)
        let known = Dictionary(grouping: here, by: \.area).mapValues { things in things.filter { states[$0.id]?.isKnown == true }.count }
        var taken = known
        while let area = Thing.Area.allCases.filter({ queues[$0]?.isEmpty == false }).min(by: { taken[$0, default: 0] < taken[$1, default: 0] }) {
            rest.append(queues[area]!.removeFirst())
            taken[area, default: 0] += 1
        }
        var seen: Set<Thing.ID> = []
        return (started + needed + rest).filter { seen.insert($0.id).inserted }
    }

    /// The things to show again, the longest waiting first: those practised some days ago, then those learned long ago.
    static func toShow(map: LearningMap = .bundled, states: [Thing.ID: ThingProgress], now: Date = .now) -> [Thing] {
        let waiting = map.things.filter { if case .resting(let day)? = states[$0.id]?.state { day <= now } else { false } }
        let due = map.things.filter { states[$0.id]?.state == .due }
        let oldestFirst = { (a: Thing, b: Thing) in states[a.id]?.lastShown ?? .distantPast < states[b.id]?.lastShown ?? .distantPast }
        return waiting.sorted(by: oldestFirst) + due.sorted(by: oldestFirst)
    }
}

/// How far the learner is from a song: the things it needs that are still missing, and the bars that need them.
struct SongDistance: Equatable {
    enum Reach: Int, Comparable {
        /// Nothing is missing.
        case ready
        /// At most `PathTuning.nearThings` are missing.
        case near
        case later

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let missing: [SongDemands.Demand]
    let known: [SongDemands.Demand]
    let stage: Int

    init(demands: SongDemands, states: [Thing.ID: ThingProgress]) {
        missing = demands.demands.filter { states[$0.thing]?.isKnown != true }
        known = demands.demands.filter { states[$0.thing]?.isKnown == true }
        stage = demands.stage
    }

    var reach: Reach { missing.isEmpty ? .ready : missing.count <= PathTuning.nearThings ? .near : .later }

    /// The bars that need something the learner does not know yet.
    var newBars: Set<Int> { Set(missing.flatMap(\.bars)) }
}

/// Today on the learning map: something to show again, something new, and a piece.
struct MapPlan: Equatable {
    var review: Thing?
    var learn: Thing?
    var piece: Score?

    /// `isFinished` tells whether a song is finished, `lastSongID` is the one the learner played last.
    static func today(map: LearningMap = .bundled, states: [Thing.ID: ThingProgress], songs: [MapProgress.DemandingSong],
                      lastSongID: Score.ID? = nil, isFinished: (Score) -> Bool, now: Date = .now) -> MapPlan {
        let piece = nextPiece(songs: songs, stage: MapProgress.currentStage(map: map, states: states), states: states,
                              lastSongID: lastSongID, isFinished: isFinished)
        let distance = piece.map { SongDistance(demands: $0.demands, states: states) }
        let review = MapProgress.toShow(map: map, states: states, now: now).first
        return MapPlan(review: review, learn: MapProgress.upNext(map: map, states: states, piece: distance).first, piece: piece?.score)
    }

    private static let stageWeight = 3

    /// The song being learned, until it is finished. Then a song at most at the learner's stage with few things missing,
    /// where one stage further back weighs as much as `stageWeight` missing things: a learner at stage 3 has outgrown
    /// the first tunes, even when nothing in them is missing.
    static func nextPiece(songs: [MapProgress.DemandingSong], stage: Int, states: [Thing.ID: ThingProgress],
                          lastSongID: Score.ID?, isFinished: (Score) -> Bool) -> MapProgress.DemandingSong? {
        let open = songs.filter { !isFinished($0.score) }
        if let current = open.first(where: { $0.score.id == lastSongID }) { return current }
        let near = open.filter { $0.demands.stage <= stage }
        return (near.isEmpty ? open : near).min { a, b in
            let cost = { (song: MapProgress.DemandingSong) in
                SongDistance(demands: song.demands, states: states).missing.count + stageWeight * abs(song.demands.stage - stage)
            }
            return (cost(a), a.score.title) < (cost(b), b.score.title)
        }
    }
}
