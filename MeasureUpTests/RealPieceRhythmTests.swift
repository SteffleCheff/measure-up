import Foundation
import Testing
@testable import MeasureUp

/// What real pieces have and the first songs did not: triplets, very short notes, several voices in one hand, more metres.
struct RealPieceRhythmTests {
    private func score(_ events: [ScoreEvent], key: String = "C", timeSignature: [Int] = [4, 4], clefs: [ScoreClef]? = nil) -> Score {
        Score(id: "s", title: "S", composer: "C", arranger: nil, source: "s", key: key, timeSignature: timeSignature, tempo: 60, events: events, clefs: clefs)
    }

    private func note(_ start: Double, _ beats: Double, _ midi: Int..., hand: ScoreEvent.Hand = .right, tie: Bool? = nil, voice: Int? = nil,
                      tuplet: [Int]? = nil, staff: ScoreEvent.Hand? = nil, names: [String]? = nil) -> ScoreEvent {
        ScoreEvent(start: start, beats: beats, midi: midi, hand: hand, finger: nil, tie: tie, voice: voice, tuplet: tuplet, staff: staff, names: names)
    }

    /// Triplet eighths from `start`, as many beats as asked for, with the rounded numbers a song file has.
    private func triplets(_ beats: Range<Int>, voice: Int? = nil) -> [ScoreEvent] {
        beats.flatMap { beat in [0, 0.33333, 0.66667].map { note(Double(beat) + $0, 0.33333, 60, voice: voice) } }
    }

    // MARK: Time

