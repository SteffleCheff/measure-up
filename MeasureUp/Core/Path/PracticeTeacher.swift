import Foundation

/// A snapshot of one finished passage. Keep the score position and type of difficulty,
/// never a recording. Timing judgments only exist when the learner chose a pulse.
struct TeacherRun: Codable, Equatable {
    enum Issue: String, Codable { case pitch, missed, early, late, pause }
    let hands: String
    let tempo: Int?
    var issues: [Double: Issue] = [:]
    var matched = 0
    var total = 0
    var uncertain = false
    var usedHints = false

    init(settings: PracticeSettings, moments: [ScoreMoment], wrong: [Int],
         marks: [BeatFollower.Mark?]? = nil, microphone: Bool = false, usedHints: Bool = false) {
        hands = settings.hands.rawValue
        tempo = settings.inTime ? Int((settings.tempo * 100).rounded()) : nil
        total = moments.count
        self.usedHints = usedHints
        for (i, event) in moments.enumerated() {
            if let marks {
                switch marks[i] {
                case .missed, nil: issues[event.start] = .missed
                case .early: issues[event.start] = .early
                case .late: issues[event.start] = .late
                case .onTime: break
                }
                if marks[i] != nil && marks[i] != .missed { matched += 1 }
            } else {
                matched += 1
            }
            if wrong[i] > 0 { issues[event.start] = .pitch }
        }
        uncertain = microphone && !issues.isEmpty
    }

    var sufficient: Bool { total > 0 && matched * 5 >= total * 4 && !uncertain }

    /// The notes and chords with the same issue in both takes.
    func repeated(after previous: TeacherRun?) -> Set<Double> {
        guard sufficient, let previous, previous.sufficient, hands == previous.hands, tempo == previous.tempo else { return [] }
        return Set(issues.keys.filter { previous.issues[$0] == issues[$0] })
    }

    static func previous(for id: String, defaults: UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey: "teacher.last." + id) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func save(for id: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "teacher.last." + id) }
    }
}

nonisolated struct TeachingDecision: Equatable, Codable {
    enum Action: Equatable, Codable {
        case focus(ClosedRange<Int>, pulse: Bool), connect, continueFrom(Int), addHand, removeHints, timed, slower, repeatTake, finish
    }
    let action: Action
    let title: String
    let message: String
    let reason: String
    /// With "Done for today" after a good take below full tempo: the tempo of "Faster".
    var fasterTempo: Double?
}

enum PracticeTeacher {
    static func hint(wrong: Int, microphone: Bool, timed: Bool) -> Bool {
        !timed && !microphone && wrong >= 2
    }

    /// The section that went worst, when at least half of its notes or chords were wrong or missed. One take is enough.
    /// Early, late and paused notes need a second take, because a steady lag would mark every section.
    static func worstSection(piece: PilotPiece, hands: Hands, run: TeacherRun,
                             declined: [ClosedRange<Int>]) -> SectionTrouble? {
        let wrong = Set(run.issues.filter { $0.value == .pitch || $0.value == .missed }.keys)
        // A single wrong note stays a slip, also in a section with one or two notes.
        guard !run.uncertain, let worst = piece.sections(byTrouble: wrong, hands: hands)
            .first(where: { $0.count >= 2 && $0.count * 2 >= $0.total && !PassageTeacher.isDeclined($0.phrase.bars, by: declined) }) else { return nil }
        // In time, 80% of the other sections must be right. Otherwise the pulse was too fast for the whole passage.
        let others = run.total - worst.total
        guard run.sufficient || (others > 0 && (others - (wrong.count - worst.count)) * 5 >= others * 4) else { return nil }
        return worst
    }

    /// The bar to come back to after a take: the start of the worst section, or else a repeated problem.
    static func revisitBar(piece: PilotPiece, hands: Hands, run: TeacherRun, previous: TeacherRun?,
                           declined: [ClosedRange<Int>] = []) -> Int? {
        worstSection(piece: piece, hands: hands, run: run, declined: declined)?.phrase.bars.lowerBound
            ?? repeatedBeat(piece: piece, hands: hands, run: run, previous: previous, declined: declined)
                .map(piece.score.bar(atBeat:))
    }

    /// The bars to practise for a problem in `bar`: with the approach and the exit.
    private static func around(_ bar: Int, in score: Score) -> ClosedRange<Int> {
        max(1, bar - 1)...min(score.barCount, bar + 1)
    }

