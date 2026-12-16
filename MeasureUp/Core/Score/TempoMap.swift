import Foundation

/// How long each quarter beat takes, from beat to beat: a song can change its tempo along the way.
/// Before its first step, the tempo of the first step holds.
nonisolated struct TempoMap: Equatable, Sendable {
    struct Step: Equatable, Sendable {
        let beat: Double
        let secondsPerBeat: Double
    }

    /// In order of `beat`. Never empty.
    let steps: [Step]

    init(secondsPerBeat: Double) { steps = [Step(beat: 0, secondsPerBeat: secondsPerBeat)] }

    /// `steps` must not be empty.
    init(steps: [Step]) {
        precondition(!steps.isEmpty)
        self.steps = steps.sorted { $0.beat < $1.beat }
    }

    func secondsPerBeat(at beat: Double) -> Double { (steps.last { $0.beat <= beat } ?? steps[0]).secondsPerBeat }

    /// The time from beat `from` to beat `to`, negative when `to` comes first.
    func seconds(from: Double, to: Double) -> Double {
        guard from <= to else { return -seconds(from: to, to: from) }
        var seconds = 0.0
        for (index, step) in steps.enumerated() {
            let start = index == 0 ? -Double.infinity : step.beat
            let end = index + 1 < steps.count ? steps[index + 1].beat : .infinity
            let overlap = min(end, to) - max(start, from)
            if overlap > 0 { seconds += overlap * step.secondsPerBeat }
        }
        return seconds
    }

    /// The beat `seconds` after beat `from`, or before it when `seconds` is negative.
    func beat(after seconds: Double, from: Double) -> Double {
        var beat = from, left = seconds
        if left >= 0 {
            while true {
                let next = steps.first { $0.beat > beat + 1e-9 }?.beat ?? .infinity
                let room = (next - beat) * secondsPerBeat(at: beat)
                if left <= room { return beat + left / secondsPerBeat(at: beat) }
                left -= room
                beat = next
            }
        }
        while true {
            // The step the beat just before `beat` is in.
            let current = steps.last { $0.beat < beat - 1e-9 }
            let previous = current.flatMap { step in steps.first == step ? nil : step.beat } ?? -.infinity
            let spb = current?.secondsPerBeat ?? steps[0].secondsPerBeat
            let room = (beat - previous) * spb
            if -left <= room { return beat + left / spb }
            left += room
            beat = previous
        }
    }
}

nonisolated extension Score {
    /// The printed tempo at `beat`, in quarter notes per minute.
    func tempo(atBeat beat: Double) -> Int { changes?.last { $0.tempo != nil && $0.start <= beat }?.tempo ?? tempo }

    /// The song's tempos, played at `share` of them.
    func tempoMap(share: Double = 1) -> TempoMap {
        let changes = (changes ?? []).compactMap { change in change.tempo.map { (change.start, $0) } }
        return TempoMap(steps: ([(0.0, tempo)] + changes).map { TempoMap.Step(beat: $0.0, secondsPerBeat: 60 / (Double($0.1) * share)) })
    }
}
