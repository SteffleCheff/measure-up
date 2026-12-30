import Foundation
import Testing
@testable import MeasureUp

struct PlayedKeysTests {
    let time = Date(timeIntervalSince1970: 0)

    /// One 4/4 bar: the given chord on the first beat, then a quarter G.
    private func score(_ chord: [Int] = [60, 64, 67], key: String = "C", left: [Int] = [], beats: Double = 2) -> Score {
        var events = [ScoreEvent(start: 0, beats: beats, midi: chord, hand: .right, finger: nil),
                      ScoreEvent(start: beats, beats: 4 - beats, midi: [67], hand: .right, finger: nil)]
        if !left.isEmpty { events.append(ScoreEvent(start: 0, beats: 4, midi: left, hand: .left, finger: nil)) }
        return Score(id: "played-keys", title: "Played keys", composer: "Test", arranger: nil, source: "invented", key: key,
                     timeSignature: [4, 4], tempo: 90, events: events)
    }

    /// Plays like the practice screen: the follower scores, the picture watches. Times are in seconds.
    private func play(_ presses: [(Int, Double)], in score: Score, hands: Hands = .both, held: Bool = false) -> (PlayedKeys, ScoreFollower) {
        let follower = ScoreFollower(score: score, bars: 1...1, hands: hands)
        var keys: PlayedKeys?, down: Set<Int> = []
        for (id, (note, seconds)) in presses.enumerated() {
            down = held ? down.union([note]) : [note]
            let noteOn = NoteInput.NoteOn(id: id, note: note, velocity: 80, source: .midi, held: down, time: time + seconds)
            let due = follower.current!, index = follower.currentIndex
            follower.noteOn(note, held: down, at: noteOn.time)
            keys = PlayedKeys.after(noteOn, at: due, completed: follower.currentIndex != index, previous: keys)
        }
        return (keys!, follower)
    }

    private func placement(_ keys: PlayedKeys, in score: Score, width: CGFloat = 600) -> PlayedKeysMarks.Placement {
        let line = LineGeometry(spacing: 8, width: width, bars: 1...1, trebleBottom: 80, bassBottom: 148, edges: [60, width], layout: ScoreLayout(score: score))
        return PlayedKeysMarks(keys: keys, layout: line.layout, line: line, height: 180, showsChords: false).placement
    }

    @Test func aRightChordIsAllMatched() {
        let (keys, follower) = play([(64, 0), (60, 0.1), (67, 0.2)], in: score())
        #expect(keys.isComplete && follower.currentIndex == 1)
        #expect(keys.matched == [60, 64, 67] && keys.extras == [])
        #expect(keys.announcement(in: score()) == "Played C four, E four, G four. Correct.")
    }

    @Test func aPartlyRightChordKeepsTheMatches() {
        let (keys, follower) = play([(60, 0), (64, 0.1), (69, 0.2)], in: score())
        #expect(keys.matched == [60, 64] && keys.extras == [69] && follower.currentIndex == 0)
        #expect(keys.announcement(in: score()) == "C four and E four match. A four extra. Try the whole chord again.")
        #expect(placement(keys, in: score()).crosses.map(\.midi) == [69])
        #expect(placement(keys, in: score()).rings.map(\.midi) == [60, 64])
    }

    @Test func aWrongChordShowsThreeCrosses() {
        let (keys, _) = play([(62, 0), (65, 0.05), (69, 0.1)], in: score())
        #expect(keys.matched == [] && keys.extras == [62, 65, 69])
        #expect(keys.announcement(in: score()) == "D four, F four, and A four extra.")
        #expect(placement(keys, in: score()).crosses.count == 3)
    }

    /// Keys within the follower's lockout join the picture, later ones start it again.
    @Test func keysOneAfterTheOtherAfterASlip() {
        #expect(play([(62, 0), (60, 0.19)], in: score()).0.matched == [60])
        let later = play([(62, 0), (60, 0.2)], in: score()).0
        #expect(later.matched == [60] && later.extras == [])
    }

    @Test func aSlowChordBuildsUpWhileHeld() {
        #expect(play([(60, 0), (64, 0.9)], in: score()).0.matched == [60, 64])
        #expect(play([(60, 0), (64, 1.5)], in: score()).0.matched == [64])
        #expect(play([(60, 0), (64, 1.5)], in: score(), held: true).0.matched == [60, 64])
        #expect(play([(60, 0)], in: score()).0.announcement(in: score()) == "C four matches.")
    }

