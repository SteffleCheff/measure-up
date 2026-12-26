import SwiftUI

/// What to practise of a song, picked in the practice settings.
struct PracticeSettings: Hashable {
    var bars: ClosedRange<Int>
    var hands: Hands
    /// Share of the score tempo. Only used in time.
    var tempo: Double
    /// In time the music keeps the beat and timing counts. At my pace (false) the music waits for each note.
    var inTime: Bool
    /// In time: metronome clicks during the passage. The count-in clicks always play.
    var click: Bool
    var view: SongView
    /// Starts the passage again when it ends.
    var repeats: Bool
    /// Plays the hand the learner is not practising.
    var playsOtherHand: Bool
    var guided = false

    static func lesson(_ score: Score, from bar: Int, hands: Hands, inTime: Bool = false) -> Self {
        var settings = saved(for: score)
        settings.guided = true
        settings.bars = bar...score.barCount
        settings.hands = hands
        settings.repeats = false
        settings.inTime = inTime
        settings.playsOtherHand = false
        return settings
    }
}

/// How the song is shown while practising.
enum SongView: String {
    case sheetMusic, fallingNotes
}

/// Plays a passage of a song on its sheet music. At my pace the cursor waits for the right notes.
/// In time the cursor moves on the beat and each note is marked on time, early, late or missed.
/// A song opens straight away with the choices kept for it. The practice settings open over it at any time:
/// opening them pauses the music, and new choices start the passage again and are kept for the next time.
struct SongPracticeView: View {
    let score: Score
    /// Whether the learner can change the settings. A skill test keeps the settings of its test.
    let isAdjustable: Bool
    private let firstID: Int?
    @State private var settings: PracticeSettings
    /// The choices the settings edit, taken over when they close.
    @State private var draft: PracticeSettings
    @State private var showsSettings = false

