import Foundation
import Synchronization

/// Where the learner is on the path, and which results pass which skills. Pure: the views and the store feed it.
enum PathProgress {
    enum State: Equatable {
        /// The test was passed, and recently enough.
        case passed
        /// The test was passed, but long ago: take it again.
        case checkAgain
        /// The first skill of its strand that is not passed yet.
        case next
        case waiting

        var isPassed: Bool { self == .passed || self == .checkAgain }
    }

    /// The state of each skill from the day each one was last passed. A strand moves on only past passed skills,
    /// but a later skill passed early (placement by test) stays passed.
    static func states(lastPassed: [String: Date], now: Date = .now, calendar: Calendar = .current) -> [String: State] {
        let retestFrom = calendar.date(byAdding: .day, value: -PathTuning.retestDays, to: now)!
        var states: [String: State] = [:]
        for strand in Strand.allCases {
            var hasNext = false
            for skill in Skill.all where skill.strand == strand {
                if let date = lastPassed[skill.id] {
                    states[skill.id] = date < retestFrom ? .checkAgain : .passed
                } else {
                    states[skill.id] = hasNext ? .waiting : .next
                    hasNext = true
                }
            }
        }
        return states
    }

    typealias AnalysedSong = (score: Score, analysis: SongAnalysis)

    /// Each song is analysed once: home asks for all songs again whenever the songbook closes, and analysing them all
    /// took long enough to stop the card on its way down.
    static func analyse(_ songs: [Score]) -> [AnalysedSong] {
        songs.map { ($0, analysis(of: $0)) }
    }

    private static func analysis(of score: Score) -> SongAnalysis {
        if let analysis = analyses.withLock({ $0[score] }) { return analysis }
        let analysis = SongAnalysis(score: score)
        analyses.withLock { $0[score] = analysis }
        return analysis
    }

    private static let analyses = Mutex<[Score: SongAnalysis]>([:])

    /// The songs that train `skill`, from easy to hard.
    static func songs(for skill: Skill, in songs: [AnalysedSong]) -> [Score] {
        guard let trainedBy = skill.trainedBy else { return [] }
        return songs.filter { trainedBy($0.analysis) }.sorted { $0.analysis.difficulty < $1.analysis.difficulty }.map(\.score)
    }

    // MARK: Pass rules

    static func roundPasses(_ score: GameScore) -> Bool {
        score.correct + score.wrong >= PathTuning.minimumAnswers && score.accuracy >= PathTuning.gameAccuracy
    }

    /// The skills a finished game round passes.
    static func skillsPassed(byRound score: GameScore, game: PracticeGame, level: Int) -> [Skill] {
        guard roundPasses(score) else { return [] }
        return Skill.all.filter { skill in
            if case .game(game, level) = skill.test { true } else { false }
        }
    }

    /// The share of the bars with notes for `hands` that are in `cleanBars`.
    static func cleanShare(of score: Score, bars: ClosedRange<Int>, hands: Hands, cleanBars: Set<Int>) -> (share: Double, bars: Int) {
        let barsWithNotes = Set(ScoreMoment.moments(in: score, bars: bars, hands: hands).map { score.bar(atBeat: $0.start) })
        guard !barsWithNotes.isEmpty else { return (0, 0) }
        return (Double(barsWithNotes.intersection(cleanBars).count) / Double(barsWithNotes.count), barsWithNotes.count)
    }

    /// One run in time, fast and clean enough.
    static func runPasses(_ score: Score, bars: ClosedRange<Int>, hands: Hands, cleanBars: Set<Int>, tempo: Double) -> Bool {
        tempo >= PathTuning.songTempo - 0.001 && cleanShare(of: score, bars: bars, hands: hands, cleanBars: cleanBars).share >= PathTuning.songCleanShare
    }

    /// The share of a song's bars played clean in time, fast enough, over all its runs.
    static func bestShare(_ score: Score, bests: [SongBarBest], bothHands: Bool) -> Double {
        let clean = Set(bests.filter { $0.bestTempo >= PathTuning.songTempo - 0.001 && (!bothHands || $0.hands == Hands.both.rawValue) }.map(\.bar))
        return cleanShare(of: score, bars: 1...score.barCount, hands: .both, cleanBars: clean).share
    }

    /// Whether what `skill` trains is in these bars for these hands: a leap of the left hand is not tested by the right.
    static func trains(_ skill: Skill, _ score: Score, bars: ClosedRange<Int>? = nil, hands: Hands) -> Bool {
        guard let trainedBy = skill.trainedBy else { return false }
        return trainedBy(analysis(of: score.passage(bars: bars ?? 1...score.barCount, hands: hands)))
    }

    /// The hand that tests `skill` in a song: the right one if it can, else the left, else both.
    static func testHands(for skill: Skill, in score: Score) -> Hands {
        if case .song(bothHands: true) = skill.test { return .both }
        return [.right, .left].first { trains(skill, score, hands: $0) } ?? .both
    }

