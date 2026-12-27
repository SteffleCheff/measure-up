import SwiftUI

/// Where the learner is in the songs of the songbook. Home owns it, so the path can open the songbook at a stage.
@Observable
final class SongbookPlace {
    enum Look: String, CaseIterable, Identifiable {
        case forYou = "For you", stages = "By stage", titles = "A to Z"
        var id: Self { self }
    }

    var look = Look.forYou
    /// The stage picked in the strip. nil follows the learner.
    var stage: Int?
    /// The pages open over the songs: what a song needs, a thing to learn, or a song being played.
    var pages = NavigationPath()
    var isSearching = false
    var query = ""
    /// Shows only the songs the learner imported. Part of the search.
    var showsImports = false

    /// The songs of a stage, whatever was open before.
    func show(stage: Int) {
        endSearch()
        pages = NavigationPath()
        self.stage = stage
        look = .stages
    }

    func endSearch() {
        isSearching = false
        query = ""
        showsImports = false
    }
}

extension EnvironmentValues {
    /// Opens the songbook at a stage. Home sets it. nil where there is no songbook to open.
    @Entry var openSongbook: ((Int) -> Void)?
}
