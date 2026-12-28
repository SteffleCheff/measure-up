import SwiftUI
import UIKit

/// Where the phrases of an imported song start: the learner listens to the starts and corrects them.
/// Nothing is kept until Save.
struct PhraseStartsView: View {
    /// The start that is open in the list, or the one being added.
    private struct Open: Equatable {
        /// The beat of the start in the list, or where the row of a new start stands.
        var row: Double
        /// Where the line is now.
        var line: Double
        var isNew = false
    }

    /// Names the music of the open row, to scroll to it.
    private static let music = "phrases-music"

    let score: Score
    @Environment(AppEnvironment.self) private var app
    @Environment(PianoSound.self) private var sound
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var editor: PhraseEditor
    @State private var open: Open?
    @State private var chosenBar: Int?
    @State private var asksBar = false
    @State private var barText = ""
    /// What the learner asked to do while a previewed start was not kept yet.
    @State private var next: (() -> Void)?
    /// The row to scroll to.
    @State private var target: Double?
    @State private var player = ScorePlayer()
    @State private var width: CGFloat = 0
    @State private var errorMessage: String?
    @AccessibilityFocusState private var focusedRow: Double?

    init(score: Score) {
        self.score = score
        _editor = State(initialValue: PhraseEditor(score: score))
    }

