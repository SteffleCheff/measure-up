import Foundation

/// Finds a song from the first notes the learner plays on home. Only the melody counts: the top note of each right-hand
/// beat, and only its steps from note to note, so a song is found in any octave and any key.
nonisolated struct SongFinder: Sendable {
    /// Notes to hear before a song may open. Fewer would open songs by accident.
    static let notesNeeded = 5
    /// The opening of each song that it compares, in notes.
    static let openingLength = 8

    private let openings: [(id: Score.ID, steps: [Int])]

    init(songs: [Score]) {
        openings = songs.map { ($0.id, Self.steps(Self.opening(of: $0))) }
    }

    /// The melody a song starts with: the top note of each right-hand onset, ties left out.
    static func opening(of score: Score) -> [Int] {
        let right = score.events.filter { $0.hand == .right && !$0.isTied }
        let onsets = Dictionary(grouping: right, by: \.start)
        return onsets.keys.sorted().prefix(openingLength).compactMap { onsets[$0]?.flatMap(\.midi).max() }
    }

    /// The step in semitones from each note to the next.
    static func steps(_ notes: [Int]) -> [Int] { zip(notes, notes.dropFirst()).map { $1 - $0 } }

    /// The songs that start like `played`, in library order.
    func candidates(for played: [Int]) -> [Score.ID] {
        let steps = Self.steps(played)
        return openings.filter { $0.steps.count >= steps.count && Array($0.steps.prefix(steps.count)) == steps }.map(\.id)
    }

    /// The song to open, once enough notes were played and only one song starts like them.
    func match(for played: [Int]) -> Score.ID? {
        guard played.count >= Self.notesNeeded else { return nil }
        let found = candidates(for: played)
        return found.count == 1 ? found[0] : nil
    }
}
