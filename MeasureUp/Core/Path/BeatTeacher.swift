import Foundation

/// The helper for takes with the beat. For now only the developer inspector shows it.
nonisolated enum BeatTeacher {
    struct Run {
        /// Share of the score tempo.
        let tempo: Double
        /// `broken` means stuck. A place the take did not get to is left out.
        let places: [(place: Place, result: Attempt.Result)]
        let isGood: Bool
        /// The run played to its end.
        let isFinished: Bool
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
            let last = max(bar + 1, score.bar(atBeat: moments[window.upperBound - 1].start))
            let place = Place(bar: bar, entry: take.bars.lowerBound == bar ? .start : .join,
                              beat: beat == score.startBeat(ofBar: bar) ? nil : beat,
                              last: last == bar + 1 || last > score.barCount ? nil : last)
            guard let slip = window.first(where: { !isRight[$0] }) else { return (place, .clean) }
            // Back: 2 right notes in a row within one bar of the slip.
            let limit = moments[slip].start + score.beatsPerBar(ofBar: bar)
            let isBack = due.contains { $0 > slip && due.contains($0 + 1) && moments[$0].start <= limit && isRight[$0] && isRight[$0 + 1] }
            return (place, isBack ? .recovered : microphone ? .notSure : .broken)
        }

        let close = due.count { follower.marks[$0] != .missed }
        let isGood = isFinished && close * 5 >= moments.count * 4 && wrongKeys <= 3 && !places.contains { $0.result == .broken }
        return Run(tempo: (tempo * 100).rounded() / 100, places: places, isGood: isGood, isFinished: isFinished)
    }

    /// The next step after the last of `runs`, which are in the order they were played.
    static func suggestion(after runs: [Run], in score: Score) -> String {
        guard let run = runs.last else { return "" }
        let percent = { (tempo: Double) in "\(Int((tempo * 100).rounded()))%" }
        let stuck = run.places.filter { $0.result == .broken }.map(\.place)
        for place in stuck {
            // Twice at this place and tempo, with no clean pass in between.
            let sinceClean = runs.reversed().filter { $0.tempo == run.tempo }
                .compactMap { run in run.places.first { $0.place.bar == place.bar && $0.place.beat == place.beat }?.result }
                .prefix { $0 != .clean }
            if sinceClean.count(where: { $0 == .broken }) >= PassageTeacher.brokenForOffer {
                return "Would offer · \(PracticeTeacher.title(place.bars)): at my pace, then with the beat at "
                    + "\(percent(PracticeSettings.slower(than: run.tempo))), then the whole piece at \(percent(run.tempo))"
            }
        }
        if let place = stuck.first { return "Bar \(place.bar) got away. Play it once more." }
        if run.isGood {
            return run.tempo < 0.999 ? "Try \(percent(min(run.tempo + 0.1, 1)))" : "Done for today, or choose another song."
        }
        if !run.isFinished { return "Silent · Stopped early" }
        return run.tempo > PracticeSettings.slowestTempo ? "Try \(percent(PracticeSettings.slower(than: run.tempo)))" : "Try at my pace"
    }
}
