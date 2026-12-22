import Foundation
import Testing
@testable import MeasureUp

struct BeatFollowerTests {
    /// One bar of 4/4 at 120 bpm: C, E, G, then a C chord. After the count-in bar they are due at 2, 2.5, 3 and 3.5 s.
    let follower = BeatFollower(
        moments: [
            ScoreMoment(start: 0, events: [ScoreEvent(start: 0, beats: 1, midi: [60], hand: .right, finger: 1)]),
            ScoreMoment(start: 1, events: [ScoreEvent(start: 1, beats: 1, midi: [64], hand: .right, finger: 3)]),
            ScoreMoment(start: 2, events: [ScoreEvent(start: 2, beats: 1, midi: [67], hand: .right, finger: 5)]),
            ScoreMoment(start: 3, events: [ScoreEvent(start: 3, beats: 1, midi: [60, 64, 67], hand: .right, finger: nil)]),
        ],
        secondsPerBeat: 0.5, barLengths: [4], firstBeat: 0)
    let time = Date(timeIntervalSince1970: 0)

    init() { follower.start(at: time) }

    func playChord(at seconds: Double, spread: Double = 0) {
        for (i, note) in [60, 64, 67].enumerated() { follower.noteOn(note, at: time + seconds + Double(i) * spread) }
    }

    /// The microphone reports a key a little after it went down, so a moment is expected until then.
    @Test func expectsTheNotesDueAroundNow() {
        #expect(follower.expectedNotes(at: time + 1.5) == [])
        #expect(follower.expectedNotes(at: time + 1.8) == [60])
        #expect(follower.expectedNotes(at: time + 2.3) == [60, 64])
        #expect(follower.expectedNotes(at: time + 2.8) == [64, 67])
        #expect(follower.expectedNotes(at: time + 5) == [])
    }

    @Test func allOnTimePasses() {
        follower.noteOn(60, at: time + 2)
        follower.noteOn(64, at: time + 2.55)
        follower.noteOn(67, at: time + 2.95)
        playChord(at: 3.5)
        #expect(follower.marks == [.onTime, .onTime, .onTime, .onTime])
        #expect(follower.summary.passed)
    }

    @Test func earlyAndLateInsideTheBand() {
        follower.noteOn(60, at: time + 1.8)
        follower.noteOn(64, at: time + 2.7)
        #expect(follower.marks[0] == .early)
        #expect(follower.marks[1] == .late)
    }

    @Test func tooFarOffIsWrongAndMissed() {
        follower.noteOn(60, at: time + 2.3)
        #expect(follower.wrongNotes == 1)
        #expect(follower.lastWrongNote == 60)
        follower.update(at: time + 2.3)
        #expect(follower.marks[0] == .missed)
    }

    @Test func chordCountsWithinTheSpread() {
        playChord(at: 3.5, spread: 0.05)
        #expect(follower.marks[3] == .onTime)
    }

    @Test func chordSpreadTooWideIsMissed() {
        playChord(at: 3.4, spread: 0.1)
        #expect(follower.marks[3] == .missed)
    }

    @Test func updateMarksOnlyPassedMoments() {
        follower.update(at: time + 2.3)
        #expect(follower.marks == [.missed, nil, nil, nil])
    }

    @Test func countInBeatsAreNegative() {
        #expect(follower.beat(at: time) == -4)
        #expect(follower.beat(at: time + 1.5) == -1)
        #expect(follower.beat(at: time + 2) == 0)
        #expect(follower.dueDate(of: 3) == time + 3.5)
    }

    @Test func wrongNoteIsCountedAndCleared() {
        follower.noteOn(61, at: time + 2)
        #expect(follower.lastWrongNote == 61)
        follower.noteOn(60, at: time + 2)
        #expect(follower.lastWrongNote == nil)
        #expect(follower.wrongNotes == 1)
        #expect(follower.marks[0] == .onTime)
    }

    @Test func finishesAtTheEndOfTheLastBar() {
        follower.update(at: time + 3.9)
        #expect(!follower.isFinished)
        follower.update(at: time + 4)
        #expect(follower.isFinished)
        #expect(follower.marks == [.missed, .missed, .missed, .missed])
    }

    @Test func clicksCoverCountInAndPassage() {
        #expect(follower.clicks.count == 8)
        #expect(follower.clicks.map(\.isBarStart) == [true, false, false, false, true, false, false, false])
        #expect(follower.clicks[4].at == time + 2)
    }

    @Test func quickNotesGetANarrowerBand() {
        let note = { (start: Double, midi: Int) in
            ScoreMoment(start: start, events: [ScoreEvent(start: start, beats: 0.25, midi: [midi], hand: .right, finger: nil)])
        }
        // Sixteenths at 120 bpm are 0.125 s apart: 0.2 s off would be the place of another note.
        let follower = BeatFollower(moments: [note(0, 60), note(0.25, 62), note(0.5, 64)], secondsPerBeat: 0.5, barLengths: [4], firstBeat: 0)
        follower.start(at: time)
        follower.noteOn(60, at: time + 2.2)
        #expect(follower.wrongNotes == 1)
        follower.noteOn(62, at: time + 2.13)
        #expect(follower.marks[1] == .onTime)
    }

