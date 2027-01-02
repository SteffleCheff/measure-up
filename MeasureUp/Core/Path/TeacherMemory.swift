import Foundation

/// What the teacher remembers across songs and days: one line for each try at a phrase start. It follows each
/// `PlaceKind` on its own, and warns about one before another song. The numbers are guesses to test at the piano. It
/// never changes learned skills or songs.
nonisolated struct TeacherMemory: Codable, Equatable {
    /// A new field here or in `TeacherMemory` must be optional, or the saved file no longer decodes.
    struct Line: Codable, Equatable {
        /// `PassageTeacher.rules` when it was judged. Lines of other rules are not used.
        var rules: Int?
        let songID: String
        let date: Date
        let bar: Int
        /// The same music in a song is one place: the bar and beat of the first time it comes.
        let placeBar: Int
        var placeBeat: Double?
        let entry: Attempt.Entry
        let result: Attempt.Result
        var isWideLeft: Bool
        /// Broken by a note written for the left hand.
        let isLeftSlip: Bool
        var isNewLeft: Bool?
        var isHandChange: Bool?

        func isAbout(_ kind: PlaceKind) -> Bool {
            switch kind {
            case .wideLeft: isWideLeft
            case .newLeft: isNewLeft == true
            case .handChange: isHandChange == true
            }
        }
    }

    struct Conclusion: Equatable {
        enum Kind { case mayBeTricky, goesWell }
        let kind: Kind
        /// No try for 8 weeks. The teacher does not use it until there is one again.
        let isNotCheckedLately: Bool
        /// The tries it comes from.
        let reason: [Line]
        /// The broken tries behind a warning. Empty: no warning.
        let warning: [Line]
    }

    struct Warning: Equatable {
        let bar: Int
        let kind: PlaceKind
        /// The songs it comes from.
        let songIDs: Set<String>
    }

    private(set) var lines: [Line] = []
    /// "Not hard for me": tries up to the end of that day no longer count. This one is for a wide left hand, the other
    /// kinds are in `dismissedKinds`.
    private(set) var dismissed: Date?
    private(set) var dismissedKinds: [String: Date]?
    /// When the learner saw the warning in each song. Files of the tester-only version also have `warned`, marked
    /// without anything shown, which is not read.
    private(set) var shown: [String: Date]?

    static let notCheckedAfter: TimeInterval = 8 * 7 * 86_400

    /// Lines older than one year are left out, so the next write removes them.
    static func read(_ url: URL, at now: Date = .now) -> Self { load(url, at: now) ?? Self() }

    /// None for a file that does not decode. It must not be overwritten.
    private static func load(_ url: URL, at now: Date) -> Self? {
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        guard var memory = try? JSONDecoder().decode(Self.self, from: Data(contentsOf: url)) else { return nil }
        if let oldest = Calendar.current.date(byAdding: .year, value: -1, to: now) { memory.lines.removeAll { $0.date < oldest } }
        return memory
    }

    static func update(_ url: URL, at now: Date = .now, _ change: (inout Self) -> Void) {
        guard var memory = load(url, at: now) else { return }
        let before = memory
        change(&memory)
        guard memory != before else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(memory).write(to: url, options: .atomic)
    }

    /// The tries of one take. A take saved again, after the app was in the background, replaces its lines.
    mutating func add(_ attempts: [Attempt], at date: Date, in score: Score, hands: Hands) {
        lines.removeAll { $0.songID == score.id && $0.date == date }
        lines += attempts.map { attempt in
            func isAbout(_ kind: PlaceKind) -> Bool { kind.fits(hands) && score.has(kind, inBar: attempt.bar) }
            return Line(rules: PassageTeacher.rules, songID: score.id, date: date, bar: attempt.bar, placeBar: attempt.place.bar,
                        placeBeat: attempt.place.beat, entry: attempt.entry, result: attempt.result, isWideLeft: isAbout(.wideLeft),
                        isLeftSlip: attempt.leftSlip == true, isNewLeft: isAbout(.newLeft) ? true : nil,
                        isHandChange: isAbout(.handChange) ? true : nil)
        }
    }

    mutating func dismiss(_ kind: PlaceKind, at now: Date = .now) {
        if kind == .wideLeft { dismissed = now } else { dismissedKinds = (dismissedKinds ?? [:]).merging([kind.rawValue: now]) { $1 } }
    }

    /// Deletes the conclusion about `kind` with its tries. A try that is also about another kind stays for that one.
    mutating func delete(_ kind: PlaceKind) {
        lines.removeAll { line in line.isAbout(kind) && PlaceKind.allCases.allSatisfy { $0 == kind || !line.isAbout($0) } }
        for index in lines.indices {
            switch kind {
            case .wideLeft: lines[index].isWideLeft = false
            case .newLeft: lines[index].isNewLeft = nil
            case .handChange: lines[index].isHandChange = nil
            }
        }
    }

    mutating func forget(songID: String) {
        lines.removeAll { $0.songID == songID }
        shown?[songID] = nil
    }

    mutating func warned(_ songID: String, at now: Date = .now) { shown = (shown ?? [:]).merging([songID: now]) { $1 } }

    /// Goes through the tries in the order they were made.
    /// shortcut: replays up to a year of lines on each call; keep the result if the inspector or a take start gets slow.
    func conclusion(of kind: PlaceKind, at now: Date = .now) -> Conclusion? {
        let day = Calendar.current.startOfDay(for:)
        let dismissed = kind == .wideLeft ? dismissed : dismissedKinds?[kind.rawValue]
        var tries: [Line] = [], sinceStop: [Line] = [], cleanFirst: [Line] = []
        var isTricky = false
        var daysSinceBroken: Set<Date> = []
        /// The songs the warning came from when it started.
        var sources: Set<String>?
        var tried: Set<String> = []

        func place(_ line: Line) -> String { "\(line.songID) \(line.placeBar) \(line.placeBeat ?? 0)" }
        /// Broken at two places, or at one place on two days, and fewer clean tries than broken ones.
        func isEnough(_ lines: [Line]) -> Bool {
            let broken = lines.filter { $0.result == .broken }
            return Set(broken.map { "\(place($0)) \(day($0.date))" }).count >= 2 && lines.count { $0.result == .clean } < broken.count
        }

        for line in lines.sorted(by: { $0.date < $1.date })
        where line.rules == PassageTeacher.rules && line.isAbout(kind) && dismissed.map({ day(line.date) > day($0) }) != false {
            // The first try at this place on this day.
            let isFirst = tried.insert("\(place(line)) \(day(line.date))").inserted
            // A try that is not sure says nothing, but it was the first one.
            if line.result == .notSure { continue }
            // For a left-hand place, trouble counts only when it was the left hand.
            if line.result == .broken && kind.isLeftHand && !line.isLeftSlip { continue }
            // A clean first try in a song the warning does not come from stops it in all songs.
            if line.result == .clean, isFirst, let songs = sources, !songs.contains(line.songID) {
                (sinceStop, sources) = ([], nil)
            } else {
                sinceStop.append(line)
                if sources == nil, isEnough(sinceStop) { sources = Set(sinceStop.filter { $0.result == .broken }.map(\.songID)) }
            }
            tries.append(line)
            if line.result == .broken {
                daysSinceBroken = []
                isTricky = isTricky || isEnough(tries)
            } else if line.result == .clean && isFirst {
                cleanFirst.append(line)
                guard isTricky else { continue }
                if !tries.contains(where: { $0.result == .broken && day($0.date) == day(line.date) }) { daysSinceBroken.insert(day(line.date)) }
                if daysSinceBroken.count == 2 {
                    // The difficulty ends, and counting starts again from zero.
                    (tries, sinceStop, cleanFirst, daysSinceBroken, isTricky, sources) = ([], [], [], [], false, nil)
                }
            }
        }

        guard let last = tries.last else { return nil }
        let isOld = now.timeIntervalSince(last.date) > Self.notCheckedAfter
        if isTricky {
            return Conclusion(kind: .mayBeTricky, isNotCheckedLately: isOld, reason: tries.filter { $0.result == .broken },
                              warning: !isOld && isEnough(sinceStop) ? sinceStop.filter { $0.result == .broken } : [])
        }
        guard Set(cleanFirst.map { day($0.date) }).count >= 3, Set(cleanFirst.map(\.songID)).count >= 2 else { return nil }
        return Conclusion(kind: .goesWell, isNotCheckedLately: isOld, reason: cleanFirst, warning: [])
    }

    /// What to warn about before the learner plays `bars` of this song: the first phrase start there that is of a kind
    /// with a warning. Once for each song, and not about a kind whose warning comes from this song.
    func warning(for score: Score, bars: ClosedRange<Int>, hands: Hands, at now: Date = .now) -> Warning? {
        let all = PlaceKind.allCases.compactMap { kind in conclusion(of: kind, at: now).map { (kind: kind, tries: $0.warning) } }
            .filter { !$0.tries.isEmpty }
        // Seen in this song since the oldest of the warnings of today started.
        guard let since = all.compactMap({ $0.tries.first?.date }).min(), shown?[score.id].map({ $0 < since }) != false else { return nil }
        let kinds = all.filter { $0.kind.fits(hands) && !$0.tries.contains { $0.songID == score.id } }
        guard !kinds.isEmpty else { return nil }
        for bar in PassageTeacher.starts(in: score).map(score.bar(atBeat:)) where bars.contains(bar) {
            if let found = kinds.first(where: { score.has($0.kind, inBar: bar) }) {
                return Warning(bar: bar, kind: found.kind, songIDs: Set(found.tries.map(\.songID)))
            }
        }
        return nil
    }
}
