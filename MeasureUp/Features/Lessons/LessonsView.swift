import SwiftUI

/// All lessons in order. Any of them opens, also one already learned, to do it again.
struct LessonsView: View {
    @Environment(ProgressStore.self) private var progress
    @State private var opened: LessonSession?

    var body: some View {
        let states = LessonProgress.states(plays: progress.plays)
        let next = Lesson.all.first { states[$0.id] == .new }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("First notes").font(.screenTitle).foregroundStyle(Color.textPrimary)
                Text("Each lesson takes a few minutes. Another day you show it again without help.")
                    .foregroundStyle(Color.textSecondary)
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
        case .learned: "Learned today"
        case .due: "Show it again without help"
        case .proved: "You can do this"
        }
    }
}