    private static func repeatedBeat(piece: PilotPiece, hands: Hands, run: TeacherRun, previous: TeacherRun?,
                                     declined: [ClosedRange<Int>]) -> Double? {
        let replaced = PassageTeacher.replacedBeats(in: piece.score, hands: hands, inTime: run.tempo != nil)
        let repeated = run.repeated(after: previous).subtracting(replaced)
            .filter { !PassageTeacher.isDeclined(around(piece.score.bar(atBeat: $0), in: piece.score), by: declined) }
        return piece.worst(of: repeated, trouble: Set(run.issues.keys), hands: hands)
    }

    /// "Practise bars 5–6", or "Practise bar 39" for one bar.
    nonisolated static func title(_ bars: ClosedRange<Int>) -> String {
        bars.count == 1 ? "Practise bar \(bars.lowerBound)" : "Practise bars \(bars.lowerBound)–\(bars.upperBound)"
    }

    static func exercise(_ place: Place, in score: Score) -> TeachingDecision {
        .init(action: .focus(place.bars, pulse: false), title: title(place.bars), message: place.message(in: score),
              reason: "Two attempts to \(place.entry == .start ? "start at" : "play into") bar \(place.bar) got stuck, with no clean one between them.")
    }

    private static let unclear = TeachingDecision(
        action: .repeatTake, title: "Try again", message: "Some notes were unclear. How did that feel?",
        reason: "Microphone input can miss notes. Unclear matches cannot establish a recurring difficulty.")

    /// The next step after a few bars on their own. `offered`: they were the exercise of an offer.
    static func afterExercise(_ run: TeacherRun, offered: Bool) -> TeachingDecision {
        if run.uncertain { return unclear }
        if !run.issues.isEmpty {
            return .init(action: .repeatTake, title: "Try the change again", message: "Listen to the approach, then play through the change.",
                         reason: "The short passage still has a slip. Listen is available, and you can return to the piece at any time.")
        }
        return .init(action: .connect, title: "Back to the piece",
                     message: offered ? "Try it in the piece." : "That worked in isolation. Now play the change in context.",
                     reason: "The focused passage was clean. Restore the original passage, hands and tempo to check the connection.")
    }

    /// `offer` is the due offer, or during an exercise the offer it practises. `beat` is what `BeatTeacher` says about a
    /// take of the piece with the beat, which was played up to `playedTo`. `returnTempo` is set in an
    /// exercise that leads back to the piece with the beat.
    static func next(piece: PilotPiece, settings: PracticeSettings, run: TeacherRun, previous: TeacherRun?,
                     focused: Bool, offer: Place? = nil, declined: [ClosedRange<Int>] = [],
                     beat: TeachingDecision? = nil, playedTo: Double = .infinity, returnTempo: Double? = nil) -> TeachingDecision {
        let score = piece.score
        let last = settings.bars.upperBound
        let full = settings.bars == 1...score.barCount
        if run.uncertain { return unclear }
        if !focused, let beat {
            // A stuck phrase comes first, then the older rules, then "Done for today" or a slower beat.
            if beat.action != .finish && beat.action != .slower { return beat }
            var played = run
            played.issues = run.issues.filter { $0.key <= playedTo }
            if let worst = worstSection(piece: piece, hands: settings.hands, run: played, declined: declined) { return section(worst) }
            // Where a phrase starts, being stuck replaces the older rule for wrong and missed notes.
            let starts = PassageTeacher.starts(in: score)
            played.issues = played.issues.filter { !(starts.contains($0.key) && ($0.value == .pitch || $0.value == .missed)) }
            return repeated(piece: piece, settings: settings, run: played, previous: previous, declined: declined) ?? beat
        }
        if focused, let returnTempo {
            // First the keys, then the beat. With the beat, a little early or late is good enough.
            if !settings.inTime && run.issues.isEmpty {
                let percent = Int((PracticeSettings.slower(than: returnTempo) * 100).rounded())
                return .init(action: .focus(settings.bars, pulse: true), title: "Try with the beat at \(percent)%",
                             message: "You found the keys. Now add the beat.", reason: "The passage was clean at your own pace.")
            }
            if settings.inTime && run.sufficient && !run.issues.values.contains(where: { $0 == .pitch || $0 == .missed }) {
                return .init(action: .connect, title: "Back to the piece",
                             message: "Now the whole piece at \(Int((returnTempo * 100).rounded()))%.",
                             reason: "The focused passage worked with the slower beat.")
            }
        }
        let offer = !settings.inTime && settings.hands == .both ? offer : nil
        if !focused, let offer { return exercise(offer, in: score) }
        if !focused, let worst = worstSection(piece: piece, hands: settings.hands, run: run, declined: declined) {
            return section(worst)
        }
        if !run.sufficient {
            return .init(action: .slower, title: settings.tempo > 0.4 ? "Try a slower pulse" : "Try at my pace",
                         message: run.matched == 0 ? "No notes matched the beat. Check the input before trying again." : "Try giving yourself more time between notes.",
                         reason: "Fewer than 80% of the expected moments matched. There’s too little evidence to isolate one change.")
        }
        if focused { return afterExercise(run, offered: offer?.bars == settings.bars) }
        if let decision = repeated(piece: piece, settings: settings, run: run, previous: previous, declined: declined) {
            return decision
        }
        if last < score.barCount {
            let following = ScoreMoment.moments(in: score, bars: (last + 1)...score.barCount, hands: settings.hands)
            if let first = following.first {
                let bar = score.bar(atBeat: first.start)
                return .init(action: .continueFrom(bar), title: "Continue from bar \(bar)", message: piece.phrase(at: bar).title,
                             reason: "The selected passage ended. The same hand has more music ahead.")
            }
        }
        if !full {
            return .init(action: .connect, title: "Play from the beginning", message: "Now join this passage to the rest of the piece.",
                         reason: "The run covered only part of the score. A connected take checks the transitions.")
        }
        if !run.issues.isEmpty && (settings.inTime || run.issues.values.filter({ $0 != .pause }).count > 1) {
            return .init(action: .repeatTake, title: "Play another take", message: "Keep going through the changes. See what feels easier this time.",
                         reason: "There were slips, but no matching pattern on consecutive comparable takes. No drill yet.")
        }
        if settings.hands != .both && score.playableHands(.left, inBars: settings.bars) == .left &&
            score.playableHands(.right, inBars: settings.bars) == .right {
            return .init(action: .addHand, title: "Try both hands", message: settings.hands == .right ? piece.addHandCue : "Bring the right hand back into the piece.",
                         reason: "One hand covered the entire arrangement. Coordination has not been tested on this take.")
        }
        if !settings.inTime && run.usedHints {
            return .init(action: .removeHints, title: "Play without hints", message: "You played the whole piece. Try it with just the score.",
                         reason: "Highlights were available during this run. Keep the pace unchanged while removing that support.")
        }
        if !settings.inTime {
            return .init(action: .timed, title: "Try with the beat", message: "You reached the end at your own pace. Add a steady pulse.",
                         reason: "Pitch matching alone cannot establish rhythm. Start a counted take at the selected tempo.")
        }
        return .init(action: .finish, title: "Finish for today", message: "A complete take on the beat. See what comes back tomorrow.",
                     reason: "Every expected onset matched on time at this tempo. This says nothing about recall tomorrow.")
    }

