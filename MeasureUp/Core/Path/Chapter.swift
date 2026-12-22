import Foundation

/// The path as a book: eight chapters, each a short list of lessons, with a piece to play at its end.
struct Chapter: Identifiable {
    /// One line of a chapter. For the learner both are lessons: one leads through steps, the other explains, lets them
    /// practise with a game, an exercise or a song, and checks that by itself.
    enum Entry: Identifiable {
        case lesson(Lesson)
        case skill(Skill)

        var id: String {
            switch self {
            case .lesson(let lesson): "lesson-\(lesson.id)"
            case .skill(let skill): "skill-\(skill.id)"
            }
        }

        var title: String {
            switch self {
            case .lesson(let lesson): lesson.title
            case .skill(let skill): skill.name
            }
        }

        var goal: String {
            switch self {
            case .lesson(let lesson): lesson.goal
            case .skill(let skill): skill.why
            }
        }

        var strand: Strand {
            switch self {
            case .lesson(let lesson): lesson.strand
            case .skill(let skill): skill.strand
            }
        }
    }

    let number: Int
    let title: String
    let summary: String
    let entries: [Entry]
    /// The song of the songbook that ends the chapter.
    let pieceID: String

    var id: Int { number }

    private init(_ number: Int, _ title: String, _ summary: String, lessons: [Lesson] = [], skills: [Skill.ID], piece: String) {
        self.number = number
        self.title = title
        self.summary = summary
        entries = lessons.map(Entry.lesson) + skills.compactMap { id in Skill.all.first { $0.id == id } }.map(Entry.skill)
        pieceID = piece
    }

    /// Five fingers in each hand are taught and tested by the lessons of chapter 1, so they have no line of their own.
    static let coveredSkills: [Skill.ID] = ["five-finger-right", "five-finger-left"]

    static let all: [Chapter] = [
        Chapter(1, "First notes", "Find the keys, keep a beat and play a first tune", lessons: Lesson.firstNotes, skills: [], piece: "au-clair-de-la-lune"),
        Chapter(2, "Reading in one position", "Read and play small pieces from the staff", lessons: Lesson.readingNotes,
                skills: ["quarters", "read-five-finger"], piece: "mary-had-a-little-lamb"),
        Chapter(3, "Two hands", "Hands together, loud and soft, first chords",
                skills: ["contrary-motion", "treble", "bass", "eighths", "soft-loud", "legato-staccato", "intervals", "major-chords", "hands-together"],
                piece: "ode-to-joy"),
        Chapter(4, "The hand moves", "Thumb under, the first scale, new keys",
                skills: ["scale", "both-clefs", "dots-rests", "families-145", "ledger-lines", "major-minor", "minor-chords", "three-four", "key-one", "read-wide"],
                piece: "haenschen-klein"),
        Chapter(5, "Independence", "Each hand does its own thing, and the pedal joins in",
                skills: ["triads", "scale-hands-together", "intervals-staff", "scales-one", "accidentals", "families-1456", "which-chord", "crescendo",
                         "harmonic-minor", "families-all", "pedal", "key-two"],
                piece: "minuet-in-g"),
        Chapter(6, "Intermediate", "Arpeggios, faster notes and richer chords",
                skills: ["arpeggio", "six-eight", "scales-two", "progression", "sixteenths", "sevenths", "echo", "syncopation"], piece: "bach-prelude-c"),
        Chapter(7, "Advanced", "A singing melody, wide leaps and longer pieces",
                skills: ["chromatic", "balance", "leaps", "key-more", "long-piece"], piece: "fur-elise"),
        Chapter(8, "Toward mastery", "Great pieces, played your own way", skills: ["key-many"], piece: "clair-de-lune"),
    ]

    /// The place of each skill in the book, so today's plan follows the book too.
    static let skillOrder: [Skill.ID: Int] = {
        let ids = coveredSkills + all.flatMap(\.entries).compactMap { if case .skill(let skill) = $0 { skill.id } else { nil } }
        return Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
    }()
}

/// How far the learner is in the book.
struct BookProgress {
    enum State {
        case new
        /// A lesson with some steps still open.
        case started
        case done
        /// Done on an earlier day: show it again without help.
        case again

        var isDone: Bool { self == .done || self == .again }
    }

    private let lessons: [Lesson.ID: LessonProgress.State]
    private let skills: [Skill.ID: PathProgress.State]

    init(lessons: [Lesson.ID: LessonProgress.State], skills: [Skill.ID: PathProgress.State]) {
        self.lessons = lessons
        self.skills = skills
    }

    func state(of entry: Chapter.Entry) -> State {
        switch entry {
        case .lesson(let lesson):
            switch lessons[lesson.id] ?? .new {
            case .new: .new
            case .started: .started
            case .learned, .proved: .done
            case .due: .again
            }
        case .skill(let skill):
            switch skills[skill.id] ?? .waiting {
            case .passed: .done
            case .checkAgain: .again
            case .next, .waiting: .new
            }
        }
    }

    func doneCount(in chapter: Chapter) -> Int { chapter.entries.count { state(of: $0).isDone } }

    /// The first lesson of the book that is not done, with its chapter. Nil at the end of the book.
    var next: (chapter: Chapter, entry: Chapter.Entry)? {
        for chapter in Chapter.all {
            if let entry = chapter.entries.first(where: { !state(of: $0).isDone }) { return (chapter, entry) }
        }
        return nil
    }

    /// The chapter the learner is in, the last one at the end of the book.
    var chapter: Chapter { next?.chapter ?? Chapter.all[Chapter.all.count - 1] }
}

extension ProgressStore {
    var book: BookProgress { BookProgress(lessons: lessonStates, skills: PathProgress.states(lastPassed: skillsLastPassed)) }
}
