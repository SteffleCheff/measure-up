import Foundation

/// About where a song without a published stage belongs, from its notes alone.
///
/// The weights come from 52 pieces with a published grade (RCM, ABRSM and Trinity lists), from "Twinkle" to the last movement
/// of the Moonlight Sonata. Each piece was rated by weights found without it: 3 out of 4 came out at their published stage,
/// and none was more than one stage off. So the app says "about stage 3", and the learner can change it.
/// Fit them again when a thing of the map gets another rule or another stage.
nonisolated struct StageEstimate {
    /// Before rounding, for sorting and tests.
    let value: Double
    /// From 1 to 7. No list of an exam board tells a diploma piece from one for a professional.
    let stage: Int

    /// `demands` are the things the song needs.
    init(reader: SongReader, demands: [SongDemands.Demand], map: LearningMap) {
        let bars = 1...reader.barCount
        // The hardest thing in the notes. Signs do not count: many editions leave them out.
        let things = demands.compactMap { demand in map.thing(demand.thing).map { (thing: $0, bars: demand.bars.count) } }.filter { $0.thing.found == .notes }
        let hardest = things.map(\.thing.stage).max() ?? 1
        // How much of the song is as hard as stage 5: octaves, leaps, many voices and the like.
        let hardBars = things.filter { $0.thing.stage >= 5 && $0.thing.area != .harmony }.map(\.bars).reduce(0, +)
        let hardShare = Double(hardBars) / Double(bars.count)
        // How far the hands travel in a second, in semitones, in a busy bar: one that is busier than 4 out of 5.
        let travels = bars.map { Self.travel(in: $0, reader: reader) }.sorted()
        let travel = travels[min(bars.count - 1, bars.count * 4 / 5)]
        // Long pieces ask for more, up to three minutes.
        let length = min(max(reader.seconds(from: 0, to: reader.end(ofBar: bars.count)), 20), 180)

        let notes = 0.506 * Double(hardest) + 0.256 * log2(1 + 4 * hardShare)
        let hands = 0.366 * log2(1 + travel) + 0.5 * log2(length)
        value = notes + hands - 2.945
        stage = Int(min(max(value, 1), 7).rounded())
    }

    private static func travel(in bar: Int, reader: SongReader) -> Double {
        var moved = 0.0
        for hand in [ScoreEvent.Hand.right, .left] {
            let middles = reader.moments(in: bar, of: hand).map { Double($0.midi.first! + $0.midi.last!) / 2 }
            for (from, to) in zip(middles, middles.dropFirst()) { moved += abs(to - from) }
        }
        return moved / max(reader.seconds(from: reader.start(ofBar: bar), to: reader.end(ofBar: bar)), 0.1)
    }
}
