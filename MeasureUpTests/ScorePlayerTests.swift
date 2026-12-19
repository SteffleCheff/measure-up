import Foundation
import Testing
@testable import MeasureUp

// A playback that never ends fails here instead of hanging the run.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct ScorePlayerTests {
    let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "src", key: "C", timeSignature: [4, 4], tempo: 100, events: [
        ScoreEvent(start: 0, beats: 1, midi: [60], hand: .right, finger: 1),
        ScoreEvent(start: 1, beats: 1, midi: [64], hand: .right, finger: 3),
    ])

    @Test func isPlayingFollowsPlayAndStop() {
        let player = ScorePlayer()
        #expect(!player.isPlaying)
        player.play(score, bars: 1...1, hands: .right, sound: PianoSound(isEnabled: false))
        #expect(player.isPlaying)
        player.stop()
        #expect(!player.isPlaying)
    }

    @Test func shortPassageEndsByItselfAndCallsOnFinish() async {
        let player = ScorePlayer()
        var finished = 0
        // 60 times the score tempo: the whole bar takes about 40 ms.
        player.play(score, bars: 1...1, hands: .right, tempo: 60, sound: PianoSound(isEnabled: false)) { finished += 1 }
        #expect(player.isPlaying)
        // Waits for the end itself, however late a busy machine runs it.
        await player.playback?.value
        #expect(!player.isPlaying)
        #expect(finished == 1)
    }

    @Test func playsOnlyTheMomentsInsideTheBeats() {
        let player = ScorePlayer()
        player.play(score, bars: 1...1, hands: .right, beats: 1..<4, delay: 10, sound: PianoSound(isEnabled: false))
        #expect(player.moments.map(\.start) == [1])
        #expect(player.current == nil)
        player.stop()
    }

    @Test func stopDoesNotCallOnFinish() async {
        let player = ScorePlayer()
        var finished = 0
        player.play(score, bars: 1...1, hands: .right, tempo: 60, sound: PianoSound(isEnabled: false)) { finished += 1 }
        let playback = player.playback
        player.stop()
        // The stopped playback ends without calling onFinish.
        await playback?.value
        #expect(finished == 0)
    }
}
