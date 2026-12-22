import SwiftUI

/// "I already play": a few short things to play, one after the other. The lessons start where one does not work yet.
struct PlacementView: View {
    @State var placement: Placement
    @Environment(\.dismiss) private var dismiss
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        Group {
            switch placement.phase {
            case .intro:
                page("Show me what you play",
                     "You play up to \(placement.roundCount) short things, a few minutes in all. I stop at the first one that does not work yet, and your lessons start there.",
                     main: "Begin", action: placement.begin, other: "Not now", otherAction: { dismiss() })
            case .playing(let session):
                LessonView(session: session, onFinish: finish).id(ObjectIdentifier(session))
            case .missed(let session):
                page("Not quite yet",
                     "\(session.weakSpot ?? "Some keys took more than one try.") Was it only a slip? Then play it once more.",
                     main: "Once more", action: placement.again, other: "Start my lessons here", otherAction: placement.startHere)
            case .finished:
                if let start = placement.start {
                    page("Your lessons start here", "Chapter \(start.chapter), lesson \(start.number): \(start.title). \(start.goal).", main: "Done", action: { dismiss() })
                } else {
                    page("You know the first two chapters", "Your lessons go on in chapter 3. Each day has a warm-up, a song and a new lesson.",
                         main: "Done", action: { dismiss() })
                }
            }
        }
        .stage()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-placement")
    }

    private func finish(_ session: LessonSession) {
        for lesson in placement.finish(session) {
            let isOwn = lesson.id == session.lesson.id
            progress.recordLesson(lesson, proof: isOwn ? session.result : 1, provesSkill: isOwn && session.provesSkill)
        }
    }

    private func page(_ title: String, _ text: String, main: String, action: @escaping () -> Void, other: String? = nil,
                      otherAction: @escaping () -> Void = {}) -> some View {
        StagePage(title: title, main: main, action: action, other: other, otherAction: otherAction) {
            Text(text)
                .foregroundStyle(Color.textPrimary.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A page between two things to play: a title, something to read and one or two buttons.
struct StagePage<Content: View>: View {
    let title: String
    let main: String
    let action: () -> Void
    var other: String?
    var otherAction: () -> Void = {}
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            // Scrolls only when the largest text sizes need more room than the screen has.
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }
            }
            Spacer(minLength: 0)
            Button(action: action) { Text(main).frame(maxWidth: .infinity) }
                .buttonStyle(.primary)
                .accessibilityIdentifier("page-main")
            if let other {
                Button(other, action: otherAction)
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("page-other")
            }
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(20)
    }

    private var words: some View {
        VStack(spacing: 16) {
            Text(title)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("page-title")
            content
        }
        .frame(maxWidth: .infinity)
    }
}
