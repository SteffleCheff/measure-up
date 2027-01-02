import SwiftUI

/// A place in this song that may be tricky, because of how it went in other songs. See `TeacherMemory`.
struct PlaceWarning: Equatable {
    let bar: Int
    let songIDs: Set<String>
}

struct PlaceWarningCard: View {
    let warning: PlaceWarning
    let shown: () -> Void
    let notHard: () -> Void
    let close: () -> Void
    @Environment(\.library) private var library
    @Environment(\.verticalSizeClass) private var height

    private var message: String {
        let titles = library.songs.filter { warning.songIDs.contains($0.id) }.map(\.title).formatted(.list(type: .and))
        return "Bar \(warning.bar): the left hand travels far. This may be tricky, as in \(titles)."
    }

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 8) {
                // Beside each other where there is little height, as on a phone in landscape.
                let layout = height == .compact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                layout {
                    Text(message).font(.system(.subheadline, design: .serif)).foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("place-warning-message")
                    Button("This is not hard for me", action: notHard)
                        .buttonStyle(.secondary)
                        .accessibilityIdentifier("place-warning-notHard")
                }
                Button(action: close) {
                    Label("Close warning", systemImage: "xmark").labelStyle(.iconOnly)
                        .foregroundStyle(Color.textSecondary)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("place-warning-close")
            }
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, height == .compact ? 12 : 16)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("place-warning")
        .onAppear {
            shown()
            AccessibilityNotification.Announcement(message).post()
        }
    }
}
