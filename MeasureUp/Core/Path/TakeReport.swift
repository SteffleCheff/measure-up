import Foundation

/// One recorded take as the developer inspector shows it. Calculated from the saved takes, never stored.
nonisolated struct TakeReport: Identifiable {
    struct Passage: Identifiable {
        /// Where the phrase starts: two phrases can start in one bar.
        let id: Double
        let attempt: Attempt
        /// "Would offer · …" or "Silent · …".
        let decision: String
        /// Recovered attempts at this place, up to and including this take.
        let recovered: Int
        /// "Bar 9", or "Bar 15, beat 3" for a phrase that starts inside its bar.
        let name: String
        /// The place that this one counts for, when it has the same music.
        let sameAs: String?

        var title: String { "\(name) · \(attempt.entry.name) · \(attempt.result.name)" }
        var recoveredLine: String { "Recovered at bar \(attempt.place.bar) so far · \(recovered)" }
    }

    let take: Take
    /// The take before this one, which decides whether a key before the start was left over from it.
    let previous: Take?
    let isTooLong: Bool
    let passages: [Passage]
    /// The offer that is due after this take, when none of its passages shows it.
    let outstanding: String?
    /// For a take with the beat: the tempo, each place it got to, and the next step.
    let beat: [String]?

    var id: Date { take.date }

    /// Why the rules leave this take out, if they do.
    var notJudged: String? {
        let reason = isTooLong ? "Too long" : take.isExercise ? "Exercise" : take.tempo != nil ? "Practice in time" : take.hands != .both ? "One hand" : nil
        return beat != nil ? nil : reason.map { "Not judged · \($0)" }
    }

    var title: String {
        let date = take.date.formatted(.dateTime.day().month(.abbreviated).hour().minute().second())
        let sources = Set(take.presses.map(\.source))
        let input = sources.contains(.midi) ? "MIDI" : sources.contains(.microphone) ? "Microphone" : "Screen keys"
        let bars = take.bars.count == 1 ? "Bar \(take.bars.lowerBound)" : "Bars \(take.bars.lowerBound)–\(take.bars.upperBound)"
        let ending = switch take.ended {
        case .finished: "Finished"
        case .restarted: "Restart"
        case .left: "Left practice"
        case .background: "App in background"
        }
        return [date, input, bars, ending].joined(separator: " · ")
    }

    /// Newest first. `takes` are in the order they were saved. Later takes do not change what an earlier one says.
    static func reports(for takes: [(take: Take, attempts: [Attempt])], offers: [PassageOffer] = [], score: Score) -> [TakeReport] {
        var history: [(attempt: Attempt, date: Date)] = []
        var previous: Take?
        var runs: [BeatTeacher.Run] = []
        return takes.map { take, attempts in
            history += attempts.map { (attempt: $0, date: take.date) }
            let counted = history.filter { PassageTeacher.counts($0.attempt, on: $0.date, offers: offers, at: take.date) }.map(\.attempt)
            let offer = PassageTeacher.dueOffer(after: counted).map(offerLine)
            let passages = attempts.map { attempt in
                let declined = offers.filter { offer in
                    offer.declined.map { $0 <= take.date && Calendar.current.isDate($0, inSameDayAs: take.date) } == true
                }.map(\.place.bars)
                let declinedToday = PassageTeacher.isDeclined(attempt.place.bars, by: declined)
                return Passage(id: attempt.start(in: score), attempt: attempt,
                               decision: declinedToday && attempt.result == .broken ? "Silent · Declined today" : decision(on: attempt, after: counted, in: score),
                               recovered: history.count { $0.attempt.place.bar == attempt.place.bar && $0.attempt.result == .recovered },
                               name: name(Place(bar: attempt.bar, entry: attempt.entry, beat: attempt.beat), in: score),
                               sameAs: attempt.repeats.map { "Same tune as " + name($0, in: score) })
            }
            var beat: [String]?
            if let run = BeatTeacher.judge(take, score: score) {
                runs.append(run)
                beat = ["With the beat at \(Int((run.tempo * 100).rounded()))%"]
                    + run.places.map { "\(name($0.place, in: score)) · \($0.place.entry.name) · \($0.result == .broken ? "Stuck" : $0.result.name)" }
                    + [BeatTeacher.suggestion(after: runs, in: score, offers: offers).map { step in
                        step.offer == nil ? step.decision.message : "Offers \(step.decision.title)"
                    } ?? "Silent · Stopped early"]
            }
            defer { previous = take }
            return TakeReport(take: take, previous: previous, isTooLong: PassageTeacher.isTooLong(take, in: score), passages: passages,
                              outstanding: passages.contains { $0.decision == offer } ? nil : offer,
                              beat: beat)
        }.reversed()
    }

    static func name(_ place: Place, in score: Score) -> String {
        place.beat == nil ? "Bar \(place.bar)" : place.caption(in: score)
    }

    private static func decision(on attempt: Attempt, after history: [Attempt], in score: Score) -> String {
        switch attempt.result {
        case .clean: return "Silent · Clean"
        case .recovered: return "Silent · Recovered"
        case .notSure: return "Silent · Not sure"
        case .broken: break
        }
        let same = history.filter { $0.place == attempt.place }
        guard PassageTeacher.dueOffer(after: same) != nil, let due = PassageTeacher.dueOffer(after: history) else {
            return "Silent · First break"
        }
        if due.bar != attempt.place.bar || due.beat != attempt.place.beat { return "Silent · \(name(due, in: score)) first" }
        if due.entry != attempt.entry { return "Silent · \(due.entry.name) first" }
        return offerLine(due)
    }

    private static func offerLine(_ place: Place) -> String {
        "Would offer · " + PracticeTeacher.title(place.bars)
    }

    /// The take and how it was judged, to keep as a test take.
    var copyText: String {
        struct Copy: Encodable {
            struct Judgement: Encodable {
                let bar: Int
                let entry, result, reason, decision: String
                let recoveredSoFar: Int
            }
            let previousTake: Take?
            let take: Take
            let judgements: [Judgement]
            let outstandingOffer: String?
        }
        let copy = Copy(previousTake: previous, take: take, judgements: passages.map {
            .init(bar: $0.attempt.bar, entry: "\($0.attempt.entry)", result: "\($0.attempt.result)",
                  reason: "\($0.attempt.reason)", decision: $0.decision, recoveredSoFar: $0.recovered)
        }, outstandingOffer: outstanding)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(copy)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

nonisolated extension PassageOffer {
    /// What happened to the offer, for the developer inspector.
    var history: [String] {
        let day = { (date: Date) in date.formatted(.dateTime.day().month(.abbreviated)) }
        return ["Offered \(day(offered))", declined.map { "Declined \(day($0))" }, exercised.map { "Exercise done \(day($0))" },
                improved.map { $0 ? "Improved in the piece" : "Not clean in the piece" },
                held.map { $0 ? "Held on a later day" : "Did not hold on a later day" }].compactMap { $0 }
    }
}

nonisolated extension Attempt.Entry {
    var name: String {
        switch self {
        case .start: "Start"
        case .join: "Join"
        }
    }
}

nonisolated extension Attempt.Result {
    var name: String {
        switch self {
        case .clean: "Clean"
        case .recovered: "Recovered"
        case .broken: "Broken"
        case .notSure: "Not sure"
        }
    }
}

nonisolated extension Attempt {
    /// The reason in plain words.
    var explanation: String {
        switch reason {
        case .firstTry: "Right at the first try."
        case .wrongKey: "A wrong key, then played on."
        case .longGap: "A long wait, then played on."
        case .groupSkipped: "The repeated notes skipped, played on."
        case .startedOver: "Got stuck, started over, then clean."
        case .stopped: result == .broken ? "Got stuck, then stopped." : "Stopped too early to judge."
        case .moreMistakes: "More mistakes, but played on."
        case .wrongKeyBeforeStart: "A wrong key just before the start."
        case .interrupted: "Paused to listen, change settings or leave."
        case .unclearApproach: "Unclear how the bar was reached."
        case .gapTooLong: "The wait was too long to judge."
        case .unknownPace: "Too few notes to know the pace."
        case .microphone: "Trouble heard by microphone."
        case .repeatedNoteSkipped: "One repeated note skipped, played on."
        case .chordIncomplete: "Not all keys of a chord were played."
        case .laterSlip: "A slip after a clean first note."
        }
    }
}