    @Test func theNextKeyStartsAgainAndCarriesNothingOver() {
        let (keys, _) = play([(60, 0), (64, 0.1), (67, 0.2), (69, 0.3)], in: score(), held: true)
        #expect(keys.matched == [] && keys.extras == [69] && keys.moment.start == 2)
    }

    @Test func anExtraKeyOnASingleNoteShowsBesideIt() {
        let melody = score([60])
        let (keys, _) = play([(64, 0)], in: melody)
        #expect(placement(keys, in: melody).crosses.map(\.step) == [0])
        #expect(keys.announcement(in: melody) == "E four extra.")
    }

    @Test func extrasGetSignsAndTheNamesTheKeyGivesThem() {
        let inG = score(key: "G")
        // F natural needs its sign in G major, F sharp is shown with one too.
        let (keys, _) = play([(65, 0), (66, 0.05)], in: inG)
        #expect(placement(keys, in: inG).crosses.map(\.sign) == [.natural, .sharp])
        #expect(keys.announcement(in: inG) == "F four and F sharp four extra.")
    }

    @Test func bothHandsKeepTheirStaff() {
        let twoHands = score(left: [48, 55])
        let (keys, _) = play([(48, 0), (50, 0.05), (72, 0.1)], in: twoHands)
        let placement = placement(keys, in: twoHands)
        #expect(placement.rings.map(\.hand) == [.left])
        #expect(Dictionary(uniqueKeysWithValues: placement.crosses.map { ($0.midi, $0.hand) }) == [50: .left, 72: .right])
    }

    @Test func theHandThatIsNotDueGetsNoMarks() {
        // The left hand has a C3 and shares middle C with the right one. Only the right hand plays.
        let twoHands = score(left: [48, 60])
        let (keys, _) = play([(60, 0), (55, 0.05)], in: twoHands, hands: .right)
        let placement = placement(keys, in: twoHands)
        #expect(placement.rings.map(\.hand) == [.right])
        // G3 is nearest to the grey C3, but belongs to the right hand.
        #expect(placement.crosses.map(\.hand) == [.right])
    }

    @Test func ledgerLinesStayOnTheLineOrBecomeNames() {
        let (near, _) = play([(57, 0)], in: score())
        #expect(placement(near, in: score()).crosses.map(\.step) == [-4])
        let (far, _) = play([(108, 0)], in: score())
        #expect(placement(far, in: score()).crosses == [] && placement(far, in: score()).names == ["C8"])
    }

    @Test func crossesWithNoRoomOnTheRightStandOnTheLeft() {
        let tight = score(beats: 0.25)
        let (keys, _) = play([(62, 0), (65, 0.05), (69, 0.1)], in: tight)
        let placement = placement(keys, in: tight, width: 190)
        // The column of the chord is at 76: two spaces after the bar.
        #expect(placement.names == [] && placement.crosses.count == 3 && placement.crosses.allSatisfy { $0.x < 76 })
    }

    @Test func crossesWithNoRoomBecomeNames() {
        let tight = score(key: "C", beats: 0.25)
        let (keys, _) = play([(61, 0), (63, 0.05), (66, 0.1)], in: tight)
        #expect(placement(keys, in: tight, width: 190).names == ["C♯4", "E♭4", "F♯4"])
    }

    @Test func aChordKeyStruckAgainKeepsTheRings() {
        let chord = [(60, 0.0), (64, 0.1), (67, 0.2)]
        let (again, follower) = play(chord + [(64, 0.49), (60, 0.7)], in: score())
        #expect(again.isComplete && again.matched == [60, 64, 67] && again.extras == [])
        // The picture only: the follower still counts it at the next note.
        #expect(follower.wrongNotesByMoment[1] == 2)
        #expect(play(chord + [(64, 0.51)], in: score()).0.extras == [64])
        // G is due next, so it is no repeat.
        #expect(play(chord + [(67, 0.3)], in: score()).0.moment.start == 2)
    }

