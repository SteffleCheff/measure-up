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
        let tempo: TempoMap

        /// Before `start` the beat is below `firstBeat`, so notes keep falling towards the keys during a count-in, at
        /// the tempo of the first beat.
        func beat(at date: Date) -> Double {
            let seconds = date.timeIntervalSince(start)
            return seconds < 0 ? firstBeat + seconds / tempo.secondsPerBeat(at: firstBeat) : tempo.beat(after: seconds, from: firstBeat)
        }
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
    /// Ends when the passage played to the end or was stopped, so a caller can wait for it instead of guessing how long it takes.
    @ObservationIgnored private(set) var playback: Task<Void, Never>?
    @ObservationIgnored private var scheduling: Task<Void, Never>?
    @ObservationIgnored private weak var sound: PianoSound?
    private let group = ScorePlayer.nextGroup()
    private let startTimeline: Timeline

    /// Waits until this many seconds after the start of a passage, or until the task is cancelled.
    typealias Wait = @MainActor (TimeInterval) async -> Void
    /// Starts the timeline of a passage now.
    typealias Timeline = @MainActor () -> Wait

    /// `timeline` is the real clock in the app; tests pass a clock they move by hand, so they never wait for real time.
    init(timeline: @escaping Timeline = ScorePlayer.realTime) {
        startTimeline = timeline
    }

    static func realTime() -> Wait {
        let start = ContinuousClock.now
        return { seconds in try? await Task.sleep(until: start + .seconds(seconds)) }
    }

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
        let tempoMap = score.tempoMap(share: tempo)
        // A caller's delay already leaves the engine time to start, and keeps the notes in step with clicks set at the same delay.
        let wait = max(delay, Self.lead)
        let startDate = Date.now + wait
        let waitUntil = startTimeline()
        let moments = self.moments
        self.sound = sound
        timing = Timing(start: startDate, firstBeat: firstBeat, tempo: tempoMap)
        isPlaying = true

        // Sound: every note on an exact audio frame from one anchor, a little ahead of time.
        let anchor = sound.frame(heardAt: startDate)
        let group = group
        // A key that two voices share sounds once, for the longer of the two.
        let durations = moments.map { moment in
            let lengths = moment.events.flatMap { event in event.midi.map { ($0, score.soundingBeats(of: $0, in: event)) } }
            return Dictionary(lengths, uniquingKeysWith: max).mapValues { tempoMap.seconds(from: moment.start, to: moment.start + $0) * 0.95 }
        }
        scheduling = Task {
            for (index, moment) in moments.enumerated() {
                let offset = tempoMap.seconds(from: firstBeat, to: moment.start)
                await waitUntil(wait + offset - Self.lookahead)
                guard !Task.isCancelled else { return }
                for (note, duration) in durations[index] {
                    sound.play([note], atFrame: anchor, offset: offset, duration: duration, group: group)
                }
            }
        }

        // Cursor: moves when each moment is heard.
        playback = Task {
            for index in moments.indices {
                await waitUntil(wait + tempoMap.seconds(from: firstBeat, to: moments[index].start))
                guard !Task.isCancelled else { return }
                currentIndex = index
            }
            await waitUntil(wait + tempoMap.seconds(from: firstBeat, to: endBeat))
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
