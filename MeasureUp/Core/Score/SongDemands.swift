import Foundation

/// What a song asks of the player, as things of the learning map, and where the song belongs on the map.
/// The path, the distance to a song and the songs of each stage all read this, for built-in and imported songs alike.
nonisolated struct SongDemands: Codable, Equatable, Sendable {
    /// A thing the song needs, and the bars that need it.
    struct Demand: Codable, Equatable, Sendable {
        let thing: Thing.ID
        /// From 1, in order, never empty.
        let bars: [Int]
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
    /// First version, so the path can be built on it: a few things that are plain in the notes, and a rough stage.
    /// The song analysis work replaces this body and keeps the signature.
    init(score: Score, map: LearningMap = .bundled) {
        let notes = score.events.filter { !$0.isTied && !(score.generatedLeftHand == true && $0.hand == .left) }
        let analysis = SongAnalysis(score: score)
        let everyBar = Array(1...max(score.barCount, 1))
        var found: [Thing.ID: Set<Int>] = [:]
        func add(_ thing: Thing.ID, _ bars: some Sequence<Int>) { found[thing, default: []].formUnion(bars) }
        func bars(where isIt: (ScoreEvent) -> Bool) -> [Int] { notes.filter(isIt).map { score.bar(atBeat: $0.start) } }

        add("quarters", bars { $0.beats >= 1 && $0.beats.truncatingRemainder(dividingBy: 1) == 0 })
        add("eighths", bars { $0.beats == 0.5 })
        add("dotted-notes", bars { [1.5, 3].contains($0.beats) })
        add("dotted-eighths", bars { $0.beats == 0.75 })
        add("sixteenths-groups", bars { $0.beats == 0.25 })
        let starts = Dictionary(grouping: notes, by: \.start).filter { Set($0.value.map(\.hand)).count == 2 }
        add("both-staves", starts.keys.map(score.bar(atBeat:)))
        switch analysis.accidentals {
        case 0: break
        case 1: add("keys-one", everyBar)
        case 2, 3: add("keys-two-three", everyBar)
        case 4: add("scales-four", everyBar)
        default: add("keys-five-more", everyBar)
        }
        if analysis.meter == .compound { add("six-eight", everyBar) }
        if analysis.meter == .triple { add("three-four", everyBar) }
        if !analysis.isFiveFinger { add("moving-position", everyBar) }

        demands = map.things.compactMap { thing in
            found[thing.id].flatMap { $0.isEmpty ? nil : Demand(thing: thing.id, bars: $0.sorted()) }
        }
        if let stage = score.stage {
            self.stage = stage
            stageSource = score.importedAt == nil ? .published : .learner
        } else {
            stage = demands.compactMap { map.thing($0.thing)?.stage }.max() ?? 1
            stageSource = .estimate
        }
    }
}
