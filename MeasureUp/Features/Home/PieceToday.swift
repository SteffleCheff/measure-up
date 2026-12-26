import SwiftUI

/// The score is a window onto a continuous performance. A section is a place to begin.
struct PieceToday: View {
    let piece: PilotPiece
    let memory: PhraseMemory
    let zoomSpace: Namespace.ID
    let isCovered: Bool
    let begin: (PracticeSettings, Int?) -> Void
    let lesson: (String) -> Void
    @Environment(MIDIManager.self) private var midi
    @Environment(PianoSound.self) private var sound
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var type
    @State private var player = ScorePlayer()
    @State private var selectedBar: Int?
    @State private var timeOverride: Bool?
    @State private var showJournal = false

    private var score: Score { piece.score }
    private var wide: Bool { sizeClass == .regular }
    private var plan: PiecePlan { PiecePlan(piece: piece, memory: memory, selectedBar: selectedBar) }
    private func select(_ bar: Int?) {
        player.stop()
        selectedBar = bar
        timeOverride = nil
    }

    private func launch(_ plan: PiecePlan, firstID: Int? = nil) {
        player.stop()
        var settings = plan.settings
        if let timeOverride {
            settings.inTime = timeOverride
            settings.click = true
            settings.recall = false
            settings.withoutHints = false
        }
        begin(settings, firstID)
    }

