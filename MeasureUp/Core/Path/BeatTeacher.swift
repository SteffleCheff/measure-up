import Foundation

/// The helper for takes with the beat.
nonisolated enum BeatTeacher {
    struct Run {
        let date: Date
        /// Share of the score tempo.
        let tempo: Double
        /// `broken` means stuck. A place the take did not get to is left out.
        let places: [(place: Place, result: Attempt.Result)]
        let isGood: Bool
        /// The run played to its end.
        let isFinished: Bool
        /// Where the last note or chord starts that was due while keys still came. Later ones were not played.
        let playedTo: Double
    }

    /// Plays the saved keys to the same beat again. None for takes at the learner's own pace, exercises, one hand,
    /// and takes saved before the time of the beat was kept.
    static func judge(_ take: Take, score: Score) -> Run? {
        guard let tempo = take.tempo, let downbeat = take.downbeat, !take.isExercise, take.hands == .both,
              !PassageTeacher.isTooLong(take, in: score) else { return nil }
        let moments = ScoreMoment.moments(in: score, bars: take.bars, hands: take.hands)
        let follower = BeatFollower(moments: moments, tempo: score.tempoMap(share: tempo),
                                    barLengths: take.bars.map(score.beatsPerBar(ofBar:)),
                                    firstBeat: score.startBeat(ofBar: take.bars.lowerBound))
        let first = take.date.addingTimeInterval(Double(downbeat) / 1000)
        follower.start(at: first)
        follower.start(at: first.addingTimeInterval(-follower.date(ofBeat: 0)!.timeIntervalSince(first)))

        let hasMIDI = take.presses.contains { $0.source == .midi }
        // Keys tried out during the count-in are not part of the take.
        let earliest = downbeat - Int(BeatFollower.closeBand * 1000)
        let presses = take.presses.filter { $0.time >= earliest && (!hasMIDI || $0.source != .microphone) }
        var wrongKeys = 0
        for press in presses {
            let time = take.date.addingTimeInterval(Double(press.time) / 1000)
            // A right key that is too late already counts as a missed note, so not as a wrong key too.
            if let index = follower.noteOn(press.note, at: time), !moments[index].notes.contains(press.note) { wrongKeys += 1 }
        }
        follower.update(at: .distantFuture)

        let isFinished = take.ended == .finished
        let lastPress = presses.last.map { take.date.addingTimeInterval(Double($0.time) / 1000) } ?? take.date
        // A run that was stopped says nothing about the notes that were not due yet.
        let due = moments.indices.filter { isFinished || follower.dueDate(of: $0)! <= lastPress }
        let isRight = moments.indices.map { follower.marks[$0] != .missed && follower.wrongNotesByMoment[$0] == 0 }
        let microphone = presses.contains { $0.source == .microphone }

        let places = PassageTeacher.starts(in: score).compactMap { beat -> (place: Place, result: Attempt.Result)? in
            let bar = score.bar(atBeat: beat)
            guard let start = moments.firstIndex(where: { $0.start >= beat }), score.bar(atBeat: moments[start].start) == bar else { return nil }
            let window = start..<min(start + 1 + PassageTeacher.stepsAfter, moments.count)
            // Reached: the learner still played one bar before it.
            let barBefore = follower.date(ofBeat: beat - follower.firstBeat - score.beatsPerBar(ofBar: max(bar - 1, 1)))!
            guard due.contains(window.upperBound - 1), lastPress >= barBefore.addingTimeInterval(-BeatFollower.closeBand) else { return nil }
            let last = min(max(bar + 1, score.bar(atBeat: moments[window.upperBound - 1].start)), score.barCount)
            let place = Place(bar: bar, entry: take.bars.lowerBound == bar ? .start : .join,
                              beat: beat == score.startBeat(ofBar: bar) ? nil : beat,
                              last: last == bar + 1 ? nil : last)
            guard let slip = window.first(where: { !isRight[$0] }) else { return (place, .clean) }
            // Back: 2 right notes in a row within one bar of the slip.
            let limit = moments[slip].start + score.beatsPerBar(ofBar: bar)
            let isBack = due.contains { $0 > slip && due.contains($0 + 1) && moments[$0].start <= limit && isRight[$0] && isRight[$0 + 1] }
            return (place, isBack ? .recovered : microphone ? .notSure : .broken)
        }

        let close = due.count { follower.marks[$0] != .missed }
        let isGood = isFinished && close * 5 >= moments.count * 4 && wrongKeys <= 3 && !places.contains { $0.result == .broken }
        let playedTo = moments.indices.last { follower.dueDate(of: $0)! <= lastPress.addingTimeInterval(BeatFollower.closeBand) }
            .map { moments[$0].start } ?? 0
        return Run(date: take.date, tempo: (tempo * 100).rounded() / 100, places: places, isGood: isGood, isFinished: isFinished,
                   playedTo: playedTo)
    }

    /// The next step after the last of `runs`, which are in the order they were played, and the exercise it offers.
    /// None for a take that was stopped early and got stuck nowhere. `now` decides what "Not now" still silences.
    static func suggestion(after runs: [Run], in score: Score, offers: [PassageOffer] = [],
                           at now: Date? = nil) -> (decision: TeachingDecision, offer: Place?)? {
        guard let run = runs.last else { return nil }
        let now = now ?? run.date
        let percent = { (tempo: Double) in "\(Int((tempo * 100).rounded()))%" }
        let slower = PracticeSettings.slower(than: run.tempo)
        let declined = offers.filter { offer in
            offer.declined.map { $0 <= now && Calendar.current.isDate($0, inSameDayAs: now) } == true
        }.map(\.place.bars)
        let stuck = run.places.filter { $0.result == .broken && !PassageTeacher.isDeclined($0.place.bars, by: declined) }.map(\.place)
        for place in stuck {
            let isHere = { (other: Place) in other.bar == place.bar && other.beat == place.beat }
            // As at my pace: the count starts again after the exercise, and the day after "Not now".
            var since = Date.distantPast
            for offer in offers {
                if isHere(offer.place), let exercised = offer.exercised, exercised <= now { since = max(since, exercised) }
                if let declined = offer.declined, declined <= now, PassageTeacher.isDeclined(place.bars, by: [offer.place.bars]) {
                    since = max(since, Calendar.current.dateInterval(of: .day, for: declined)!.end)
                }
            }
            // Twice at this place and tempo, with no clean pass in between.
            let sinceClean = runs.reversed().filter { $0.tempo == run.tempo && $0.date > since }
                .compactMap { run in run.places.first { isHere($0.place) }?.result }
                .prefix { $0 != .clean }
            if sinceClean.count(where: { $0 == .broken }) >= PassageTeacher.brokenForOffer {
                return (TeachingDecision(
                    action: .focus(place.bars, pulse: false), title: PracticeTeacher.title(place.bars),
                    message: "Bar \(place.bar) got away twice. Find the keys at my pace, then add the beat at \(percent(slower)).",
                    reason: "Stuck at bar \(place.bar) in two takes at \(percent(run.tempo)), with no clean pass between them."), place)
            }
        }
        if let place = stuck.first {
            return (TeachingDecision(action: .repeatTake, title: "Play again", message: "Bar \(place.bar) got away. Play it once more.",
                                     reason: "Stuck once at bar \(place.bar)."), nil)
        }
        if run.isGood {
            let faster = run.tempo < 0.999 ? min(run.tempo + 0.1, 1) : nil
            return (TeachingDecision(
                action: .finish, title: "Done for today",
                message: faster == nil ? "Done for today, or choose another song." : "That went well at \(percent(run.tempo)).",
                reason: "Most notes were close to the beat and no phrase got stuck.", fasterTempo: faster), nil)
        }
        if !run.isFinished { return nil }
        return (TeachingDecision(
            action: .slower, title: run.tempo > PracticeSettings.slowestTempo ? "Try \(percent(slower))" : "Try at my pace",
            message: "Try giving yourself more time between notes.", reason: "Too many notes were off the beat or wrong."), nil)
    }
}
