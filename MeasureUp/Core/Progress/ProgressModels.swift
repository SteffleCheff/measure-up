import Foundation
import SwiftData

/// The best score and the best accuracy of a practice game, level and key. `key` is empty for games without a key.
@Model
final class GameBest {
    #Unique<GameBest>([\.game, \.level, \.key])
    /// The raw value of `PracticeGame`.
    var game: String
    var level: Int
    var key: String
    var points: Int
    /// The best share of right first answers in a round with at least `PathTuning.minimumAnswers` answers. 0 if none yet.
    var bestAccuracy = 0.0
    /// The answers of the round with `bestAccuracy`.
    var bestAnswers = 0

    init(game: String, level: Int, key: String, points: Int) {
        self.game = game
        self.level = level
        self.key = key
        self.points = points
    }
}

/// The best clean result of one bar of a song, played with one part: right hand, left hand or both hands.
/// Best ever, never lowered.
@Model
final class SongBarBest {
    #Unique<SongBarBest>([\.songID, \.bar, \.hands])
    var songID: String
    var bar: Int
    /// The raw value of `Hands`.
    var hands: String
    var cleanAtMyPace = false
    /// The best tempo played clean in time, as a share of the song's tempo (at most 1). 0 if never.
    var bestTempo = 0.0

    init(songID: String, bar: Int, hands: Hands) {
        self.songID = songID
        self.bar = bar
        self.hands = hands.rawValue
    }
}

/// A day the learner practised, stored as the start of that day.
@Model
final class PracticeDay {
    #Unique<PracticeDay>([\.day])
    var day: Date

    init(day: Date) {
        self.day = day
    }
}

/// A skill of the path whose test the learner passed: when first, and when last, so it can come back for a re-test.
@Model
final class SkillRecord {
    #Unique<SkillRecord>([\.skill])
    /// The id of a `Skill`.
    var skill: String
    var firstPassed: Date
    var lastPassed: Date

    init(skill: String, passed: Date) {
        self.skill = skill
        firstPassed = passed
        lastPassed = passed
    }
}

/// One finished game round or song run, kept for the history on home.
@Model
final class PlayRecord {
    var date: Date
    /// What was played, as `TodayItem.key` writes it: "game:<game>:<level>", "song:<song id>",
    /// "lesson:<id>" or "proof:<id>".
    var item: String
    /// From 0 to 1: the right first answers of a round, or the clean share of a run's bars with notes.
    var result: Double
    /// The bars and hands of a song run. nil for a game round, and for a run saved before the app kept them.
    var firstBar: Int?
    var lastBar: Int?
    /// The raw value of `Hands`.
    var hands: String?
    /// The share of the song's tempo of a run in time. nil at my pace too.
    var tempo: Double?

    init(date: Date, item: String, result: Double) {
        self.date = date
        self.item = item
        self.result = result
    }

    convenience init(date: Date, item: String, result: Double, bars: ClosedRange<Int>, hands: Hands, tempo: Double?) {
        self.init(date: date, item: item, result: result)
        firstBar = bars.lowerBound
        lastBar = bars.upperBound
        self.hands = hands.rawValue
        self.tempo = tempo
    }
}

enum ProgressSchema {
    /// Stores of older versions also hold lesson progress. They open with this schema: those tables are dropped, the game scores stay.
    static let models: [any PersistentModel.Type] = [
        GameBest.self,
        SongBarBest.self,
        PracticeDay.self,
        SkillRecord.self,
        PlayRecord.self,
    ]

    /// `url` is for tests; the app uses the default store file.
    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let configuration = url.map { ModelConfiguration(url: $0) } ?? ModelConfiguration(isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: Schema(models), configurations: configuration)
    }
}
