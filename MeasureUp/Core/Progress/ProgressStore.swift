import Foundation
import Observation
import SwiftData

/// The learner's progress: the best score of each practice game, the best clean result of each bar of a song,
/// and the days the learner practised.
@Observable
final class ProgressStore {
    /// The best points and the best accuracy per `slot(game:level:key:)`.
    private(set) var gameBests: [String: Int] = [:]
    private(set) var gameAccuracies: [String: Double] = [:]
    /// The bests of each song, by song id.
    private var songBarBests: [String: [SongBarBest]] = [:]
    /// The start of each day the learner practised.
    private(set) var practiceDays: Set<Date> = []
    /// The day each passed skill was last passed, by skill id.
    private(set) var skillsLastPassed: [String: Date] = [:]
    /// Every finished round and run, oldest first.
    private(set) var plays: [PlayRecord] = []

    /// Whether anything was ever practised, passed or saved.
    var hasPractised: Bool {
        !(plays.isEmpty && practiceDays.isEmpty && skillsLastPassed.isEmpty && gameBests.isEmpty && songBarBests.isEmpty)
    }

    /// The clean bars of finished runs, in a file next to the database.
    private(set) var cleanRuns = CleanRuns()
    @ObservationIgnored private let cleanRunsFile: URL?
    @ObservationIgnored private let context: ModelContext

    /// Without `cleanRunsFile`, for tests, the clean runs are only kept in memory.
    init(context: ModelContext, cleanRunsFile: URL? = nil) {
        self.context = context
        self.cleanRunsFile = cleanRunsFile
        if let cleanRunsFile { cleanRuns = .read(cleanRunsFile) }
        reload()
        reloadSongBarBests()
        reloadPracticeDays()
        reloadSkills()
        reloadPlays()
    }

    /// Keeps the best points, and the best accuracy of a round with enough answers to count.
    func recordGameScore(_ score: GameScore, game: PracticeGame, level: Int, key: String?) {
        let answers = score.correct + score.wrong
        let countsAccuracy = answers >= PathTuning.minimumAnswers
        let slot = Self.slot(game: game, level: level, key: key)
        guard score.points > gameBests[slot] ?? 0 || (countsAccuracy && score.accuracy > gameAccuracies[slot] ?? 0) else { return }
        let keyName = key ?? ""
        let rows = (try? context.fetch(FetchDescriptor<GameBest>())) ?? []
        let row: GameBest
        if let saved = rows.first(where: { $0.game == game.rawValue && $0.level == level && $0.key == keyName }) {
            row = saved
        } else {
            row = GameBest(game: game.rawValue, level: level, key: keyName, points: 0)
            context.insert(row)
        }
        row.points = max(row.points, score.points)
        if countsAccuracy, score.accuracy > row.bestAccuracy {
            row.bestAccuracy = score.accuracy
            row.bestAnswers = answers
        }
        save()
    }

    /// With `key` nil the best over all keys of that game and level.
    func bestGameScore(game: PracticeGame, level: Int, key: String?) -> Int {
        best(in: gameBests, game: game, level: level, key: key) ?? 0
    }

    /// The best accuracy of a round with enough answers, from 0 to 1. With `key` nil the best over all keys.
    func bestAccuracy(game: PracticeGame, level: Int, key: String?) -> Double {
        best(in: gameAccuracies, game: game, level: level, key: key) ?? 0
    }

    private func best<Value: Comparable>(in bests: [String: Value], game: PracticeGame, level: Int, key: String?) -> Value? {
        if key != nil { return bests[Self.slot(game: game, level: level, key: key)] }
        let prefix = "\(game.rawValue)|\(level)|"
        return bests.filter { $0.key.hasPrefix(prefix) }.values.max()
    }

    private static func slot(game: PracticeGame, level: Int, key: String?) -> String { "\(game.rawValue)|\(level)|\(key ?? "")" }

    private func save() {
        try? context.save()
        reload()
    }

    private func reload() {
        let bests = (try? context.fetch(FetchDescriptor<GameBest>())) ?? []
        gameBests = Dictionary(bests.map { ("\($0.game)|\($0.level)|\($0.key)", $0.points) }) { max($0, $1) }
        gameAccuracies = Dictionary(bests.map { ("\($0.game)|\($0.level)|\($0.key)", $0.bestAccuracy) }) { max($0, $1) }
    }

    // MARK: Songs

