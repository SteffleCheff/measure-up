import Foundation

/// Every key the learner pressed between starting the piece and finishing, restarting or leaving it.
/// New fields must be optional: a file that does not decode counts as empty.
struct Take: Codable, Equatable {
    enum Ending: String, Codable { case finished, restarted, left, background }

    struct Press: Codable, Equatable {
        let note: Int
        /// Milliseconds from the start of the take. Negative: pressed before it.
        let time: Int
        let source: NoteInput.Source
    }

    static let keptPresses = 300

    let scoreID: String
    let date: Date
    let bars: ClosedRange<Int>
    let hands: Hands
    /// Share of the score tempo. None: at the learner's own pace.
    let tempo: Double?
    let isExercise: Bool
    var usedHints = false
    var ended = Ending.left
    /// When the learner paused to listen, to change settings or to leave the app, in milliseconds from the start.
    var interruptions: [Int] = []
    var presses: [Press] = []

    func milliseconds(at moment: Date) -> Int { Int((moment.timeIntervalSince(date) * 1000).rounded()) }

    mutating func add(_ noteOn: NoteInput.NoteOn) {
        guard presses.count < Self.keptPresses else { return }
        presses.append(Press(note: noteOn.note, time: milliseconds(at: noteOn.time), source: noteOn.source))
    }
}

/// Holds the open take and keeps the takes of the teacher piece in one local file.
struct TakeRecorder {
    static let standardFile = AppEnvironment.isUITesting
        ? UserDefaults.standard.string(forKey: "takesFile").map { URL(filePath: $0) }
            ?? .temporaryDirectory.appending(path: "Teacher/au-clair-de-la-lune.json")
        : .applicationSupportDirectory.appending(path: "Teacher/au-clair-de-la-lune.json")
    static let keptTakes = 50
    /// Keys kept by `NoteInput` this long before a take starts belong to it: a wrong first key shows a hard start.
    static let leadIn: TimeInterval = 5

    let score: Score
    var file = standardFile
    private(set) var take: Take?
    /// Goes up with every saved take, so the inspector knows when to read the file again.
    private(set) var saves = 0

    /// `new` is the take to open if none is open. Its date is the time of `noteOn`.
    mutating func record(_ noteOn: NoteInput.NoteOn, from input: NoteInput, opening new: Take) {
        if take == nil {
            var new = new
            for earlier in input.takeLeadIn()
            where earlier.id < noteOn.id && noteOn.time.timeIntervalSince(earlier.time) <= Self.leadIn {
                new.add(earlier)
            }
            take = new
        }
        take?.add(noteOn)
    }

    mutating func interrupt(at moment: Date = .now) {
        guard let take else { return }
        self.take?.interruptions.append(take.milliseconds(at: moment))
    }

    /// Saves the open take and closes it. In the background it stays open, as the learner may come back and play on:
    /// the next save then replaces it.
    mutating func end(_ ending: Take.Ending, usedHints: Bool) {
        if ending == .background { interrupt() }
        guard var ended = take else { return }
        ended.ended = ending
        ended.usedHints = usedHints
        // The microphone can report notes out of order.
        ended.presses.sort { $0.time < $1.time }
        save(ended)
        saves += 1
        if ending != .background { take = nil }
    }

    /// Empty when the file is missing or damaged.
    func takes() -> [Take] {
        (try? JSONDecoder().decode([Take].self, from: Data(contentsOf: file))) ?? []
    }

    /// Removes the recordings only. A take still being played is saved when it ends.
    func deleteTakes() {
        try? FileManager.default.removeItem(at: file)
    }

    private func save(_ take: Take) {
        var kept = takes().filter { $0.date != take.date } + [take]
        if kept.count > Self.keptTakes {
            // Many short takes of the opening must not push out the ones the teacher needs on a later day.
            kept.remove(at: kept.firstIndex { PassageTeacher.attempts(in: $0, score: score).isEmpty } ?? 0)
        }
        // A take that cannot be written is lost. Practice goes on.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(kept).write(to: file, options: .atomic)
    }
}