    @Test func sixEightClicksInDottedQuarters() {
        let score = SongAnalysisTests.score([SongAnalysisTests.note(0, 1.5, [60])])
        #expect(score.clickBeats(ofBar: 1) == 1)
        let sixEight = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [6, 8], tempo: 120,
                             events: [ScoreEvent(start: 0, beats: 1.5, midi: [60], hand: .right, finger: nil)])
        let follower = BeatFollower(moments: ScoreMoment.moments(in: sixEight, bars: 1...1, hands: .right), tempo: sixEight.tempoMap(),
                                    barLengths: [3], firstBeat: 0, clickBeats: sixEight.clickBeats(ofBar: 1))
        follower.start(at: time)
        #expect(follower.clicks.map(\.isBarStart) == [true, false, true, false], "two clicks in a bar, not three")
        #expect(follower.clicks[1].at == time + 0.75)
    }

    @Test func clicksFollowEachBarLength() {
        let note = { (start: Double) in ScoreMoment(start: start, events: [ScoreEvent(start: start, beats: 1, midi: [60], hand: .right, finger: nil)]) }
        // A 2/4 bar before a 4/4 bar: the count-in is as long as the first bar.
        let follower = BeatFollower(moments: [note(0), note(2)], secondsPerBeat: 0.5, barLengths: [2, 4], firstBeat: 0)
        follower.start(at: time)
        #expect(follower.clicks.map(\.isBarStart) == [true, false, true, false, true, false, false, false])
        #expect(follower.dueDate(of: 0) == time + 1)
    }

    @Test func wrongNoteCountsForTheNearestMoment() {
        follower.noteOn(61, at: time + 2.05)
        follower.noteOn(62, at: time + 3.6)
        #expect(follower.wrongNotesByMoment == [1, 0, 0, 1], "the nearest beat to 3.6 s is the chord at 3.5 s")
        #expect(follower.wrongNotes == 2)
    }

    /// Two bars of one note each, due at 2 s and 4 s.
    @Test func cleanBarsNeedNoWrongNoteAndNoMiss() {
        let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 120, events: [
            ScoreEvent(start: 0, beats: 4, midi: [60], hand: .right, finger: nil),
            ScoreEvent(start: 4, beats: 4, midi: [62], hand: .right, finger: nil),
            ScoreEvent(start: 8, beats: 4, midi: [64], hand: .right, finger: nil),
        ])
        let follower = BeatFollower(moments: ScoreMoment.moments(in: score, bars: 1...3, hands: .right),
                                    secondsPerBeat: 0.5, barLengths: [4, 4, 4], firstBeat: 0)
        follower.start(at: time)
        follower.noteOn(60, at: time + 2.05)
        follower.noteOn(62, at: time + 3.8)
        follower.noteOn(70, at: time + 4.1)
        follower.update(at: time + 8)
        #expect(follower.marks == [.onTime, .early, .missed])
        #expect(follower.cleanBars(in: score) == [1], "bar 2 has a wrong note, bar 3 was missed")
    }

    /// Two bars without notes: the count-in ends at 2 s and the first bar at 4 s.
    @Test func aPassageWithoutNotesEnds() {
        let follower = BeatFollower(moments: [], secondsPerBeat: 0.5, barLengths: [4, 4], firstBeat: 0)
        follower.start(at: time)
        follower.update(at: time + 1)
        #expect(!follower.isFinished, "still in the count-in")
        follower.update(at: time + 10)
        #expect(follower.isFinished)
    }

    @Test func summaryCountsAndPassThreshold() {
        follower.noteOn(60, at: time + 2)
        follower.noteOn(64, at: time + 2.7)
        for note in [50, 51, 52, 53] { follower.noteOn(note, at: time + 2.8) }
        follower.update(at: time + 4)
        let summary = follower.summary
        #expect(summary == BeatFollower.Summary(onTime: 1, early: 0, late: 1, missed: 2, wrongNotes: 4))
        #expect(summary.closeFraction == 0.5)
        #expect(!summary.passed)
    }
}

struct HeldNoteTests {
    /// One bar of 4/4 at 120 bpm: a half note due at 2 s that lasts to 3 s, then two quarters.
    let follower = BeatFollower(
        moments: [
            ScoreMoment(start: 0, events: [ScoreEvent(start: 0, beats: 2, midi: [71], hand: .right, finger: nil)]),
            ScoreMoment(start: 2, events: [ScoreEvent(start: 2, beats: 1, midi: [71], hand: .right, finger: nil)]),
            ScoreMoment(start: 3, events: [ScoreEvent(start: 3, beats: 1, midi: [71], hand: .right, finger: nil)]),
        ],
        secondsPerBeat: 0.5, barLengths: [4], firstBeat: 0)
    let time = Date(timeIntervalSince1970: 0)

    init() {
        follower.start(at: time)
        follower.noteOn(71, at: time + 2)
    }

    @Test func halfNoteLetGoAfterOneBeatIsMissed() {
        follower.noteOff(71, at: time + 2.5)
        #expect(follower.marks[0] == .missed)
    }

    @Test func halfNoteLetGoJustBeforeTheNextNoteStaysOnTime() {
        follower.noteOff(71, at: time + 2.8)
        #expect(follower.marks[0] == .onTime)
    }

    @Test func quarterNoteLetGoRightAwayStaysOnTime() {
        follower.noteOff(71, at: time + 2.8)
        follower.noteOn(71, at: time + 3)
        follower.noteOff(71, at: time + 3.05)
        #expect(follower.marks[1] == .onTime)
    }
}

struct SlowerTempoTests {
    @Test(arguments: [(0.6, 0.5), (0.5, 0.4), (0.4, 0.4), (0.45, 0.4), (1, 0.9)])
    func stepsDownToTheSlowest(tempo: Double, slower: Double) {
        #expect(SongPracticeView.slower(than: tempo) == slower)
    }
}
