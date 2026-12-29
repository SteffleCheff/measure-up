import Foundation
import Observation
import UIKit

/// Every key the learner pressed between starting the piece and finishing, restarting or leaving it.
/// New fields must be optional: a file that does not decode counts as empty.
nonisolated struct Take: Codable, Equatable {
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
private nonisolated struct SavedTake: Codable {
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

private nonisolated struct Judgement: Codable {
    let rules: Int
    let attempts: [Attempt]
}

/// How the rules judged one saved take.
nonisolated struct JudgedTake: Equatable {
    let date: Date
    let attempts: [Attempt]
}

/// The file with the takes of one song. Reading, judging and writing are slow, so `TakeDesk` does them in the background.
nonisolated struct TakeFile {
    static let keptTakes = 50

    let score: Score
    let url: URL

    /// Empty when the file is missing or damaged.
    func takes() -> [Take] { saved().map(\.whole) }

    /// Every take with its attempts, for the inspector.
    func judgedTakes() -> [(take: Take, attempts: [Attempt])] {
        let saved = saved()
        return saved.indices.map { (saved[$0].whole, attempts(of: $0, in: saved)) }
    }

    /// Adds `take`, if there is one, judges what no rules of today judged, and gives the attempts of all takes.
    func update(adding take: Take?) -> [JudgedTake] {
        var kept = saved()
        if let take { kept = kept.filter { $0.take.date != take.date } + [SavedTake(take)] }
        var isChanged = take != nil
        func judge() {
            for index in kept.indices where kept[index].attempts == nil {
                kept[index].judgement = try? JSONEncoder().encode(Judgement(rules: PassageTeacher.rules, attempts: attempts(of: index, in: kept)))
                isChanged = true
            }
        }
        judge()
        if kept.count > Self.keptTakes {
            // Many short takes of the opening must not push out the ones the teacher needs on a later day.
            let dropped = kept.firstIndex { $0.attempts?.isEmpty != false } ?? 0
            kept.remove(at: dropped)
            // The next one follows another take now, which can change what its keys before the start mean.
            if kept.indices.contains(dropped), kept[dropped].times.contains(where: { $0 < 0 }) { kept[dropped].judgement = nil }
            judge()
        }
        if isChanged {
            // A take that cannot be written is lost. Practice goes on.
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? (JSONEncoder().encode(kept) as NSData).compressed(using: .lzfse).write(to: url, options: .atomic)
        }
        return kept.map { JudgedTake(date: $0.take.date, attempts: $0.attempts ?? []) }
    }

    private func saved() -> [SavedTake] {
        guard let data = try? Data(contentsOf: url) else { return [] }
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
}

/// Works on the files of takes in the background, one job after another, and keeps the attempts for the screens.
@Observable
final class TakeDesk {
    static let shared = TakeDesk()

    /// By file. Nothing until the file was read.
    private(set) var judged: [URL: [JudgedTake]] = [:]
    /// The files with a take on its way. Until it is judged, `judged` is one take behind.
    private var saving: [URL: Int] = [:]
    @ObservationIgnored private var last: Task<Void, Never>?

    func isSaving(_ url: URL) -> Bool { saving[url] != nil }

    /// Waits for every job started so far.
    func settled() async { await last?.value }

    /// Reads the file, unless that was done before.
    func load(_ file: TakeFile) {
        guard judged[file.url] == nil else { return }
        guard FileManager.default.fileExists(atPath: file.url.path) else {
            judged[file.url] = []
            return
        }
        add { [self] in
            guard judged[file.url] == nil else { return }
            judged[file.url] = await Task.detached(priority: .userInitiated) { file.update(adding: nil) }.value
        }
    }

    /// `done` gets the attempts in the take before the screens see them.
    func save(_ take: Take, in file: TakeFile, done: @escaping ([Attempt]) -> Void) {
        saving[file.url, default: 0] += 1
        // The learner may be leaving the app, which must not lose the take.
        let time = BackgroundTime()
        add { [self] in
            let takes = await Task.detached(priority: .userInitiated) { file.update(adding: take) }.value
            done(takes.last { $0.date == take.date }?.attempts ?? [])
            judged[file.url] = takes
            saving[file.url] = saving[file.url].flatMap { $0 > 1 ? $0 - 1 : nil }
            time.end()
        }
    }

    func delete(_ urls: [URL]) {
        add { [self] in
            for url in urls {
                try? FileManager.default.removeItem(at: url)
                if judged[url] != nil { judged[url] = [] }
            }
        }
    }

    private func add(_ job: @escaping () async -> Void) {
        last = Task { [last] in
            await last?.value
            await job()
        }
    }
}

/// Keeps the app running for a moment after the learner leaves it.
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() } }

    func end() {
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Holds the open take and keeps the takes of the teacher piece in one local file.
struct TakeRecorder {
    static let standardFile = AppEnvironment.isUITesting
        ? UserDefaults.standard.string(forKey: "takesFile").map { URL(filePath: $0) }
            ?? .temporaryDirectory.appending(path: "Teacher/au-clair-de-la-lune.json")
        : .applicationSupportDirectory.appending(path: "Teacher/au-clair-de-la-lune.json")
    /// Keys kept by `NoteInput` this long before a take starts belong to it: a wrong first key shows a hard start.
    static let leadIn: TimeInterval = 5

    let score: Score
    var file = standardFile
    var desk = TakeDesk.shared
    private(set) var take: Take?
    /// Goes up with every take that ends, so the inspector knows when to read the file again.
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

    /// Closes the open take and saves it in the background. When the app goes to the background the take stays open, as the
    /// learner may come back and play on: the next save then replaces it.
    mutating func end(_ ending: Take.Ending, usedHints: Bool) {
        if ending == .background { interrupt() }
        guard var ended = take else { return }
        ended.ended = ending
        ended.usedHints = usedHints
        // The microphone can report notes out of order.
        ended.presses.sort { $0.time < $1.time }
        let date = ended.date
        desk.save(ended, in: takeFile) { [self] in if ending != .background { check($0, ofTakeAt: date) } }
        saves += 1
        if ending != .background { take = nil }
    }

    var takeFile: TakeFile { TakeFile(score: score, url: file) }

    /// Whether every take that ended is judged. Before that there is no saying which offer is due.
    var isJudged: Bool { desk.judged[file] != nil && !desk.isSaving(file) }
    var isSaving: Bool { desk.isSaving(file) }

    /// Reads and judges the takes in the background, for the screens that ask for an offer.
    func load() { if score.id == PilotPiece.starter { desk.load(takeFile) } }

    func settled() async { await desk.settled() }

    /// Removes the recordings only. A take still being played is saved when it ends.
    func deleteTakes() { desk.delete([file]) }

    // MARK: Offers

    static func offersFile(beside file: URL) -> URL { file.deletingPathExtension().appendingPathExtension("offers.json") }
    private var offersFile: URL { Self.offersFile(beside: file) }

    /// Empty for other songs, and when the file is missing or damaged. The offers belong to the teacher piece only,
    /// so the same bars of another song do not answer them.
    func offers() -> [PassageOffer] {
        guard score.id == PilotPiece.starter else { return [] }
        return (try? JSONDecoder().decode([PassageOffer].self, from: Data(contentsOf: offersFile))) ?? []
    }

    /// None before the takes are judged, see `isJudged`.
    func dueOffer(at now: Date = .now) -> Place? {
        PassageTeacher.due(after: desk.judged[file] ?? [], offers: offers(), at: now)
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
    private func check(_ attempts: [Attempt], ofTakeAt date: Date) {
        var offers = offers()
        for attempt in attempts where attempt.result != .notSure {
            guard let index = offers.lastIndex(where: { $0.place == attempt.place }),
                  let exercised = offers[index].exercised, date > exercised else { continue }
            offers[index].improved = offers[index].improved ?? (attempt.result == .clean)
            if !Calendar.current.isDate(date, inSameDayAs: exercised) {
                offers[index].held = offers[index].held ?? (attempt.result == .clean)
            }
        }
        if offers != self.offers() { saveOffers(offers) }
    }

    private func saveOffers(_ offers: [PassageOffer]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(offers).write(to: offersFile, options: .atomic)
    }
}
