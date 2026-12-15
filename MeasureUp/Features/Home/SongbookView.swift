import SwiftUI

/// Every song and every game, free to pick. Songs keep their import and search. Switching changes only what is under the
/// switch, without a new screen.
struct SongbookView: View, Equatable {
    enum Shelf: String, CaseIterable, Identifiable {
        case songs = "Songs", games = "Games"
        var id: Self { self }
    }

    let shelf: Shelf

    var body: some View {
        ZStack {
            // Only the shelf on show: a hidden one would still take VoiceOver's hit test over the other.
            if shelf == .songs {
                SongsView().transition(.opacity)
            } else {
                PracticeView().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: shelf)
    }
}

extension View {
    /// The way back home from a screen that home opened.
    func closeButton(_ close: @escaping () -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Home", systemImage: "xmark", action: close)
                    .accessibilityIdentifier("closeCover")
            }
        }
    }
}
