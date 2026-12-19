import Foundation
import Testing
@testable import MeasureUp

/// Time that moves only when a test moves it, so the tests never wait for the real clock.
@MainActor
final class ManualTime {
    private(set) var now: TimeInterval = 0
    private var waiting: [(id: Int, until: TimeInterval, resume: CheckedContinuation<Void, Never>)] = []
    private var nextID = 0

    /// For `ScorePlayer(timeline:)`: the passage starts at the current time.
    func timeline() -> ScorePlayer.Wait {
        let start = now
        return { [self] seconds in await wait(until: start + seconds) }
    }

    /// Wakes every wait whose moment has come.
    func advance(by seconds: TimeInterval) {
        now += seconds
        let due = waiting.filter { $0.until <= now }
        waiting.removeAll { $0.until <= now }
        due.forEach { $0.resume.resume() }
    }

    private func wait(until moment: TimeInterval) async {
        guard moment > now else { return }
        nextID += 1
        let id = nextID
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume() } else { waiting.append((id, moment, continuation)) }
            }
        } onCancel: {
            Task { @MainActor in self.wake(id) }
        }
    }

    private func wake(_ id: Int) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).resume.resume()
    }
}

// A playback that never ends fails here instead of hanging the run.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct ScorePlayerTests {
    let time = ManualTime()

    let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "src", key: "C", timeSignature: [4, 4], tempo: 100, events: [
        ScoreEvent(start: 0, beats: 1, midi: [60], hand: .right, finger: 1),
        ScoreEvent(start: 1, beats: 1, midi: [64], hand: .right, finger: 3),
    ])

    @Test func isPlayingFollowsPlayAndStop() {
        let player = ScorePlayer(timeline: time.timeline)
        #expect(!player.isPlaying)
        player.play(score, bars: 1...1, hands: .right, sound: PianoSound(isEnabled: false))
        #expect(player.isPlaying)
        player.stop()
        #expect(!player.isPlaying)
    }

    @Test func shortPassageEndsByItselfAndCallsOnFinish() async {
        let player = ScorePlayer(timeline: time.timeline)
        var finished = 0
        player.play(score, bars: 1...1, hands: .right, sound: PianoSound(isEnabled: false)) { finished += 1 }
        #expect(player.isPlaying)
        // A bar of 4/4 at 100 beats a minute lasts 2.4 seconds, after a short lead: move the clock past its end.
        time.advance(by: 3)
        await player.playback?.value
        #expect(!player.isPlaying)
        #expect(finished == 1)
    }

    @Test func playsOnlyTheMomentsInsideTheBeats() {
        let player = ScorePlayer(timeline: time.timeline)
        player.play(score, bars: 1...1, hands: .right, beats: 1..<4, delay: 10, sound: PianoSound(isEnabled: false))
        #expect(player.moments.map(\.start) == [1])
        #expect(player.current == nil)
        player.stop()
    }

    @Test func stopDoesNotCallOnFinish() async {
        let player = ScorePlayer(timeline: time.timeline)
        var finished = 0
        player.play(score, bars: 1...1, hands: .right, sound: PianoSound(isEnabled: false)) { finished += 1 }
        let playback = player.playback
        player.stop()
        // The stopped playback ends without calling onFinish, even once its end has passed.
        time.advance(by: 3)
        await playback?.value
        #expect(finished == 0)
    }
}
