import SwiftUI

/// Plays today's plan as one lesson. Between a lesson, a song and a game it shows what comes next, and at the end what
/// was done today. Closing something before its end goes back home.
struct TodayRunView<Item: View>: View {
    let run: TodayRun
    let onLeave: () -> Void
    /// The screen of an item, with what closes it.
    @ViewBuilder let screen: (TodayRun.Screen, @escaping () -> Void) -> Item
    @Environment(ProgressStore.self) private var progress
    /// How much was played and passed when the item started, to tell an item played from one only opened.
    @State private var before: Mark?
    /// The item `before` belongs to. An item appears again when a screen over it closes, which starts nothing new.
    @State private var markedIndex: Int?
    /// When the page between two items appeared. A key still going down from the last item does not turn it.
    @State private var pageShown = Date.now

    private struct Mark: Equatable {
        let plays: Int
        let passes: [String: Date]
    }

    private var mark: Mark { Mark(plays: progress.plays.count, passes: progress.skillsLastPassed) }

    var body: some View {
        switch run.phase {
        case .playing(let item):
            screen(item, close)
                .onAppear {
                    guard markedIndex != run.index else { return }
                    markedIndex = run.index
                    before = mark
                }
                // Outside onAppear, so a lesson right after a lesson appears anew too.
                .id(run.index)
        case .next:
            StagePage(title: run.item.title, main: "Go on", action: run.play, other: "Stop for today", otherAction: onLeave) {
                Text("Next: \(run.item.kind), \(run.index + 1) of \(run.items.count) today")
                    .foregroundStyle(Color.textPrimary.opacity(0.85))
                    .multilineTextAlignment(.center)
                Text("Or press any key on the piano.").font(.subheadline).foregroundStyle(Color.textSecondary)
            }
            .stage()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("screen-next")
            .onAppear { pageShown = .now }
            .onNoteOn { note in
                // Not the microphone: it also hears talking and a note that still rings.
                guard note.source == .midi, note.time.timeIntervalSince(pageShown) > 1 else { return }
                run.play()
            }
        case .finished:
            StagePage(title: "Done for today", main: "Done", action: onLeave) { summary }
                .stage()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("screen-summary")
        }
    }

    private func close() {
        // `before` is set when the item appears, which is always earlier than its closing.
        if !run.close(didPlay: before != mark) { onLeave() }
    }

    // MARK: Summary

    private struct Line: Identifiable {
        let item: TodayItem
        let result: Double?
        var id: String { item.key }
        var isGood: Bool { (result ?? 0) >= (item.isTest ? 1 : item.goal) }

        var words: String {
            switch item {
            case .lesson: isGood ? "Learned" : "Not finished"
            case .proof: isGood ? "You kept it" : "Not yet"
            case .test: isGood ? "Learned" : "Not learned yet"
            case .song, .warmUp: result?.formatted(.percent.precision(.fractionLength(0))) ?? "Practised"
            }
        }
    }

    private var lines: [Line] {
        let calendar = Calendar.current
        let plays = progress.plays.filter { calendar.isDateInToday($0.date) }
        let passed = Set(progress.skillsLastPassed.filter { calendar.isDateInToday($0.value) }.keys)
        return run.items.map { Line(item: $0, result: TodayPlan.result(of: $0, plays: plays, passedToday: passed)) }
    }

    @ViewBuilder private var summary: some View {
        let lines = lines
        VStack(spacing: 0) {
            ForEach(lines) { line in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(line.item.title).foregroundStyle(Color.textPrimary)
                    Spacer(minLength: 8)
                    Text(line.words)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(line.isGood ? Color.onTime : Color.offBeat)
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
                Divider()
            }
        }
        Text(outlook(lines))
            .foregroundStyle(Color.textPrimary.opacity(0.85))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("summary-outlook")
    }

    /// One thing to take along: what needs work, else what the next day asks.
    private func outlook(_ lines: [Line]) -> String {
        if let weak = lines.first(where: { !$0.isGood }) { return "Next time, give \(weak.item.title) another try." }
        let learned = lines.filter { if case .lesson = $0.item { true } else { false } }
        return learned.isEmpty ? "All of it went well." : "Next time you show what you learned today, without help."
    }
}

extension TodayItem {
    var isTest: Bool { if case .test = self { true } else { false } }

    /// What it is, in a word or two.
    var kind: String {
        switch self {
        case .warmUp: "a warm-up"
        case .song: "a song"
        case .test: "a lesson"
        case .lesson: "a lesson"
        case .proof: "something you learned"
        }
    }
}
