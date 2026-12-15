import Foundation
import Testing
@testable import MeasureUp

struct SongLibraryTests {
    let library: SongLibrary = {
        var library = SongLibrary()
        library.songs = [
            Self.song("b", title: "beta", artist: "Zed"),
            Self.song("a", title: "Alpha", artist: ""),
            Self.song("c", title: "Gamma", artist: "Amy", importedAt: Date(timeIntervalSince1970: 100)),
            Self.song("d", title: "Delta", artist: "amy", importedAt: Date(timeIntervalSince1970: 200)),
        ]
        return library
    }()

    @Test func searchesTitleAndArtistIgnoringCase() {
        #expect(library.songs(matching: "ALP", in: .title).map(\.id) == ["a"])
        #expect(library.songs(matching: "amy", in: .title).map(\.id) == ["d", "c"])
    }

    @Test func sortsByTitleIgnoringCase() {
        #expect(library.songs(matching: "", in: .title).map(\.id) == ["a", "b", "d", "c"])
    }

    @Test func sortsByArtistWithUnknownArtistsLast() {
        #expect(library.songs(matching: "", in: .artist).map(\.id) == ["d", "c", "b", "a"])
    }

    @Test func sortsNewestImportFirstThenBundledByTitle() {
        #expect(library.songs(matching: "", in: .recentlyAdded).map(\.id) == ["d", "c", "a", "b"])
    }

    private static func song(_ id: String, title: String, artist: String, importedAt: Date? = nil) -> Score {
        Score(id: id, title: title, composer: artist, arranger: nil, source: "s", key: "C", timeSignature: [4, 4], tempo: 100,
              events: [], importedAt: importedAt)
    }
}
