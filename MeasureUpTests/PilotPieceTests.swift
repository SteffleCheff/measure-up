import Foundation
import Testing
@testable import MeasureUp

struct PilotPieceTests {
    private func piece(_ id: String = PilotPiece.starter) throws -> PilotPiece {
        let song = try #require(SongLibrary.loadBundled().songs.first { $0.id == id })
        return try #require(PilotPiece(score: song))
    }

    @Test func everyBundledScoreHasAGuideAndFiveAreFeatured() throws {
        let library = SongLibrary.loadBundled()
        let pieces = library.songs.compactMap(PilotPiece.init(score:))
        #expect(PilotPiece.ids == [
            PilotPiece.starter, "ode-to-joy", "beethoven-symphony-7-allegretto",
            "mozart-twinkle-theme", "mary-had-a-little-lamb"
        ])
        #expect(pieces.count == 62)
        #expect(pieces.count == library.songs.count)
        #expect(pieces.filter(\.isFeatured).map(\.score.id).sorted() == PilotPiece.ids.sorted())
        for piece in pieces {
            #expect(!piece.reason.isEmpty)
            #expect(piece.phrases.flatMap(\.bars) == Array(1...piece.score.barCount))
            #expect(piece.phrases.allSatisfy { LearningMap.bundled.thing($0.skill) != nil })
            let playable = Set(piece.score.events.filter { !$0.isTied }.map { piece.score.bar(atBeat: $0.start) })
            for phrase in piece.phrases {
                let firstBar = phrase.bars.lowerBound
                #expect(!phrase.title.isEmpty && !phrase.cue.isEmpty)
                #expect(phrase.bars.count >= 2)
                #expect(playable.contains(firstBar))
                if piece.melodyFirst {
                    #expect(piece.score.hasNotes(inBars: firstBar...firstBar, hands: .right))
                    #expect(piece.score.hasNotes(inBars: firstBar...firstBar, hands: .left))
                }
            }
            var imported = piece.score
            imported.importedAt = .now
            #expect(PilotPiece(score: imported) == nil)
        }
    }

    @Test func sectionsFollowReturnsAndChangesInTheScore() throws {
        let gymnopedie = try piece("gymnopedie-1")
        #expect(gymnopedie.phrase(at: 3).bars.lowerBound == 3)
        #expect(gymnopedie.phrase(at: 3).cue.contains("bars 1–2"))
        let ballade = try piece("burgmuller-ballade")
        #expect(ballade.phrase(at: 31).bars.lowerBound == 31)
        #expect(ballade.phrase(at: 31).skill == "key-changes")
        let tune = try piece("haenschen-klein")
        #expect(tune.reason.contains("right hand"))
        #expect(!tune.melodyFirst)
    }

    @Test func melodyProgressUsesEachArrangementLength() throws {
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        for id in ["mary-had-a-little-lamb", "mozart-twinkle-theme"] {
            let guide = try piece(id)
            let last = guide.score.barCount
            #expect(guide.melodyFirst)
            var state = PhraseMemory()
            state.record(piece: guide, through: last - 1, hands: .right, misses: [], from: 1)
            #expect(!state.melodyPlayed)
            state.record(piece: guide, through: last, hands: .right, misses: [], from: last)
            #expect(state.melodyPlayed)
            #expect(!state.completed)
            guide.save(state, in: preferences)
            #expect(guide.memory(in: preferences) == state)
            state.record(piece: guide, through: last, hands: .both, misses: [], from: 1)
            #expect(state.completed)
        }
    }

    @Test func oldOdeBookmarkStillUnlocksBothHands() throws {
        let ode = try piece("ode-to-joy")
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        let legacy = """
        {"start":1,"melodyBars":[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16],"previousMisses":[],"completed":false}
        """
        preferences.set(Data(legacy.utf8), forKey: "phrase.1.ode-to-joy")
        #expect(ode.memory(in: preferences).melodyPlayed)
    }

    @Test func allegrettoPairsBothHandsOnEveryNote() throws {
        let guide = try piece("beethoven-symphony-7-allegretto")
        #expect(!guide.melodyFirst)
        let moments = ScoreMoment.moments(in: guide.score, bars: 1...guide.score.barCount, hands: .both)
        #expect(moments.allSatisfy { $0.events.contains { $0.hand == .right } && $0.events.contains { $0.hand == .left } })
        #expect(moments.prefix(5).map(\.start) == [0, 1, 1.5, 2, 3])
    }

    @Test func bookmarkSurvivesAVisitToAnotherSong() throws {
        let lune = try piece(), ode = try piece("ode-to-joy")
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        var state = PhraseMemory()
        state.record(piece: lune, through: 4, hands: .both, misses: [], from: 1)
        lune.save(state, in: preferences)
        #expect(ode.memory(in: preferences).start == 1)
        #expect(lune.memory(in: preferences).start == 5)
    }

    @Test func repeatedMissesLeadIntoTheChangeAndClearAfterRecovery() throws {
        let lune = try piece()
        var state = PhraseMemory()
        let error = lune.score.startBeat(ofBar: 9) + 1
        state.record(piece: lune, through: 10, hands: .both, misses: [error], from: 1)
        #expect(state.revisit == nil)
        state.record(piece: lune, through: 10, hands: .both, misses: [error], from: 9)
        #expect(state.revisit == 9)
        #expect(state.start == 8)
        state.record(piece: lune, through: 12, hands: .both, misses: [], from: 8)
        #expect(state.revisit == nil)
        #expect(state.start == 13)
    }

    @Test func differentModesDoNotTriggerARevisit() throws {
        let ode = try piece("ode-to-joy")
        var state = PhraseMemory()
        let error = ode.score.startBeat(ofBar: 2)
        state.record(piece: ode, through: 4, hands: .right, misses: [error], from: 1)
        state.record(piece: ode, through: 4, hands: .both, misses: [error], from: 1)
        #expect(state.revisit == nil)
        state.record(piece: ode, through: 4, hands: .both, misses: [error], from: 1, inTime: true)
        #expect(state.revisit == nil)
    }

    @Test func endingAloneDoesNotCountAsPlayingTheMelody() throws {
        let ode = try piece("ode-to-joy")
        var state = PhraseMemory()
        state.record(piece: ode, through: 16, hands: .right, misses: [], from: 13)
        #expect(!state.melodyPlayed)
        state.record(piece: ode, through: 16, hands: .right, misses: [], from: 1)
        #expect(state.melodyPlayed)
        #expect(!state.completed)
        state.record(piece: ode, through: 16, hands: .both, misses: [], from: 1)
        #expect(state.completed)
    }

    @Test func theBookmarkReturnsToTheRepeatedMissInTheWorstSection() throws {
        let lune = try #require(PilotPiece(score: SongLibrary.loadBundled().songs.first { $0.id == PilotPiece.starter }!))
        var state = PhraseMemory()
        for _ in 1...2 { state.record(piece: lune, through: 14, hands: .both, misses: [3, 33, 36, 40], from: 1, nextBar: 15) }
        #expect(state.revisit == 9)
        #expect(state.start == 8)
    }
}
