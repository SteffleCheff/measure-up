import Foundation
import Observation

/// Where the learner is on the map, worked out once and shared by home, the map and the pages of things and songs.
/// Reading what a song asks for takes a while, so it is kept for each song.
@Observable
final class PathModel {
    let map = LearningMap.bundled
    private(set) var states: [Thing.ID: ThingProgress] = [:]
    private(set) var songs: [MapProgress.DemandingSong] = []
    private(set) var stage = 1
    /// What to learn, best first.
    private(set) var upNext: [Thing] = []
    private(set) var today = MapPlan()
    /// The song to play after the one being played now.
    private(set) var nextSong: Score?
    @ObservationIgnored private var demands: [Score: SongDemands] = [:]

    var learnedCount: Int { states.values.filter(\.isLearned).count }

    func refresh(songs scores: [Score], progress: ProgressStore, lastSongID: Score.ID) {
        demands = Dictionary(scores.map { ($0, demands[$0] ?? SongDemands(score: $0, map: map)) }) { first, _ in first }
        songs = scores.compactMap { score in demands[score].map { (score, $0) } }
        states = MapProgress.states(map: map, history: .init(plays: progress.plays, passed: progress.skillsLastPassed, songs: songs))
        // Kept for good, so a later change of what a thing practises never takes it away.
        for (id, state) in states where state.isLearned && progress.skillsLastPassed[MapProgress.recordKey(id)] == nil {
            progress.recordLearned([id], at: state.lastShown ?? .now)
        }
        stage = MapProgress.currentStage(map: map, states: states)
        let isFinished = { (score: Score) in PathProgress.isFinished(score, bests: progress.songBests(for: score.id), plays: progress.plays) }
        today = MapPlan.today(map: map, states: states, songs: songs, lastSongID: lastSongID, isFinished: isFinished)
        nextSong = MapPlan.nextPiece(songs: songs, stage: stage, states: states, lastSongID: nil) { $0.id == lastSongID || isFinished($0) }?.score
        let piece = songs.first { $0.score.id == today.piece?.id }
        upNext = MapProgress.upNext(map: map, states: states, piece: piece.map { SongDistance(demands: $0.demands, states: states) })
    }

    func state(of thing: Thing) -> ThingProgress { states[thing.id] ?? ThingProgress() }

    func learnedCount(inStage stage: Int) -> Int { map.things(inStage: stage).filter { state(of: $0).isLearned }.count }

    func song(_ id: Score.ID) -> MapProgress.DemandingSong? { songs.first { $0.score.id == id } }

    func distance(to song: MapProgress.DemandingSong) -> SongDistance { SongDistance(demands: song.demands, states: states) }

    /// The songs of a stage, the nearest first.
    func songs(inStage stage: Int) -> [MapProgress.DemandingSong] {
        songs.filter { $0.demands.stage == stage }
            .map { (song: $0, missing: distance(to: $0).missing.count) }
            .sorted { ($0.missing, $0.song.score.title) < ($1.missing, $1.song.score.title) }
            .map(\.song)
    }
}
