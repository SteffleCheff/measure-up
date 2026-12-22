import Foundation
import Observation

/// Finds where a learner who already plays should start: the proofs of the first stage, one after the other, until one
/// does not work. Every lesson before that one counts as shown.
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

    /// Finding the keys and the finger numbers need no round of their own: who plays five notes by heart can do both.
    private static let withoutRound: Set<Lesson.ID> = ["keys", "fingers"]

    /// What `states` says the learner has shown already gets no round.
    init(states: [Lesson.ID: LessonProgress.State]) {
        shown = Set(states.filter { $0.value == .proved }.keys)
        waiting = Self.rounds(states: states)
    }

    private static func rounds(states: [Lesson.ID: LessonProgress.State]) -> [Lesson] {
        Lesson.all.filter { !withoutRound.contains($0.id) && states[$0.id] != .proved }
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
        let proved = Lesson.all.filter { $0.number <= session.lesson.number && !shown.contains($0.id) }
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