    /// Records a finished run: the bars played clean with `hands`, at my pace (`tempo` nil) or in time at `tempo`.
    /// A result is only kept when it is better than the one before.
    func recordSongRun(songID: String, cleanBars: Set<Int>, hands: Hands, tempo: Double?) {
        for bar in cleanBars {
            let best: SongBarBest
            if let saved = songBarBests[songID]?.first(where: { $0.bar == bar && $0.hands == hands.rawValue }) {
                best = saved
            } else {
                best = SongBarBest(songID: songID, bar: bar, hands: hands)
                context.insert(best)
            }
            if let tempo {
                best.bestTempo = max(best.bestTempo, min(tempo, 1))
            } else {
                best.cleanAtMyPace = true
            }
        }
        try? context.save()
        reloadSongBarBests()
    }

    func recordCleanRun(_ run: CleanRuns.Run) {
        cleanRuns.runs.append(run)
        if let cleanRunsFile { cleanRuns.write(to: cleanRunsFile) }
    }

    /// The best results of each bar of a song.
    func songBests(for songID: String) -> [SongBarBest] { songBarBests[songID] ?? [] }

    func songProgress(for score: Score) -> SongProgress {
        SongProgress(score: score, bests: songBarBests[score.id] ?? [])
    }

    private func reloadSongBarBests() {
        songBarBests = Dictionary(grouping: (try? context.fetch(FetchDescriptor<SongBarBest>())) ?? [], by: \.songID)
    }

    /// Marks the day of `date` as practised. Safe to call more than once a day.
    func recordPracticeDay(_ date: Date = .now, calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: date)
        guard !practiceDays.contains(day) else { return }
        context.insert(PracticeDay(day: day))
        try? context.save()
        reloadPracticeDays()
    }

    private func reloadPracticeDays() {
        practiceDays = Set(((try? context.fetch(FetchDescriptor<PracticeDay>())) ?? []).map(\.day))
    }

    // MARK: Skills

    /// Also passes the earlier skills the passed ones place the learner past.
    func recordSkillPasses(_ skills: [Skill], at date: Date = .now) {
        guard !skills.isEmpty else { return }
        let skills = skills + PathProgress.placed(by: skills, passed: Set(skillsLastPassed.keys))
        let rows = (try? context.fetch(FetchDescriptor<SkillRecord>())) ?? []
        for skill in skills {
            if let row = rows.first(where: { $0.skill == skill.id }) {
                row.lastPassed = max(row.lastPassed, date)
            } else {
                context.insert(SkillRecord(skill: skill.id, passed: date))
            }
        }
        try? context.save()
        reloadSkills()
    }

    /// Saves a thing of the learning map as learned, next to the skills of the old path, so a later change of the map's
    /// practice never takes it away.
    func recordLearned(_ things: [Thing.ID], at date: Date = .now) {
        guard !things.isEmpty else { return }
        let rows = (try? context.fetch(FetchDescriptor<SkillRecord>())) ?? []
        for key in things.map(MapProgress.recordKey) {
            if let row = rows.first(where: { $0.skill == key }) {
                row.lastPassed = max(row.lastPassed, date)
            } else {
                context.insert(SkillRecord(skill: key, passed: date))
            }
        }
        try? context.save()
        reloadSkills()
    }

    /// Logs a step done on the page of a thing.
    func logStep(_ step: LearningStep, of thing: Thing.ID, at date: Date = .now) { logPlay(step.key(for: thing), result: 1, at: date) }

    private func reloadSkills() {
        skillsLastPassed = Dictionary(((try? context.fetch(FetchDescriptor<SkillRecord>())) ?? []).map { ($0.skill, $0.lastPassed) }) { max($0, $1) }
    }

    // MARK: History

    /// Logs a finished round or run for the history on home.
    func logPlay(_ item: String, result: Double, at date: Date = .now) {
        log(PlayRecord(date: date, item: item, result: result))
    }

    private func log(_ play: PlayRecord) {
        // A round without one right answer does not count as done.
        guard play.result > 0 else { return }
        context.insert(play)
        try? context.save()
        reloadPlays()
    }

    /// Logs a finished run of a song with the share of its bars with notes for `hands` that were clean.
    /// `tempo` is nil at my pace. With `watch` the run can prove a skill, and its clean run gets the same date.
    func logRun(of score: Score, bars: ClosedRange<Int>, hands: Hands, cleanBars: Set<Int>, tempo: Double?, at date: Date = .now,
                watch: RunWatch? = nil, moments: [ScoreMoment] = []) {
        if let run = watch?.run(of: score, moments: moments, cleanBars: cleanBars, hands: hands, tempo: tempo, at: date) {
            recordCleanRun(run)
        }
        log(PlayRecord(date: date, item: TodayItem.song(score).key,
                       result: PathProgress.cleanShare(of: score, bars: bars, hands: hands, cleanBars: cleanBars).share,
                       bars: bars, hands: hands, tempo: tempo))
    }

    private func reloadPlays() {
        plays = (try? context.fetch(FetchDescriptor<PlayRecord>(sortBy: [SortDescriptor(\.date)]))) ?? []
    }
}
