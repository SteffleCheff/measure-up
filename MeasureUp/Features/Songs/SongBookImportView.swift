import SwiftUI

/// The songs found in a PDF with several songs, like a song book. The learner picks the songs to keep. The songs
/// MeasureUp could not read are listed with the reason.
struct SongBookImportView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let songs: [Result<Score, SheetMusicPDF.UnreadSong>]
    @State private var skippedIDs: Set<String> = []
    @State private var errorMessage: String?
    @State private var searchText = ""

    var body: some View {
        let readable = songs.compactMap { try? $0.get() }
        let unread = songs.compactMap { song in if case .failure(let unread) = song { unread } else { nil } }
        let chosen = readable.filter { !skippedIDs.contains($0.id) }
        let shown = readable.filter { matches($0.title) }
        let shownUnread = unread.filter { matches($0.title) }
        NavigationStack {
            Form {
                if !shown.isEmpty {
                    Section("^[\(readable.count) song](inflect: true) MeasureUp can read") {
                        ForEach(shown) { score in
                            Toggle(score.title, isOn: Binding {
                                !skippedIDs.contains(score.id)
                            } set: { isOn in
                                if isOn { skippedIDs.remove(score.id) } else { skippedIDs.insert(score.id) }
                            })
                        }
                    }
                }
                if !shownUnread.isEmpty {
                    Section("MeasureUp could not read ^[\(unread.count) song](inflect: true)") {
                        ForEach(shownUnread.indices, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(shownUnread[index].title)
                                Text(shownUnread[index].error.localizedDescription)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search songs")
            // Switches that are on in brass: in ink they turn white on white in dark mode.
            .tint(.accent)
            .navigationTitle("Import Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save \(chosen.count)") { save(chosen) }
                        .disabled(chosen.isEmpty)
                        .accessibilityIdentifier("songBook-save")
                }
                // Acts on the songs the search shows, so the learner can search and pick a group at once.
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Select All") { skippedIDs.subtract(shown.map(\.id)) }
                        .accessibilityIdentifier("songBook-selectAll")
                    Spacer()
                    Button("Deselect All") { skippedIDs.formUnion(shown.map(\.id)) }
                        .accessibilityIdentifier("songBook-deselectAll")
                }
            }
            .alert("MeasureUp could not save the songs", isPresented: Binding { errorMessage != nil } set: { _ in errorMessage = nil }) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func matches(_ title: String) -> Bool {
        searchText.isEmpty || title.localizedStandardContains(searchText)
    }

    private func save(_ scores: [Score]) {
        do {
            for score in scores { try app.saveImportedSong(score) }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
