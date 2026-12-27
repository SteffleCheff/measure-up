import SwiftUI

/// Kept only for this visit. A tester can leave the drawer open and keep playing.
struct TeacherTrace: Identifiable {
    let id = UUID()
    let title: String
    let reason: String
    let bar: Int
}

struct TeacherInspector: View {
    let traces: [TeacherTrace]
    let passage: String
    let input: String
    let evidence: String
    /// Only for the piece whose takes are recorded.
    let recorder: TakeRecorder?
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Teacher decisions", systemImage: "stethoscope").font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(action: close) {
                    Label("Close teacher decisions", systemImage: "xmark").labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("teacher-close")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(passage + " · Live input: " + input).font(.footnote).foregroundStyle(Color.textSecondary)
                    Text(evidence).font(.subheadline.monospacedDigit()).accessibilityIdentifier("teacher-evidence")
                    if let recorder { RecordedTakes(recorder: recorder) }
                    Divider()
                    Text("This visit").font(.headline).foregroundStyle(Color.accent)
                        .accessibilityAddTraits(.isHeader)
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(traces) { trace in
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Bar \(trace.bar) · \(trace.title)").font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accent)
                                Text(trace.reason).font(.footnote).fixedSize(horizontal: false, vertical: true)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        .accessibilityElement(children: .contain).accessibilityIdentifier("teacher-inspector")
    }
}

struct GuidedResult: View {
    let decision: TeachingDecision
    let summary: String
    let focused: Bool
    let timed: Bool
    let accept: () -> Void
    let again: () -> Void
    let changePace: () -> Void
    let listen: () -> Void
    let listening: Bool
    let connect: () -> Void
    let finish: () -> Void
    let explain: (() -> Void)?
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        VStack(spacing: 8) {
            Text(summary).font(.caption.monospacedDigit()).foregroundStyle(Color.textSecondary)
            Text(decision.message).font(.system(height == .compact ? .subheadline : .title3, design: .serif))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("teacher-message")
            HStack(spacing: 12) {
                Button(decision.title, action: accept).buttonStyle(.primary)
                    .accessibilityIdentifier("teacher-next")
                Menu {
                    if decision.action != .repeatTake { Button("Play again", action: again) }
                    if focused && decision.action != .connect { Button("Back to the piece", action: connect) }
                    if decision.action != .timed {
                        Button(timed ? "Play at my pace" : "Try with the beat", action: changePace)
                    }
                    Button(listening ? "Stop listening" : "Listen", action: listen)
                    if let explain { Button("Why this suggestion?", action: explain) }
                    if decision.action != .finish { Button("Finish for today", action: finish) }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("More options").accessibilityIdentifier("teacher-options")
            }
            if height != .compact {
                HStack(spacing: 24) {
                    if decision.action != .repeatTake {
                        Button("Play again", action: again).accessibilityIdentifier("song-playAgain")
                    }
                    if decision.action != .finish { Button("Finish for today", action: finish) }
                }.font(.subheadline).frame(minHeight: 44)
            }
        }
        .foregroundStyle(Color.textPrimary).tint(Color.accent)
        .frame(maxWidth: 540).padding(.horizontal, 16).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(timed ? "song-beatSummary" : "song-done")
    }
}
