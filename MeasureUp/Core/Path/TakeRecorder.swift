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
        presses.append(Press(note: noteOn.note, time: milliseconds(at: noteOn.time), source: noteOn.source))
    }
}

/// A take as the file keeps it. With the presses as columns and the attempts next to them, 50 long takes read quickly.
private struct SavedTake: Codable {
    /// Without its presses.
    let take: Take
    let notes: [Int]
    let times: [Int]
    let sources: [NoteInput.Source]
    /// `Judgement` as JSON, so that one from other rules can never make the takes unreadable.
    var judgement: Data?

    init(_ take: Take) {
        notes = take.presses.map(\.note)
        times = take.presses.map(\.time)
        sources = take.presses.map(\.source)
        var take = take
        take.presses = []
        self.take = take
    }

    var whole: Take {
        var take = take
        take.presses = zip(zip(notes, times), sources).map { .init(note: $0.0, time: $0.1, source: $1) }
        return take
    }

    /// The attempts, if they were judged with the present rules.
    var attempts: [Attempt]? {
        guard let judgement = judgement.flatMap({ try? JSONDecoder().decode(Judgement.self, from: $0) }),
              judgement.rules == PassageTeacher.rules else { return nil }
        return judgement.attempts
    }
}

private struct Judgement: Codable {
    let rules: Int
    let attempts: [Attempt]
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
        let attempts = save(ended)
        if ending != .background { check(attempts, of: ended) }
        saves += 1
        if ending != .background { take = nil }
    }

    /// Empty when the file is missing or damaged.
    func takes() -> [Take] { savedTakes().map(\.whole) }

    private func savedTakes() -> [SavedTake] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        guard let json = try? (data as NSData).decompressed(using: .lzfse) as Data else {
            // A file from before takes were stored whole.
            return ((try? JSONDecoder().decode([Take].self, from: data)) ?? []).map(SavedTake.init)
        }
        return (try? JSONDecoder().decode([SavedTake].self, from: json)) ?? []
    }

    private func attempts(of index: Int, in saved: [SavedTake]) -> [Attempt] {
        saved[index].attempts
            ?? PassageTeacher.attempts(in: saved[index].whole, after: index > 0 ? saved[index - 1].whole : nil, score: score)
    }

    /// Removes the recordings only. A take still being played is saved when it ends.
    func deleteTakes() {
        try? FileManager.default.removeItem(at: file)
    }

    // MARK: Offers

    static func offersFile(beside file: URL) -> URL { file.deletingPathExtension().appendingPathExtension("offers.json") }
    private var offersFile: URL { Self.offersFile(beside: file) }

    /// Empty for other songs, and when the file is missing or damaged. The offers belong to the teacher piece only,
    /// so the same bars of another song do not answer them.
    func offers() -> [PassageOffer] {
        guard score.id == PilotPiece.starter else { return [] }
        return (try? JSONDecoder().decode([PassageOffer].self, from: Data(contentsOf: offersFile))) ?? []
    }

    func dueOffer(at now: Date = .now) -> Place? {
        let saved = savedTakes()
        return PassageTeacher.due(after: saved.indices.map { (saved[$0].take.date, attempts(of: $0, in: saved)) }, offers: offers(), at: now)
    }

    /// The exercises the learner answered with "Not now" today.
    func declinedBars(at now: Date = .now) -> [ClosedRange<Int>] {
        offers().filter { $0.declined.map { Calendar.current.isDate($0, inSameDayAs: now) } == true }.map(\.place.bars)
    }

    /// The open offer whose exercise is these bars.
    func openOffer(practising bars: ClosedRange<Int>) -> Place? {
        offers().last { $0.isOpen && $0.place.bars == bars }?.place
    }

    /// The place to visit once, on a day after its exercise.
    func visit(at now: Date = .now) -> Place? {
        let offers = offers()
        let declined = declinedBars(at: now)
        return offers.indices.first { index in
            let offer = offers[index]
            guard let exercised = offer.exercised, offer.returned == nil, offer.held == nil,
                  now > exercised, !Calendar.current.isDate(now, inSameDayAs: exercised),
                  !PassageTeacher.isDeclined(offer.place.bars, by: declined) else { return false }
            // A newer offer for the place takes over.
            return !offers[(index + 1)...].contains { $0.place == offer.place }
        }.map { offers[$0].place }
    }

    /// The result card shows the offer.
    func offered(_ place: Place, at now: Date = .now) {
        guard !offers().contains(where: { $0.place == place && $0.isOpen }) else { return }
        saveOffers(offers() + [PassageOffer(place: place, offered: now)])
    }

    func declined(_ place: Place, at now: Date = .now) { update(place) { $0.declined = now } }
    func exercised(_ place: Place, at now: Date = .now) { update(place) { $0.exercised = now } }
    func returned(_ place: Place, at now: Date = .now) { update(place) { $0.returned = now } }

    private func update(_ place: Place, _ change: (inout PassageOffer) -> Void) {
        var offers = offers()
        guard let index = offers.lastIndex(where: { $0.place == place }) else { return }
        change(&offers[index])
        saveOffers(offers)
    }

    /// Notes how the first attempts after an exercise went. An attempt that is not sure says nothing.
    private func check(_ attempts: [Attempt], of take: Take) {
        var offers = offers()
        for attempt in attempts where attempt.result != .notSure {
            guard let index = offers.lastIndex(where: { $0.place == Place(bar: attempt.bar, entry: attempt.entry) }),
                  let exercised = offers[index].exercised, take.date > exercised else { continue }
            offers[index].improved = offers[index].improved ?? (attempt.result == .clean)
            if !Calendar.current.isDate(take.date, inSameDayAs: exercised) {
                offers[index].held = offers[index].held ?? (attempt.result == .clean)
            }
        }
        if offers != self.offers() { saveOffers(offers) }
    }

    private func saveOffers(_ offers: [PassageOffer]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(offers).write(to: offersFile, options: .atomic)
    }

    /// Writes before it returns, so a take is not lost when the app goes to the background. Gives the attempts in the take.
    private func save(_ take: Take) -> [Attempt] {
        var kept = savedTakes().filter { $0.take.date != take.date } + [SavedTake(take)]
        /// Judges the takes that are new, or that were judged with other rules.
        func judge() {
            for index in kept.indices where kept[index].attempts == nil {
                kept[index].judgement = try? JSONEncoder().encode(Judgement(rules: PassageTeacher.rules, attempts: attempts(of: index, in: kept)))
            }
        }
        judge()
        let new = kept.last?.attempts ?? []
        if kept.count > Self.keptTakes {
            // Many short takes of the opening must not push out the ones the teacher needs on a later day.
            let dropped = kept.firstIndex { $0.attempts?.isEmpty != false } ?? 0
            kept.remove(at: dropped)
            // The next one follows another take now, which can change what its keys before the start mean.
            if kept.indices.contains(dropped), kept[dropped].times.contains(where: { $0 < 0 }) { kept[dropped].judgement = nil }
            judge()
        }
        // A take that cannot be written is lost. Practice goes on.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (JSONEncoder().encode(kept) as NSData).compressed(using: .lzfse).write(to: file, options: .atomic)
        return new
    }
}
