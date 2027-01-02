import Foundation

/// What the teacher remembers across songs and days: one line for each try at a phrase start. It follows one kind of
/// place so far, a wide left hand, and warns about it before another song. The numbers are guesses to test at the
/// piano. It never changes learned skills or songs.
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
        let isWideLeft: Bool
        /// Broken by a note written for the left hand.
        let isLeftSlip: Bool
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

    private(set) var lines: [Line] = []
    /// "Not hard for me": tries up to the end of that day no longer count.
    private(set) var dismissed: Date?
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
    mutating func add(_ attempts: [Attempt], at date: Date, in score: Score) {
        lines.removeAll { $0.songID == score.id && $0.date == date }
        lines += attempts.map {
            Line(rules: PassageTeacher.rules, songID: score.id, date: date, bar: $0.bar, placeBar: $0.place.bar, placeBeat: $0.place.beat, entry: $0.entry,
                 result: $0.result, isWideLeft: score.hasWideLeftHand(inBar: $0.bar), isLeftSlip: $0.leftSlip == true)
        }
    }

    mutating func dismiss(at now: Date = .now) { dismissed = now }

    /// Deletes the conclusion with its tries.
    mutating func deleteWideLeft() {
        lines.removeAll(where: \.isWideLeft)
        shown = nil
    }

    mutating func forget(songID: String) {
        lines.removeAll { $0.songID == songID }
        shown?[songID] = nil
    }

    mutating func warned(_ songID: String, at now: Date = .now) { shown = (shown ?? [:]).merging([songID: now]) { $1 } }

    /// Goes through the tries in the order they were made.
    /// shortcut: replays up to a year of lines on each call; keep the result if the inspector or a take start gets slow.
    func conclusion(at now: Date = .now) -> Conclusion? {
        let day = Calendar.current.startOfDay(for:)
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
        where line.rules == PassageTeacher.rules && line.isWideLeft && dismissed.map({ day(line.date) > day($0) }) != false {
            // The first try at this place on this day.
            let isFirst = tried.insert("\(place(line)) \(day(line.date))").inserted
            // A try that is not sure says nothing, but it was the first one.
            if line.result == .notSure { continue }
            // Trouble counts only when it was the left hand.
            if line.result == .broken && !line.isLeftSlip { continue }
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

    /// The bar to warn about before the learner plays `bars` of this song: the first phrase start there with a wide
    /// left hand. Once for each song, and not in a song the warning comes from.
    func warningBar(for score: Score, bars: ClosedRange<Int>, hands: Hands, at now: Date = .now) -> Int? {
        guard hands.includes(.left), let warning = conclusion(at: now)?.warning, let since = warning.first?.date,
              !warning.contains(where: { $0.songID == score.id }), shown?[score.id].map({ $0 < since }) != false else { return nil }
        return PassageTeacher.starts(in: score).lazy.map(score.bar(atBeat:))
            .first { bars.contains($0) && score.hasWideLeftHand(inBar: $0) }
    }
}

nonisolated extension Score {
    /// The left hand covers more than an octave in this bar.
    func hasWideLeftHand(inBar bar: Int) -> Bool {
        let notes = events(inBars: bar...bar, hands: .left).filter { !$0.isTied }.flatMap(\.midi)
        return (notes.max() ?? 0) - (notes.min() ?? 0) > 12
    }
}
