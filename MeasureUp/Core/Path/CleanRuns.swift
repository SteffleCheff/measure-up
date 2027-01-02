import Foundation

/// What the progress database does not keep about a finished run, and a skill needs to count: the bars played cleanly and
/// the help used. Saved in a small file of its own.
nonisolated struct CleanRuns: Equatable {
    /// A new field must be optional, or the saved file no longer decodes.
    struct Run: Codable, Equatable {
        /// A song or an exercise, as `TodayItem.key` writes it.
        let item: String
        let date: Date
        /// No wrong key, no missed note and no long stop.
        let cleanBars: [Int]
        /// The raw value of `Hands`.
        let hands: String
        /// The share of the song's tempo. nil at my pace.
        var tempo: Double?
        /// The keys or note names were shown.
        let keyHints: Bool
    }

    /// From then on a skill counts only after clean days. What was earned before stays.
    var since = Date.distantFuture
    var runs: [Run] = []

    /// The first read keeps the day in `defaults`, so a lost file never brings the old rule back. A file that cannot be read
    /// is moved aside.
    static func read(_ url: URL, defaults: UserDefaults = .standard, now: Date = .now) -> Self {
        let key = "map.cleanRunsSince"
        let since = defaults.object(forKey: key) as? Date ?? now
        defaults.set(since, forKey: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return Self(since: since) }
        guard let runs = try? JSONDecoder().decode([Run].self, from: Data(contentsOf: url)) else {
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("bad-\(Int(now.timeIntervalSince1970))"))
            return Self(since: since)
        }
        return Self(since: since, runs: runs)
    }

    func write(to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(runs).write(to: url, options: .atomic)
    }
}

/// Watches one run for what `CleanRuns.Run` keeps.
struct RunWatch {
    /// Finds long stops at my pace. In time, a stop is a missed note.
    /// shortcut: before four notes set the learner's pace, only a stop of `PhraseFlow.longBreak` counts.
    var pace = PhraseFlow()
    var heardMicrophone = false
    var sawKeys = false

    /// nil when no bar was clean, or when the microphone heard mistakes: it may have misheard, so the run is unclear.
    func run(of score: Score, moments: [ScoreMoment], cleanBars: Set<Int>, hands: Hands, tempo: Double?, at date: Date) -> CleanRuns.Run? {
        var clean = cleanBars
        if tempo == nil { clean.subtract(pace.gaps.union(pace.breaks).map(score.bar(atBeat:))) }
        let isUnclear = heardMicrophone && clean.count < Set(moments.map { score.bar(atBeat: $0.start) }).count
        guard !clean.isEmpty, !isUnclear else { return nil }
        return CleanRuns.Run(item: TodayItem.song(score).key, date: date, cleanBars: clean.sorted(), hands: hands.rawValue,
                             tempo: tempo, keyHints: sawKeys)
    }
}
