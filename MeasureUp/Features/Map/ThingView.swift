import SwiftUI

/// The page of one thing to learn: why and how, its phrase on the staff and the keys, the five steps, and one button for
/// what to do now. What that is comes from `ThingGuide`.
struct ThingView: View {
    let id: Thing.ID
    @Environment(\.library) private var library
    @Environment(PathModel.self) private var path
    @Environment(ProgressStore.self) private var progress
    @Environment(PianoSound.self) private var sound
    @Environment(NoteInput.self) private var input
    @Environment(MicrophoneListener.self) private var microphone
    @Environment(MIDIManager.self) private var midi
    @AppStorage("song.last") private var lastSongID = ""
    @AppStorage("practice.goal") private var goalID = ""
    private var currentID: Score.ID { goalID }
    @State private var player = ScorePlayer()
    @State private var play: MapPlay?
    /// While the learner plays the phrase: which step it is for, and the notes to play.
    @State private var tryStep: LearningStep?
    @State private var follower: ScoreFollower?
    @State private var wrongNote: Int?
    @State private var message: String?
    /// The learner said "I know this already": the page goes straight to the practice.
    @State private var provesIt = false
    @State private var width: CGFloat = 0

    private static let phraseID = "phrase"

    var body: some View {
        Group {
            if let thing = path.map.thing(id) {
                let guide = ThingGuide(thing: thing, plays: progress.plays, songs: path.songs, states: path.states, preferredSong: currentID)
                page(guide)
            } else {
                Color.clear
            }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .mapCover($play)
        .onNoteOn(perform: hear)
        .onChange(of: play == nil) { if play == nil { refresh() } }
        .onDisappear { stopPlaying() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-thing")
    }

    private func page(_ guide: ThingGuide) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(guide.thing.title).font(.screenTitle).foregroundStyle(Color.textPrimary)
                            Text("Stage \(guide.thing.stage) · \(guide.thing.area.title)")
                                .font(.subheadline).foregroundStyle(Color.textSecondary)
                            if let state = guide.progress.stateText {
                                Text(state).font(.subheadline.weight(.medium)).foregroundStyle(Color.accent)
                            }
                            if guide.progress.isLearned, !guide.progress.proof.isEmpty {
                                Text(guide.progress.proof.map { "\($0.title), \($0.date.formatted(.dateTime.day().month(.wide)))" }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                                    .accessibilityIdentifier("thing-proof")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if guide.demo != nil, tryStep == nil {
                            PlayButton(isPlaying: player.isPlaying, label: "Hear it") {
                                player.isPlaying ? player.stop() : start(.hear, guide: guide)
                            }
                            .accessibilityIdentifier("thing-hear")
                        }
                    }
                    Text(guide.thing.why).font(.system(.title3, design: .serif)).foregroundStyle(Color.textPrimary)
                    if let passage = guide.goalPassage {
                        goalPractice(passage.piece, bars: passage.bars, cue: passage.cue)
                    }
                    if guide.how != guide.thing.why {
                        Text(guide.how).foregroundStyle(Color.textPrimary).lineSpacing(3)
                    }
                    if let demo = guide.demo { phrase(demo, showsNames: guide.thing.stage <= 2).id(Self.phraseID) }
                    if !midi.isConnected, guide.practices.contains(where: { if case .game(.touch, _) = $0 { true } else { false } }) {
                        Label("The practice needs a connected piano. Only that tells how hard a key goes down and when the pedal moves.", systemImage: "pianokeys")
                            .font(.footnote).foregroundStyle(Color.textSecondary)
                    }
                    if !guide.practices.isEmpty {
                        exercises(guide)
                    }
                    DisclosureGroup("How this skill is learned") {
                        steps(guide).padding(.top, 8)
                    }
                    .foregroundStyle(Color.textPrimary)
                    .tint(.accent)
                    .accessibilityIdentifier("thing-steps")
                }
                .padding(20)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) { if message != nil || !guide.isAtRest { footer(guide) } }
            .onChange(of: tryStep) { if tryStep != nil { withAnimation { proxy.scrollTo(Self.phraseID, anchor: .top) } } }
        }
    }

    private func goalPractice(_ piece: PilotPiece, bars: ClosedRange<Int>, cue: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let location = bars.count == 1 ? "Bar \(bars.lowerBound)" : "Bars \(bars.lowerBound)–\(bars.upperBound)"
            Text("\(piece.score.title) · \(location)").font(.headline).foregroundStyle(Color.textPrimary)
            if let cue { Text(cue).foregroundStyle(Color.textSecondary) }
            Button {
                stopPlaying()
                message = nil
                var settings = PiecePlan(piece: piece, memory: piece.memory(), selectedBar: bars.lowerBound).settings
                // A melody-first piece still needs both hands when practising its accompaniment.
                if ["first-chords", "both-staves", "chords-under-tune", "inversions-accompany"].contains(id) {
                    settings.hands = .both
                }
                play = .song(piece.score, settings)
            } label: {
                Label("Practise from bar \(bars.lowerBound)", systemImage: "chevron.right")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("thing-goal-practice")
        }
    }

    // MARK: The phrase

    private func phrase(_ demo: Score, showsNames: Bool) -> some View {
        let hasBass = demo.events.contains { $0.hand == .left }
        var staff = GrandStaffView(score: demo, cursor: follower?.current?.start ?? player.current?.start, playedBefore: follower?.current?.start,
                                   wrongNote: wrongNote, showsBass: hasBass, spacing: 9)
        // A single staff has no brace, so it starts at the edge of the text.
        let outset = hasBass ? 0 : staff.spacing
        let staffWidth = max(width, 280) + outset
        staff.spacing = staff.fittingSpacing(width: staffWidth)
        return VStack(spacing: 0) {
            staff
                .frame(height: staff.fullHeight(width: staffWidth))
                .padding(.leading, -outset)
                .allowsHitTesting(false)
                .padding(.bottom, 8)
            PianoKeyboardView(range: Self.keys(covering: demo.events.flatMap(\.midi)),
                              targetNotes: lit(demo, hand: .right), targetID: follower?.current?.start ?? player.current?.start,
                              leftHandNotes: lit(demo, hand: .left), fingers: fingers(demo),
                              wrongNotes: wrongNote.map { [$0] } ?? [], showLabels: showsNames,
                              // Otherwise a finger on the keys scrolls the page.
                              isInteractive: tryStep != nil)
                .frame(height: 120)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// The notes on the keys: those to play or heard now, else a short melody as a whole, or the first chord.
    private func shown(_ demo: Score) -> [ScoreEvent] {
        if let current = follower?.current ?? player.current { return current.events }
        let moments = ScoreMoment.moments(in: demo, bars: 1...demo.barCount, hands: .both)
        let isShortMelody = moments.allSatisfy { $0.notes.count == 1 } && Set(moments.flatMap(\.notes)).count <= 8
        return isShortMelody ? demo.events : moments.first?.events ?? []
    }

    /// From the lowest key of the phrase, at least ten white keys, so no half of the keyboard stays empty.
    private static func keys(covering notes: [Int]) -> ClosedRange<Int> {
        let lowest = notes.min() ?? 60, low = Note.isBlack(lowest) ? lowest - 1 : lowest
        let highest = max(notes.max() ?? 76, low + 16)
        return low...(Note.isBlack(highest) ? highest + 1 : highest)
    }

    private func lit(_ demo: Score, hand: ScoreEvent.Hand) -> Set<Int> {
        let events = shown(demo)
        // The keyboard lights every target key, and draws those of the left hand in blue.
        return Set((hand == .left ? events.filter { $0.hand == .left } : events).flatMap(\.midi))
    }

    private func fingers(_ demo: Score) -> [Int: Int] {
        Dictionary(shown(demo).compactMap { event in event.finger.flatMap { finger in event.midi.first.map { ($0, finger) } } }) { first, _ in first }
    }

    // MARK: Practice and progress

    private func exercises(_ guide: ThingGuide) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Practise \(guide.thing.nameInSentence)")
                .font(.headline).foregroundStyle(Color.textPrimary)
                .padding(.bottom, 6)
            ForEach(guide.practices) { practice in
                Button { start(.practise(practice), guide: guide) } label: {
                    HStack {
                        Text(practice.title).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        if guide.passed.contains(practice.id) {
                            Label("Passed", systemImage: "checkmark").foregroundStyle(Color.textSecondary)
                        } else {
                            Image(systemName: "chevron.right").fontWeight(.semibold).foregroundStyle(Color.textSecondary).accessibilityHidden(true)
                        }
                    }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("practice-\(practice.id)")
                Divider()
            }
        }
    }

    private func steps(_ guide: ThingGuide) -> some View {
        VStack(spacing: 0) {
            ForEach(LearningStep.allCases, id: \.self) { step in
                let isNext = guide.progress.next == step
                let look: MapHead.Look = guide.progress.done.contains(step) ? .full : isNext ? .next : .open
                if step == .use, let piece = guide.piece {
                    NavigationLink(value: MapPage.song(piece.score.id)) {
                        MapRow(look: look, title: step.title, detail: "\(piece.score.title), \(SongDistance.text(for: piece.bars, of: piece.score.barCount).lowercased())",
                               value: "Open", isStrong: isNext)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("thing-use")
                } else {
                    MapRow(look: look, title: step.title, detail: detail(step, guide: guide), isStrong: isNext)
                }
                if step != .show { Divider() }
            }
        }
    }

    private func detail(_ step: LearningStep, guide: ThingGuide) -> String {
        switch step {
        case .see: guide.demo == nil ? "Read how it works" : "Read how it works and hear it"
        case .attempt: "At your piano, as slowly as you like"
        case .practise:
            guide.practices.isEmpty ? (guide.demo == nil ? "On your own, until it feels easy" : "Play the phrase without mistakes")
                : guide.practices.count == 1 ? "Until you pass it" : "\(guide.passed.count) of \(guide.practices.count) passed"
        case .use: "When a piece you play has it"
        case .show:
            switch guide.progress.state {
            case .resting(let day) where day > .now: "From \(day.formatted(.dateTime.day().month(.wide))), so it stays"
            case .due: "It has been a while. Play it once to keep it."
            case .learned: "Learned"
            default: "\(PathTuning.showAgainDays) days later, so it stays"
            }
        }
    }

    // MARK: What to do now

    private func footer(_ guide: ThingGuide) -> some View {
        // A learner who knows it already goes straight to the practice.
        let action = provesIt && !guide.progress.isKnown ? guide.practise : guide.action()
        return VStack(spacing: 8) {
            if let message {
                Text(message).font(.subheadline).foregroundStyle(Color.textPrimary).multilineTextAlignment(.center)
                    .accessibilityIdentifier("thing-message")
            }
            if tryStep != nil {
                Button { stopPlaying() } label: { Text("Stop").frame(maxWidth: .infinity) }.buttonStyle(.secondary)
                    .accessibilityIdentifier("thing-stop")
            } else {
                if let title = title(action, guide: guide) {
                    Button { start(action, guide: guide) } label: { Text(title).frame(maxWidth: .infinity) }
                        .buttonStyle(.primary)
                        .accessibilityIdentifier("thing-main")
                }
                if !guide.progress.isKnown, !provesIt {
                    Button("I know this already") {
                        provesIt = true
                        start(guide.practise, guide: guide)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.textPrimary)
                    .frame(minHeight: 36)
                    .accessibilityIdentifier("thing-known")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(Color.appBackground)
        .overlay(alignment: .top) { Divider() }
    }

    /// nil when there is nothing to do now. A main button always says what happens.
    private func title(_ action: ThingGuide.Action, guide: ThingGuide) -> String? {
        switch action {
        case .hear: player.isPlaying ? nil : "Hear it"
        case .play(let step): step == .attempt ? "Try it" : step == .show ? "Show it again" : "Play it without mistakes"
        case .practise: guide.progress.isKnown ? "Show it again" : "Practise it"
        case .use(_, let bars): "Play \(SongDistance.text(for: Array(bars), of: guide.piece?.score.barCount ?? 0).lowercased()) in time"
        case .confirm(let step):
            switch step {
            case .see: "I have read it"
            case .attempt: "I tried it"
            case .show: "I can still do it"
            default: "I practised it"
            }
        case .wait, .nothing: nil
        }
    }

    private func start(_ action: ThingGuide.Action, guide: ThingGuide) {
        stopPlaying()
        message = nil
        switch action {
        case .hear:
            guard let demo = guide.demo else { return }
            player.play(demo, bars: 1...demo.barCount, hands: .both, sound: sound) {
                if !progress.hasDone(.see, of: id) { log(.see) }
            }
        case .play(let step):
            guard let demo = guide.demo else { return }
            tryStep = step
            follower = ScoreFollower(score: demo, bars: 1...demo.barCount, hands: .both)
            message = "Play the lit keys. The music waits for you."
            listen(for: demo)
        case .practise(let practice):
            play = MapPlay(practice)
        case .use(let songID, let bars):
            guard let song = path.song(songID)?.score else { return }
            var settings = PracticeSettings.saved(for: song)
            // In time, because only a run in time shows that the thing holds in a piece.
            settings.bars = bars
            settings.hands = .both
            settings.inTime = true
            settings.tempo = max(settings.tempo, PathTuning.songTempo)
            play = .song(song, settings)
        case .confirm(let step):
            log(step)
        case .wait, .nothing:
            break
        }
    }

    // MARK: Playing the phrase

    private func hear(_ noteOn: NoteInput.NoteOn) {
        guard let follower, let tryStep, let demo = path.map.thing(id).flatMap({ LearningSteps.steps(for: $0.id)?.demo?.score(id: "thing-\($0.id)", title: $0.title) }) else { return }
        withAnimation(.easeOut(duration: 0.15)) { follower.noteOn(noteOn.note, held: noteOn.held, at: noteOn.time) }
        listen(for: demo)
        if follower.lastWrongNote == noteOn.note {
            wrongNote = noteOn.note
            Haptics.tap()
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                if wrongNote == noteOn.note { wrongNote = nil }
            }
        }
        guard follower.isFinished else { return }
        if ThingGuide.isGoodEnough(follower.wrongNotesByMoment, for: tryStep) {
            stopPlaying()
            message = "That was it."
            log(tryStep)
        } else {
            follower.restart()
            listen(for: demo)
            message = "Nearly. Play it once more, without wrong keys."
        }
    }

    /// The microphone hears better when it knows what to expect.
    private func listen(for demo: Score) { microphone.expectedNotes = follower?.expectedNotes(tempo: demo.tempoMap()) ?? [] }

    private func stopPlaying() {
        player.stop()
        if follower != nil { microphone.expectedNotes = [] }
        follower = nil
        tryStep = nil
        wrongNote = nil
    }

    // MARK: Results

    private func log(_ step: LearningStep) {
        progress.logStep(step, of: id)
        progress.recordPracticeDay()
        refresh()
    }

    private func refresh() {
        path.refresh(songs: library.songs, progress: progress, lastSongID: currentID.isEmpty ? lastSongID : currentID)
        guard provesIt, path.states[id]?.isKnown == true else { return }
        provesIt = false
        if path.states[id]?.isLearned == false {
            message = "Practised. It counts after clean days \(PathTuning.showAgainDays) days apart."
        }
    }
}

private extension ProgressStore {
    func hasDone(_ step: LearningStep, of thing: Thing.ID) -> Bool { plays.contains { $0.item == step.key(for: thing) } }
}
