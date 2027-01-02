import Foundation
import Observation

/// Where the learner is on the map, worked out once and shared by home, the map and the pages of things and songs.
/// Reading what a song asks for takes a while, so it is done once for each song, off the main thread.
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
    /// The songbook, by what the learner can play.
    private(set) var shelves = SongShelves()
    /// Whether the songs were read. Until then the map shows no songs.
    private(set) var isReady = false
    @ObservationIgnored private var demands: [String: SongDemands] = [:]

    /// Changes with the stage the learner sets, not only with the song.
    private static func key(_ score: Score) -> String { "\(score.id)|\(score.stage ?? 0)|\(score.events.count)" }

    /// Reads what new and changed songs ask for. Call `refresh` after it.
    func read(_ scores: [Score]) async {
        let new = scores.filter { demands[Self.key($0)] == nil }
        let map = map
        // Side by side: one after the other, the songbook waits for them.
        let read = await withTaskGroup(of: (String, SongDemands).self) { group in
            for score in new {
                let key = Self.key(score)
                group.addTask(priority: .userInitiated) { (key, SongDemands(score: score, map: map)) }
            }
            var all: [String: SongDemands] = [:]
            for await (key, demand) in group { all[key] = demand }
            return all
        }
        // Merged: another read may have finished in the meantime.
        demands.merge(read) { $1 }
        isReady = true
    }

    var learnedCount: Int { states.values.filter(\.isLearned).count }

    /// Returns what counts as learned but is not saved as such yet, with the day it was last shown.
    func refresh(songs scores: [Score], plays: [PlayRecord], passed: [String: Date], cleanRuns: CleanRuns = CleanRuns(), lastSongID: Score.ID,
                 isFinished: @escaping (Score) -> Bool) -> [(id: Thing.ID, day: Date)] {
        songs = scores.compactMap { score in demands[Self.key(score)].map { (score, $0) } }
        states = MapProgress.states(map: map, history: .init(plays: plays, passed: passed, songs: songs,
                                                             handsCountFrom: MapProgress.handsCountFrom(), cleanRuns: cleanRuns,
                                                             allSongsRead: songs.count == scores.count))
        stage = MapProgress.currentStage(map: map, states: states)
        today = MapPlan.today(map: map, states: states, songs: songs, lastSongID: lastSongID, isFinished: isFinished)
        nextSong = MapPlan.nextPiece(songs: songs, stage: stage, states: states, lastSongID: nil) { $0.id == lastSongID || isFinished($0) }?.score
        shelves = SongShelves(songs: songs, states: states, plays: plays, lastSongID: lastSongID, nextSongID: nextSong?.id, isFinished: isFinished)
        let piece = songs.first { $0.score.id == today.piece?.id }
        upNext = MapProgress.upNext(map: map, states: states, piece: piece.map { SongDistance(demands: $0.demands, states: states) })
        return states.filter { $0.value.isLearned && passed[MapProgress.recordKey($0.key)] == nil }.map { ($0.key, $0.value.lastShown ?? .now) }
    }

    func state(of thing: Thing) -> ThingProgress { states[thing.id] ?? ThingProgress() }

    func learnedCount(inStage stage: Int) -> Int { map.things(inStage: stage).filter { state(of: $0).isLearned }.count }

    func song(_ id: Score.ID) -> MapProgress.DemandingSong? { songs.first { $0.score.id == id } }

    /// The area of the first thing in a song that is still to learn, or of its first thing.
    func mainArea(of id: Score.ID) -> Thing.Area? {
        guard let song = song(id) else { return nil }
        return (distance(to: song).missing.first ?? song.demands.demands.first).flatMap { map.thing($0.thing)?.area }
    }

    func distance(to song: MapProgress.DemandingSong) -> SongDistance { SongDistance(demands: song.demands, states: states) }

    /// The songs of a stage, the nearest first.
    func songs(inStage stage: Int) -> [MapProgress.DemandingSong] {
        songs.filter { $0.demands.stage == stage }
            .map { (song: $0, missing: distance(to: $0).missing.count) }
            .sorted { ($0.missing, $0.song.score.title) < ($1.missing, $1.song.score.title) }
            .map(\.song)
    }
}
