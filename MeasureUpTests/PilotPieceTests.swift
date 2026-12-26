import Foundation
import Testing
@testable import MeasureUp

struct PilotPieceTests {
    private func piece(_ id: String = PilotPiece.starter) throws -> PilotPiece {
        let song = try #require(SongLibrary.loadBundled().songs.first { $0.id == id })
        return try #require(PilotPiece(score: song))
    }

    @Test func onlyTheTwoBundledArrangementsHaveLessons() throws {
        let library = SongLibrary.loadBundled()
        let pieces = library.songs.compactMap(PilotPiece.init(score:))
        #expect(pieces.map(\.score.id).sorted() == [PilotPiece.starter, "ode-to-joy"])
        for piece in pieces {
            #expect(piece.phrases.flatMap(\.bars) == Array(1...piece.score.barCount))
            #expect(piece.phrases.allSatisfy { LearningMap.bundled.thing($0.skill) != nil })
            var imported = piece.score
            imported.importedAt = .now
            #expect(PilotPiece(score: imported) == nil)
        }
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
        let error = lune.score.startBeat(ofBar: 9)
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
}
