import Foundation

/// What a song asks of the player, as things of the learning map, and where the song belongs on the map.
/// The path, the distance to a song and the songs of each stage all read this, for built-in and imported songs alike.
nonisolated struct SongDemands: Codable, Equatable, Sendable {
    /// A thing the song needs, and the bars that need it.
    struct Demand: Codable, Equatable, Sendable {
        let thing: Thing.ID
        /// From 1, in order, never empty.
        let bars: [Int]
        /// The bars where one hand alone plays it. Empty in both when it takes the two hands.
        var right: [Int] = []
        var left: [Int] = []
    }

    enum StageSource: String, Codable, Sendable {
        /// Set in the song file, from a published list.
        case published
        /// Set by the learner for an imported song.
        case learner
        /// Worked out from the notes: say "about stage 3".
        case estimate
    }

    /// In the order of the map, each thing once. Only things with a `found` source.
    let demands: [Demand]
    /// 1 to 8.
    let stage: Int
    let stageSource: StageSource

    var things: [Thing.ID] { demands.map(\.thing) }

    func bars(for thing: Thing.ID) -> [Int] { demands.first { $0.thing == thing }?.bars ?? [] }

    init(demands: [Demand], stage: Int, stageSource: StageSource) {
        self.demands = demands
        self.stage = stage
        self.stageSource = stageSource
    }
}

nonisolated extension SongDemands {
    /// Reads the notes and the signs of the song. The bars of a thing are the ones where a teacher would point at it.
    init(score: Score, map: LearningMap = .bundled) {
        let finder = DemandFinder(score: score)
        func found(by hand: ScoreEvent.Hand) -> [Thing.ID: Set<Int>] {
            // In a song for one hand, that hand plays all of it.
            score.events.contains { $0.hand != hand } ? DemandFinder(score: score.part(of: hand)).found : finder.found
        }
        let right = found(by: .right), left = found(by: .left)
        demands = map.things.compactMap { thing in
            guard thing.found != nil, let bars = finder.found[thing.id], !bars.isEmpty else { return nil }
            return Demand(thing: thing.id, bars: bars.sorted(),
                          right: bars.intersection(right[thing.id] ?? []).sorted(), left: bars.intersection(left[thing.id] ?? []).sorted())
        }
        if let stage = score.stage {
            self.stage = stage
            stageSource = score.importedAt == nil ? .published : .learner
        } else {
            stage = StageEstimate(reader: finder.reader, demands: demands, map: map).stage
            stageSource = .estimate
        }
    }
}