    @Environment(PianoSound.self) private var sound
    @Environment(NoteInput.self) private var input
    @Environment(MIDIManager.self) private var midi
    @Environment(MicrophoneListener.self) private var microphone
    @Environment(ProgressStore.self) private var progress
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dismiss) private var dismiss
    @AppStorage("song.showsKeyboard") private var prefersKeyboard = true
    @AppStorage("song.showsChords") private var showsChords = false
    @AppStorage("song.showsFingers") private var showsFingers = true
    @AppStorage("song.last") private var lastSongID = ""

    @State private var follower: ScoreFollower
    @State private var shortcuts = PianoShortcuts()
    @State private var hideHints: Bool?
    private var hintsHidden: Bool {
        guard settings.guided, !settings.inTime else { return false }
        if let hideHints { return hideHints }
        // The second line repeats the opening exactly. Let a clean first pass lead into recall.
        guard score.id == PilotPiece.starter, settings.bars.lowerBound == 1, let current = follower.current,
              (5...8).contains(score.bar(atBeat: current.start)) else { return false }
        return follower.wrongNotesByMoment.prefix(follower.currentIndex + 1).allSatisfy { $0 == 0 }
    }

    private var needsHelp: Bool {
        guard settings.guided, !settings.inTime, let current = follower.current, lastCorrection != nil else { return false }
        let count = follower.wrongNotesByMoment[follower.currentIndex]
        return count >= 2 || (count > 0 && earlier.previousHands == settings.hands.rawValue && earlier.previousInTime == false && earlier.previousMisses.contains(current.start))
    }
    @State private var lastCorrection: String?
    @State private var recorded = false
    @State private var earlier = PhraseMemory()

    private var pilot: PilotPiece? { settings.guided ? PilotPiece(score: score) : nil }
    @State private var player = ScorePlayer()
    /// Plays the hand the learner is not practising, in time with them.
    @State private var accompaniment = ScorePlayer()
    @State private var flashedNote: Int?
    /// In time only: the current run, its tempo (Slower lowers it), and the time the screen last showed.
    @State private var beatFollower: BeatFollower?
    @State private var tempo: Double
    @State private var beatNow = Date.now
    @State private var isLandscape = false
    /// How the last finished run went. With repeat on it stays while the next run plays.
    @State private var report: RunReport?
    /// While the learner practises the weak bars of a run: the practice they came from, to go back to.
    @State private var wholePassage: PracticeSettings?

    /// The song with the choices kept for it, which the learner can change.
    init(score: Score) {
        self.init(score: score, settings: .saved(for: score), isAdjustable: true)
    }

    init(score: Score, settings: PracticeSettings, isAdjustable: Bool = false, firstID: Int? = nil) {
        self.firstID = firstID
        // Choices kept from before, or bars picked for another hand, may leave the hand without notes.
        let settings = settings.playable(in: score)
        self.score = score
        self.isAdjustable = isAdjustable
        _settings = State(initialValue: settings)
        _draft = State(initialValue: settings)
        _follower = State(initialValue: ScoreFollower(score: score, bars: settings.bars, hands: settings.hands))
        _tempo = State(initialValue: settings.tempo)
    }

    /// The on-screen keyboard is the only input without a MIDI piano, so it can only be hidden with one.
    /// Falling notes need the keys they fall onto.
    /// Without a piano or the microphone the screen keys are the only way to play, so they stay whatever the setting.
    private var showsKeyboard: Bool { prefersKeyboard || !(midi.isConnected || microphone.isListening) || showsFallingNotes }
    private var showsFallingNotes: Bool { settings.view == .fallingNotes }

    var body: some View {
        VStack(spacing: 0) {
            if showsFallingNotes { fallingNotes } else { sheet }
            transport
            // Landscape has no height to spare for the report, so it covers the keys there.
            if let visibleReport, !(isOneRow && showsKeyboard) { reportCard(visibleReport) }
            if showsKeyboard {
                keyboard.overlay(alignment: .bottom) {
                    if let visibleReport, isOneRow { reportCard(visibleReport) }
                }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isLandscape = $0 }
        .stage()
        .navigationTitle(score.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { titleView } }
        .settingsButton()
        .sheet(isPresented: $showsSettings, onDismiss: applySettings) {
            SongSettingsView(score: score, settings: $draft)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-songPractice")
        .onNoteOn(startingAt: firstID) { handle($0) }
        .onRelease { shortcuts.release($0) }
        .onChange(of: midi.sources) { shortcuts.reset() }
        .task(id: follower.isFinished) {
            guard follower.isFinished, settings.repeats, !settings.inTime else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { restart() }
        }
        .onAppear {
            earlier = pilot?.memory() ?? PhraseMemory()
            // The screenshots and UI tests open a song by launch argument, with its settings open or not, and only once.
            guard isAdjustable, let screen = AppEnvironment.startScreen, screen == "song-setup" || screen == "song-practice" else { return }
            AppEnvironment.startScreen = nil
            if screen == "song-setup" { openSettings() }
        }
        .onDisappear {
            saveGuidedAttempt()
            player.stop()
            accompaniment.stop()
            stopBeat()
            microphone.expectedNotes = []
        }
        // In time, `followBeat` keeps the expected notes up to date.
        .onChange(of: settings.inTime ? [] : follower.expectedNotes(tempo: score.tempoMap()), initial: true) { _, notes in
            microphone.expectedNotes = notes
        }
        .task(id: beatFollower?.startDate) { await followBeat() }
        // Partial attempts leave a bookmark, but only finished runs count towards assessments.
        .onChange(of: follower.isFinished) { _, isFinished in
            guard isFinished, !settings.inTime else { return }
            recordRun(cleanBars: follower.cleanBars(in: score), tempo: nil)
            show(RunReport(bars: settings.bars, mistakes: follower.mistakes(in: score)))
        }
        .onChange(of: beatFollower?.isFinished == true) { _, isFinished in
            guard isFinished, let beatFollower else { return }
            recordRun(cleanBars: beatFollower.cleanBars(in: score), tempo: tempo)
            show(RunReport(bars: settings.bars, mistakes: beatFollower.mistakes(in: score), timing: beatFollower.summary))
        }
    }

    private func show(_ report: RunReport) {
        withAnimation(.easeOut(duration: 0.2)) { self.report = report }
    }

    /// Saves the run and the skills of the path it passes.
    private func recordRun(cleanBars: Set<Int>, tempo: Double?) {
        // shortcut: a run without a clean bar saves nothing, so the song still counts as unseen for reading. Keep a "played" mark if that gets abused.
        saveGuidedAttempt()
        if isAdjustable { lastSongID = score.id }
        let wasUnseen = progress.songBests(for: score.id).isEmpty
        progress.recordSongRun(songID: score.id, cleanBars: cleanBars, hands: settings.hands, tempo: tempo)
        progress.logRun(of: score, bars: settings.bars, hands: settings.hands, cleanBars: cleanBars, tempo: tempo)
        progress.recordPracticeDay()
        // A few weak bars, practised on their own, are not a test.
        guard wholePassage == nil else { return }
        progress.recordSkillPasses(PathProgress.skillsPassed(
            bySong: score, bars: settings.bars, hands: settings.hands, cleanBars: cleanBars, tempo: tempo,
            bests: progress.songBests(for: score.id), wasUnseen: wasUnseen, passed: Set(progress.skillsLastPassed.keys),
            otherBests: { progress.songBests(for: $0.id) }))
    }

    // MARK: Layout

    private var staffSpacing: CGFloat {
        if verticalSizeClass == .compact { 6.5 } else if horizontalSizeClass == .regular { isLandscape ? 8 : 10.5 } else { 7.5 }
    }

    private var isCompactHeight: Bool { verticalSizeClass == .compact }
    private var isOneRow: Bool { isCompactHeight || isLandscape }

    /// The title, and under it what is practised. Tapping that opens the practice settings: the one way in, which also
    /// says what is set.
    private var titleView: some View {
        VStack(spacing: 1) {
            Text(score.title).font(.system(.headline, design: .serif).bold()).foregroundStyle(Color.textPrimary).lineLimit(1)
            if isAdjustable {
                Button(action: openSettings) {
                    HStack(spacing: 3) {
                        Text(shortPassage)
                        Image(systemName: "chevron.down").imageScale(.small)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accent)
                    .lineLimit(1)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(passage)
                .accessibilityHint("Opens the practice settings")
                .accessibilityIdentifier("song-settings")
            } else {
                Text(shortPassage).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1)
            }
        }
    }

    /// "Bars 1 to 8, right hand, 60%", or "at my pace" instead of the tempo. VoiceOver reads it for the subtitle.
    private var passage: String {
        let bars = settings.bars.count == 1 ? "Bar \(settings.bars.lowerBound)" : "Bars \(settings.bars.lowerBound) to \(settings.bars.upperBound)"
        return "\(bars), \(handsName), \(settings.inTime ? "\(Int((tempo * 100).rounded()))%" : "at my pace")"
    }

    /// "Bars 1–8 · right hand · 60%": short enough for one line under the title.
    private var shortPassage: String {
        let bars = settings.bars.count == 1 ? "Bar \(settings.bars.lowerBound)" : "Bars \(settings.bars.lowerBound)–\(settings.bars.upperBound)"
        return ([bars, handsName] + (settings.inTime ? ["\(Int((tempo * 100).rounded()))%"] : [])).joined(separator: " · ")
    }

    private var handsName: String {
        switch settings.hands {
        case .right: "right hand"
        case .left: "left hand"
        case .both: "both hands"
        }
    }

    /// The buttons that play, between the music and the keys, where the hands already are. At my pace Listen and
    /// Restart sit at the two ends; in time the count-in fills the middle. With the microphone on, the last note it
    /// heard shows above them, so the learner sees it hears the piano.
    private var transport: some View {
        VStack(spacing: 6) {
            if let pilot, !settings.inTime, report == nil, let current = follower.current {
                let bar = score.bar(atBeat: current.start)
                let line = pilot.phrase(at: bar)
                let cue = needsHelp ? lastCorrection ?? line.title : line.title
                HStack {
                    Text(cue).font(.subheadline.weight(.medium))
                        .accessibilityIdentifier("pilot-cue")
                    Spacer()
                    Button(hintsHidden ? "Show hints" : "Hide hints") { hideHints = !hintsHidden }
                        .font(.subheadline).foregroundStyle(Color.accent)
                        .accessibilityIdentifier("pilot-hints")
                }
                .frame(maxWidth: 640)
            }
            if microphone.isListening {
                let heard = input.lastNoteOn.flatMap { $0.source == .microphone ? Note.name($0.note) : nil }
                Label(heard.map { "Heard \($0)" } ?? "Play a note", systemImage: "mic.fill")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(heard == nil ? Color.textSecondary : Color.onTime)
                    .lineLimit(1)
                    .accessibilityIdentifier("song-microphone")
            }
            if settings.repeats, let report {
                Text("Last time: \(report.title). \(report.sentence)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(isCompactHeight ? 1 : 2)
                    .accessibilityIdentifier("song-lastRun")
            }
            HStack(spacing: 10) {
                // In time on an iPhone the count-in needs the width, so Listen shows as its icon.
                if settings.inTime && horizontalSizeClass == .compact && !isOneRow {
                    listenButton.labelStyle(.iconOnly)
                } else {
                    listenButton.labelStyle(.titleAndIcon)
                }
                if settings.inTime {
                    Button { isBeatRunning ? stopBeat() : startBeat() } label: {
                        Label(isBeatRunning ? "Stop" : "Start with count-in", systemImage: isBeatRunning ? "stop.fill" : "metronome")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("song-beat")
                } else {
                    Spacer(minLength: 0)
                    Button("Restart", systemImage: "arrow.counterclockwise") { restart() }
                        .buttonStyle(.secondary)
                        .accessibilityIdentifier("song-restart")
                }
            }
            .frame(maxWidth: 640)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, isCompactHeight ? 12 : 16)
        // The sheet music keeps a margin under it, the falling notes run down to the keys.
        .padding(.top, showsFallingNotes ? 10 : 0)
        .padding(.bottom, isCompactHeight ? 6 : 10)
    }

    private var listenButton: some View {
        Button(player.isPlaying ? "Stop" : needsHelp ? "Hear change" : "Listen", systemImage: player.isPlaying ? "stop.fill" : "ear") {
            player.isPlaying ? player.stop() : listen()
        }
        .buttonStyle(.secondary)
        .disabled(isBeatRunning)
        .accessibilityIdentifier("song-listen")
    }

    /// The sheet music on a page of its own.
    private var sheet: some View {
        GrandStaffView(score: score, focusBars: settings.bars, hands: settings.hands, cursor: cursor, playedBefore: playedBefore,
                       wrongNote: showsKeyboard ? nil : flashedNote, marks: marks,
                       circledBars: Set(visibleReport?.weakBars ?? []), showsChords: showsChords, showsFingers: showsFingers && !hintsHidden,
                       spacing: staffSpacing)
            .padding(.horizontal, isCompactHeight ? 6 : 10)
            .padding(.vertical, isCompactHeight ? 4 : 10)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
            .overlay { if let countIn { countInLabel(countIn) } }
            .padding(.horizontal, isCompactHeight ? 12 : 16)
            .padding(.bottom, isCompactHeight ? 8 : 12)
    }

    /// Instead of the sheet music: the notes fall onto the keys, in the same width as the keyboard below.
    private var fallingNotes: some View {
        FallingNotesView(score: score, bars: settings.bars, focusHands: settings.hands, range: keyboardRange, showsFingers: showsFingers,
                         position: fallingPosition, timing: fallingTiming)
            .animation(fallingTiming == nil ? .easeOut(duration: 0.25) : nil, value: fallingPosition)
            .padding(.horizontal, 4)
            .overlay { if let countIn { countInLabel(countIn) } }
            .padding(.horizontal, isCompactHeight ? 12 : 16)
    }

    /// While music runs, listening or in time: its clock, so the notes fall smoothly on every screen refresh.
    private var fallingTiming: ScorePlayer.Timing? {
        if let timing = player.timing { return timing }
        guard isBeatRunning, let beatFollower, let start = beatFollower.date(ofBeat: 0) else { return nil }
        return ScorePlayer.Timing(start: start, firstBeat: beatFollower.firstBeat, tempo: beatFollower.tempo)
    }

    /// The beat at the keys while no music runs: the moment due, or where a run in time ended.
    private var fallingPosition: Double {
        if let playing = player.current { return playing.start }
        if settings.inTime {
            guard let beatFollower, let beat = beatFollower.beat(at: beatNow) else { return score.startBeat(ofBar: settings.bars.lowerBound) }
            return beatFollower.firstBeat + beat
        }
        return follower.current?.start ?? score.startBeat(ofBar: settings.bars.upperBound + 1)
    }

    /// A phone upright under the sheet music shows only the keys of the passage, so they stay big enough to tap.
    /// Otherwise the keys cover the whole song with both hands, like a piano, so falling notes of both hands fit.
    private var keyboardRange: ClosedRange<Int> {
        if horizontalSizeClass == .compact && !isLandscape && !showsFallingNotes {
            return PianoKeyboardView.compactRange(covering: score.events(inBars: settings.bars, hands: settings.hands).flatMap(\.midi))
        }
        return PianoKeyboardView.wideRange(covering: score.events.flatMap(\.midi))
    }

    private var keyboard: some View {
        let events = hintsHidden ? [] : targetMoment?.events ?? []
        return PianoKeyboardView(range: keyboardRange, targetNotes: hintsHidden ? [] : targetMoment?.notes ?? [], targetID: targetMoment?.start,
                                 leftHandNotes: Set(events.filter { $0.hand == .left }.flatMap(\.midi)),
                                 fingers: showsFingers ? fingers(of: events) : [:],
                                 wrongNotes: flashedNote.map { [$0] } ?? [], showLabels: true)
            .frame(height: isCompactHeight ? 68 : horizontalSizeClass == .regular ? (isLandscape ? 150 : 230) : 128)
            .padding(.horizontal, isCompactHeight ? 12 : 16)
            .padding(.bottom, 8)
    }

    private func countInLabel(_ count: Int) -> some View {
        let side: CGFloat = isCompactHeight ? 104 : 150
        return Text("\(count)")
            .font(.system(size: side * 0.6, weight: .regular, design: .serif).monospacedDigit())
            .foregroundStyle(Color.accent)
            .frame(width: side, height: side)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
            .accessibilityIdentifier("song-countIn")
    }

    private func reportCard(_ report: RunReport) -> some View {
        RunReportCard(report: report, shape: isCompactHeight ? .short : isOneRow ? .row : .column) { reportButtons(report) }
            .accessibilityIdentifier(settings.inTime ? "song-beatSummary" : "song-done")
    }

    /// The next step as the main button, and one other. Practising a few bars leads back to the passage they came from.
    private func reportButtons(_ report: RunReport) -> some View {
        // Under each other where "Practise bars 12 to 13" leaves no width for the other one.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { reportActions(report) }
            VStack(spacing: 8) { reportActions(report) }
        }
    }

    @ViewBuilder private func reportActions(_ report: RunReport) -> some View {
        if let wholePassage {
            let back = Button("Back to \(Self.barsName(wholePassage.bars))") { practise(wholePassage) }
                .accessibilityIdentifier("song-backToPassage")
            if report.reachesGoal {
                playAgainButton.buttonStyle(.secondary)
                back.buttonStyle(.primary)
            } else {
                back.buttonStyle(.secondary)
                playAgainButton.buttonStyle(.primary)
            }
        } else if let bars = report.practiceBars, isAdjustable {
            let practiceButton = Button("Practise \(Self.barsName(bars))") { practiseWeakBars(bars) }
                .accessibilityIdentifier("song-practiseBars")
            if report.reachesGoal {
                practiceButton.buttonStyle(.secondary)
                playAgainButton.buttonStyle(.primary)
            } else {
                playAgainButton.buttonStyle(.secondary)
                practiceButton.buttonStyle(.primary)
            }
        } else {
            if !settings.inTime {
                Button("Change settings") { isAdjustable ? openSettings() : dismiss() }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("song-changeSettings")
            } else if !report.reachesGoal && tempo > Self.slowestTempo {
                Button("Slower", systemImage: "tortoise") {
                    tempo = Self.slower(than: tempo)
                    startBeat()
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("song-slower")
            }
            playAgainButton.buttonStyle(.primary)
        }
    }

    private var playAgainButton: some View {
        Button("Play again", systemImage: "arrow.counterclockwise") { settings.inTime ? startBeat() : restart() }
            .accessibilityIdentifier("song-playAgain")
    }

    /// "bar 7" or "bars 7 to 8".
    private static func barsName(_ bars: ClosedRange<Int>) -> String {
        bars.count == 1 ? "bar \(bars.lowerBound)" : "bars \(bars.lowerBound) to \(bars.upperBound)"
    }

    // MARK: State

    /// The report with its buttons. With repeat on, the music goes on and `transport` says it in a line.
    private var visibleReport: RunReport? { settings.repeats ? nil : report }

    /// The hand the app can play for the learner when they practise only one.
    private var otherHand: Hands? {
        switch settings.hands {
        case .right: .left
        case .left: .right
        case .both: nil
        }
    }

    private var accompanyingHand: Hands? { settings.playsOtherHand ? otherHand : nil }

    private var isBeatRunning: Bool { beatFollower.map { !$0.isFinished } ?? false }

    /// The moment due now: the cursor jumps from note to note on the beat, so it always points at what to play.
    private var beatMoment: ScoreMoment? {
        guard let beatFollower, !beatFollower.isFinished, let beat = beatFollower.beat(at: beatNow) else { return nil }
        return beatFollower.moments.last { $0.start - beatFollower.firstBeat <= beat } ?? beatFollower.moments.first
    }

    /// What the screen shows of the beat at `date`: the moment due and the count-in click.
    private func beatDisplay(at date: Date) -> [Double?] {
        guard let beatFollower, let beat = beatFollower.beat(at: date) else { return [] }
        let moment = beatFollower.moments.last { $0.start - beatFollower.firstBeat <= beat }?.start
        let clicks = beat < 0 ? Double(beatFollower.clicks.filter { $0.at <= date }.count) : nil
        return [moment, clicks]
    }

    /// The count-in click heard last, while the passage has not started.
    private var countIn: Int? {
        guard isBeatRunning, let beatFollower, let beat = beatFollower.beat(at: beatNow), beat < 0 else { return nil }
        let count = beatFollower.clicks.filter { $0.at <= beatNow }.count
        return count > 0 ? count : nil
    }

    private var marks: [Double: BeatFollower.Mark] {
        guard let beatFollower else { return [:] }
        return Dictionary(uniqueKeysWithValues: zip(beatFollower.moments, beatFollower.marks).compactMap { moment, mark in mark.map { (moment.start, $0) } })
    }

    private var cursor: Double? {
        if let playing = player.current { return playing.start }
        return settings.inTime ? beatMoment?.start : follower.current?.start
    }

    private var playedBefore: Double? {
        if player.isPlaying { return player.current?.start }
        guard !settings.inTime else { return nil }
        return follower.current?.start ?? .infinity
    }

    private var targetMoment: ScoreMoment? {
        player.current ?? (settings.inTime ? beatMoment : follower.current)
    }

    /// A finger in the score belongs to a single note; a chord event has no one finger per key.
    private func fingers(of events: [ScoreEvent]) -> [Int: Int] {
        Dictionary(events.compactMap { event in event.finger.flatMap { finger in event.midi.count == 1 ? (event.midi[0], finger) : nil } },
                   uniquingKeysWith: { first, _ in first })
    }

    // MARK: Actions

    /// Pauses the music and opens the settings on the choices of now.
    private func openSettings() {
        player.stop()
        stopBeat()
        draft = settings
        showsSettings = true
    }

    /// New choices are kept for the song and start the passage again with them. The same choices leave the practice as it was.
    private func applySettings() {
        guard isAdjustable, draft != settings else { return }
        saveGuidedAttempt()
        draft.save(for: score)
        practise(draft)
    }

    /// Starts over with other settings, without keeping them for the song.
    private func practise(_ settings: PracticeSettings) {
        clearAttempt()
        player.stop()
        accompaniment.stop()
        withAnimation(.easeOut(duration: 0.2)) {
            self.settings = settings
            tempo = settings.tempo
            beatFollower = nil
            flashedNote = nil
            report = nil
            wholePassage = nil
            follower = ScoreFollower(score: score, bars: settings.bars, hands: settings.hands)
        }
    }

    /// Only the bars that went wrong, a step slower in time. The choices kept for the song stay as they are.
    private func practiseWeakBars(_ bars: ClosedRange<Int>) {
        var whole = settings
        whole.tempo = tempo
        var part = whole
        part.bars = bars
        if part.inTime { part.tempo = Self.slower(than: tempo) }
        practise(part)
        wholePassage = whole
        if part.inTime { startBeat() }
    }

    static let slowestTempo = 0.4

    /// One tenth slower, rounded so repeated steps land on 0.5 and 0.4, not 0.39999.
    static func slower(than tempo: Double) -> Double {
        max(slowestTempo, ((tempo - 0.1) * 10).rounded() / 10)
    }

    /// At my pace there is no tempo to use, so the music plays at its own speed.
    private func listen() {
        if needsHelp {
            // Include the approach and the resolution, even when the change crosses a bar line.
            let i = follower.currentIndex
            let notes = follower.moments
            let start = notes[max(0, i - 1)].start
            let end = i + 2 < notes.count ? notes[i + 2].start : score.startBeat(ofBar: settings.bars.upperBound + 1)
            player.play(score, bars: settings.bars, hands: settings.hands, beats: start..<end, tempo: 0.65, sound: sound)
            return
        }
        player.play(score, bars: settings.bars, hands: accompanyingHand == nil ? settings.hands : .both,
                    tempo: settings.inTime ? tempo : 1, sound: sound)
    }

    private func restart() {
        saveGuidedAttempt()
        clearAttempt()
        player.stop()
        accompaniment.stop()
        withAnimation(.easeOut(duration: 0.2)) {
            follower.restart()
            flashedNote = nil
            if !settings.repeats { report = nil }
        }
    }

    private func startBeat() {
        clearAttempt()
        player.stop()
        stopBeat()
        let moments = ScoreMoment.moments(in: score, bars: settings.bars, hands: settings.hands)
        // Nothing to play for the picked hand in these bars, so there is no run to start.
        guard !moments.isEmpty else { return }
        let tempoMap = score.tempoMap(share: tempo)
        let follower = BeatFollower(moments: moments, tempo: tempoMap, barLengths: settings.bars.map(score.beatsPerBar(ofBar:)),
                                    clickLengths: settings.bars.map { score.clickLength(ofBar: $0, tempo: tempoMap) }, firstBeat: score.startBeat(ofBar: settings.bars.lowerBound))
        // A short lead lets the audio engine start before the first click is due.
        follower.start(at: .now + 0.3)
        sound.playClicks(settings.click ? follower.clicks : follower.clicks.filter { $0.at < follower.date(ofBeat: 0)! })
        if let accompanyingHand {
            accompaniment.play(score, bars: settings.bars, hands: accompanyingHand, tempo: tempo,
                               delay: 0.3 + follower.beatsPerBar * follower.secondsPerBeat, sound: sound)
        }
        withAnimation(.easeOut(duration: 0.2)) { beatFollower = follower }
    }

    private func stopBeat() {
        accompaniment.stop()
        if isBeatRunning { sound.stopAll() }
        // At my pace there is no run to stop, and the report stays.
        if beatFollower != nil, !settings.repeats { report = nil }
        beatFollower = nil
    }

    /// Runs while a run in time is on screen; SwiftUI cancels it when the run is replaced or the screen goes away.
    private func followBeat() async {
        while let beatFollower, !beatFollower.isFinished, !Task.isCancelled {
            let now = Date.now
            beatFollower.update(at: now)
            microphone.expectedNotes = beatFollower.expectedNotes(at: now)
            // The screen shows the moment due and the count-in from `beatNow`, so only set it when one of them changes:
            // every set redraws the whole screen, keyboard included. The falling notes keep their own smooth clock.
            if beatDisplay(at: now) != beatDisplay(at: beatNow) { beatNow = now }
            try? await Task.sleep(for: .milliseconds(10))
        }
        beatNow = .now
        if settings.inTime, !Task.isCancelled { microphone.expectedNotes = [] }
        // Long enough to look at the marks before the next run.
        guard settings.repeats, beatFollower?.isFinished == true else { return }
        try? await Task.sleep(for: .seconds(3))
        if !Task.isCancelled { startBeat() }
    }

    /// At my pace: once the learner played a moment, the other hand plays up to their next one at the music's own speed.
    /// shortcut: other-hand notes before the learner's first moment are not played; fine while passages start on a bar.
    private func accompanyOnwards(from beat: Double, hand: Hands) {
        let end = follower.current?.start ?? score.startBeat(ofBar: settings.bars.upperBound + 1)
        accompaniment.play(score, bars: settings.bars, hands: hand, beats: beat..<end, tempo: 1, sound: sound)
    }

    private func clearAttempt() {
        recorded = false
        lastCorrection = nil
        earlier = pilot?.memory() ?? PhraseMemory()
    }

    /// Keep a position within the piece even when someone puts the piano away mid-session.
    /// Never treat reaching the end of the clock alone as playing the notes.
    private func saveGuidedAttempt() {
        guard !recorded, let pilot, wholePassage == nil, settings.bars.upperBound == score.barCount,
              settings.hands == .both || (pilot.melodyFirst && settings.hands == .right) else { return }
        let through: Int
        let misses: Set<Double>
        if settings.inTime {
            guard let beatFollower, beatFollower.isFinished, beatFollower.summary.closeFraction >= 0.8 else { return }
            through = settings.bars.upperBound
            misses = Set(beatFollower.moments.indices.compactMap { i in
                beatFollower.marks[i] == .missed || beatFollower.wrongNotesByMoment[i] > 0 ? beatFollower.moments[i].start : nil
            })
        } else {
            guard follower.currentIndex > 0 else { return }
            let played = follower.moments[follower.currentIndex - 1]
            through = score.bar(atBeat: played.start)
            misses = Set(follower.moments.indices.compactMap { i in
                follower.wrongNotesByMoment[i] > 0 ? follower.moments[i].start : nil
            })
        }
        var memory = earlier
        let nextBar = settings.inTime ? nil : follower.current.map { score.bar(atBeat: $0.start) }
        memory.record(piece: pilot, through: through, hands: settings.hands, misses: misses,
                      from: settings.bars.lowerBound, nextBar: nextBar, inTime: settings.inTime)
        pilot.save(memory)
        recorded = true
    }

    private func handle(_ noteOn: NoteInput.NoteOn) {
        let paused = report != nil && !settings.repeats && !showsSettings && !player.isPlaying && !isBeatRunning
        if let command = shortcuts.command(for: noteOn, score: score, isPaused: paused, input: input) {
            switch command {
            case .listen: listen()
            case .retry: settings.inTime ? startBeat() : restart()
            }
            return
        }
        guard !showsSettings, !(player.isPlaying && noteOn.source == .microphone) else { return }
        let note = noteOn.note
        if paused, settings.guided, !settings.inTime, noteOn.source == .midi,
           follower.moments.first?.notes.contains(note) == true {
            restart()
        }
        let wrongNote: Int?
        if settings.inTime {
            guard let beatFollower, !beatFollower.isFinished else { return }
            beatFollower.noteOn(note, at: noteOn.time)
            wrongNote = beatFollower.lastWrongNote
        } else {
            guard !follower.isFinished else { return }
            player.stop()
            let played = follower.current
            withAnimation(.easeOut(duration: 0.2)) { follower.noteOn(note, held: noteOn.held, at: noteOn.time) }
            wrongNote = follower.lastWrongNote
            lastCorrection = nil
            if let played, wrongNote == note, noteOn.source != .microphone, played.notes.count == 1, let expected = played.notes.first {
                lastCorrection = "You played \(Note.name(note)). Try \(Note.name(expected))."
            }
            if let accompanyingHand, let played, follower.current != played {
                accompanyOnwards(from: played.start, hand: accompanyingHand)
            }
        }
        guard wrongNote == note else { return }
        flashedNote = note
        Haptics.tap()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if flashedNote == note { flashedNote = nil }
        }
    }
}

