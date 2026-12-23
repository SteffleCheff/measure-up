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
}