    /// The share of a song's bars played clean in time, fast enough, by the hand that tests `skill`, over all its runs.
    static func bestShare(_ score: Score, bests: [SongBarBest], skill: Skill) -> Double {
        guard !bests.isEmpty else { return 0 }
        let isEither = if case .song(bothHands: true) = skill.test { false } else { true }
        let hands: [Hands] = isEither ? [.right, .left, .both].filter { trains(skill, score, hands: $0) } : [.both]
        return hands.map { hands in
            let clean = bests.filter { $0.bestTempo >= PathTuning.songTempo - 0.001 && [Hands.both.rawValue, hands.rawValue].contains($0.hands) }
            return cleanShare(of: score, bars: 1...score.barCount, hands: hands, cleanBars: Set(clean.map(\.bar))).share
        }.max() ?? 0
    }

    static func bestsPass(_ score: Score, bests: [SongBarBest], bothHands: Bool) -> Bool {
        bestShare(score, bests: bests, bothHands: bothHands) >= PathTuning.songCleanShare
    }

    /// A first reading at my pace, long and clean enough.
    static func readingPasses(_ score: Score, bars: ClosedRange<Int>, hands: Hands, cleanBars: Set<Int>) -> Bool {
        let result = cleanShare(of: score, bars: bars, hands: hands, cleanBars: cleanBars)
        return result.bars >= PathTuning.readingBars && result.share >= PathTuning.readingCleanShare
    }

    /// The skills a finished run of a song or exercise passes. `tempo` is nil at my pace. `bests` are the song's bests
    /// with this run, `wasUnseen` tells whether the song had no results before it, `passed` are the skills passed before.
    /// `otherBests` are the bests of the other exercises of a skill that needs several.
    static func skillsPassed(bySong score: Score, bars: ClosedRange<Int>, hands: Hands, cleanBars: Set<Int>, tempo: Double?,
                             bests: [SongBarBest], wasUnseen: Bool, passed: Set<String>,
                             otherBests: (Score) -> [SongBarBest] = { _ in [] }) -> [Skill] {
        let analysis = Self.analysis(of: score)
        // An exercise trains only its own skill, not the song skills its notes happen to have.
        let isExercise = TechniqueExercise.allCases.contains { $0.score.id == score.id }
        // One clean bar says little: a run counts as a test over a real passage, the whole song when it is short.
        let barsWithNotes = { (bars: ClosedRange<Int>) in cleanShare(of: score, bars: bars, hands: hands, cleanBars: []).bars }
        let isPassage = barsWithNotes(bars) >= min(PathTuning.songPassageBars, barsWithNotes(1...score.barCount))
        return Skill.all.filter { skill in
            switch skill.test {
            case .exercises(let exercises):
                guard exercises.contains(where: { $0.score.id == score.id }), hands == .both, let tempo else { return false }
                return runPasses(score, bars: 1...score.barCount, hands: .both, cleanBars: cleanBars, tempo: tempo)
                    && exercises.filter { $0.score.id != score.id }.allSatisfy { bestsPass($0.score, bests: otherBests($0.score), bothHands: true) }
            case .song(let bothHands):
                guard !isExercise, skill.trainedBy?(analysis) == true, let tempo, !bothHands || hands == .both else { return false }
                // The first pass may come from bars played in different runs. Later only a good run counts as a re-test.
                return (isPassage && runPasses(score, bars: bars, hands: hands, cleanBars: cleanBars, tempo: tempo)
                        && trains(skill, score, bars: bars, hands: hands))
                    || (!passed.contains(skill.id) && bestShare(score, bests: bests, skill: skill) >= PathTuning.songCleanShare)
            case .reading:
                return !isExercise && wasUnseen && tempo == nil && skill.trainedBy?(analysis) == true
                    && readingPasses(score, bars: bars, hands: hands, cleanBars: cleanBars)
            case .game:
                return false
            }
        }
    }

    /// Song skills the learner's earlier results already pass, without a record yet: results from before the path existed.
    static func skillsPassedEarlier(songs: [AnalysedSong], bests: (Score) -> [SongBarBest], passed: Set<String>) -> [Skill] {
        Skill.all.filter { skill in
            guard !passed.contains(skill.id), case .song = skill.test else { return false }
            return Self.songs(for: skill, in: songs).contains { bestShare($0, bests: bests($0), skill: skill) >= PathTuning.songCleanShare }
        }
    }

    // MARK: Placement

    /// Passing a game or an exercise also passes the ones of the same kind before it in its strand, up to its level: the
    /// learner who passes a later test knows the earlier ones. A song places nobody: playing one well does not show
    /// that every sign before it can be read. Returns those not passed yet.
    static func placed(by skills: [Skill], passed: Set<String>) -> [Skill] {
        let index = { (skill: Skill) in Skill.all.firstIndex { $0.id == skill.id } ?? 0 }
        return Skill.all.filter { earlier in
            !passed.contains(earlier.id) && !skills.contains { $0.id == earlier.id }
                && skills.contains { isPlacedBySameTest(earlier, $0) && $0.strand == earlier.strand && earlier.level <= $0.level && index(earlier) < index($0) }
        }
    }

    private static func isPlacedBySameTest(_ earlier: Skill, _ later: Skill) -> Bool {
        switch (earlier.test, later.test) {
        case (.game, .game), (.exercises, .exercises): true
        default: false
        }
    }

