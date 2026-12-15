import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct SongFinderTests {
    static let songs = SongLibrary.loadBundled(bundle: Bundle(for: AppEnvironment.self)).songs

    @Test func theFirstNotesOfAuClairDeLaLuneOpenIt() throws {
        let score = try #require(Self.songs.first { $0.id == "au-clair-de-la-lune" })
        let finder = SongFinder(songs: Self.songs)
        let opening = SongFinder.opening(of: score)
        let found = (SongFinder.notesNeeded...opening.count).lazy.compactMap { finder.match(for: Array(opening.prefix($0))) }.first
        #expect(found == score.id)
    }

    @Test func aSongIsFoundInAnotherKey() throws {
        let score = try #require(Self.songs.first { $0.id == "au-clair-de-la-lune" })
        let finder = SongFinder(songs: Self.songs)
        let up = SongFinder.opening(of: score).map { $0 + 5 }
        #expect(finder.candidates(for: up).contains(score.id))
    }

    @Test func fewNotesOpenNothing() {
        let finder = SongFinder(songs: Self.songs)
        #expect(finder.match(for: [60, 60, 60]) == nil)
    }

    @Test func notesNoSongStartsWithOpenNothing() {
        let finder = SongFinder(songs: Self.songs)
        #expect(finder.match(for: [60, 61, 60, 61, 60, 61]) == nil)
    }
}
