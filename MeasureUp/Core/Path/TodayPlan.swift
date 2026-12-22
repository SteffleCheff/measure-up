import Foundation

/// What to practise today, as the home screen suggests it: something to show again,
/// something new to learn, and a piece. Days planned before the learning map have warm-ups and tests of the old path.
/// The learner can still pick anything in the songbook.
enum TodayItem: Hashable, Identifiable {
    case warmUp(PracticeGame, level: Int)
    case song(Score)
    case test(Skill.ID)
    /// A thing of the learning map.
    case thing(Thing.ID)

    var id: String { key }

    /// The same key the practice log uses, so a logged round or run finds its item.
    var key: String {
        switch self {
        case .warmUp(let game, let level): "game:\(game.rawValue):\(level)"
        case .song(let score): "song:\(score.id)"
        case .test(let skillID): "test:\(skillID)"
        case .thing(let id): "thing:\(id)"
        }
    }

    init?(key: String, songs: [Score]) {
        let parts = key.split(separator: ":", maxSplits: 2).map(String.init)
        switch (parts.first, parts.count) {
        case ("game", 3):
            guard let game = PracticeGame(rawValue: parts[1]), let level = Int(parts[2]), game.levels.indices.contains(level) else { return nil }
            self = .warmUp(game, level: level)
        case ("song", 2):
            // A warm-up exercise is played like a song.
            guard let score = songs.first(where: { $0.id == parts[1] }) ?? Practice.exercises[parts[1]] else { return nil }
            self = .song(score)
        case ("test", 2):
            guard Skill.all.contains(where: { $0.id == parts[1] }) else { return nil }
            self = .test(parts[1])
        case ("thing", 2), ("thing", 3):
            // Seeing or trying a thing once is not yet something practised.
            if parts.count == 3, [LearningStep.see, .attempt].map(\.rawValue).contains(parts[2]) { return nil }
            guard LearningMap.bundled.thing(parts[1]) != nil else { return nil }
            self = .thing(parts[1])
        default:
            return nil
        }
    }

    /// The skill of the path this item tests, if any.
    var skill: Skill? {
        switch self {
        case .test(let id): Skill.all.first { $0.id == id }
        case .thing: nil
        case .warmUp: Skill.all.first { $0.gameKey == key }
        case .song(let score): Skill.all.first { skill in
            if case .exercises(let exercises) = skill.test { exercises.contains { $0.score.id == score.id } } else { false }
        }
        }
    }
}

extension Skill {
    /// The practice log key of the game round that tests this skill, if a game tests it.
    var gameKey: String? {
        guard case .game(let game, let level) = test else { return nil }
        return TodayItem.warmUp(game, level: level).key
    }

    /// What to play to practise this skill before a song: its game, or its first exercise.
    var warmUp: TodayItem? {
        switch test {
        case .game(let game, let level): .warmUp(game, level: level)
        case .exercises(let exercises): exercises.first.map { .song($0.score) }
        case .song, .reading: nil
        }
    }
}

extension Thing.Area {
    /// The line of home's staff its notes sit on. Playing freely is about chords, and practising goes with technique.
    var strand: Strand {
        switch self {
        case .technique, .expression, .practising: .technique
        case .reading: .reading
        case .rhythm: .rhythm
        case .harmony, .free: .chords
        case .ear: .ear
        }
    }
}

enum TodayPlan {
    /// Today on the learning map, in the order to play it.
    static func items(_ plan: MapPlan) -> [TodayItem] {
        [plan.review, plan.learn].compactMap { $0.map { .thing($0.id) } } + (plan.piece.map { [.song($0)] } ?? [])
    }

    /// The plan follows the next piece: its warm-up is the first skill the piece still misses that a game or exercise
    /// trains, and its test another skill it misses. Without a piece, or for what the piece leaves open, re-tests come
    /// first, then the next skill of each strand, like the path's own list. `song` is played when there is no piece.
    static func items(states: [String: PathProgress.State], piece: PathProgress.Piece? = nil, song: Score?) -> [TodayItem] {
        let upNext = Skill.all.filter { states[$0.id] == .checkAgain } + Skill.all.filter { states[$0.id] == .next }
        let missing = piece?.missing.compactMap { id in Skill.all.first { $0.id == id } } ?? []
        let warmUpSkill = missing.first { $0.warmUp != nil }
        let test = missing.first { $0.id != warmUpSkill?.id } ?? upNext.first { $0.id != warmUpSkill?.id }
        let warmUp: TodayItem = warmUpSkill?.warmUp ?? upNext.lazy.filter { $0.id != test?.id }.compactMap { skill -> TodayItem? in
            guard case .game(let game, let level) = skill.test else { return nil }
            return .warmUp(game, level: level)
        }.first ?? .warmUp(.chordSprint, level: 0)
        return [warmUp] + ((piece?.score ?? song).map { [.song($0)] } ?? []) + (test.map { [.test($0.id)] } ?? [])
    }

    /// The plan is made once a day and kept as "day|key,key", so it does not change under the learner's hands.
    static func saved(_ record: String, on day: Date = .now, calendar: Calendar = .current, songs: [Score]) -> [TodayItem]? {
        let parts = record.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] == dayKey(day, calendar: calendar) else { return nil }
        let keys = parts[1].split(separator: ",")
        let items = keys.compactMap { TodayItem(key: String($0), songs: songs) }
        // A song of the plan that is no longer in the library (removed or deleted) would leave a gap: plan the day
        // again instead of showing fewer exercises.
        return items.isEmpty || items.count != keys.count ? nil : items
    }

    static func record(_ items: [TodayItem], on day: Date = .now, calendar: Calendar = .current) -> String {
        "\(dayKey(day, calendar: calendar))|\(items.map(\.key).joined(separator: ","))"
    }

    /// The result of an item today, or nil if not done yet. A test is done when passed today, or when its game was played.
    static func result(of item: TodayItem, plays: [PlayRecord], passedToday: Set<Skill.ID>) -> Double? {
        if case .thing(let id) = item {
            let practices = Set((LearningSteps.steps(for: id)?.practice ?? []) + [LearningStep.practise, .use, .show].map { $0.key(for: id) })
            return plays.filter { practices.contains($0.item) }.map(\.result).max()
        }
        guard case .test(let id) = item else { return plays.last { $0.item == item.key }?.result }
        if passedToday.contains(id) { return 1 }
        return item.skill?.gameKey.flatMap { key in plays.last { $0.item == key }?.result }
    }

    /// The learner's own day, not the day in UTC: a plan made in the evening west of Greenwich would otherwise still be
    /// "today" the next morning, and one made after midnight east of it would belong to the day before.
    private static func dayKey(_ day: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The notes of a day that fit in its bar, at most `room` of them: the first `kept` (today's plan) always, then the
    /// latest of the others. A day with more notes than room would squeeze them into columns too narrow to read.
    static func fitting<Note>(_ notes: [Note], room: Int, keepingFirst kept: Int = 0) -> [Note] {
        let kept = min(max(kept, 0), notes.count)
        let room = max(room, kept)
        guard notes.count > room else { return notes }
        return Array(notes.prefix(kept)) + Array(notes.suffix(room - kept))
    }
}
