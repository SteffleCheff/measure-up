import Foundation
import Observation

/// Finds where a learner who already plays should start: a few proofs of the first two chapters, one after the other, until one
/// does not work. What the others show counts as learned.
@Observable
final class Placement: Identifiable {
    enum Phase {
        case intro
        case playing(LessonSession)
        /// The proof did not pass: once more, or start here.
        case missed(LessonSession)
        case finished
    }

    private(set) var phase = Phase.intro
    /// Where the lessons start. Nil when the learner has shown all of them.
    private(set) var start: Lesson?

    @ObservationIgnored private var waiting: [Lesson]
    @ObservationIgnored private var shown: Set<Lesson.ID>

    /// The proofs to play and the lessons each one shows. A few of them stand for the easier lessons before them: who
    /// plays five notes by heart can find the keys, and who reads both staves in time knows how long the notes are.
    private static let order: [(id: Lesson.ID, shows: [Lesson.ID])] = [
        ("right-five", ["keys", "fingers", "right-five"]),
        ("copy", ["copy", "hear-skip"]),
        ("left-tune", ["beat", "left-five", "first-tune", "left-tune"]),
        ("treble-five", ["landmarks", "steps-skips", "treble-five"]),
        ("bass-five", ["bass-five"]),
        ("counting-three", ["long-short", "counting-three"]),
        ("both-read", ["both-read"]),
    ]

    /// What `states` says the learner has shown already gets no round.
    init(states: [Lesson.ID: LessonProgress.State]) {
        shown = Set(states.filter { $0.value == .proved }.keys)
        waiting = Self.rounds(states: states)
    }

    /// The rounds that would show something new.
    private static func rounds(states: [Lesson.ID: LessonProgress.State]) -> [Lesson] {
        order.filter { round in round.shows.contains { states[$0] != .proved } }.compactMap { Lesson.with(id: $0.id) }
    }

    /// Whether there is anything left to show.
    static func isUseful(states: [Lesson.ID: LessonProgress.State]) -> Bool { !rounds(states: states).isEmpty }

    var roundCount: Int { waiting.count }

    func begin() { playNext() }

    /// The learner finished a round. Returns the lessons it shows, none when it did not pass.
    func finish(_ session: LessonSession) -> [Lesson] {
        guard case .playing(let current) = phase, current === session else { return [] }
        guard (session.result ?? 0) >= LessonProgress.passShare else {
            phase = .missed(session)
            return []
        }
        waiting.removeFirst()
        let shows = Self.order.first { $0.id == session.lesson.id }?.shows ?? []
        let proved = Lesson.all.filter { shows.contains($0.id) && !shown.contains($0.id) }
        shown.formUnion(proved.map(\.id))
        playNext()
        return proved
    }

    func again() { playNext() }

    func startHere() {
        start = Lesson.all.first { !shown.contains($0.id) }
        phase = .finished
    }

    private func playNext() {
        phase = waiting.first.map { .playing(LessonSession(lesson: $0, isProof: true)) } ?? .finished
    }
}
