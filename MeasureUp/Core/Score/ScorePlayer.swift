import Foundation
import Observation

/// Plays a passage of a score and moves a cursor through its moments, like `ScoreFollower`.
@Observable
final class ScorePlayer {
    /// When the passage is heard, so a view can move with it smoothly instead of jumping from moment to moment.
    struct Timing: Equatable {
        /// When `firstBeat` is heard.
        let start: Date
        let firstBeat: Double
        let secondsPerBeat: Double

        /// Before `start` the beat is below `firstBeat`, so notes keep falling towards the keys during a count-in.
        func beat(at date: Date) -> Double { firstBeat + date.timeIntervalSince(start) / secondsPerBeat }
    }

    /// Notes are handed to the audio engine this far ahead, so a busy screen cannot make them late.
    static let lookahead: TimeInterval = 0.3
    /// Time for the audio engine to start before the first note, when the caller asks for no delay.
    static let lead: TimeInterval = 0.08

    private(set) var moments: [ScoreMoment] = []
    private(set) var currentIndex: Int?
    /// Stored, not computed from `playback`, so SwiftUI hears when it changes.
    private(set) var isPlaying = false
    private(set) var timing: Timing?
    @ObservationIgnored private var playback: Task<Void, Never>?
    @ObservationIgnored private var scheduling: Task<Void, Never>?
    @ObservationIgnored private weak var sound: PianoSound?
    private let group = ScorePlayer.nextGroup()

    private static var groups = 0
    private static func nextGroup() -> Int {
        groups += 1
        return groups
    }

    var current: ScoreMoment? { currentIndex.map { moments[$0] } }

    /// Plays `bars`, or only the `beats` inside them, starting after `delay` seconds.
    /// Calls `onFinish` only when the passage played to the end, not after `stop()`.
    func play(_ score: Score, bars: ClosedRange<Int>, hands: Hands, beats: Range<Double>? = nil, tempo: Double = 1, delay: TimeInterval = 0,
              sound: PianoSound, onFinish: @escaping () -> Void = {}) {
        stop()
        let firstBeat = beats?.lowerBound ?? score.startBeat(ofBar: bars.lowerBound)
        let endBeat = beats?.upperBound ?? score.startBeat(ofBar: bars.upperBound + 1)
        moments = ScoreMoment.moments(in: score, bars: bars, hands: hands).filter { (firstBeat..<endBeat).contains($0.start) }
        let secondsPerBeat = 60 / (Double(score.tempo) * tempo)
        // A caller's delay already leaves the engine time to start, and keeps the notes in step with clicks set at the same delay.
        let wait = max(delay, Self.lead)
        let startDate = Date.now + wait
        let begin = ContinuousClock.now + .seconds(wait)
        let moments = self.moments
        self.sound = sound
        timing = Timing(start: startDate, firstBeat: firstBeat, secondsPerBeat: secondsPerBeat)
        isPlaying = true

        // Sound: every note on an exact audio frame from one anchor, a little ahead of time.
        let anchor = sound.frame(heardAt: startDate)
        let group = group
        let durations = moments.map { $0.events.map { score.soundingBeats(of: $0) * secondsPerBeat * 0.95 } }
        scheduling = Task {
            for (index, moment) in moments.enumerated() {
                let offset = (moment.start - firstBeat) * secondsPerBeat
                try? await Task.sleep(until: begin + .seconds(offset - Self.lookahead))
                guard !Task.isCancelled else { return }
                for (event, duration) in zip(moment.events, durations[index]) {
                    sound.play(event.midi, atFrame: anchor, offset: offset, duration: duration, group: group)
                }
            }
        }

        // Cursor: moves when each moment is heard.
        playback = Task {
            for index in moments.indices {
                try? await Task.sleep(until: begin + .seconds((moments[index].start - firstBeat) * secondsPerBeat))
                guard !Task.isCancelled else { return }
                currentIndex = index
            }
            try? await Task.sleep(until: begin + .seconds((endBeat - firstBeat) * secondsPerBeat))
            guard !Task.isCancelled else { return }
            currentIndex = nil
            playback = nil
            scheduling = nil
            timing = nil
            isPlaying = false
            onFinish()
        }
    }

    /// Notes already sounding ring on; the ones not heard yet are dropped.
    func stop() {
        playback?.cancel()
        playback = nil
        scheduling?.cancel()
        scheduling = nil
        sound?.cancel(group: group)
        currentIndex = nil
        timing = nil
        isPlaying = false
    }
}
