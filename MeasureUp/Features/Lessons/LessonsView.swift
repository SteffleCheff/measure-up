import SwiftUI

/// The first stage and its lessons in order. Any of them opens, also one already learned, to do it again.
struct LessonsView: View {
    @Environment(ProgressStore.self) private var progress
    @State private var opened: LessonSession?
    @State private var placement: Placement?

    var body: some View {
        let states = LessonProgress.states(plays: progress.plays)
        let next = Lesson.all.first { states[$0.id]?.isToLearn == true }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Stage 1").font(.eyebrow).foregroundStyle(Color.textSecondary)
                    Text("First notes").font(.screenTitle).foregroundStyle(Color.textPrimary)
                }
                Text("\(Lesson.all.count) short lessons, a few minutes each. Another day you show each one again without help.")
                    .foregroundStyle(Color.textSecondary)
                if Placement.isUseful(states: states) {
                    Button { placement = Placement(states: states) } label: { Text("I already play").frame(maxWidth: .infinity) }
                        .buttonStyle(.secondary)
                        .accessibilityHint("Finds the lesson to start with")
                        .accessibilityIdentifier("lessons-placement")
                }
                VStack(spacing: 0) {
                    ForEach(Lesson.all) { lesson in
                        let state = states[lesson.id] ?? .new
                        Button { opened = LessonSession(lesson: lesson, isProof: state == .due) } label: {
                            row(lesson, state: state, isNext: lesson.id == next?.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("lesson-\(lesson.id)")
                        Divider()
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Lessons")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $opened) { LessonView(session: $0) }
        .fullScreenCover(item: $placement) { PlacementView(placement: $0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-lessons")
    }

    private func row(_ lesson: Lesson, state: LessonProgress.State, isNext: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(lesson.number)")
                .font(.system(.title3, design: .serif).monospacedDigit())
                .foregroundStyle(isNext ? Color.accent : Color.textSecondary)
                .frame(minWidth: 22, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(lesson.title).font(.cardTitle).foregroundStyle(isNext ? Color.accent : Color.textPrimary)
                Text(lesson.goal).font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.leading)
                if let status = state.text { Text(status).font(.footnote.weight(.semibold)).foregroundStyle(Color.textPrimary) }
            }
            Spacer(minLength: 0)
            if state == .proved { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.onTime) }
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

extension LessonProgress.State {
    var text: String? {
        switch self {
        case .new: nil
        case .started: "Not finished yet"
        case .learned: "Learned today"
        case .due: "Show it again without help"
        case .proved: "You can do this"
        }
    }
}
