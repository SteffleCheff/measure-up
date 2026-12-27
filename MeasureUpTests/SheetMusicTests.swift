import Foundation
import Testing
@testable import MeasureUp

struct SheetMusicTests {
    /// Bar 1: C E G melody with a held C chord. Bar 2: a G chord in the right hand, then a rest.
    let score = Score(id: "s", title: "S", composer: "C", arranger: nil, source: "src", key: "C", timeSignature: [4, 4], tempo: 100, events: [
        ScoreEvent(start: 0, beats: 4, midi: [48, 52, 55], hand: .left, finger: 5),
        ScoreEvent(start: 0, beats: 1, midi: [60], hand: .right, finger: 1),
        ScoreEvent(start: 1, beats: 1, midi: [64], hand: .right, finger: 3),
        ScoreEvent(start: 2, beats: 2, midi: [67], hand: .right, finger: 5),
        ScoreEvent(start: 4, beats: 2, midi: [67, 71, 74], hand: .right, finger: nil),
    ])
    let time = Date(timeIntervalSince1970: 0)

    // MARK: Follower

    @Test func melodyAdvancesNoteByNote() {
        let follower = ScoreFollower(score: score, bars: 1...1, hands: .right)
        #expect(follower.moments.map(\.notes) == [[60], [64], [67]])
        follower.noteOn(60, at: time)
        follower.noteOn(64, at: time)
        #expect(follower.current?.notes == [67])
        follower.noteOn(67, at: time)
        #expect(follower.isFinished)
    }

    @Test func chordNeedsAllNotesWithinTheWindow() {
        let follower = ScoreFollower(score: score, bars: 2...2, hands: .right)
        follower.noteOn(67, at: time)
        follower.noteOn(71, at: time)
        #expect(!follower.isFinished)
        follower.noteOn(74, at: time + 5)
        #expect(!follower.isFinished, "67 and 71 were released and are too old")
        follower.noteOn(67, at: time + 5.2)
        follower.noteOn(71, at: time + 5.4)
        #expect(follower.isFinished)
    }

    /// At 60 bpm the next note comes a second later, at 240 bpm so soon that the microphone may report it first.
    @Test func expectsTheNextMomentOnlyWhenItComesQuickly() {
        let follower = ScoreFollower(score: score, bars: 1...1, hands: .right)
        #expect(follower.expectedNotes(tempo: TempoMap(secondsPerBeat: 1)) == [60])
        #expect(follower.expectedNotes(tempo: TempoMap(secondsPerBeat: 0.25)) == [60, 64])
        for note in [60, 64, 67] { follower.noteOn(note, at: time) }
        #expect(follower.expectedNotes(tempo: TempoMap(secondsPerBeat: 1)) == [])
    }

    @Test func heldNotesCountForAChordBuiltUpSlowly() {
        let follower = ScoreFollower(score: score, bars: 2...2, hands: .right)
        follower.noteOn(67, held: [67], at: time)
        follower.noteOn(71, held: [67, 71], at: time + 3)
        follower.noteOn(74, held: [67, 71, 74], at: time + 6)
        #expect(follower.isFinished)
    }

    @Test func wrongNoteDoesNotAdvance() {
        let follower = ScoreFollower(score: score, bars: 1...1, hands: .right)
        follower.noteOn(62, at: time)
        #expect(follower.lastWrongNote == 62)
        #expect(follower.currentIndex == 0)
        follower.noteOn(60, at: time + 1)
        #expect(follower.lastWrongNote == nil)
        #expect(follower.currentIndex == 1)
    }

    @Test func rightNoteRightAfterAWrongNoteDoesNotCount() {
        let follower = ScoreFollower(score: score, bars: 1...1, hands: .right)
        follower.noteOn(61, at: time)
        follower.noteOn(60, at: time + 0.05)
        #expect(follower.currentIndex == 0)
        #expect(follower.lastWrongNote == 61)
        follower.noteOn(60, at: time + 0.5)
        #expect(follower.currentIndex == 1)
    }

