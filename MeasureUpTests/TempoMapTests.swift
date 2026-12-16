import Foundation
import Testing
@testable import MeasureUp

struct TempoMapTests {
    /// Half a second per beat, then a quarter of a second from beat 4 on.
    let map = TempoMap(steps: [.init(beat: 0, secondsPerBeat: 0.5), .init(beat: 4, secondsPerBeat: 0.25)])

    @Test func addsTheTimeOfEachTempo() {
        #expect(map.seconds(from: 0, to: 4) == 2)
        #expect(map.seconds(from: 2, to: 6) == 1.5)
        #expect(map.seconds(from: 6, to: 2) == -1.5)
        // Before the first step, its tempo holds.
        #expect(map.seconds(from: -2, to: 0) == 1)
    }

    @Test func findsTheBeatAfterATime() {
        #expect(map.beat(after: 1.5, from: 2) == 6)
        #expect(map.beat(after: -1.5, from: 6) == 2)
        #expect(map.beat(after: -1, from: 0) == -2)
        #expect(map.beat(after: 0, from: 5) == 5)
    }

    @Test func followsTheTempoChangesOfAScore() {
        let score = Score(id: "t", title: "t", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: 60,
                          changes: [ScoreChange(start: 4, tempo: 120), ScoreChange(start: 8, timeSignature: [3, 4])],
                          events: [ScoreEvent(start: 0, beats: 4, midi: [60], hand: .right, finger: nil),
                                   ScoreEvent(start: 8, beats: 3, midi: [60], hand: .right, finger: nil)])
        #expect(score.tempo(atBeat: 3) == 60)
        #expect(score.tempo(atBeat: 4) == 120)
        #expect(score.tempoMap().seconds(from: 0, to: 8) == 6)
        // At half speed every beat takes twice as long.
        #expect(score.tempoMap(share: 0.5).seconds(from: 0, to: 8) == 12)
        // A new tempo alone starts no new line of music.
        #expect(score.changeBars == [3])
    }

    @Test func aRunInTimeFollowsTheTempo() {
        let moments = [0.0, 4, 6].map { ScoreMoment(start: $0, events: [ScoreEvent(start: $0, beats: 1, midi: [60], hand: .right, finger: nil)]) }
        let follower = BeatFollower(moments: moments, tempo: map, barLengths: [4, 4], firstBeat: 0)
        let time = Date(timeIntervalSince1970: 0)
        follower.start(at: time)
        // The count-in bar takes 2 seconds, bar 1 two more, then beats come every quarter of a second.
        #expect(follower.date(ofBeat: 0) == time + 2)
        #expect(follower.date(ofBeat: 6) == time + 4.5)
        #expect(follower.beat(at: time + 4.5) == 6)
        #expect(follower.beat(at: time + 1) == -2)
        // A passage from beat 4 counts in at the tempo there.
        let later = BeatFollower(moments: Array(moments.dropFirst()), tempo: map, barLengths: [4], firstBeat: 4)
        later.start(at: time)
        #expect(later.date(ofBeat: 0) == time + 1)
        #expect(later.dueDate(of: 1) == time + 1.5)
    }
}