    // MARK: Levels and pieces

    /// A level is done when its skills are passed and one of its songs is finished. Expression needs a MIDI keyboard,
    /// so its skills do not hold a level back, and a level without songs needs only its skills.
    static func isDone(_ level: PathLevel, states: [String: State], songs: [AnalysedSong], finished: (Score) -> Bool) -> Bool {
        let skills = Skill.all.filter { $0.level == level && $0.strand != .expression }
        let levelSongs = songs.filter { PathLevel(difficulty: $0.analysis.difficulty) == level }
        return skills.allSatisfy { states[$0.id]?.isPassed == true } && (levelSongs.isEmpty || levelSongs.contains { finished($0.score) })
    }

    /// The first level not done.
    static func currentLevel(states: [String: State], songs: [AnalysedSong], finished: (Score) -> Bool) -> PathLevel {
        PathLevel.allCases.first { !isDone($0, states: states, songs: songs, finished: finished) } ?? .repertoire
    }

    /// The skills a song needs: those it trains.
    static func needs(_ analysis: SongAnalysis) -> [Skill] {
        Skill.all.filter { $0.trainedBy?(analysis) == true }
    }

    /// The next song to learn, the hands for this step, and the skills it still misses: those are its warm-ups.
    struct Piece: Equatable {
        let score: Score
        let hands: Hands
        let missing: [Skill.ID]
    }

    /// A song of the current level, not finished, that misses the fewest skills (at most `PathTuning.pieceMissingSkills`),
    /// then the easiest.
    static func nextPiece(songs: [AnalysedSong], states: [String: State], bests: (Score) -> [SongBarBest],
                          finished: (Score) -> Bool) -> Piece? {
        let level = currentLevel(states: states, songs: songs, finished: finished)
        let candidates = songs.filter { PathLevel(difficulty: $0.analysis.difficulty) == level && !finished($0.score) }
            .map { song in (song: song, missing: needs(song.analysis).filter { states[$0.id]?.isPassed != true }.map(\.id)) }
            .filter { $0.missing.count <= PathTuning.pieceMissingSkills }
        guard let best = candidates.min(by: { ($0.missing.count, $0.song.analysis.difficulty) < ($1.missing.count, $1.song.analysis.difficulty) })
        else { return nil }
        return Piece(score: best.song.score, hands: pieceHands(best.song.score, bests: bests(best.song.score)), missing: best.missing)
    }

    /// A song is learned twice: the right hand first, until it is clean in time, then both hands.
    /// `bars` are the ones it opens with: when they have no notes for the right hand, both hands play what is there.
    static func pieceHands(_ score: Score, bests: [SongBarBest], bars: ClosedRange<Int>? = nil) -> Hands {
        let whole = 1...score.barCount
        guard score.hasNotes(inBars: whole, hands: .left), score.hasNotes(inBars: bars ?? whole, hands: .right) else { return .both }
        let clean = Set(bests.filter { $0.bestTempo >= PathTuning.songTempo - 0.001 && $0.hands != Hands.left.rawValue }.map(\.bar))
        return cleanShare(of: score, bars: 1...score.barCount, hands: .right, cleanBars: clean).share >= PathTuning.songCleanShare ? .both : .right
    }

    // MARK: Finished songs

    /// What a song still needs to be finished: bars not yet clean in time with both hands at full tempo, and days with a
    /// good run of the whole song still to come.
    struct Finish: Equatable {
        let barsLeft: Int
        let daysLeft: Int
        var isFinished: Bool { barsLeft == 0 && daysLeft == 0 }
    }

    static func finish(_ score: Score, bests: [SongBarBest], plays: [PlayRecord], calendar: Calendar = .current) -> Finish {
        let clean = Set(bests.filter { $0.hands == Hands.both.rawValue && $0.bestTempo >= PathTuning.finishedTempo - 0.001 }.map(\.bar))
        let barsWithNotes = Set(ScoreMoment.moments(in: score, bars: 1...score.barCount, hands: .both).map { score.bar(atBeat: $0.start) })
        let goodDays = Set(plays.filter { isGoodRun($0, of: score) }.map { calendar.startOfDay(for: $0.date) })
        return Finish(barsLeft: barsWithNotes.subtracting(clean).count, daysLeft: max(0, 2 - goodDays.count))
    }

    /// A run of the whole song in time, with both hands at full tempo, and clean enough (`songCleanShare` or more).
    private static func isGoodRun(_ play: PlayRecord, of score: Score) -> Bool {
        guard play.item == TodayItem.song(score).key, play.result >= PathTuning.songCleanShare else { return false }
        // Runs saved before the app kept their bars still count, so no finished song opens again.
        guard let firstBar = play.firstBar, let lastBar = play.lastBar else { return true }
        return firstBar == 1 && lastBar == score.barCount && play.hands == Hands.both.rawValue
            && (play.tempo ?? 0) >= PathTuning.finishedTempo - 0.001
    }

    static func isFinished(_ score: Score, bests: [SongBarBest], plays: [PlayRecord]) -> Bool {
        finish(score, bests: bests, plays: plays).isFinished
    }
}
