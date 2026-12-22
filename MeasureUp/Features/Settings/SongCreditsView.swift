import SwiftUI

/// Where the notes of each song of the app come from, by composer. Some editions are free only when the app names who made
/// them, under which license, and what was changed.
struct SongCreditsView: View {
    @Environment(\.library) private var library

    var body: some View {
        let songs = library.songs.filter { !library.importedIDs.contains($0.id) }
        let byComposer = Dictionary(grouping: songs, by: \.composer).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        List {
            Section {
                Text("The music itself is free for everyone. The notes come from digital editions, most of them by volunteers of the Mutopia Project.")
                    .foregroundStyle(Color.textSecondary)
                Link("Open the Mutopia Project", destination: URL(string: "https://www.mutopiaproject.org")!)
            }
            .listRowBackground(Color.surface)

            ForEach(byComposer, id: \.key) { composer, songs in
                Section(composer) {
                    ForEach(songs) { SongCreditRow(song: $0) }
                }
                .listRowBackground(Color.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Song credits")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("screen-songCredits")
    }
}

private struct SongCreditRow: View {
    let song: Score

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(song.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
            Text(song.source).font(.subheadline).foregroundStyle(Color.textSecondary)
            if let license = song.license, let page = Self.licensePages[license] {
                Link("Read the license, \(license)", destination: page).font(.subheadline)
            }
        }
        .padding(.vertical, 4)
    }

    private static let licensePages = [
        "CC BY 4.0": URL(string: "https://creativecommons.org/licenses/by/4.0/")!,
        "CC BY-SA 4.0": URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!,
    ]
}
