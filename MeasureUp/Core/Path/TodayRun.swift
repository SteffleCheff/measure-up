import Foundation
import Observation

/// Today's plan played as one lesson: one item after the other, a look at what comes next between them, and a short
/// summary at the end.
@Observable
final class TodayRun {
    /// What plays an item. Made once when the item starts, so a redraw never starts it again.
    enum Screen {
        case game(GameSession)
        case song(Score)
        case test(Skill)
        case lesson(LessonSession)
    }

    enum Phase {
        case playing(Screen)
        /// Between two items, with `item` coming next.
        case next
        case finished
    }

    let items: [TodayItem]
    private(set) var index = 0
    private(set) var phase: Phase

    var item: TodayItem { items[index] }

    /// Starts with `first`, then the other items of the plan that are not done yet, in the plan's order.
    init?(first: TodayItem, plan: [TodayItem], isDone: (TodayItem) -> Bool) {
        guard let screen = Self.screen(for: first) else { return nil }
        items = [first] + plan.filter { $0 != first && !isDone($0) }
        phase = .playing(screen)
    }

    /// The learner closed the item. Returns false when nothing was played to its end: then they want to leave.
    func close(didPlay: Bool) -> Bool {
        guard didPlay else { return false }
        guard index + 1 < items.count else {
            phase = .finished
            return true
        }
        let wasLesson = item.lesson != nil
        index += 1
        // A lesson says itself what it is about, so the next one needs no page of its own.
        if wasLesson, item.lesson != nil { play() } else { phase = .next }
        return true
    }

    func play() {
        phase = Self.screen(for: item).map(Phase.playing) ?? .finished
    }

    static func screen(for item: TodayItem) -> Screen? {
        switch item {
        case .warmUp(let game, let level): .game(GameSession(game: game, level: level))
        case .song(let score): .song(score)
        case .test: item.skill.map(Screen.test)
        case .lesson(let id): Lesson.with(id: id).map { .lesson(LessonSession(lesson: $0)) }
        case .proof(let id): Lesson.with(id: id).map { .lesson(LessonSession(lesson: $0, isProof: true)) }
        }
    }
}
