import Foundation

/// Something to play once in time in a game, with a count-in: a rhythm, a new piece, a steady beat or a lead sheet.
struct TimedRun: Equatable {
    /// Which keys count for the notes of the score.
    enum Keys {
        /// Any key: only the timing is judged.
        case any
        /// Any key from middle C up for the right hand, any key below it for the left.
        case anyInEachHand
        case asWritten
        /// The tune as written, and the chords of the left hand in any inversion below middle C.
        case tuneAndChords
    }

    let score: Score
    var hands = Hands.right
    var keys = Keys.any
    /// What to do, above the music.
    var title = ""
    /// Bars without clicks.
    var silentBars: Set<Int> = []
    /// Bars in which a note a little early or late is still right, because the notes are the task or the click is silent.
    var forgivingBars: Set<Int> = []
    /// The run stays until it is good enough. A piece to read at sight is played only once.
    var staysUntilPassed = true
    /// The other hand is played by the app.
    var appPlaysOtherHand = false
    /// Time to look at the music before the count-in, in seconds.
    var lookSeconds = 0

    var bars: ClosedRange<Int> { 1...score.barCount }

    /// The left hand plays below middle C, the right hand from it up.
    static func hand(of note: Int) -> ScoreEvent.Hand { note < Note.middleC ? .left : .right }

    /// How each moment went: right, or what went wrong with it.
    func isRight(_ mark: BeatFollower.Mark?, bar: Int) -> Bool {
        switch mark {
        case .onTime: true
        case .early, .late: forgivingBars.contains(bar)
        case .missed, nil: false
        }
    }
}

/// Finds the chord of a lead sheet in the notes of the left hand, in any inversion. The notes may come a little apart.
struct ChordHand {
    /// How far apart the notes of one chord may be, and how far from its beat, in seconds.
    static let spread: TimeInterval = 0.3
    static let window: TimeInterval = 0.45

    enum Result: Equatable {
        case pending
        /// All notes are down. `at` is when the first one was.
        case complete(event: ScoreEvent, at: Date)
        case wrong
    }

    private var played: [Int: Date] = [:]
    /// The chord that was completed last: its notes doubled in another octave are no mistake.
    private var done: ScoreEvent?

    init() {}

    /// `chords` are the events of the left hand with the time each is due.
    mutating func noteOn(_ note: Int, at time: Date, chords: [(event: ScoreEvent, due: Date)]) -> Result {
        guard let next = chords.min(by: { abs($0.due.timeIntervalSince(time)) < abs($1.due.timeIntervalSince(time)) }),
              abs(next.due.timeIntervalSince(time)) <= Self.window else { return .wrong }
        let pitchClass = Note.pitchClass(note), wanted = Set(next.event.midi.map(Note.pitchClass))
        guard wanted.contains(pitchClass) else { return .wrong }
        if done == next.event { return .pending }
        played = played.filter { time.timeIntervalSince($0.value) <= Self.spread }
        played[pitchClass] = time
        guard wanted.isSubset(of: played.keys), let first = played.values.min() else { return .pending }
        played = [:]
        done = next.event
        return .complete(event: next.event, at: first)
    }
}