    @Test func smudgeAfterARightNoteDoesNotAcceptTheNextNote() {
        let follower = ScoreFollower(score: score, bars: 1...1, hands: .right)
        follower.noteOn(60, at: time)
        follower.noteOn(62, at: time + 0.02)
        follower.noteOn(64, at: time + 0.1)
        #expect(follower.currentIndex == 1)
        follower.noteOn(64, at: time + 0.6)
        #expect(follower.currentIndex == 2)
    }

    @Test func wrongNoteInAChordStartsTheChordAgain() {
        let follower = ScoreFollower(score: score, bars: 2...2, hands: .right)
        follower.noteOn(67, at: time)
        follower.noteOn(71, at: time)
        follower.noteOn(72, at: time)
        follower.noteOn(74, at: time)
        #expect(!follower.isFinished)
    }

    @Test func cleanBarsLeaveOutBarsWithAWrongNote() {
        let follower = ScoreFollower(score: score, bars: 1...2, hands: .right)
        for note in [60, 64, 67] { follower.noteOn(note, at: time) }
        #expect(follower.cleanBars(in: score) == [1], "bar 2 is not played yet")
        follower.noteOn(72, at: time)
        for note in [67, 71, 74] { follower.noteOn(note, at: time) }
        #expect(follower.wrongNotesByMoment == [0, 0, 0, 1])
        #expect(follower.cleanBars(in: score) == [1])
        follower.restart()
        #expect(follower.wrongNotesByMoment == [0, 0, 0, 0])
    }

    @Test func handFilterKeepsOnlyThatHand() {
        #expect(ScoreFollower(score: score, bars: 1...2, hands: .left).moments.map(\.notes) == [[48, 52, 55]])
        let both = ScoreFollower(score: score, bars: 1...1, hands: .both)
        #expect(both.moments.first?.notes == [48, 52, 55, 60])
    }

    @Test func aPassageWithoutNotesIsNotFinished() {
        let follower = ScoreFollower(score: score, bars: 2...2, hands: .left)
        #expect(follower.moments.isEmpty)
        #expect(!follower.isFinished, "nothing was played")
        follower.noteOn(60, at: time)
        #expect(!follower.isFinished)
        #expect(follower.cleanBars(in: score).isEmpty)
    }

    @Test func barRangeLimitsTheMoments() {
        let follower = ScoreFollower(score: score, bars: 2...2, hands: .both)
        #expect(follower.moments.map(\.start) == [4])
        follower.restart()
        #expect(follower.current?.start == 4)
    }

    @Test func barNumbers() {
        #expect(score.barCount == 2)
        #expect(score.bar(atBeat: 3.5) == 1)
        #expect(score.bar(atBeat: 4) == 2)
        let waltz = Score(id: "w", title: "W", composer: "C", arranger: nil, source: "s", key: "G", timeSignature: [3, 4], tempo: 90, events: [])
        #expect(waltz.bar(atBeat: 3) == 2)
    }

    // MARK: Notation

    @Test func staffPositions() throws {
        let c = try #require(Key(name: "C")), bFlat = try #require(Key(name: "Bb"))
        #expect(ScoreNotation.step(of: 64, hand: .right, in: c) == 0, "E4 sits on the bottom treble line")
        #expect(ScoreNotation.step(of: 60, hand: .right, in: c) == -2, "middle C needs one ledger line below")
        #expect(ScoreNotation.step(of: 77, hand: .right, in: c) == 8, "F5 is the top treble line")
        #expect(ScoreNotation.step(of: 43, hand: .left, in: c) == 0, "G2 sits on the bottom bass line")
        #expect(ScoreNotation.step(of: 60, hand: .left, in: c) == 10, "middle C needs one ledger line above")
        #expect(ScoreNotation.step(of: 61, hand: .right, in: c) == -2, "C# shares the C position")
        #expect(ScoreNotation.step(of: 61, hand: .right, in: bFlat) == -1, "Db shares the D position")
        #expect(ScoreNotation.ledgerSteps(for: -2) == [-2])
        #expect(ScoreNotation.ledgerSteps(for: -3) == [-2])
        #expect(ScoreNotation.ledgerSteps(for: 12) == [10, 12])
        #expect(ScoreNotation.ledgerSteps(for: 4).isEmpty)
    }