    var body: some View {
        let plan = plan
        let journal = PieceJournal.read(score.id)
        let timed = timeOverride ?? plan.settings.inTime
        let preview = plan.previewBars
        let opening = ScoreMoment.moments(in: score, bars: preview, hands: plan.hands).first
        GeometryReader { geo in
            let short = geo.size.width > 500 && geo.size.height < 410 && !type.isAccessibilitySize
            let columnWidth = short ? (geo.size.width - 72) / 2 : geo.size.width
            let introduction = VStack(spacing: 0) {
                Text(score.title).font(.system(short ? .title2 : wide ? .largeTitle : .title, design: .serif).weight(.semibold))
                    .multilineTextAlignment(.center).accessibilityIdentifier("pilot-title")
                Text(score.composer).font(.subheadline).foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center).padding(.top, 5)
                notation(plan, preview: preview, width: columnWidth, short: short)
                    .matchedTransitionSource(id: "pilot", in: zoomSpace)
                HStack {
                    Menu {
                        Button("Teacher’s suggestion") { select(nil) }
                        ForEach(piece.phrases, id: \.bars.lowerBound) { p in
                            Button("\(p.bars.lowerBound)–\(p.bars.upperBound)   \(p.title)") { select(p.bars.lowerBound) }
                        }
                    } label: {
                        Label("From bar \(plan.start)", systemImage: "chevron.down")
                    }
                    .accessibilityIdentifier("pilot-phrase")
                    Spacer()
                    Button(player.isPlaying ? "Stop" : "Listen", systemImage: player.isPlaying ? "stop.fill" : "ear") {
                        if player.isPlaying { player.stop() }
                        else { player.play(score, bars: preview, hands: plan.hands, sound: sound) }
                    }.accessibilityIdentifier("pilot-listen")
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.accent).frame(minHeight: 44)
                sectionStrip(plan, journal: journal, width: columnWidth)
            }
            let controls = VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.title).font(.system(.title2, design: .serif).weight(.semibold))
                        .accessibilityIdentifier("pilot-focus")
                    Text(plan.cue).foregroundStyle(Color.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(TodayItem.thing(plan.phrase.skill).title)
                .accessibilityIdentifier("home-next")
                .padding(.top, 12).padding(.bottom, 16)
                if midi.isConnected, !timed, let first = opening?.notes.min() {
                    Text("Or play \(Note.name(first)) to begin").font(.footnote).foregroundStyle(Color.textSecondary).padding(.bottom, 8)
                }
                Button { launch(plan) } label: {
                    Text(timeOverride == nil ? plan.actionTitle : timed ? "Play with count-in" : "Play at my pace").frame(maxWidth: .infinity)
                }.buttonStyle(.primary).accessibilityIdentifier("pilot-start")
                HStack {
                    let name = TodayItem.thing(plan.phrase.skill).title
                    Button { player.stop(); lesson(plan.phrase.skill) } label: {
                        Label(name, systemImage: "book.closed").multilineTextAlignment(.leading)
                    }
                    .accessibilityLabel(name + ", open lesson").accessibilityIdentifier("today-thing:" + plan.phrase.skill)
                    .matchedTransitionSource(id: "pilot-lesson", in: zoomSpace)
                    Spacer()
                    Button(timed ? "At my pace" : "In time", systemImage: timed ? "hand.raised" : "metronome") {
                        timeOverride = timed == plan.settings.inTime ? !timed : nil
                    }
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.accent).frame(minHeight: 48)
                if journal.savedAt != nil || memory.lastVisit != nil {
                    Button("Your playing", systemImage: "clock.arrow.circlepath") { player.stop(); showJournal = true }
                        .font(.subheadline).foregroundStyle(Color.textSecondary).frame(minHeight: 44)
                        .accessibilityIdentifier("piece-journal")
                }
            }
            ScrollView {
                Group {
                    if short {
                        HStack(spacing: 28) {
                            introduction.frame(maxWidth: .infinity)
                            controls.frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 0) {
                            Spacer(minLength: 10)
                            introduction
                            controls
                            Spacer(minLength: 8)
                        }
                    }
                }
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: short ? .infinity : 680, minHeight: geo.size.height)
                .padding(.horizontal, 22)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .sheet(isPresented: $showJournal) {
            PieceReview(piece: piece, memory: memory, journal: journal) { bar in
                showJournal = false
                select(bar)
            }
        }
        .onNoteOn { note in
            guard note.source == .midi, !isCovered, !showJournal, !timed, !player.isPlaying,
                  opening?.notes.contains(note.note) == true else { return }
            launch(plan, firstID: note.id)
        }
        .onChange(of: isCovered) { if isCovered { player.stop() } }
        .onChange(of: memory) { select(nil) }
        .onDisappear { player.stop() }
    }

    private func notation(_ plan: PiecePlan, preview: ClosedRange<Int>, width: CGFloat, short: Bool) -> some View {
        let window = width > 620 ? 4 : 2
        let bar = player.current.map { score.bar(atBeat: $0.start) } ?? plan.start
        let first = min(preview.upperBound, plan.start + max(0, bar - plan.start) / window * window)
        let last = min(preview.upperBound, first + window - 1)
        let dense = score.events(inBars: first...last, hands: plan.hands).count > window * 9
        let compact = dense ? max(1, window / 2) : window
        let start = min(last, first + max(0, bar - first) / compact * compact)
        return PhraseStaff(score: score, bars: start...min(last, start + compact - 1), hands: plan.hands, cursor: player.current?.start)
            .frame(height: short ? 84 : wide ? 205 : 145)
    }

    /// Keep section starts visible. Long scores use a moving window with the full list in the menu.
    private func sectionStrip(_ plan: PiecePlan, journal: PieceJournal, width: CGFloat) -> some View {
        let count = piece.phrases.count
        let current = piece.phrases.firstIndex(of: plan.phrase) ?? 0
        let capacity = min(count, max(2, Int((min(width, 724) - 44) / (type.isAccessibilitySize ? 140 : 72))))
        let first = min(max(0, current - capacity / 2), count - capacity)
        return HStack(spacing: 5) {
            ForEach(first..<(first + capacity), id: \.self) { i in
                let section = piece.phrases[i]
                let selected = i == current
                let played = section.bars.allSatisfy { journal.covered.contains($0) || memory.melodyBars.contains($0) }
                Button { select(section.bars.lowerBound) } label: {
                    VStack(spacing: 7) {
                        Capsule().fill(selected ? Color.accent : played ? Color.playedNote : Color.divider).frame(height: selected ? 4 : 2)
                        Text("\(section.bars.lowerBound)–\(section.bars.upperBound)")
                            .monospacedDigit().font(.footnote.weight(selected ? .bold : .regular))
                            .foregroundStyle(selected ? Color.accent : Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
                .accessibilityLabel("\(section.title), bars \(section.bars.lowerBound) to \(section.bars.upperBound)")
                .accessibilityValue(played ? "Played" : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("section-\(section.bars.lowerBound)")
            }
        }
    }
}

private struct PieceReview: View {
    let piece: PilotPiece
    let memory: PhraseMemory
    let journal: PieceJournal
    let select: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section(piece.score.title) {
                    if let day = memory.lastVisit ?? journal.savedAt {
                        LabeledContent("Last played", value: day.formatted(date: .abbreviated, time: .omitted))
                    }
                    if !memory.melodyBars.isEmpty { LabeledContent("Melody", value: "\(memory.melodyBars.count) of \(piece.score.barCount) bars") }
                    if !journal.covered.isEmpty { LabeledContent("Full score", value: "\(journal.covered.count) bars played") }
                    if memory.completed { Label("Played from start to finish", systemImage: "checkmark") }
                    if journal.playedWithoutHints { Label("Full clean take without key hints", systemImage: "checkmark") }
                    if let tempo = journal.bestPulse { LabeledContent("Clean take on the beat", value: "\(tempo)% tempo") }
                    if journal.recalled { Label("Played without hints on a later day", systemImage: "checkmark") }
                }
                Section("Where to start") {
                    ForEach(piece.phrases, id: \.bars.lowerBound) { line in
                        Button { select(line.bars.lowerBound) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(line.title).font(.cardTitle)
                                    Text("Bars \(line.bars.lowerBound)–\(line.bars.upperBound)").font(.subheadline).foregroundStyle(Color.textSecondary)
                                }
                                Spacer()
                                if let bar = memory.revisit, line.bars.contains(bar) { Text("Revisit").foregroundStyle(Color.accent) }
                                else if line.bars.allSatisfy(journal.clean.contains) { Image(systemName: "checkmark").accessibilityLabel("Each bar played cleanly") }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Color.homePaper).foregroundStyle(Color.textPrimary)
            .navigationTitle("Your playing").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