    @Test func tripletsEndExactlyOnTheBeat() {
        let events = triplets(0..<120)
        #expect(events[2].end == 1)
        #expect(events.last?.end == 120, "rounding never adds up")
        for (event, next) in zip(events, events.dropFirst()) { #expect(event.end == next.start) }
    }

    @Test func handsMeetWhereTripletsAndEighthsDo() {
        let score = score(triplets(0..<4) + (0..<8).map { note(Double($0) / 2, 0.5, 48, hand: .left) })
        let moments = ScoreMoment.moments(in: score, bars: 1...1, hands: .both)
        #expect(moments.count == 16, "six starts, two of them shared, in each beat: 0, 1/3, 1/2 and 2/3")
        #expect(moments.filter { $0.notes == [48, 60] }.map(\.start) == [0, 1, 2, 3])
    }

    @Test func aSavedSongReadsBackTheSame() throws {
        let score = score(triplets(0..<4) + [note(0, 4, 40, hand: .left, voice: 2, staff: .right, names: ["E"])], clefs: [ScoreClef(start: 2, hand: .left, clef: .treble)])
        #expect(try JSONDecoder().decode(Score.self, from: JSONEncoder().encode(score)) == score)
    }

    @Test func aTieCanHoldPartOfAChordAndGoOnInAnotherVoice() {
        let score = score([note(0, 4, 60, 64), note(4, 2, 64, tie: true, voice: 2), note(4, 1, 72)])
        #expect(score.soundingBeats(of: 60, in: score.events[0]) == 4)
        #expect(score.soundingBeats(of: 64, in: score.events[0]) == 6)
    }

    // MARK: Written lengths

    /// Beats, the written length, and the number of the group.
    nonisolated static let lengths: [(Double, Double, Int)] = [
        (0.333333, 0.5, 3), (0.666667, 1, 3), (0.166667, 0.25, 3), (0.2, 0.25, 5), (0.142857, 0.25, 7),
        (0.5, 0.5, 0), (1.75, 1.75, 0), (6, 6, 0), (0.0625, 0.0625, 0),
    ]

    @Test(arguments: lengths)
    func writtenLengthFromTheTime(beats: Double, written: Double, group: Int) {
        #expect(note(0, beats, 60).written.beats == written)
        #expect(note(0, beats, 60).written.tuplet?.first ?? 0 == group)
    }

    @Test func theTupletTellsADottedTripletFromAnEighth() {
        #expect(note(0, 0.5, 60, tuplet: [3, 2]).written == WrittenLength(beats: 0.5, tuplet: [3, 2]))
        #expect(note(0, 0.5, 60, tuplet: [3, 2]).written.beats == 0.75)
        #expect(note(0, 0.09091, 60, tuplet: [11, 8]).written.beats == 0.125)
    }

    @Test func shapesOfShortAndDottedNotes() {
        #expect(ScoreNotation.shape(forBeats: 0.125) == .init(flags: 3))
        #expect(ScoreNotation.shape(forBeats: 0.0625) == .init(flags: 4))
        #expect(ScoreNotation.shape(forBeats: 0.375) == .init(flags: 2, isDotted: true))
        #expect(ScoreNotation.shape(forBeats: 1.75) == .init(isDotted: true, isDoubleDotted: true))
        #expect(ScoreNotation.shape(forBeats: 6) == .init(isFilled: false, hasStem: false, isDotted: true))
    }

    // MARK: Layout

    @Test func eachTripletGetsItsNumber() {
        let voice = ScoreLayout(score: score(triplets(0..<4))).voice(bar: 1, hand: .right)
        #expect(voice.beams == [0..<3, 3..<6, 6..<9, 9..<12])
        #expect(voice.tuplets.map(\.number) == [3, 3, 3, 3])
        #expect(voice.tuplets.map(\.events) == voice.beams)
        #expect(voice.tuplets.map(\.isBeamed) == [true, true, true, true])
        #expect(voice.rests.isEmpty)
    }

    @Test func aRestInsideATripletBelongsToIt() {
        let voice = ScoreLayout(score: score([note(0, 0.33333, 60), note(0.66667, 0.33333, 62), note(1, 3, 64)])).voice(bar: 1, hand: .right)
        #expect(voice.rests.map(\.written) == [WrittenLength(beats: 1.0 / 3)])
        #expect(voice.tuplets.count == 1)
        #expect(voice.tuplets.first?.isBeamed == false, "a bracket holds the rest")
        #expect(voice.tuplets.first?.lastStart == note(0.66667, 1, 60).start)
    }

    @Test func aQuarterAndAnEighthMakeATriplet() {
        let voice = ScoreLayout(score: score([note(0, 0.66667, 60), note(0.66667, 0.33333, 62), note(1, 3, 64)])).voice(bar: 1, hand: .right)
        #expect(voice.tuplets.map(\.events) == [0..<2])
    }

    @Test func sixNotesUnderOneNumberStayOneGroup() {
        let sextuplet = (0..<6).map { note(Double($0) / 6, 1.0 / 6, 60 + $0, tuplet: [6, 4]) }
        #expect(ScoreLayout(score: score(sextuplet + [note(1, 3, 60)])).voice(bar: 1, hand: .right).tuplets.map(\.events) == [0..<6])
    }

    @Test func twoVoicesPointTheirStemsApart() {
        let voices = ScoreLayout(score: score([note(0, 1, 72), note(1, 3, 74), note(0, 4, 64, voice: 2)])).voices(bar: 1, staff: .right)
        #expect(voices.map(\.stemUp) == [true, false])
        #expect(voices.map { $0.events.count } == [2, 1])
        #expect(voices.flatMap(\.rests).isEmpty, "one of the voices always sounds")
    }

    @Test func aVoiceStepsAsideForASecondButSharesAUnison() {
        let shifts = { (lower: ScoreEvent) in ScoreLayout(score: self.score([self.note(0, 1, 72), lower])).voices(bar: 1, staff: .right)[1].shifts }
        #expect(shifts(note(0, 1, 60, voice: 2)) == [0])
        #expect(shifts(note(0, 1, 71, voice: 2)) == [1.25])
        #expect(shifts(note(0, 1, 72, voice: 2)) == [0], "one head for both")
        #expect(shifts(note(0, 2, 72, voice: 2)) == [1.25], "a half note cannot share the head of a quarter")
    }

    @Test func aHandOnTheOtherStaffDoesNotRestOnItsOwn() {
        let layout = ScoreLayout(score: score([note(0, 2, 55, staff: .left), note(2, 2, 72), note(0, 4, 40, hand: .left)]))
        #expect(layout.voices(bar: 1, staff: .right).flatMap(\.rests).isEmpty)
        #expect(layout.voices(bar: 1, staff: .left).map { $0.events.map(\.hand) } == [[.right], [.left]], "the right hand is the upper voice")
    }

    @Test func aClefMovesTheNotesAndTheirSteps() {
        let layout = ScoreLayout(score: score([note(0, 2, 64, hand: .left), note(2, 2, 64, hand: .left)], clefs: [ScoreClef(start: 2, hand: .left, clef: .treble)]))
        #expect(layout.voice(bar: 1, hand: .left).written.map { $0[0].step } == [12, 0])
    }

    @Test func threeAgainstFourNeedsLessRoomThanItsSmallestGap() {
        let three = (0..<3).map { Double($0) / 3 }, four = (0..<4).map { Double($0) / 4 }
        let apart = ScoreNotation.barWeight(staves: [three, four], barStart: 0, beatsPerBar: 1)
        #expect(apart < ScoreNotation.barWeight(starts: three + four, barStart: 0, beatsPerBar: 1))
    }

    @Test func onlyMusicTooWideForTheScreenShrinks() {
        #expect(ScoreNotation.shrink(weights: [18, 40], room: 40) == 1)
        #expect(ScoreNotation.shrink(weights: [18, 64], room: 40) < 0.9)
        #expect(ScoreNotation.shrink(weights: [200], room: 40) == 0.7)
    }

    // MARK: Spelling

    @Test func aGivenNameWins() {
        let c = Key(tonic: 0, mode: .major)
        #expect(ScoreNotation.written([note(0, 1, 63, names: ["D#"])], in: c)[0] == [.init(step: -1, accidental: .sharp)])
        #expect(ScoreNotation.written([note(0, 1, 62, names: ["C##"])], in: c)[0] == [.init(step: -2, accidental: .doubleSharp)])
        #expect(ScoreNotation.written([note(0, 1, 71, names: ["Cb"])], in: c)[0] == [.init(step: 5, accidental: .flat)], "C flat sits on the C above")
        #expect(ScoreNotation.written([note(0, 1, 62, names: ["E"])], in: c)[0] == [.init(step: -1)], "a wrong name is ignored")
    }

    @Test func fSharpMajorHasSharps() throws {
        #expect(ScoreNotation.signatureCount(of: try #require(Key(name: "F#"))) == 6)
        #expect(ScoreNotation.signatureCount(of: try #require(Key(name: "Gb"))) == -6)
        #expect(ScoreNotation.signatureCount(of: try #require(Key(name: "C#"))) == 7)
        #expect(Key(name: "F#") == Key(name: "Gb"), "the same keys on the piano")
    }

    // MARK: Practice

    @Test(arguments: [([6, 8], 90, 1.5), ([6, 8], 40, 0.5), ([9, 8], 90, 1.5), ([4, 4], 40, 1), ([3, 8], 90, 0.5), ([6, 4], 90, 1), ([9, 16], 90, 0.75), ([2, 2], 90, 1)])
    func theMetronomeClicksTheBeat(timeSignature: [Int], tempo: Int, length: Double) {
        #expect(score([], timeSignature: timeSignature).clickLength(ofBar: 1, tempo: TempoMap(secondsPerBeat: 60 / Double(tempo))) == length)
    }

    @Test func clicksOfSixEight() {
        let moments = [ScoreMoment(start: 0, events: [note(0, 3, 60)])]
        let follower = BeatFollower(moments: moments, tempo: TempoMap(secondsPerBeat: 0.5), barLengths: [3], clickLengths: [1.5], firstBeat: 0)
        follower.start(at: Date(timeIntervalSince1970: 0))
        #expect(follower.clicks.map(\.isBarStart) == [true, false, true, false])
    }

    @Test func lettingGoOfAShortNoteIsNoMistakeUnderALongOne() {
        let start = Date(timeIntervalSince1970: 0)
        let moments = ScoreMoment.moments(in: score([note(0, 0.5, 72), note(0, 4, 48, voice: 2)]), bars: 1...1, hands: .both)
        let follower = BeatFollower(moments: moments, secondsPerBeat: 1, barLengths: [4], firstBeat: 0)
        follower.start(at: start)
        follower.noteOn(72, at: start + 4)
        follower.noteOn(48, at: start + 4)
        follower.noteOff(72, at: start + 4.4)
        #expect(follower.marks == [.onTime])
        follower.noteOff(48, at: start + 5)
        #expect(follower.marks == [.missed], "the long note was let go too early")
    }

    // MARK: Dense music

    /// Four 32nds that are held one by one into a chord, written like a song file does: the held keys in a second voice.
    private var roll: [ScoreEvent] {
        [note(0, 0.5, 48), note(0.5, 0.125, 49), note(0.625, 0.125, 52), note(0.625, 0.125, 49, tie: true, voice: 2),
         note(0.75, 0.125, 55), note(0.75, 0.125, 49, 52, tie: true, voice: 2), note(0.875, 0.125, 58), note(0.875, 0.125, 49, 52, 55, tie: true, voice: 2),
         note(1, 3, 61), note(1, 3, 49, 52, 55, 58, tie: true, voice: 2)]
    }

    @Test func aRolledChordIsWrittenOnceWithTiesIntoTheChord() throws {
        let voices = ScoreLayout(score: score(roll)).voices(bar: 1, staff: .right)
        let voice = try #require(voices.first)
        #expect(voices.count == 1)
        #expect(voice.events.map(\.midi) == [[48], [49], [52], [55], [58], [49, 52, 55, 58, 61]])
        #expect(voice.beams == [0..<5], "one beam over the roll")
        #expect(voice.held.last == [true, true, true, true, false])
        let ties = try #require(voice.ties.last)
        #expect((0..<4).map { ties[$0]?.start } == [0.5, 0.625, 0.75, 0.875], "each tie starts at the note that was played")
        #expect(ties.values.allSatisfy { !$0.above }, "under a roll that goes up")
    }

    @Test func aRollStaysInItsVoicesNextToAnotherVoice() {
        let voices = ScoreLayout(score: score(roll + [note(0, 4, 36, voice: 3)])).voices(bar: 1, staff: .right)
        #expect(voices.count == 3)
        #expect(voices.flatMap(\.events).count == 8, "only the three held chords inside the roll are left out")
    }

    @Test func notesThatEndTogetherShareABeam() {
        let stairs = [note(0, 1, 40), note(1, 0.5, 45, voice: 2), note(1.125, 0.375, 48, voice: 3), note(1.25, 0.25, 51), note(1.5, 2.5, 57)]
        let voices = ScoreLayout(score: score(stairs)).voices(bar: 1, staff: .right)
        #expect(voices.count == 1)
        #expect(voices[0].events.map(\.beats) == [1, 0.125, 0.125, 0.25, 2.5])
        #expect(voices[0].beams == [1..<4])
        #expect(voices[0].ringing == [1, 2], "the first two stay down")
    }

    @Test func twoVoicesThatOnlyShareATieStayApart() {
        let layout = ScoreLayout(score: score([note(0, 4, 60, 64), note(4, 1, 60, 64, tie: true, voice: 2), note(4, 1, 72, 76), note(5, 3, 74)]))
        #expect(layout.voices(bar: 2, staff: .right).count == 2)
        #expect(layout.voices(bar: 2, staff: .right)[1].ties[0].count == 2)
        #expect(layout.voice(bar: 1, hand: .right).tiedOnward[0].count == 2, "the first half is drawn when the line ends in between")
    }

    @Test func dotsStandInSpacesOfTheirOwn() {
        #expect(ScoreNotation.dotSteps(of: [2, 4], isLowerVoice: false) == [3, 5])
        #expect(ScoreNotation.dotSteps(of: [2, 3], isLowerVoice: false) == [1, 3], "the space above is taken")
        #expect(ScoreNotation.dotSteps(of: [2], isLowerVoice: true) == [1])
    }

    @Test func signsCloseToEachOtherGetColumns() {
        let columns = { (steps: [Int]) in ScoreNotation.signColumns(of: steps.map { ScoreNotation.WrittenNote(step: $0, accidental: .sharp) }) }
        #expect(columns([0, 2, 4]) == [0, 1, 2])
        #expect(columns([0, 7]) == [0, 0])
        #expect(ScoreNotation.headOffsets(steps: [0, 1, 2, 4], stemUp: true) == [0, 1.2, 0, 0])
        #expect(ScoreNotation.headOffsets(steps: [0, 1], stemUp: false) == [0, -1.2])
    }

    @Test func signsPushTheNotesBeforeThemAway() throws {
        let plain = ScoreLayout(score: score((0..<16).map { note(Double($0) / 4, 0.25, 60) }))
        let signed = ScoreLayout(score: score((0..<16).map { $0 == 1 ? note(0.25, 0.25, 61, 63, 66, names: ["C#", "D#", "F#"]) : note(Double($0) / 4, 0.25, 60) }))
        let gap = { (layout: ScoreLayout) in try #require(layout.columns[0][0.25]) * (layout.weights[0] - 2.5) }
        #expect(try gap(signed) > gap(plain) + 1.5)
        #expect(signed.weights[0] > plain.weights[0], "the bar grows with it")
    }

    @Test func barNumbersStandOverHighNotes() {
        let layout = ScoreLayout(score: score([note(0, 4, 72), note(4, 4, 96), note(8, 4, 98, names: ["D"]), note(12, 4, 60)]))
        #expect(layout.numberStep(ofBar: 1) == 12.2)
        #expect(layout.numberStep(ofBar: 2) == 20.5, "C7 is step 19")
        #expect(layout.numberStep(ofBar: 4) == 12.2)
    }
}