    @Test(arguments: [("C", 0), ("G", 1), ("D", 2), ("E", 4), ("Gb", -6), ("F", -1), ("Bb", -2), ("Eb", -3), ("Db", -5),
                      ("Am", 0), ("Em", 1), ("F#m", 3), ("Dm", -1), ("Cm", -3)])
    func keySignatureCount(name: String, count: Int) throws {
        #expect(ScoreNotation.signatureCount(of: try #require(Key(name: name))) == count)
    }

    @Test func keySignatureSteps() throws {
        #expect(ScoreNotation.signatureSteps(of: try #require(Key(name: "D")), hand: .right) == [8, 5], "F# on the top line, C# in the third space")
        #expect(ScoreNotation.signatureSteps(of: try #require(Key(name: "D")), hand: .left) == [6, 3], "bass F# on the fourth line, C# in the second space")
        #expect(ScoreNotation.signatureSteps(of: try #require(Key(name: "Eb")), hand: .right) == [4, 7, 3], "Bb on the middle line, Eb, Ab")
        #expect(ScoreNotation.signatureSteps(of: try #require(Key(name: "Bb")), hand: .left) == [2, 5])
        #expect(ScoreNotation.signature(of: try #require(Key(name: "G"))) == [0, 0, 0, 1, 0, 0, 0], "only F is sharp")
    }

    @Test func accidentalsOnlyWhereTheKeyDiffers() throws {
        let note = { (midi: Int, start: Double) in ScoreEvent(start: start, beats: 1, midi: [midi], hand: .right, finger: nil) }
        let signs = { (key: String, events: [ScoreEvent]) in
            ScoreNotation.written(events, in: Key(name: key)!).map { $0[0].accidental }
        }
        #expect(signs("G", [note(66, 0), note(65, 1), note(66, 2)]) == [nil, .natural, .sharp], "F# is in G, F needs a natural, then F# again")
        #expect(signs("C", [note(66, 0), note(66, 1), note(70, 2)]) == [.sharp, nil, .flat], "a sign carries to the end of the bar, and the 7th of C is Bb")
        #expect(signs("F", [note(70, 0), note(71, 1)]) == [nil, .natural], "Bb is in F, B needs a natural")
        #expect(signs("Am", [note(68, 0)]) == [.sharp], "the leading tone of A minor is G#")
        #expect(signs("Dm", [note(61, 0), note(70, 1)]) == [.sharp, nil], "C# in D minor, Bb from the key")
        #expect(signs("Eb", [note(63, 0), note(68, 1)]) == [nil, nil])
        let tied = [note(66, 0), ScoreEvent(start: 1, beats: 1, midi: [66], hand: .right, finger: nil, tie: true)]
        #expect(signs("C", tied) == [.sharp, nil])
    }

    /// The spelling of one black key as a letter and a sign, like "Bb" or "C#".
    private func spelled(_ midi: Int, key: String, chord: String? = nil, next: [Int] = []) -> String {
        let (diatonic, alteration) = ScoreNotation.spelling(of: midi, in: Key(name: key)!, chord: chord, next: next)
        let letters = Array("CDEFGAB")
        return String(letters[diatonic % 7]) + (alteration > 0 ? "#" : alteration < 0 ? "b" : "")
    }

    @Test func chordSymbolSpellsItsTones() {
        #expect(spelled(70, key: "C", chord: "C7") == "Bb")
        #expect(spelled(63, key: "C", chord: "F7") == "Eb", "F7 has Eb as its seventh")
        #expect(spelled(63, key: "C", chord: "Cm7") == "Eb")
        #expect(spelled(70, key: "C", chord: "Cm7") == "Bb")
        #expect(spelled(61, key: "F", chord: "A7") == "C#", "the third of A7")
        #expect(spelled(68, key: "C", chord: "Fm/Ab") == "Ab", "the bass of a slash chord")
        #expect(spelled(68, key: "Em", chord: "G#dim/F") == "G#", "the root of G#dim")
    }

    @Test func melodyDecidesWithoutAChord() {
        #expect(spelled(68, key: "C", next: [67]) == "Ab", "falls to G")
        #expect(spelled(63, key: "C", next: [64]) == "D#", "rises to E")
        #expect(spelled(66, key: "C", next: [67]) == "F#", "rises to G")
        #expect(spelled(66, key: "C", next: [65, 67]) == "F#", "up and down: the scale degree decides")
    }

