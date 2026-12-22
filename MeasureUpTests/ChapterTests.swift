import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct ChapterTests {
    static let today = Date(timeIntervalSince1970: 1_800_000_000)

    static func book(plays: [PlayRecord] = [], passed: [Skill.ID] = []) -> BookProgress {
        BookProgress(lessons: LessonProgress.states(plays: plays, passed: Set(passed), now: today),
                     skills: PathProgress.states(lastPassed: Dictionary(uniqueKeysWithValues: passed.map { ($0, today) }), now: today))
    }

    @Test func everyLessonAndTestHasOnePlaceInTheBook() {
        let ids = Chapter.all.flatMap(\.entries).map(\.id)
        #expect(Set(ids).count == ids.count)
        let expected = Lesson.all.map { "lesson-\($0.id)" } + Skill.all.filter { !Chapter.coveredSkills.contains($0.id) }.map { "skill-\($0.id)" }
        #expect(Set(ids) == Set(expected))
        #expect(Chapter.all.map(\.number) == Array(1...8))
    }

    @Test func everyChapterEndsWithAPieceOfTheSongbook() {
        let songs = Set(SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self)).songs.map(\.id))
        for chapter in Chapter.all { #expect(songs.contains(chapter.pieceID), "\(chapter.title)") }
    }

    @Test func everyTestExplainsHowItWorks() {
        for skill in Skill.all { #expect(!skill.how.isEmpty, "\(skill.id)") }
    }

    @Test func theLessonsNameTestsThatExist() {
        let ids = Set(Skill.all.map(\.id))
        for lesson in Lesson.all { #expect(!lesson.knownFrom.isEmpty && ids.isSuperset(of: lesson.knownFrom), "\(lesson.id)") }
    }

    @Test func aNewLearnerStartsWithTheFirstLesson() {
        let book = Self.book()
        #expect(book.chapter.number == 1 && book.next?.entry.id == "lesson-keys")
    }

    @Test func whatWasPassedBeforeStaysPassed() {
        let book = Self.book(passed: ["five-finger-right", "five-finger-left", "quarters", "intervals", "treble", "bass", "both-clefs"])
        #expect(book.doneCount(in: Chapter.all[0]) == 8)
        #expect(book.chapter.number == 2 && book.next?.entry.id == "lesson-counting-three")
    }

    @Test func aLessonDueAgainIsDoneButAsksForItsProof() {
        let yesterday = Self.today.addingTimeInterval(-86_400)
        let book = Self.book(plays: [PlayRecord(date: yesterday, item: "lesson:keys", result: 1)])
        #expect(book.state(of: Chapter.all[0].entries[0]) == .again)
        #expect(book.doneCount(in: Chapter.all[0]) == 1 && book.next?.entry.id == "lesson-fingers")
    }
}