    private static func section(_ worst: SectionTrouble) -> TeachingDecision {
        let bars = worst.phrase.bars
        return .init(action: .focus(bars, pulse: false), title: title(bars), message: worst.phrase.cue,
                     reason: "\(worst.count) of \(worst.total) notes or chords in bars \(bars.lowerBound)–\(bars.upperBound) were wrong or missed. No other section went worse. From half on, one take is enough.")
    }

    /// The same problem at the same place as in the take before.
    private static func repeated(piece: PilotPiece, settings: PracticeSettings, run: TeacherRun, previous: TeacherRun?,
                                 declined: [ClosedRange<Int>]) -> TeachingDecision? {
        let score = piece.score
        guard let beat = repeatedBeat(piece: piece, hands: settings.hands, run: run, previous: previous, declined: declined),
              let kind = run.issues[beat] else { return nil }
        let bar = score.bar(atBeat: beat)
        let bars = around(bar, in: score)
        let pulse = kind == .early || kind == .late
        let localBeat = (beat - score.startBeat(ofBar: bar) + 1).formatted()
        let message: String
        if kind == .pause {
            message = "You paused at the same change twice. Try playing through bar \(bar) in one movement."
        } else if pulse {
            message = "You landed \(kind.rawValue) in bar \(bar) on both takes. Try this change with the click."
        } else if score.id == PilotPiece.starter && bar == 9 && beat == score.startBeat(ofBar: 9) && settings.hands == .both {
            message = "Try moving from the long C to D with your left thumb."
        } else {
            message = bar == 1 ? "Try the opening slowly, then carry on into the next bar." : "Start just before bar \(bar). Keep going through the change."
        }
        return .init(action: .focus(bars, pulse: pulse), title: "Practise bars \(bars.lowerBound)–\(bars.upperBound)",
                     message: message, reason: "Same \(kind.rawValue) issue at bar \(bar), beat \(localBeat) in two completed runs with matching hands and pace. Of the repeated issues, this one is in the section with the most trouble. Include the approach and exit.")
    }
}