    @Test func scaleDegreeIsTheLastRule() {
        #expect(spelled(63, key: "C") == "Eb", "blues notes in C")
        #expect(spelled(70, key: "C") == "Bb")
        #expect(spelled(66, key: "C") == "F#")
        #expect(spelled(68, key: "C") == "G#")
        #expect(spelled(61, key: "C") == "C#")
        #expect(spelled(68, key: "Am") == "G#", "the leading tone stays a sharp")
        #expect(spelled(63, key: "Em", chord: "F7") == "D#", "the leading tone wins over a chord")
        #expect(spelled(70, key: "F", chord: "C7") == "Bb", "the key signature wins")
    }

    @Test func writtenUsesChordsAndTheNextBar() {
        let note = { (midi: Int, start: Double) in ScoreEvent(start: start, beats: 1, midi: [midi], hand: .right, finger: nil) }
        let c = Key(name: "C")!
        let chordWith = ScoreNotation.written([note(70, 0)], in: c, chords: [ScoreChord(start: 0, name: "C7")])
        #expect(chordWith[0][0].step == ScoreNotation.step(of: 71, hand: .right, in: c), "Bb sits on the B line")
        let across = ScoreNotation.written([note(68, 0)], in: c, following: [note(67, 4)])
        #expect(across[0][0].accidental == .flat, "G# that falls to G in the next bar is Ab")
        let tiedAway = ScoreNotation.written([note(68, 0)], in: c, following: [ScoreEvent(start: 4, beats: 1, midi: [69], hand: .right, finger: nil, tie: true), note(67, 5)])
        #expect(tiedAway[0][0].accidental == .flat, "a tied event is skipped")
    }

    // MARK: Layout

    @Test func aFullBarOfSixteenthsIsWiderThanASimpleBar() {
        let quarters = ScoreNotation.barWeight(starts: [0, 1, 2, 3], barStart: 0, beatsPerBar: 4)
        let sixteenths = ScoreNotation.barWeight(starts: stride(from: 0.0, to: 4, by: 0.25).map { $0 }, barStart: 0, beatsPerBar: 4)
        #expect(quarters == ScoreNotation.minBarWeight, "simple bars keep the old width")
        #expect(ScoreNotation.barWeight(starts: [], barStart: 0, beatsPerBar: 4) == ScoreNotation.minBarWeight)
        #expect(sixteenths > 38, "16 notes need room for 16 heads")
        #expect(ScoreNotation.barWeight(starts: [0, 1, 2, 3], barStart: 0, beatsPerBar: 4, accidentalColumns: 2) == ScoreNotation.minBarWeight)
        #expect(ScoreNotation.barWeight(starts: [4, 4.5, 5, 5.5, 6, 6.5, 7, 7.5], barStart: 4, beatsPerBar: 4, accidentalColumns: 2) > 23)
    }

    @Test func linesFitTheWidthAndKeepFourBarPhrases() {
        let simple = Array(repeating: ScoreNotation.minBarWeight, count: 16)
        #expect(ScoreNotation.lines(weights: simple, room: 40) == [1...2, 3...4, 5...6, 7...8, 9...10, 11...12, 13...14, 15...16], "two bars on an iPhone, as before")
        #expect(ScoreNotation.lines(weights: simple, room: 95) == [1...4, 5...8, 9...12, 13...16], "five fit, four stay together")
        #expect(ScoreNotation.lines(weights: Array(repeating: 41, count: 3), room: 40) == [1...1, 2...2, 3...3], "a bar that is too wide still gets a line")
        let mixed: [Double] = [18, 41, 18, 18, 30, 18]
        let lines = ScoreNotation.lines(weights: mixed, room: 60)
        #expect(lines == [1...2, 3...4, 5...6])
        #expect(lines.flatMap { Array($0) } == Array(1...6), "every bar once, in order")
        #expect(ScoreNotation.lines(weights: Array(repeating: 18, count: 6), room: 95) == [1...4, 5...6])
        #expect(ScoreNotation.lines(weights: [], room: 40) == [1...1])
    }