    @Test(arguments: [0.0, 0.15])
    func aFlashStaysOnTheMomentThatScoredTheStrike(secondsAfterSingle: Double) throws {
        let single = ScoreMoment(start: 0, events: [ScoreEvent(start: 0, beats: 0.5, midi: [67], hand: .right, finger: nil)])
        let chord = ScoreMoment(start: 0.5, events: [ScoreEvent(start: 0.5, beats: 1, midi: [60, 64, 67], hand: .right, finger: nil)])
        let follower = BeatFollower(moments: [single, chord], secondsPerBeat: 0.5, barLengths: [4], firstBeat: 0)
        follower.start(at: time)
        let strike = NoteInput.NoteOn(id: 1, note: 62, velocity: 80, source: .screen, held: [62], time: time + (2 + secondsAfterSingle))
        let index = try #require(follower.noteOn(strike.note, at: strike.time))
        let scored = follower.moments[index]
        let previous = index > 0 ? follower.moments[index - 1] : nil
        let flash = try #require(PlayedKeys.Flash(strike: strike, at: scored, after: previous, inTime: true, heardSeveral: false))
        // The cursor still shows the single note 100 ms before the chord, but scoring is already nearest the chord.
        let scoredAgainstChord = secondsAfterSingle > 0
        #expect(follower.wrongNotesByMoment == (scoredAgainstChord ? [0, 1] : [1, 0]))
        #expect(flash.onSheet == !scoredAgainstChord)
        #expect(flash.note(at: single.start) == (scoredAgainstChord ? nil : 62))
        #expect(flash.note(at: chord.start) == (scoredAgainstChord ? 62 : nil))
        #expect(flash.note(at: nil) == nil)
    }

    @Test func aSecondMicrophonePitchWithdrawsTheFirstGuessEvenWhenCorrect() {
        var feedback = PlayedKeys.Feedback()
        let first = NoteInput.NoteOn(id: 1, note: 62, velocity: 80, source: .microphone, held: [62], time: time)
        let second = NoteInput.NoteOn(id: 2, note: 67, velocity: 80, source: .microphone, held: [67], time: time + 0.05)
        let single = ScoreMoment.moments(in: score([67]), bars: 1...1, hands: .both)[0]
        let follower = BeatFollower(moments: [single], secondsPerBeat: 0.5, barLengths: [4], firstBeat: 0)
        follower.start(at: time - 2)
        follower.noteOn(first.note, at: first.time)
        let firstAmbiguous = feedback.heardSeveral(first)
        #expect(!firstAmbiguous && follower.lastWrongNote == first.note)
        feedback.flash = PlayedKeys.Flash(strike: first, at: single, after: nil, inTime: true, heardSeveral: firstAmbiguous)
        #expect(feedback.flash != nil)
        follower.noteOn(second.note, at: second.time)
        let secondAmbiguous = feedback.heardSeveral(second)
        #expect(secondAmbiguous && follower.lastWrongNote == nil)
        #expect(follower.marks == [.onTime] && follower.wrongNotes == 1)
        #expect(feedback.flash == nil)
    }

    /// In time and with the microphone there is at most the one red note, and none on the sheet where a chord is due.
    @Test func theRedNoteOnKeyboardAndSheet() {
        let chord = ScoreMoment.moments(in: score(), bars: 1...1, hands: .both)[0]
        let single = ScoreMoment.moments(in: score(), bars: 1...1, hands: .both)[1]
        func red(_ note: Int = 62, inTime: Bool, microphone: Bool = false, several: Bool = false, due: ScoreMoment, before: ScoreMoment? = nil) -> [Bool] {
            let red = PlayedKeys.redNote(note, inTime: inTime, microphone: microphone, heardSeveral: several, due: due, before: before)
            return [red.keyboard, red.sheet]
        }
        // In time the keyboard key is red also where the sheet shows nothing.
        #expect(red(inTime: true, due: chord) == [true, false])
        #expect(red(inTime: true, due: single) == [true, true])
        #expect(red(inTime: true, due: single, before: chord) == [true, true])
        // A late key of the chord before.
        #expect(red(60, inTime: true, due: single, before: chord) == [true, false])
        #expect(red(inTime: true, microphone: true, several: true, due: single) == [false, false])
        #expect(red(inTime: true, microphone: true, due: chord) == [false, false])
        #expect(red(60, inTime: true, microphone: true, due: single, before: chord) == [false, false])
        #expect(red(inTime: true, microphone: true, due: single) == [true, true])
        // At my pace the marks of the try show MIDI and the screen keys.
        #expect(red(inTime: false, due: single) == [false, false])
        #expect(red(inTime: false, microphone: true, due: single) == [true, true])
        #expect(red(inTime: false, microphone: true, due: chord) == [false, false])
        #expect(red(inTime: false, microphone: true, several: true, due: single) == [false, false])
    }
}
