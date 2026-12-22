import SwiftUI

/// The title and artist of an imported song. Opens right after an import, so a guessed title can be fixed before
/// the song is saved, and later from the song's menu, where the song can also be deleted.
struct SongDetailsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var score: Score
    /// A song that is not saved yet: Cancel drops it and there is nothing to delete.
    let isNew: Bool
    var onSave: (Score) -> Void = { _ in }
    @State private var songToDelete: Score?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Title", text: $score.title, axis: .vertical)
                        .accessibilityIdentifier("songDetails-title")
                }
                Section("Artist or composer") {
                    TextField("Unknown artist", text: $score.composer)
                        .accessibilityIdentifier("songDetails-artist")
                }
                skillsSection
                if !isNew {
                    Section {
                        Button("Delete Song", role: .destructive) { songToDelete = score }
                    }
                }
            }
            .navigationTitle(isNew ? "New Song" : "Song Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(score.title.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("songDetails-save")
                }
            }
            .deleteSongDialog(for: $songToDelete) { score in
                do {
                    try app.deleteImportedSong(score)
                    dismiss()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .alert("MeasureUp could not change this song", isPresented: Binding { errorMessage != nil } set: { _ in errorMessage = nil }) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    /// What the app read from the notes, so a bad import is easy to spot.
    private var skillsSection: some View {
        let analysis = SongAnalysis(score: score)
        let skills = Skill.all.filter { $0.trainedBy?(analysis) == true }.map(\.name)
        return Section {
            Text(skills.isEmpty ? "None found" : skills.joined(separator: ", "))
                .accessibilityIdentifier("songDetails-skills")
        } header: {
            Text("Lessons this song helps with")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Found from the notes. If they look wrong, the sheet music may have been read wrongly.")
                if score.guessedTempo == true { Text("The sheet music shows no tempo, so the tempo of \(score.tempo) is a guess.") }
                if score.generatedLeftHand == true { Text("MeasureUp wrote the left hand from the chord names, so it does not count for the lessons.") }
            }
        }
    }

    private func save() {
        score.title = score.title.trimmingCharacters(in: .whitespaces)
        score.composer = score.composer.trimmingCharacters(in: .whitespaces)
        do {
            try app.saveImportedSong(score)
            dismiss()
            onSave(score)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension View {
    /// Asks before the imported song in `score` is deleted.
    func deleteSongDialog(for score: Binding<Score?>, delete: @escaping (Score) -> Void) -> some View {
        confirmationDialog(
            "Delete “\(score.wrappedValue?.title ?? "")”?",
            isPresented: Binding { score.wrappedValue != nil } set: { if !$0 { score.wrappedValue = nil } },
            titleVisibility: .visible,
            presenting: score.wrappedValue
        ) { song in
            Button("Delete Song", role: .destructive) { delete(song) }
        } message: { _ in
            Text("You can import the PDF again to get it back.")
        }
    }
}