    @Test func aNewKeyOrTimeSignatureStartsALine() {
        let simple = Array(repeating: ScoreNotation.minBarWeight, count: 8)
        #expect(ScoreNotation.lines(weights: simple, room: 95, breaks: [3]) == [1...2, 3...4, 5...8])
    }

    @Test func aShortLastLineCanShareBarsWithThePreviousLine() {
        let simple = Array(repeating: ScoreNotation.minBarWeight, count: 5)
        #expect(ScoreNotation.lines(weights: simple, room: 72) == [1...3, 4...5])
        #expect(ScoreNotation.lines(weights: simple, room: 72, breaks: [5]) == [1...4, 5...5])
    }

    @Test func systemsReserveSpaceForTheHeaderAtEachLineBreak() {
        var changed = score
        changed.changes = [ScoreChange(start: 4, key: "F#", timeSignature: [3, 4])]
        let layout = ScoreLayout(score: changed)
        #expect(layout.headerSpaces(before: 1) == 10)
        #expect(layout.headerSpaces(before: 2) == 16)
        #expect(layout.headerSpaces(before: 3) == 13)
        let lines = layout.systems(width: 350, spacing: 7.5)
        #expect(lines.map(\.bars) == [1...1, 2...2])
    }

    @Test func practiceSystemsFitThePageAndTheMusic() throws {
        let songs = SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self)).songs
        let simple = ScoreLayout(score: try #require(songs.first { $0.id == "ode-to-joy" }))
        let dense = ScoreLayout(score: try #require(songs.first { $0.id == "bach-prelude-c" }))
        let pages: [(width: CGFloat, spacing: CGFloat, limit: Int)] = [(338, 7.5, 3), (660, 6.5, 4), (716, 10.5, 4), (992, 8, 6)]
        for page in pages {
            let lines = simple.systems(width: page.width, spacing: page.spacing, barsPerLine: page.limit)
            let fast = dense.systems(width: page.width, spacing: page.spacing, barsPerLine: page.limit)
            #expect(lines.flatMap { Array($0.bars) } == Array(1...simple.score.barCount))
            #expect(lines.allSatisfy { (page.limit - 2...page.limit).contains($0.bars.count) && $0.bars.count >= 2 })
            #expect(fast.count > lines.count)
            for line in fast {
                let weight = line.bars.reduce(0.0) { $0 + dense.weights[$1 - 1] }
                let header = dense.headerSpaces(before: line.bars.lowerBound)
                #expect(line.spacing * (header + weight) <= page.width)
            }
        }
    }

    @Test func beamsJoinShortNotesInsideABeat() {
        let note = { (start: Double, beats: Double) in ScoreEvent(start: start, beats: beats, midi: [60], hand: .right, finger: nil) }
        let groups = { (events: [ScoreEvent], beat: Double) in ScoreNotation.beamGroups(events, barStart: 0, beatLength: beat) }
        #expect(groups([note(0, 0.25), note(0.25, 0.25), note(0.5, 0.25), note(0.75, 0.25)], 1) == [0..<4], "four sixteenths in a beat")
        #expect(groups([note(0, 0.5), note(1, 0.5)], 1).isEmpty, "an eighth, a rest, an eighth")
        #expect(groups([note(0, 0.5), note(0.5, 0.5), note(1, 0.5), note(1.5, 0.5)], 1) == [0..<2, 2..<4], "groups never cross a beat")
        #expect(groups([note(0, 0.5), note(0.5, 0.5), note(1, 0.5), note(1.5, 0.5), note(2, 0.5), note(2.5, 0.5)], 1.5) == [0..<3, 3..<6], "6/8 groups three eighths")
        #expect(groups([note(0, 0.75), note(0.75, 0.25), note(1, 1)], 1) == [0..<2], "swing: dotted eighth and sixteenth, the quarter stays alone")
        #expect(groups([note(0, 1), note(1, 0.5), note(1.5, 1)], 1).isEmpty, "an eighth next to quarters keeps its flag")
        let chord = ScoreEvent(start: 0, beats: 0.5, midi: [60, 64, 67], hand: .right, finger: nil)
        #expect(groups([chord, note(0.5, 0.5)], 1) == [0..<2], "chords count like notes")
        #expect(ScoreNotation.beamGroups([note(4, 0.5), note(4.5, 0.5)], barStart: 4, beatLength: 1) == [0..<2], "beats count from the bar start")
    }

    @Test func beamsSlantLessOverNarrowGroupsAndStayFlatOverUpsAndDowns() {
        #expect(ScoreNotation.beamRise(steps: [0, 2, 4, 6], width: 12) == 1, "a wide rising group slants at most one space")
        #expect(ScoreNotation.beamRise(steps: [6, 0], width: 4) == -0.5, "a narrow group slants less")
        #expect(ScoreNotation.beamRise(steps: [2, 3], width: 12) == 0.25, "a second slants a quarter space")
        #expect(ScoreNotation.beamRise(steps: [4, 0, 4, 8], width: 12) == 0, "up and down stays flat")
        #expect(ScoreNotation.beamRise(steps: [3, 3, 3], width: 12) == 0)
    }

    @Test func linesGrowForNotesFarFromTheStaves() {
        #expect(ScoreLayout(score: score).extraSpaces(bars: 1...2) == (0, 0), "fingering near the staves fits")
        let far = Score(id: "f", title: "F", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 100, events: [
            ScoreEvent(start: 0, beats: 1, midi: [28], hand: .left, finger: nil),
            ScoreEvent(start: 0, beats: 1, midi: [96], hand: .right, finger: nil),
        ])
        #expect(ScoreLayout(score: far).extraSpaces(bars: 1...1) == (3, 2), "C7 and E1 with their ledger lines")
    }

    @Test func layoutPreparesEveryBarOnce() {
        let layout = ScoreLayout(score: score)
        #expect(layout.weights.count == 2)
        #expect(layout.voice(bar: 1, hand: .right).events.map(\.start) == [0, 1, 2])
        #expect(layout.voice(bar: 2, hand: .right).rests.map(\.start) == [6])
        #expect(layout.voice(bar: 2, hand: .left).rests.map(\.beats) == [4], "an empty bar has one whole rest")
        #expect(layout.voice(bar: 9, hand: .left).events.isEmpty, "a bar outside the score is empty")
        #expect(layout.columns[0][1] != nil)
    }

    @Test func compoundRestsKeepTheDottedBeat() {
        let late = [ScoreEvent(start: 2, beats: 1, midi: [60], hand: .right, finger: nil)]
        #expect(ScoreNotation.rests(between: late, barStart: 0, beatsPerBar: 3, compound: true).map(\.beats) == [1.5, 0.5])
        #expect(ScoreNotation.rests(between: [], barStart: 3, beatsPerBar: 3, compound: true).map(\.beats) == [3])
        let first = [ScoreEvent(start: 0, beats: 0.5, midi: [60], hand: .right, finger: nil)]
        #expect(ScoreNotation.rests(between: first, barStart: 0, beatsPerBar: 1.5, compound: true).map(\.beats) == [1], "3/8: a quarter rest after an eighth")
    }

    @Test func noteShapes() {
        #expect(ScoreNotation.shape(forBeats: 4) == .init(isFilled: false, hasStem: false))
        #expect(ScoreNotation.shape(forBeats: 2) == .init(isFilled: false))
        #expect(ScoreNotation.shape(forBeats: 1.5) == .init(isDotted: true))
        #expect(ScoreNotation.shape(forBeats: 0.5) == .init(flags: 1))
    }

    @Test func restsFillGaps() {
        let right = score.events.filter { $0.hand == .right && $0.start >= 4 }
        #expect(ScoreNotation.rests(between: right, barStart: 4, beatsPerBar: 4).map(\.start) == [6])
        #expect(ScoreNotation.rests(between: right, barStart: 4, beatsPerBar: 4).map(\.beats) == [2])
        #expect(ScoreNotation.rests(between: [], barStart: 0, beatsPerBar: 3).map(\.beats) == [3])
        let late = [ScoreEvent(start: 1.5, beats: 0.5, midi: [60], hand: .right, finger: nil)]
        #expect(ScoreNotation.rests(between: late, barStart: 0, beatsPerBar: 2).map(\.beats) == [1, 0.5])
    }
}
