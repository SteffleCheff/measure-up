import Foundation

/// The learning map: everything a pianist learns, in stages, read from `Content/learning-map.json`.
/// The ids are fixed. Progress is saved under them, so a thing can get a new title or stage but never a new id.
nonisolated struct LearningMap: Codable, Equatable, Sendable {
    let stages: [Stage]
    /// In the order of the map: by stage, then by area.
    let things: [Thing]

    struct Stage: Codable, Equatable, Identifiable, Sendable {
        let number: Int
        let title: String
        let summary: String
        /// Stages 7 and 8 have goals in place of things to learn: no exam board publishes a list for them.
        var goals: [String]? = nil

        var id: Int { number }
    }

    /// The map that ships with the app. The content check and the unit tests make sure that it can be read.
    static let bundled: LearningMap = {
        guard let url = Bundle.main.url(forResource: "learning-map", withExtension: "json", subdirectory: "Content"),
              let map = try? JSONDecoder().decode(LearningMap.self, from: Data(contentsOf: url)) else {
            assertionFailure("learning-map.json is missing or broken")
            return LearningMap(stages: [], things: [])
        }
        return map
    }()

    func thing(_ id: Thing.ID) -> Thing? { things.first { $0.id == id } }

    func things(inStage stage: Int) -> [Thing] { things.filter { $0.stage == stage } }
}

/// One thing to learn, like "Thumb under".
nonisolated struct Thing: Codable, Equatable, Identifiable, Sendable {
    enum Area: String, Codable, CaseIterable, Sendable {
        case technique, reading, rhythm, harmony, ear, expression, free, practising

        var title: String {
            switch self {
            case .technique: "Technique"
            case .reading: "Reading"
            case .rhythm: "Rhythm"
            case .harmony: "Harmony"
            case .ear: "Ear"
            case .expression: "Expression"
            case .free: "Playing freely"
            case .practising: "Practising"
            }
        }

        /// Chords, pop, jazz and improvising are a side road: a stage is complete without them.
        var isSideRoad: Bool { self == .free }
    }

    /// How much of it the app can check from what the learner plays.
    enum Check: String, Codable, Sendable {
        case full
        case partly
        /// The app cannot hear it: the learner checks it with a few questions.
        case byLearner = "self"
    }

    /// Whether a song analysis can find it.
    enum Source: String, Codable, Sendable {
        /// In the notes themselves.
        case notes
        /// Only when the sheet music has the marks: loudness, slurs, dots, pedal, ornaments, clefs.
        case marks
    }

    let id: String
    let stage: Int
    let area: Area
    let title: String
    /// One or two sentences on why it is worth learning.
    let why: String
    let check: Check
    /// nil when no song can show it, like hearing a third.
    var found: Source? = nil
    /// The ids of the old skills it takes the place of. When all of them were passed, it counts as learned.
    var was: [String]? = nil
}
