import SwiftUI

struct MusicHeading: View {
    let label: String
    let title: String

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                rule
                Text(label).font(.system(.headline, design: .serif).italic()).foregroundStyle(Color.accent)
                rule
            }
            Text(title).font(.screenTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("pilot-title")
        }
        .multilineTextAlignment(.center)
    }

    private var rule: some View { Rectangle().fill(Color.divider).frame(width: 32, height: 1) }
}

/// The guided route remembers the learner's work. A separate play-through never replaces it.
struct PieceToday: View {
    let piece: PilotPiece
    let memory: PhraseMemory
    let selectedBar: Int?
    let short: Bool
    let isCovered: Bool
    let begin: (PracticeSettings, Int?) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(NoteInput.self) private var input

    var body: some View {
        let plan = PiecePlan(piece: piece, memory: memory, selectedBar: selectedBar)
        let score = piece.score
        let first = ScoreMoment.moments(in: score, bars: plan.start...plan.start, hands: plan.hands).first
        let all = plan.start == 1 && plan.settings.bars.upperBound == score.barCount && plan.hands == .both
            && !plan.settings.inTime && !plan.settings.recall && !plan.settings.withoutHints
        VStack(spacing: short ? 4 : 10) {
            MusicHeading(label: "Your piece", title: score.title)
            Group {
                if !short {
                    let count = sizeClass == .regular ? 4 : 2
                    let start = min(plan.start, max(1, score.barCount - count + 1))
                    let bars = start...min(score.barCount, start + count - 1)
                    PhraseStaff(score: score, bars: bars, hands: plan.hands, cursor: score.startBeat(ofBar: plan.start))
                        .frame(height: sizeClass == .regular ? 172 : 120)
                        .frame(maxWidth: 570)
                }
                if memory.lastVisit != nil || selectedBar != nil || plan.settings.returnBars != nil {
                    Text(plan.title).font(.subheadline).foregroundStyle(Color.textSecondary)
                        .accessibilityIdentifier("pilot-focus")
                }
                Button { start(plan, nil) } label: {
                    Text(action(plan, whole: all)).frame(maxWidth: .infinity)
                }
                .accessibilityLabel(action(plan, whole: all).replacingOccurrences(of: "–", with: " through "))
                .buttonStyle(.primary)
                .frame(maxWidth: 330)
                .accessibilityIdentifier("pilot-start")
                if !all {
                    Button { begin(.playThrough(score), nil) } label: {
                        Label("Play the whole piece", systemImage: "arrow.counterclockwise")
                            .font(.body.weight(.medium)).frame(minHeight: 44)
                    }
                    .foregroundStyle(Color.accent)
                    .accessibilityIdentifier("play-whole")
                }
            }
            .shown(when: plan.isReady)
        }
        .task(id: score.id) { TakeRecorder(score: score).load() }
        .multilineTextAlignment(.center)
        .onNoteOn { note in
            guard !isCovered else { return }
            if score.id == PilotPiece.starter { input.keepForTake(note) }
            guard plan.isReady, note.source == .midi, !plan.settings.inTime,
                  first?.notes.contains(note.note) == true else { return }
            start(plan, note.id)
        }
    }

    private func start(_ plan: PiecePlan, _ firstID: Int?) {
        plan.useVisit()
        begin(plan.settings, firstID)
    }

    private func action(_ plan: PiecePlan, whole: Bool) -> String {
        if plan.settings.inTime { return "Play with count-in" }
        if plan.settings.returnBars != nil { return "Practise bars \(plan.start)–\(plan.settings.bars.upperBound)" }
        if plan.settings.recall || plan.settings.withoutHints { return "Play without hints" }
        if plan.start > 1 { return "Continue from bar \(plan.start)" }
        if whole { return "Play the whole piece" }
        return plan.hands == .right ? "Play the melody" : "Start practice"
    }
}

extension View {
    /// Keeps the room for a plan while the last take is judged, which takes a moment, so that no suggestion shows and then changes.
    func shown(when isReady: Bool) -> some View {
        opacity(isReady ? 1 : 0).disabled(!isReady).accessibilityHidden(!isReady)
    }
}

struct PlayingHistory: View {
    let piece: PilotPiece?
    let memory: PhraseMemory
    let learned: Int
    let select: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(ProgressStore.self) private var progress
    @Environment(\.library) private var library
    @AppStorage("lesson.firstTune") private var finishedFirstTune = false

    var body: some View {
        let history = Dictionary(grouping: progress.plays) { Calendar.current.startOfDay(for: $0.date) }
        NavigationStack {
            List {
                Section("Lessons") {
                    if finishedFirstTune { Label("Your first tune", systemImage: "checkmark") }
                    LabeledContent("Skills learned", value: String(learned))
                }
                if let piece { details(piece) }
                ForEach(history.keys.sorted(by: >).prefix(60), id: \.self) { date in
                    let items = (history[date] ?? []).compactMap { play in
                        TodayItem(key: play.item, songs: library.songs).map { ($0, play.result) }
                    }
                    let best = Dictionary(items, uniquingKeysWith: max)
                    if !best.isEmpty {
                        Section(date.formatted(date: .abbreviated, time: .omitted)) {
                            ForEach(best.keys.sorted { $0.title < $1.title }) { item in
                                let result = best[item] ?? 0
                                let percent = result.formatted(.percent.precision(.fractionLength(0)))
                                LabeledContent(item.title, value: percent)
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier("day-\(item.key)")
                                    .accessibilityLabel(item.title)
                                    .accessibilityValue(result < item.goal && item.goal.isFinite
                                        ? "\(percent), below the goal of \(item.goal.formatted(.percent.precision(.fractionLength(0))))" : percent)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Color.homePaper)
            .navigationTitle("My progress").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder private func details(_ piece: PilotPiece) -> some View {
        let journal = PieceJournal.read(piece.score.id)
        Section(piece.score.title) {
            if let date = memory.lastVisit ?? journal.savedAt {
                LabeledContent("Last played", value: date.formatted(date: .abbreviated, time: .omitted))
            }
            if !memory.melodyBars.isEmpty { LabeledContent("Melody", value: "\(memory.melodyBars.count) of \(piece.score.barCount) bars") }
            if !journal.covered.isEmpty { LabeledContent("Full score", value: "\(journal.covered.count) of \(piece.score.barCount) bars played") }
            if memory.completed { Label("Played from start to finish", systemImage: "checkmark") }
            if journal.playedWithoutHints { Label("Full clean take without hints", systemImage: "checkmark") }
            if let tempo = journal.bestPulse { LabeledContent("Clean take on the beat", value: "\(tempo)% tempo") }
            if journal.recalled { Label("Played without hints on a later day", systemImage: "checkmark") }
        }
        Section("Choose where to start") {
            ForEach(piece.phrases, id: \.bars.lowerBound) { line in
                Button { select(line.bars.lowerBound) } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(line.title).font(.headline)
                            Text("Bars \(line.bars.lowerBound)–\(line.bars.upperBound)").foregroundStyle(Color.textSecondary)
                        }
                        Spacer()
                        if let bar = memory.revisit, line.bars.contains(bar) { Text("Revisit") }
                        else if line.bars.allSatisfy(journal.clean.contains) { Image(systemName: "checkmark").accessibilityLabel("Each bar played cleanly") }
                    }
                }
                .accessibilityIdentifier("section-\(line.bars.lowerBound)")
            }
        }
    }
}
