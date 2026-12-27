import Foundation

/// The songs of the songbook by what the learner can play: ready now, nearly there, and for later.
/// Each song is in one group only. The songbook draws this, so its look can change without touching the rules.
struct SongShelves {
    struct Item: Identifiable {
        /// Said in brass or in place of the composer. A song has at most one.
        enum Mark { case playing, next, new }

        let score: Score
        let distance: SongDistance
        /// The stage was worked out from the notes: say "about stage 3".
        let isEstimate: Bool
        /// The learner finished it, so it is ready whatever the map says.
        let isFinished: Bool
        fileprivate(set) var mark: Mark?

        var id: Score.ID { score.id }
        /// How many things are to learn before the song is ready.
        var toLearn: Int { isFinished ? 0 : distance.missing.count }
        var isReady: Bool { toLearn == 0 }
        var isNear: Bool { !isReady && distance.reach == .near }
        /// The bars that need something new. None once it is finished.
        var newBars: Set<Int> { isFinished ? [] : distance.newBars }
        var readyBarCount: Int { score.barCount - newBars.count }
    }

    /// Nothing to learn first. The song being played comes first, then the one next on the path, then the furthest stage.
    private(set) var ready: [Item] = []
    /// A few things to learn first, the nearest first after the song being played and the one next on the path.
    private(set) var near: [Item] = []
    /// By title.
    private(set) var all: [Item] = []
    /// Whether `near` really is near. For a beginner nothing is yet, and it holds the nearest songs there are.
    private(set) var hasNear = false

    var laterCount: Int { all.count - ready.count - near.count }

    /// The nearest songs to show when no song is ready or near.
    static let fallbackCount = 3

    init() {}

    init(songs: [MapProgress.DemandingSong], states: [Thing.ID: ThingProgress], plays: [PlayRecord], lastSongID: Score.ID, nextSongID: Score.ID?,
         isFinished: (Score) -> Bool, now: Date = .now) {
        let played = Set(plays.map(\.item))
        all = songs.map { song in
            var item = Item(score: song.score, distance: SongDistance(demands: song.demands, states: states),
                            isEstimate: song.demands.stageSource == .estimate, isFinished: isFinished(song.score))
            if item.id == lastSongID, !item.isFinished {
                item.mark = .playing
            } else if item.id == nextSongID {
                item.mark = .next
            } else if item.isReady, !played.contains(TodayItem.song(song.score).key), Self.isFresh(item.distance, states: states, now: now) {
                item.mark = .new
            }
            return item
        }
        .sorted { $0.score.title.localizedStandardCompare($1.score.title) == .orderedAscending }

        ready = all.filter(\.isReady).sorted { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.distance.stage > b.distance.stage
        }
        let open = Self.nearestFirst(all.filter { !$0.isReady })
        hasNear = open.contains(where: \.isNear)
        // The song being played and the next one are always in sight, however far they are.
        near = open.filter { $0.isNear || $0.rank < Item.lastRank }
        if ready.isEmpty, !hasNear {
            let others = open.filter { $0.rank == Item.lastRank }
            near += others.prefix(max(Self.fallbackCount - near.count, 0))
        }
        near = near.filter { $0.rank < Item.lastRank }.sorted { $0.rank < $1.rank } + near.filter { $0.rank == Item.lastRank }
    }

    /// The last thing the song needs was learned within a week.
    private static func isFresh(_ distance: SongDistance, states: [Thing.ID: ThingProgress], now: Date) -> Bool {
        guard distance.missing.isEmpty, let last = distance.known.compactMap({ states[$0.thing]?.knownSince }).max() else { return false }
        return now.timeIntervalSince(last) < Double(PathTuning.freshSongDays) * 86_400
    }

    /// Songs with the same number of things to learn come in the order of their stage. Equal ones keep their order.
    private static func nearestFirst(_ items: [Item]) -> [Item] {
        items.enumerated().sorted { a, b in
            (a.element.toLearn, a.element.distance.stage, a.offset) < (b.element.toLearn, b.element.distance.stage, b.offset)
        }.map(\.element)
    }

    func item(_ id: Score.ID) -> Item? { all.first { $0.id == id } }

    /// The songs of a stage, the nearest first.
    func songs(inStage stage: Int) -> [Item] { Self.nearestFirst(all.filter { $0.distance.stage == stage }) }

    /// The songs whose title or artist contains `query`, the nearest first. An empty query finds all.
    func songs(matching query: String) -> [Item] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return Self.nearestFirst(query.isEmpty ? all : all.filter { ($0.score.title + "\n" + $0.score.composer).localizedStandardContains(query) })
    }

    /// The thing that most of the near songs still need, and how many need it. nil when no two songs need the same.
    var mostNeeded: (thing: Thing.ID, count: Int)? {
        var counts: [Thing.ID: Int] = [:], order: [Thing.ID] = []
        for demand in near.flatMap(\.distance.missing) {
            if counts[demand.thing] == nil { order.append(demand.thing) }
            counts[demand.thing, default: 0] += 1
        }
        guard let count = counts.values.max(), count > 1, let thing = order.first(where: { counts[$0] == count }) else { return nil }
        return (thing, count)
    }
}

extension SongShelves.Item {
    fileprivate static let lastRank = 2

    /// The song being played, the next one on the path, then the others.
    fileprivate var rank: Int {
        switch mark {
        case .playing: 0
        case .next: 1
        case .new, nil: Self.lastRank
        }
    }

    /// "Ready to play" or "4 to learn".
    var stateText: String { isReady ? "Ready to play" : "\(toLearn) to learn" }

    /// "Stage 3", or "About stage 3" for a guess.
    var stageText: String { isEstimate ? "About stage \(distance.stage)" : "Stage \(distance.stage)" }

    /// "14 of 16 bars ready".
    var barsText: String { "\(readyBarCount) of \(score.barCount) bars ready" }

    /// "To learn: thumb under and broken chords". Names at most three things.
    func needsText(map: LearningMap) -> String {
        let names = distance.missing.compactMap { map.thing($0.thing)?.nameInSentence }
        guard names.count > PathTuning.nearThings else { return "To learn: " + names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))) }
        return "To learn: " + names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) more things"
    }
}

/// What a song still needs from one stage of the map.
struct MissingStage: Identifiable {
    let stage: Int
    let demands: [SongDemands.Demand]
    var id: Int { stage }
}

extension SongDistance {
    /// What is missing, stage by stage, the first stage first.
    func missingByStage(map: LearningMap) -> [MissingStage] {
        Dictionary(grouping: missing) { map.thing($0.thing)?.stage ?? 0 }
            .map { MissingStage(stage: $0.key, demands: $0.value) }
            .sorted { $0.stage < $1.stage }
    }
}

extension Thing {
    /// The title as it stands inside a sentence: "thumb under".
    var nameInSentence: String { title.prefix(1).lowercased() + title.dropFirst() }
}
