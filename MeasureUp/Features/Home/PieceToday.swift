import SwiftUI

/// The highlighted phrase tells the learner where to begin. Playing can carry on to the end.
struct PieceToday: View {
    let piece: PilotPiece
    let memory: PhraseMemory
    let zoomSpace: Namespace.ID
    let isCovered: Bool
    let begin: (PracticeSettings, Int?) -> Void
    @Environment(MIDIManager.self) private var midi
    let lesson: (String) -> Void

    @Environment(PianoSound.self) private var sound
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var player = ScorePlayer()
    @State private var selectedBar: Int?
    @State private var playThrough = false

    private var score: Score { piece.score }
    private var start: Int { selectedBar ?? memory.start }
    private var phrase: PilotPhrase { piece.phrase(at: selectedBar ?? memory.revisit ?? start) }
    private var hands: Hands { piece.melodyFirst && !memory.melodyPlayed ? .right : .both }
    private var returning: Bool { selectedBar == nil && memory.lastVisit.map { !Calendar.current.isDateInToday($0) } == true }

    private var recall: Bool { returning && memory.completed && memory.revisit == nil && start == 1 && !playThrough }

    private var focus: String {
        if recall { return "What comes back today?" }
        if selectedBar == nil, let revisit = memory.revisit { return "Join into bar \(revisit)" }
        if selectedBar == nil, memory.completed, start == 1 { return "Play the whole piece" }
        if start == 1, piece.melodyFirst, memory.melodyPlayed { return "Add the left hand" }
        return phrase.title
    }

    private var cue: String {
        if recall { return "Try the opening before you listen. The score stays visible and you can bring back the hints at any time." }
        if selectedBar == nil, let revisit = memory.revisit {
            return "Bar \(revisit) took a few tries. Start at bar \(start) and carry the beat through the change."
        }
        if selectedBar == nil, memory.completed, start == 1 { return "Try a continuous take. Keep going if a note slips." }
        if start == 1, piece.melodyFirst, memory.melodyPlayed { return piece.addHandCue }
        if returning { return "See what comes back before listening. " + phrase.cue }
        return phrase.cue
    }

    private var opening: ScoreMoment? {
        ScoreMoment.moments(in: score, bars: start...phrase.bars.upperBound, hands: hands).first
    }

    private func launch(firstID: Int? = nil) {
        player.stop()
        var settings = PracticeSettings.lesson(score, from: start, hands: hands, inTime: playThrough)
        settings.recall = recall
        if recall { settings.view = .sheetMusic }
        begin(settings, firstID)
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 10)
                    Text(score.title).font(.system(.largeTitle, design: .serif).weight(.medium))
                        .multilineTextAlignment(.center).accessibilityIdentifier("pilot-title")
                    HStack(spacing: 16) {
                        Menu {
                            ForEach(piece.phrases, id: \.bars.lowerBound) { p in
                                Button("\(p.bars.lowerBound)–\(p.bars.upperBound)   \(p.title)") {
                                    player.stop()
                                    selectedBar = p.bars.lowerBound
                                }
                            }
                        } label: {
                            Label("From bar \(start)", systemImage: "chevron.down")
                        }
                        .accessibilityIdentifier("pilot-phrase")
                        Button(player.isPlaying ? "Stop" : "Listen", systemImage: player.isPlaying ? "stop.fill" : "ear") {
                            if player.isPlaying { player.stop() }
                            else { player.play(score, bars: start...phrase.bars.upperBound, hands: hands, sound: sound) }
                        }
                        .accessibilityIdentifier("pilot-listen")
                    }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.accent).frame(minHeight: 44)
                    let width = sizeClass == .regular ? 4 : 2
                    let playingBar = player.current.map { score.bar(atBeat: $0.start) } ?? start
                    let first = start + max(0, playingBar - start) / width * width
                    PhraseStaff(score: score, bars: first...min(score.barCount, first + width - 1), hands: hands, cursor: player.current?.start)
                        .frame(height: sizeClass == .regular ? 220 : 155)
                        .matchedTransitionSource(id: "pilot", in: zoomSpace)
                    Color.clear.frame(height: sizeClass == .regular ? 32 : 12)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(focus).font(.system(.title2, design: .serif).weight(.semibold))
                            .accessibilityIdentifier("pilot-focus")
                        Text(cue).foregroundStyle(Color.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(TodayItem.thing(phrase.skill).title)
                    .accessibilityIdentifier("home-next")
                    .padding(.bottom, 16)
                    if midi.isConnected, !playThrough, let first = opening?.notes.min() {
                        Text("Or play \(Note.name(first)) to begin").font(.footnote).foregroundStyle(Color.textSecondary).padding(.bottom, 8)
                    }
                    Button {
                        launch()
                    } label: {
                        Text(playThrough ? "Play through in time" : start == 1 ? "Play at my pace" : "Play from bar \(start)").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.primary).accessibilityIdentifier("pilot-start")
                    HStack {
                        let name = TodayItem.thing(phrase.skill).title
                        Button { player.stop(); lesson(phrase.skill) } label: {
                            Label(name, systemImage: "book.closed")
                        }
                        .accessibilityLabel(name + ", open lesson").accessibilityIdentifier("today-thing:" + phrase.skill)
                        .matchedTransitionSource(id: "pilot-lesson", in: zoomSpace)
                        Spacer()
                        Button(playThrough ? "At my pace" : "In time", systemImage: playThrough ? "hand.raised" : "metronome") { playThrough.toggle() }
                    }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.accent).frame(minHeight: 48)
                    Spacer(minLength: 4)
                }
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: 660, minHeight: geo.size.height)
                .padding(.horizontal, 22)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onNoteOn { note in
            guard note.source == .midi, !isCovered, !playThrough, !player.isPlaying,
                  opening?.notes.contains(note.note) == true else { return }
            launch(firstID: note.id)
        }
        .onChange(of: isCovered) { if isCovered { player.stop() } }
        .onChange(of: memory) { selectedBar = nil }
        .onDisappear { player.stop() }
    }
}
