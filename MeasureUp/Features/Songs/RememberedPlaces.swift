import SwiftUI

/// What the teacher concluded from other songs and days, for the developer inspector. See `TeacherMemory`.
struct RememberedPlaces: View {
    let recorder: TakeRecorder
    @Environment(\.library) private var library
    @State private var memory = TeacherMemory()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Across songs").font(.headline).foregroundStyle(Color.accent)
                .accessibilityAddTraits(.isHeader)
            let conclusions = PlaceKind.allCases.compactMap { kind in memory.conclusion(of: kind).map { (kind, $0) } }
            ForEach(conclusions, id: \.0) { kind, conclusion in
                let sentence = kind.name + (conclusion.kind == .goesWell ? " goes well." : " may be tricky for you.")
                Text((conclusion.isNotCheckedLately ? "Not checked lately: " : "Would say: ") + sentence)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("teacher-would-say")
                Text(reason(conclusion)).font(.footnote)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) { buttons(kind, conclusion) }
                    VStack(alignment: .leading, spacing: 0) { buttons(kind, conclusion) }
                }.font(.subheadline)
            }
            if conclusions.isEmpty {
                Text("Nothing about a kind of place yet.").font(.footnote).foregroundStyle(Color.textSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Color.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: recorder.saves) {
            await recorder.settled()
            memory = .read(recorder.memoryFile)
        }
    }

    @ViewBuilder private func buttons(_ kind: PlaceKind, _ conclusion: TeacherMemory.Conclusion) -> some View {
        if conclusion.kind == .mayBeTricky {
            Button { change { $0.dismiss(kind) } } label: {
                Text("Not hard for me").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("teacher-not-hard")
        }
        Button(role: .destructive) { change { $0.delete(kind) } } label: {
            Text("Delete").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Delete this conclusion and its tries")
        .accessibilityIdentifier("teacher-forget")
    }

    private func change(_ change: (inout TeacherMemory) -> Void) {
        TeacherMemory.update(recorder.memoryFile, change)
        memory = .read(recorder.memoryFile)
    }

    private func title(_ songID: String) -> String { library.songs.first { $0.id == songID }?.title ?? songID }

    /// One line for each song, bar and day.
    private func reason(_ conclusion: TeacherMemory.Conclusion) -> String {
        let how = conclusion.kind == .goesWell ? "Clean" : "Broken"
        var lines: [String] = []
        for line in conclusion.reason {
            let text = "\(how) at \(title(line.songID)), bar \(line.bar), on \(line.date.formatted(.dateTime.day().month().year()))"
            if !lines.contains(text) { lines.append(text) }
        }
        return lines.joined(separator: "\n")
    }
}
