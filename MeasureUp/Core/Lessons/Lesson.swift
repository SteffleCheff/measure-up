import Foundation

/// A short lesson that teaches one thing before anything tests it: hear and see it, try it in small steps, get the
/// weak spot corrected, use it in music. Its proof comes on a later day, without the help.
struct Lesson: Identifiable {
    let id: String
    let title: String
    /// What the learner can do afterwards, in one line.
    let goal: String
    let strand: Strand
    let steps: [LessonStep]
    /// What the learner shows on a later day.
    let proof: [LessonStep]
    /// The exercise the proof plays, when that is also the test of a skill of the path.
    var proves: TechniqueExercise? = nil
    /// The tests of the path that already show all of this. Who has passed them need not do the lesson.
    var knownFrom: [Skill.ID] = []

    /// Every lesson with steps, in the order of the path.
    static let all = firstNotes + readingNotes

    var chapter: Int { Self.firstNotes.contains { $0.id == id } ? 1 : 2 }

    /// 1 for the first lesson of its chapter.
    var number: Int { ((chapter == 1 ? Self.firstNotes : Self.readingNotes).firstIndex { $0.id == id } ?? 0) + 1 }

    static func with(id: String) -> Lesson? { all.first { $0.id == id } }
}

struct LessonStep {
    /// What the learner sees of the notes to play.
    enum Show {
        /// The keys light up with their fingers, over the names of the notes.
        case keys
        /// The names of the notes, not the keys.
        case names
        /// Only the finger numbers.
        case fingers
        /// Nothing: by ear or by heart.
        case nothing
        /// The notes on the staff, with their fingers, and the keys light up.
        case staffAndKeys
        /// Only the notes on the staff.
        case staff

        var lightsKeys: Bool { self == .keys || self == .staffAndKeys }
        var isStaff: Bool { self == .staff || self == .staffAndKeys }
    }

    enum Pace: Equatable {
        /// The app waits for each note.
        case waits
        /// With the click, at this share of the phrase's tempo.
        case inTime(Double)
    }

    enum Task {
        /// Something to know. `lit` keys and `staff` show it, `checks` are what only the learner can see.
        case read(lit: [Int: Int?] = [:], checks: [String] = [], staff: Score? = nil)
        case find(Find)
        case play(Score, show: Show, pace: Pace)
    }

    /// Finding keys on the keyboard: `count` different keys of this name, or exactly one key.
    struct Find: Equatable {
        let pitchClass: Int
        let count: Int
        var exactly: Int? = nil
        /// Black keys that show the way.
        var lit: Set<Int> = []

        func accepts(_ note: Int) -> Bool { exactly.map { $0 == note } ?? (Note.pitchClass(note) == pitchClass) }
    }

    let title: String
    let text: String
    let task: Task
    /// The app plays the phrase first, by itself.
    var playsFirst = false

    var score: Score? { if case .play(let score, _, _) = task { score } else { nil } }
}

/// How far the learner is with the lessons. It is worked out from the practice log, so nothing else has to be saved.
enum LessonProgress {
    enum State: Equatable {
        case new
        /// Played to its end with some steps still open.
        case started
        /// Learned today: the proof waits until another day.
        case learned
        /// Learned on an earlier day and not shown yet.
        case due
        case proved

        /// The lesson itself still has to be done.
        var isToLearn: Bool { self == .new || self == .started }
    }

    /// A proof counts with this share of its notes right the first time.
    static let passShare = 0.8

    /// `passed` are the tests of the path the learner has passed. They count for the lessons that teach the same.
    static func states(plays: [PlayRecord], passed: Set<Skill.ID> = [], now: Date = .now, calendar: Calendar = .current) -> [Lesson.ID: State] {
        let today = calendar.startOfDay(for: now)
        return Dictionary(uniqueKeysWithValues: Lesson.all.map { lesson in
            let proof = TodayItem.proof(lesson.id).key, learned = TodayItem.lesson(lesson.id).key
            if plays.contains(where: { $0.item == proof && $0.result >= passShare }) { return (lesson.id, .proved) }
            if !lesson.knownFrom.isEmpty, passed.isSuperset(of: lesson.knownFrom) { return (lesson.id, .proved) }
            let lessonPlays = plays.filter { $0.item == learned }
            guard let first = lessonPlays.filter({ $0.result >= 1 }).map(\.date).min() else {
                return (lesson.id, lessonPlays.isEmpty ? .new : .started)
            }
            return (lesson.id, first < today ? .due : .learned)
        })
    }
}

extension ProgressStore {
    var lessonStates: [Lesson.ID: LessonProgress.State] { LessonProgress.states(plays: plays, passed: Set(skillsLastPassed.keys)) }

    /// Keeps a finished lesson with the share of its steps that are done, or with `result` a finished proof.
    func recordLesson(_ lesson: Lesson, learned share: Double = 1, proof result: Double? = nil, provesSkill: Bool = false, at date: Date = .now) {
        if let result {
            logPlay(TodayItem.proof(lesson.id).key, result: result, at: date)
            if provesSkill, let exercise = lesson.proves {
                recordSkillPasses(Skill.all.filter { skill in
                    if case .exercises(let exercises) = skill.test { exercises == [exercise] } else { false }
                }, at: date)
            }
        } else {
            // The log leaves out a result of 0, but a lesson with every step open was still started.
            logPlay(TodayItem.lesson(lesson.id).key, result: max(share, 0.01), at: date)
        }
        recordPracticeDay(date)
    }
}
