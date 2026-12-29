import Foundation
import SwiftData
import Testing
@testable import MeasureUp

@MainActor
struct PathProgressTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static func daysAgo(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: now)! }
    static func round(correct: Int, wrong: Int = 0) -> GameScore { ProgressStoreTests.round(correct: correct, wrong: wrong) }

    /// Eight bars of a five-finger melody in 3/4, right hand alone.
    static let waltz = Score(id: "waltz", title: "Waltz", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [3, 4], tempo: 90,
                             events: (0..<8).map { ScoreEvent(start: Double($0) * 3, beats: 3, midi: [60 + $0 % 5], hand: .right, finger: nil) })

    @Test func everySkillIdIsUniqueAndEveryGameLevelExists() {
        #expect(Set(Skill.all.map(\.id)).count == Skill.all.count)
        for skill in Skill.all {
            if case .game(let game, let level) = skill.test { #expect(game.levels.indices.contains(level), "\(skill.id)") }
        }
        #expect(Set(Skill.all.map(\.strand)) == Set(Strand.allCases))
    }

    @Test func eachStrandHasOneNextSkill() {
        let states = PathProgress.states(lastPassed: [:], now: Self.now)
        for strand in Strand.allCases {
            let skills = Skill.all.filter { $0.strand == strand }
            #expect(states[skills[0].id] == .next)
            #expect(skills.dropFirst().allSatisfy { states[$0.id] == .waiting })
        }
    }

    @Test func passedSkillsMoveTheStrandOnAndComeBackForARetest() {
        let states = PathProgress.states(lastPassed: ["treble": Self.daysAgo(1), "bass": Self.daysAgo(PathTuning.retestDays + 1), "read-wide": Self.daysAgo(2)],
                                         now: Self.now)
        #expect(states["treble"] == .passed)
        #expect(states["bass"] == .checkAgain)
        #expect(states["both-clefs"] == .next)
        #expect(states["read-five-finger"] == .waiting)
        #expect(states["read-wide"] == .passed, "a test passed early skips the skill")
    }

    @Test func aGameRoundPassesWithEnoughRightAnswers() {
        #expect(PathProgress.skillsPassed(byRound: Self.round(correct: 9, wrong: 1), game: .noteReading, level: 1).map(\.id) == ["bass"])
        #expect(PathProgress.skillsPassed(byRound: Self.round(correct: 8, wrong: 2), game: .noteReading, level: 1).isEmpty)
        #expect(PathProgress.skillsPassed(byRound: Self.round(correct: 5), game: .noteReading, level: 1).isEmpty, "too few answers")
    }

    @Test func aSongRunInTimePassesItsSongSkills() {
        let passed = PathProgress.skillsPassed(bySong: Self.waltz, bars: 1...8, hands: .right, cleanBars: Set(1...7), tempo: 0.8,
                                               bests: [], wasUnseen: false, passed: []).map(\.id)
        #expect(passed.contains("three-four"))
        #expect(!passed.contains("hands-together"), "the waltz has one hand")
        let tooSlow = PathProgress.skillsPassed(bySong: Self.waltz, bars: 1...8, hands: .right, cleanBars: Set(1...8), tempo: 0.6,
                                                bests: [], wasUnseen: false, passed: [])
        #expect(tooSlow.isEmpty)
    }

    @Test func oneHandPassesOnlyWhatThatHandPlays() {
        // The right hand stays in place, the left one leaps.
        let events: [ScoreEvent] = (0..<8).flatMap { (bar: Int) -> [ScoreEvent] in
            let start = Double(bar) * 4, low: Int = bar % 2 == 0 ? 36 : 55
            return [ScoreEvent(start: start, beats: 4, midi: [60], hand: .right, finger: nil),
                    ScoreEvent(start: start, beats: 4, midi: [low], hand: .left, finger: nil)]
        }
        let score = Score(id: "leaping", title: "Leaping", composer: "C", arranger: nil, source: "s", key: "C",
                          timeSignature: [4, 4], tempo: 90, events: events)
        let passes = { (hands: Hands) -> Bool in
            PathProgress.skillsPassed(bySong: score, bars: 1...8, hands: hands, cleanBars: Set(1...8), tempo: 0.8,
                                      bests: [], wasUnseen: false, passed: []).contains { $0.id == "leaps" }
        }
        #expect(!passes(.right))
        #expect(passes(.left))
        #expect(passes(.both))

        // Clean bars of the right hand do not count for the leaps, also after a run with the leaping hand.
        let after = { (hands: Hands, clean: Hands) in
            PathProgress.skillsPassed(bySong: score, bars: 1...8, hands: hands, cleanBars: [], tempo: 0.8,
                                      bests: Self.bests(score, hands: clean, tempo: 0.8), wasUnseen: false, passed: []).contains { $0.id == "leaps" }
        }
        #expect(!after(.left, .right))
        #expect(!after(.both, .right))
        #expect(after(.both, .left))
    }

    /// An imported song of 32 bars in 4/4 with both hands. The only leap is in bar 20.
    static let longSong = song(leapIn: 20)

    private static func song(leapIn: Int) -> Score {
        let events = (1...32).flatMap { bar -> [ScoreEvent] in
            let start = Double(bar - 1) * 4, top = bar == leapIn ? 76 : 62
            return [ScoreEvent(start: start, beats: 2, midi: [60], hand: .right, finger: nil),
                    ScoreEvent(start: start + 2, beats: 2, midi: [top], hand: .right, finger: nil),
                    ScoreEvent(start: start, beats: 4, midi: [48], hand: .left, finger: nil)]
        }
        return Score(id: "imported-long", title: "Long", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4],
                     tempo: 90, events: events, importedAt: now)
    }

    private func passedInTime(bars: ClosedRange<Int>) -> Set<String> {
        Set(PathProgress.skillsPassed(bySong: Self.longSong, bars: bars, hands: .both, cleanBars: Set(bars), tempo: 0.8,
                                      bests: [], wasUnseen: false, passed: []).map(\.id))
    }

    @Test func aPhraseOfASongPassesNothingThatNeedsTheRest() {
        var song = Self.longSong
        song.phrases = [PhraseStart(beat: 0, isSure: true), PhraseStart(beat: 4, isSure: false)]
        let phrase = passedInTime(bars: song.phraseParts()[0].bars)
        #expect(!phrase.contains("long-piece") && !phrase.contains("leaps"))
        #expect(phrase.contains("hands-together"), "the played bar has both hands")
        #expect(passedInTime(bars: 1...32).isSuperset(of: ["long-piece", "leaps", "hands-together"]))
    }

    @Test func barsChosenByHandPassOnlyTheMusicInThem() {
        #expect(passedInTime(bars: 17...24).contains("leaps"), "bar 20 was played")
        #expect(!passedInTime(bars: 21...32).contains("leaps"))
        #expect(!passedInTime(bars: 1...31).contains("long-piece"), "only the whole song shows a long piece")
    }

    /// The run itself is in the bests already, as the app saves it first.
    @Test func collectedBarsPassOnlyTheMusicInTheCleanOnes() {
        let score = Self.song(leapIn: 30)
        let passed = { (clean: ClosedRange<Int>) in
            Set(PathProgress.skillsPassed(bySong: score, bars: clean, hands: .both, cleanBars: Set(clean), tempo: 0.8,
                                          bests: Self.bests(score, hands: .both, tempo: 0.8).filter { clean.contains($0.bar) },
                                          wasUnseen: false, passed: []).map(\.id))
        }
        let withoutTheLeap = passed(1...26)
        #expect(!withoutTheLeap.contains("leaps"))
        #expect(withoutTheLeap.isSuperset(of: ["long-piece", "hands-together"]))
        #expect(passed(5...30).contains("leaps"))
    }

    /// The only leap of the right hand goes from bar 29 to bar 30, played with that hand and later with both.
    @Test func aBarPlayedWithBothHandsCountsForEachHand() {
        var score = Self.longSong
        score.events = []
        for bar in 1...32 {
            let start = Double(bar - 1) * 4, note = bar < 30 ? 60 : 76
            score.events.append(ScoreEvent(start: start, beats: 4, midi: [note], hand: .right, finger: nil))
            score.events.append(ScoreEvent(start: start, beats: 4, midi: [48], hand: .left, finger: nil))
        }
        let leaps = { (withBoth: Int) -> Bool in
            let right: [SongBarBest] = Self.bests(score, hands: .right, tempo: 0.8).filter { $0.bar < 30 }
            let both: [SongBarBest] = Self.bests(score, hands: .both, tempo: 0.8).filter { $0.bar == withBoth }
            let bests = right + both
            return PathProgress.skillsPassed(bySong: score, bars: 1...1, hands: .right, cleanBars: [], tempo: 0.8,
                                             bests: bests, wasUnseen: false, passed: []).contains { $0.id == "leaps" }
        }
        #expect(leaps(30))
        #expect(!leaps(32), "bar 30 is not clean, so the leap is not")
    }

    @Test func aFirstReadingOfAFiveFingerPartIsNoReadingOfAWideSong() {
        let read = { (bars: ClosedRange<Int>) in
            PathProgress.skillsPassed(bySong: Self.longSong, bars: bars, hands: .right, cleanBars: Set(bars), tempo: nil,
                                      bests: [], wasUnseen: true, passed: []).map(\.id)
        }
        #expect(!read(1...16).contains("read-wide"))
        #expect(read(17...32).contains("read-wide"))
    }

    @Test func barsFromDifferentRunsPassTheFirstTimeOnly() {
        let bests = (1...8).map { bar in
            let best = SongBarBest(songID: "waltz", bar: bar, hands: .right)
            best.bestTempo = 0.8
            return best
        }
        let first = PathProgress.skillsPassed(bySong: Self.waltz, bars: 1...2, hands: .right, cleanBars: [1], tempo: 0.8,
                                              bests: bests, wasUnseen: false, passed: [])
        #expect(first.map(\.id).contains("three-four"))
        let retest = PathProgress.skillsPassed(bySong: Self.waltz, bars: 1...2, hands: .right, cleanBars: [1], tempo: 0.8,
                                               bests: bests, wasUnseen: false, passed: ["three-four"])
        #expect(!retest.map(\.id).contains("three-four"), "a re-test needs a good run")
    }

    @Test func readingNeedsAnUnseenSongAtMyPace() {
        let read = { (wasUnseen: Bool, tempo: Double?, clean: Set<Int>) in
            PathProgress.skillsPassed(bySong: Self.waltz, bars: 1...8, hands: .right, cleanBars: clean, tempo: tempo,
                                      bests: [], wasUnseen: wasUnseen, passed: []).map(\.id).contains("read-five-finger")
        }
        #expect(read(true, nil, Set(1...7)))
        #expect(!read(false, nil, Set(1...8)), "a song played before is partly known by heart")
        #expect(!read(true, 0.8, Set(1...8)), "in time is not the reading test")
        #expect(!read(true, nil, Set(1...5)))
    }

    @Test func anExerciseNeedsBothParts() {
        let score = TechniqueExercise.scale.score
        let all = Set(1...score.barCount)
        let pass = { (hands: Hands) in
            PathProgress.skillsPassed(bySong: score, bars: 1...score.barCount, hands: hands, cleanBars: all, tempo: 0.8,
                                      bests: [], wasUnseen: false, passed: []).map(\.id)
        }
        #expect(pass(.both) == ["scale"])
        #expect(pass(.right).isEmpty)
    }

    @Test func everySkillHasALevelAndTheIdsFromBeforeStay() {
        let ids = Set(Skill.all.map(\.id))
        for id in ["five-finger-right", "scale", "chromatic", "treble", "read-wide", "key-more", "quarters", "syncopation", "sevenths", "echo"] {
            #expect(ids.contains(id), "\(id) keeps its id, so saved passes still count")
        }
        let level = { (id: String) in Skill.all.first { $0.id == id }!.level }
        #expect(level("treble") == .foundations)
        #expect(level("triads") == .building)
        #expect(level("key-more") == .repertoire)
        for strand in Strand.allCases {
            let levels = Skill.all.filter { $0.strand == strand }.map(\.level)
            #expect(levels == levels.sorted(), "\(strand) runs from Foundations to Repertoire")
        }
    }

    @Test func songsFallIntoLevelsByDifficulty() {
        #expect(PathLevel(difficulty: 1.2) == .foundations)
        #expect(PathLevel(difficulty: PathTuning.levelBounds[0]) == .foundations)
        #expect(PathLevel(difficulty: 2.2) == .building)
        #expect(PathLevel(difficulty: 3.5) == .repertoire)
    }

    @Test func keysWithThreeOrMoreAreSplit() {
        let trains = { (id: String, key: String) in
            Skill.all.first { $0.id == id }!.trainedBy!(SongAnalysis(score: SongAnalysisTests.score(key: key, [SongAnalysisTests.note(0, 1, [60])])))
        }
        #expect(trains("key-more", "A") && trains("key-more", "E"))
        #expect(!trains("key-more", "B") && trains("key-many", "B"))
    }

    @Test func leapsAndLongPieces() {
        let leap = SongAnalysis(score: SongAnalysisTests.score([SongAnalysisTests.note(0, 1, [60]), SongAnalysisTests.note(1, 1, [74])]))
        #expect(Skill.all.first { $0.id == "leaps" }!.trainedBy!(leap))
        let long = SongAnalysis(score: SongAnalysisTests.score((0..<PathTuning.longPieceBars).map { SongAnalysisTests.note(Double($0) * 4, 4, [60]) }))
        #expect(Skill.all.first { $0.id == "long-piece" }!.trainedBy!(long))
        #expect(!Skill.all.first { $0.id == "long-piece" }!.trainedBy!(SongAnalysis(score: Self.waltz)))
    }

    @Test func aKeySkillNeedsEveryExercise() {
        let g = TechniqueExercise(pattern: .scale, key: .g).score
        let run = { (otherBests: [SongBarBest]) in
            PathProgress.skillsPassed(bySong: g, bars: 1...g.barCount, hands: .both, cleanBars: Set(1...g.barCount), tempo: 0.8,
                                      bests: [], wasUnseen: false, passed: [], otherBests: { _ in otherBests }).map(\.id)
        }
        #expect(!run([]).contains("scales-one"), "the F scale and both arpeggios are still missing")
        let clean = { (score: Score) in
            (1...score.barCount).map { bar in
                let best = SongBarBest(songID: score.id, bar: bar, hands: .both)
                best.bestTempo = 0.8
                return best
            }
        }
        let others = [TechniqueExercise(pattern: .arpeggio, key: .g), .init(pattern: .scale, key: .f), .init(pattern: .arpeggio, key: .f)]
        #expect(run(others.flatMap { clean($0.score) }).contains("scales-one"))
    }

    @Test func aLaterTestPlacesTheLearnerPastTheSkillsBeforeIt() {
        let skill = { (id: String) in Skill.all.first { $0.id == id }! }
        let placed = PathProgress.placed(by: [skill("three-four")], passed: ["quarters"]).map(\.id)
        #expect(placed == ["eighths", "dots-rests"], "earlier rhythm skills of the same or a lower level")
        #expect(!PathProgress.placed(by: [skill("eighths")], passed: []).map(\.id).contains("three-four"), "never forward")
        #expect(PathProgress.placed(by: [skill("treble")], passed: []).isEmpty)
    }

    @Test func theStorePassesThePlacedSkillsToo() throws {
        let container = try ProgressSchema.makeContainer(inMemory: true)
        let store = ProgressStore(context: container.mainContext)
        store.recordSkillPasses(Skill.all.filter { $0.id == "both-clefs" }, at: Self.now)
        #expect(Set(store.skillsLastPassed.keys) == ["treble", "bass", "both-clefs"])
    }

    // MARK: Pieces and finished songs

    /// A song with a left hand: eight bars, quarters, both hands together.
    static let duet = Score(id: "duet", title: "Duet", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 90,
                            events: (0..<8).flatMap { bar in
                                [ScoreEvent(start: Double(bar) * 4, beats: 4, midi: [60 + bar % 5], hand: .right, finger: nil),
                                 ScoreEvent(start: Double(bar) * 4, beats: 4, midi: [48], hand: .left, finger: nil)]
                            })

    static func bests(_ score: Score, hands: Hands, tempo: Double) -> [SongBarBest] {
        (1...score.barCount).map { bar in
            let best = SongBarBest(songID: score.id, bar: bar, hands: hands)
            best.bestTempo = tempo
            return best
        }
    }

    @Test func aSongIsLearnedRightHandFirstThenBothHands() {
        #expect(PathProgress.pieceHands(Self.duet, bests: []) == .right)
        #expect(PathProgress.pieceHands(Self.duet, bests: Self.bests(Self.duet, hands: .right, tempo: 0.6)) == .right, "too slow")
        #expect(PathProgress.pieceHands(Self.duet, bests: Self.bests(Self.duet, hands: .right, tempo: 0.8)) == .both)
        #expect(PathProgress.pieceHands(Self.waltz, bests: []) == .both, "a song for one hand")
    }

    /// A song with notes in only one hand is played whole: both hands is that one hand, and only it finishes a song.
    @Test func aSongForTheLeftHandIsNotPlannedForTheRight() throws {
        let leftOnly = Score(id: "left", title: "Left", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 90,
                             events: Self.duet.events.filter { $0.hand == .left })
        #expect(PathProgress.pieceHands(leftOnly, bests: []) == .both)
        for score in SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self)).songs {
            let hands = PathProgress.pieceHands(score, bests: [])
            #expect(!ScoreMoment.moments(in: score, bars: 1...score.barCount, hands: hands).isEmpty, "\(score.id)")
        }
    }

    /// The right hand rests in bars 5 to 8.
    @Test func thePlanLooksAtTheBarsTheSongOpensWith() {
        let score = Score(id: "rests", title: "Rests", composer: "C", arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 90,
                          events: Self.duet.events.filter { $0.hand == .left || $0.start < 16 })
        #expect(PathProgress.pieceHands(score, bests: [], bars: 1...8) == .right)
        #expect(PathProgress.pieceHands(score, bests: [], bars: 5...8) == .both)
        #expect(score.playableHands(.right, inBars: 1...4) == .right)
        #expect(score.playableHands(.right, inBars: 5...8) == .both)
    }

    @Test func theNextPieceMissesTheFewestSkillsThenIsTheEasiest() throws {
        let songs = PathProgress.analyse([Self.waltz, Self.duet])
        #expect(songs.allSatisfy { PathLevel(difficulty: $0.analysis.difficulty) == .foundations })
        #expect(PathProgress.nextPiece(songs: songs, states: PathProgress.states(lastPassed: [:], now: Self.now), bests: { _ in [] },
                                       finished: { _ in false }) == nil, "each song misses more than two skills")
        let states = PathProgress.states(lastPassed: ["quarters": Self.now, "read-five-finger": Self.now], now: Self.now)
        let piece = try #require(PathProgress.nextPiece(songs: songs, states: states, bests: { _ in [] }, finished: { _ in false }))
        #expect(piece.score.id == "duet")
        #expect(piece.missing == ["hands-together"])
        #expect(piece.hands == .right)

        let next = PathProgress.nextPiece(songs: songs, states: states, bests: { _ in [] }, finished: { $0.id == "duet" })
        #expect(next?.score.id == "waltz", "a finished song is not next")
        #expect(next?.missing == ["dots-rests", "three-four"])
    }

    @Test func aPieceNeedsItsSkillsAndTheHandsTogether() {
        let needs = PathProgress.needs(SongAnalysis(score: Self.duet)).map(\.id)
        #expect(needs.contains("hands-together"))
        #expect(!PathProgress.needs(SongAnalysis(score: Self.waltz)).map(\.id).contains("hands-together"))
        #expect(PathProgress.needs(SongAnalysis(score: Self.waltz)).map(\.id).contains("three-four"))
    }

    @Test func aLevelIsDoneWithItsSkillsAndAFinishedSong() {
        let songs = PathProgress.analyse([Self.waltz])
        let foundations = Dictionary(uniqueKeysWithValues: Skill.all.filter { $0.level == .foundations && $0.strand != .expression }.map { ($0.id, Self.now) })
        let states = PathProgress.states(lastPassed: foundations, now: Self.now)
        #expect(PathProgress.currentLevel(states: states, songs: songs, finished: { _ in false }) == .foundations, "no finished song yet")
        #expect(PathProgress.currentLevel(states: states, songs: songs, finished: { _ in true }) == .building)
        #expect(PathProgress.currentLevel(states: states, songs: [], finished: { _ in false }) == .building, "a level without songs needs only its skills")
    }

    @Test func aSongIsFinishedCleanAtFullTempoOnTwoDays() {
        let fullTempo = Self.bests(Self.duet, hands: .both, tempo: 1)
        let run = { (day: Int, result: Double) in PlayRecord(date: Self.daysAgo(day), item: "song:duet", result: result) }
        #expect(PathProgress.finish(Self.duet, bests: fullTempo, plays: [run(1, 0.9), run(0, 0.85)]).isFinished)
        #expect(PathProgress.finish(Self.duet, bests: fullTempo, plays: [run(0, 0.9), run(0, 0.9)]) == .init(barsLeft: 0, daysLeft: 1), "one day")
        #expect(PathProgress.finish(Self.duet, bests: fullTempo, plays: [run(1, 0.5), run(0, 0.9)]).daysLeft == 1, "a weak run does not count")
        let slower = Self.bests(Self.duet, hands: .both, tempo: 0.9)
        #expect(PathProgress.finish(Self.duet, bests: slower, plays: [run(1, 0.9), run(0, 0.9)]).barsLeft == 8)
        let rightOnly = Self.bests(Self.duet, hands: .right, tempo: 1)
        #expect(!PathProgress.isFinished(Self.duet, bests: rightOnly, plays: [run(1, 0.9), run(0, 0.9)]), "both hands")
    }

    @Test func onlyARunOfTheWholeSongCountsTowardsFinishing() {
        let fullTempo = Self.bests(Self.duet, hands: .both, tempo: 1)
        let run = { (day: Int, bars: ClosedRange<Int>, hands: Hands, tempo: Double?) in
            PlayRecord(date: Self.daysAgo(day), item: "song:duet", result: 1, bars: bars, hands: hands, tempo: tempo)
        }
        let daysLeft = { (second: PlayRecord) in
            PathProgress.finish(Self.duet, bests: fullTempo, plays: [run(1, 1...8, .both, 1), second]).daysLeft
        }
        #expect(daysLeft(run(0, 1...8, .both, 1)) == 0)
        #expect(daysLeft(run(0, 3...3, .both, 1)) == 1, "one bar")
        #expect(daysLeft(run(0, 1...8, .right, 1)) == 1, "one hand")
        #expect(daysLeft(run(0, 1...8, .both, 0.9)) == 1, "too slow")
        #expect(daysLeft(run(0, 1...8, .both, nil)) == 1, "at my pace")
        #expect(daysLeft(PlayRecord(date: Self.daysAgo(0), item: "song:duet", result: 1)) == 0, "a run saved before the app kept its bars still counts")
    }

    @Test func songsOfASkillGoFromEasyToHard() {
        let songs = PathProgress.analyse(SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self)).songs)
        let skill = Skill.all.first { $0.id == "three-four" }!
        let difficulties = PathProgress.songs(for: skill, in: songs).map { SongAnalysis(score: $0).difficulty }
        #expect(!difficulties.isEmpty)
        #expect(difficulties == difficulties.sorted())
    }

    @Test func theStoreKeepsTheLastPass() throws {
        let container = try ProgressSchema.makeContainer(inMemory: true)
        let store = ProgressStore(context: container.mainContext)
        let treble = Skill.all.first { $0.id == "treble" }!
        store.recordSkillPasses([treble], at: Self.daysAgo(30))
        store.recordSkillPasses([treble], at: Self.now)
        store.recordSkillPasses([treble], at: Self.daysAgo(10))
        #expect(store.skillsLastPassed == ["treble": Self.now])
        let row = try #require(try container.mainContext.fetch(FetchDescriptor<SkillRecord>()).first)
        #expect(row.firstPassed == Self.daysAgo(30))
    }
}
