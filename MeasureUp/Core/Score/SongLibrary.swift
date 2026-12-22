import Foundation
import Synchronization

/// The songs that ship with the app, `Content/Scores/<id>.json`, and the songs the user imported from sheet music.
/// Load once at app start with `SongLibrary.loadBundled()`.
struct SongLibrary: Sendable {
    /// Sorted by title.
    var songs: [Score] = []
    /// One line per file that failed to decode. Empty when all songs are valid.
    var errors: [String] = []
    /// The user can delete these songs.
    var importedIDs: Set<String> = []

    static func loadBundled(bundle: Bundle = .main) -> SongLibrary {
        load(urls: bundle.urls(forResourcesWithExtension: "json", subdirectory: "Content/Scores") ?? [])
    }

    /// Reads the files side by side: whole sonata movements hold thousands of notes, and the app waits for them at start.
    static func load(urls: [URL]) -> SongLibrary {
        let results = Mutex<[Result<Score, any Error>?]>(Array(repeating: nil, count: urls.count))
        DispatchQueue.concurrentPerform(iterations: urls.count) { index in
            let result = Result { try JSONDecoder().decode(Score.self, from: Data(contentsOf: urls[index])) }
            results.withLock { $0[index] = result }
        }
        var library = SongLibrary()
        for (url, result) in zip(urls, results.withLock { $0 }) {
            switch result {
            case .success(let song): library.songs.append(song)
            case .failure(let error): library.errors.append("\(url.lastPathComponent): \(error)")
            case nil: break
            }
        }
        library.songs.sort { $0.title < $1.title }
        return library
    }

    /// Adds the songs saved in `folder`, one JSON file each.
    mutating func addImported(from folder: URL) {
        let imported = Self.load(urls: (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
        errors += imported.errors
        imported.songs.forEach { addImported($0) }
    }

    mutating func addImported(_ score: Score) {
        songs.append(score)
        songs.sort { $0.title < $1.title }
        importedIDs.insert(score.id)
    }

    mutating func removeImported(_ score: Score) {
        songs.removeAll { $0.id == score.id }
        importedIDs.remove(score.id)
    }

    /// The songs whose title or artist contains `query`, or all songs when it is empty.
    func songs(matching query: String, in order: SongOrder) -> [Score] {
        let matches = query.isEmpty ? songs : songs.filter { $0.title.localizedStandardContains(query) || $0.composer.localizedStandardContains(query) }
        let byTitle = { (a: Score, b: Score) in a.title.localizedStandardCompare(b.title) == .orderedAscending }
        return matches.sorted { a, b in
            switch order {
            case .title:
                return byTitle(a, b)
            case .artist:
                // Songs without an artist go last.
                if a.composer.isEmpty != b.composer.isEmpty { return b.composer.isEmpty }
                let artistOrder = a.composer.localizedStandardCompare(b.composer)
                return artistOrder == .orderedSame ? byTitle(a, b) : artistOrder == .orderedAscending
            case .recentlyAdded:
                guard a.importedAt != b.importedAt else { return byTitle(a, b) }
                return (a.importedAt ?? .distantPast) > (b.importedAt ?? .distantPast)
            }
        }
    }
}

enum SongOrder: String, CaseIterable {
    case title = "Title"
    case artist = "Artist"
    case recentlyAdded = "Recently Added"
}