    private var starts: [PhraseEditor.Start] { editor.starts }
    private var opening: Double? { editor.onsets.first }
    private var hasChanges: Bool { editor.edits != (score.phraseEdits ?? []) || preview != nil }
    /// A line that was moved, or a new start, that no button has kept yet.
    private var preview: Open? { open.flatMap { $0.isNew || $0.line != $0.row ? $0 : nil } }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    // Not lazy: at large text a lazy stack and the rows that pick their layout resized each other without end.
                    VStack(alignment: .leading, spacing: 0) {
                        // Stacked large buttons would leave little room for the list, so they scroll with it.
                        if textSize.isAccessibilitySize { tools }
                        Text("A phrase is a short musical sentence you practise in one go. Listen to any start you like. You can leave every suggestion as it is. Changes stay on this device.")
                            .foregroundStyle(Color.textSecondary)
                            .padding(.bottom, 12)
                        let starts = editor.starts
                        ForEach(Array(rows.enumerated()), id: \.element) { index, beat in
                            row(beat, index: index, in: starts).id(beat)
                            Divider()
                        }
                        Button("Restore all suggestions") {
                            close()
                            editor.restoreAll()
                        }
                        .buttonStyle(.secondary)
                        .disabled(!editor.canRestoreAll)
                        .padding(.top, 16)
                        .accessibilityIdentifier("phrases-restoreAll")
                    }
                    .padding(16)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .onChange(of: target) {
                    guard let target else { return }
                    // At the largest text the open row is taller than the screen: the music goes to the top. Otherwise
                    // the list moves only as far as needed to show the whole row.
                    withAnimation {
                        if textSize.isAccessibilitySize, target == open?.row {
                            proxy.scrollTo(Self.music, anchor: .top)
                        } else {
                            proxy.scrollTo(target, anchor: target == open?.row ? nil : .top)
                        }
                    }
                    self.target = nil
                }
                .onAppear {
                    let practised = PracticeSettings.saved(for: score).bars.lowerBound
                    if let near = rows.last(where: { score.bar(atBeat: $0) <= practised }), near != rows.first {
                        proxy.scrollTo(near, anchor: .top)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if !textSize.isAccessibilitySize { tools.padding(.horizontal, 16).background(Color.appBackground) }
            }
            .background(Color.appBackground)
            .foregroundStyle(Color.textPrimary)
            .tint(.accent)
            .navigationTitle("Phrase starts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("phrases-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { afterPreview(save) }
                        .accessibilityIdentifier("phrases-save")
                }
            }
            .alert("Go to bar", isPresented: $asksBar) {
                TextField("Bar 1 to \(score.barCount)", text: $barText).keyboardType(.numberPad)
                Button("Go") { afterPreview(goToBar) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Use this start?", isPresented: Binding { next != nil } set: { if !$0 { next = nil } }, presenting: next) { next in
                Button("Use this start") {
                    usePreview()
                    next()
                }
                Button("Leave it out") {
                    close()
                    next()
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(preview.map { score.location(ofBeat: $0.line) } ?? "")
            }
            .alert("MeasureUp could not change this song", isPresented: Binding { errorMessage != nil } set: { _ in errorMessage = nil }) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .presentationSizing(.page)
        .interactiveDismissDisabled(hasChanges)
        .onDisappear { player.stop() }
    }

    /// The beats of the rows: each start, and the new one while it is added.
    private var rows: [Double] {
        (starts.map(\.beat) + (open?.isNew == true ? [open!.row] : [])).sorted()
    }

    private var tools: some View {
        let buttons = Group {
            tool("Go to bar", id: "phrases-goToBar") {
                barText = ""
                asksBar = true
            }
            tool("Add start", id: "phrases-add") { afterPreview(startAdding) }
                .disabled(editor.places().isEmpty)
            tool("Undo", id: "phrases-undo") {
                close()
                editor.undo()
            }
            .disabled(!editor.canUndo)
        }
        return ViewThatFits(in: .horizontal) {
            HStack { buttons }
            VStack(alignment: .leading) { buttons }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tool(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(minWidth: 44, minHeight: 24)
        }
        .buttonStyle(.secondary)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func row(_ beat: Double, index: Int, in starts: [PhraseEditor.Start]) -> some View {
        // The new start has its own row, which never shares a beat with another.
        let isNew = open?.isNew == true && open?.row == beat
        let start = isNew ? nil : starts.first { $0.beat == beat }
        let isOpen = open?.row == beat
        let line = isOpen ? open!.line : beat
        let status = start.flatMap { $0.isYours ? "Yours" : $0.isSure ? nil : "Not sure" }
        let listen = isOpen && player.isPlaying ? "Stop" : "Listen"
        VStack(alignment: .leading, spacing: 12) {
            Button {
                if isOpen && player.isPlaying {
                    player.stop()
                } else if isOpen {
                    play(from: line)
                    target = beat
                } else {
                    afterPreview {
                        open = Open(row: beat, line: beat)
                        chosenBar = nil
                        play(from: beat)
                        target = beat
                    }
                }
            } label: {
                let location = VStack(alignment: .leading, spacing: 2) {
                    Text(score.location(ofBeat: line))
                    if let status { Text(status).font(.subheadline).foregroundStyle(Color.textSecondary) }
                }
                let action = Text(listen).font(.headline).foregroundStyle(Color.accent)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        location.fixedSize()
                        Spacer(minLength: 12)
                        action.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        location
                        action
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([score.location(ofBeat: line), status, listen].compactMap { $0 }.joined(separator: ", "))
            .accessibilityFocused($focusedRow, equals: beat)
            .accessibilityIdentifier("phrase-\(index)")
            if isOpen { opened(start, line: line) }
        }
        .padding(.vertical, 6)
    }

    /// The music around the line, and what can be done with it. `start` is nil for a new start.
    @ViewBuilder private func opened(_ start: PhraseEditor.Start?, line: Double) -> some View {
        let bar = score.bar(atBeat: line)
        // Two bars, the line's and the next. A wide iPad also shows one before and one after.
        let around = width >= 650 ? 1 : 0
        PhraseStaff(score: score, bars: max(1, bar - around)...min(score.barCount, bar + 1 + around), hands: .both,
                    cursor: player.current?.start, startLine: line)
            .frame(height: 190)
            .padding(8)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(Self.music)
            .id(Self.music)
        // The first note of the song stays a start.
        if start?.beat != opening {
            Text("Does the phrase start here?").font(.headline)
            let places = editor.places(moving: start)
            actions {
                tool("Earlier", id: "phrases-earlier") { step(to: places.last { $0 < line }) }
                    .disabled(!places.contains { $0 < line })
                tool("Later", id: "phrases-later") { step(to: places.first { $0 > line }) }
                    .disabled(!places.contains { $0 > line })
            }
            actions {
                if let start {
                    if line != start.beat {
                        main("Move start here") { keep(start, at: line) }
                    } else if !start.isSure {
                        main("Yes, starts here") { keep(start, at: line) }
                    }
                    tool("Remove start", id: "phrases-remove") { remove(start) }
                    if editor.canRestore(start) {
                        tool("Use suggested start", id: "phrases-restore") { restore(start) }
                    }
                } else {
                    main("Add start here") { add(at: line) }
                }
            }
        }
    }

    private func actions(@ViewBuilder _ buttons: () -> some View) -> some View {
        let content = buttons()
        return ViewThatFits(in: .horizontal) {
            HStack { content }
            VStack(alignment: .leading) { content }
        }
    }

    private func main(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(minHeight: 24)
        }
        .buttonStyle(.primary)
        .accessibilityIdentifier("phrases-keep")
    }

    /// Both hands, from the line through the next bar.
    private func play(from beat: Double, delay: TimeInterval = 0) {
        let bar = score.bar(atBeat: beat), last = min(score.barCount, bar + 1)
        player.play(score, bars: bar...last, hands: .both, beats: beat..<score.startBeat(ofBar: last + 1), delay: delay, sound: sound)
    }

    private func afterPreview(_ action: @escaping () -> Void) {
        guard preview != nil else { return action() }
        player.stop()
        next = action
    }

    private func usePreview() {
        guard let preview else { return }
        if preview.isNew {
            add(at: preview.line)
        } else if let start = starts.first(where: { $0.beat == preview.row }) {
            keep(start, at: preview.line)
        }
    }

    private func close() {
        player.stop()
        open = nil
    }

    private func step(to beat: Double?) {
        guard let beat else { return }
        player.stop()
        open?.line = beat
        // A new button can appear below, so bring it into view.
        target = open?.row
        AccessibilityNotification.Announcement(score.location(ofBeat: beat)).post()
        // VoiceOver says where the line is before the music starts.
        play(from: beat, delay: UIAccessibility.isVoiceOverRunning ? 1.5 : 0)
    }

    private func keep(_ start: PhraseEditor.Start, at beat: Double) {
        player.stop()
        editor.set(start, to: beat)
        open = Open(row: beat, line: beat)
    }

    private func add(at beat: Double) {
        player.stop()
        editor.add(at: beat)
        open = Open(row: beat, line: beat)
    }

    private func restore(_ start: PhraseEditor.Start) {
        guard let suggested = start.suggested else { return }
        player.stop()
        editor.restore(start)
        open = Open(row: suggested, line: suggested)
    }

    private func remove(_ start: PhraseEditor.Start) {
        close()
        editor.remove(start)
        focusedRow = rows.min { abs($0 - start.beat) < abs($1 - start.beat) }
    }

    /// A new start at the first free note of the open or chosen bar, or of the bar being practised.
    private func startAdding() {
        let bar = open.map { score.bar(atBeat: $0.line) } ?? chosenBar ?? PracticeSettings.saved(for: score).bars.lowerBound
        close()
        let places = editor.places()
        guard let beat = places.first(where: { $0 >= score.startBeat(ofBar: bar) }) ?? places.last else { return }
        open = Open(row: beat, line: beat, isNew: true)
        target = beat
        play(from: beat)
    }

    private func goToBar() {
        guard let number = Int(barText) else { return }
        let bar = min(max(number, 1), score.barCount)
        close()
        chosenBar = bar
        target = rows.first { score.bar(atBeat: $0) >= bar } ?? rows.last
    }

    private func save() {
        // The song as it is now, so nothing else that changed meanwhile is lost.
        guard var song = app.library.songs.first(where: { $0.id == score.id }) else { return dismiss() }
        song.phraseEdits = editor.edits.isEmpty ? nil : editor.edits
        do {
            try app.saveImportedSong(song)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
