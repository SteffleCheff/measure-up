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
    var recall = false
    var withoutHints = false
    var returnBars: ClosedRange<Int>?
    var returnTempo: Double?

    nonisolated static let slowestTempo = 0.4

    /// One tenth slower, rounded so repeated steps land on 0.5 and 0.4, not 0.39999.
    nonisolated static func slower(than tempo: Double) -> Double {
        max(slowestTempo, ((tempo - 0.1) * 10).rounded() / 10)
    }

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
    private var onSave: ((PhraseMemory) -> Void)?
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
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("teacher.showInspector") private var showInspector = false
    @AppStorage("song.showsChords") private var showsChords = false
    @AppStorage("song.showsFingers") private var showsFingers = true
    @AppStorage("teacher.adaptHints") private var adaptHints = true
    @AppStorage("song.last") private var lastSongID = ""

    @State private var follower: ScoreFollower
    @State private var shortcuts = PianoShortcuts()
    @State private var hideHints: Bool?
    @State private var showNoteNames = false
    private var hintsHidden: Bool {
        guard settings.guided, !settings.inTime else { return false }
        if let hideHints { return hideHints }
        // The second line repeats the opening exactly. Let a clean first pass lead into recall.
        guard adaptHints, score.id == PilotPiece.starter, settings.bars.lowerBound == 1, let current = follower.current,
              (5...8).contains(score.bar(atBeat: current.start)) else { return false }
        return follower.wrongNotesByMoment.prefix(follower.currentIndex + 1).allSatisfy { $0 == 0 }
    }

    private var needsHelp: Bool {
        guard settings.guided, !settings.inTime, follower.current != nil, lastCorrection != nil else { return false }
        let count = follower.wrongNotesByMoment[follower.currentIndex]
        return PracticeTeacher.hint(wrong: count, microphone: heardMicrophone, timed: settings.inTime)
    }
    @State private var decision: TeachingDecision?
    /// The offer on the result card, with what "Not now" needs to suggest the ordinary next step.
    @State private var offer: (place: Place, run: TeacherRun, previous: TeacherRun?)?
    /// The takes with the beat so far, the one just finished last. Empty when `BeatTeacher` says nothing about it.
    @State private var beatRuns: [BeatTeacher.Run] = []
    /// Whether this result card has shown an offer. Its caption then names the passage only.
    @State private var offered = false
    @State private var inspecting = false
    @State private var flow = PhraseFlow()
    @State private var traces: [TeacherTrace] = []
    @State private var inputName: String?
    @State private var heardMicrophone = false
    @State private var usedHints = false
    @State private var evidence = ""
    @State private var lastCorrection: String?
    @State private var recorded = false
    @State private var earlier = PhraseMemory()
    @State private var recorder: TakeRecorder
    /// The warning from other songs, until the learner starts to play or closes it. See `TeacherMemory`.
    @State private var warning: PlaceWarning?
    /// Waits with the result card until the teacher judged the take, so the card never changes its suggestion.
    @State private var showing: Task<Void, Never>?

    private var pilot: PilotPiece? { settings.guided ? PilotPiece(score: score) : nil }
    @State private var player = ScorePlayer()
    /// Plays the hand the learner is not practising, in time with them.
    @State private var accompaniment = ScorePlayer()
    @State private var feedback = PlayedKeys.Feedback()
    /// At my pace: the last try from MIDI or the screen keys, and whether it still shows.
    @State private var playedKeys: PlayedKeys?
    @State private var showsPlayedKeys = false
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

    init(score: Score, settings: PracticeSettings, isAdjustable: Bool = false, firstID: Int? = nil, onSave: ((PhraseMemory) -> Void)? = nil) {
        self.onSave = onSave
        self.firstID = firstID
        // Choices kept from before, or bars picked for another hand, may leave the hand without notes.
        let settings = settings.playable(in: score)
        self.score = score
        self.isAdjustable = isAdjustable
        if let bars = settings.returnBars {
            var original = settings
            original.bars = bars
            original.inTime = settings.returnTempo != nil
            original.tempo = settings.returnTempo ?? settings.tempo
            original.returnBars = nil
            original.returnTempo = nil
            _wholePassage = State(initialValue: original)
        }
        let learnedPreference = (UserDefaults.standard.object(forKey: "teacher.adaptHints") as? Bool ?? true) && settings.guided && !settings.inTime && settings.view == .sheetMusic && HintPreference.read().prefersScore
        _hideHints = State(initialValue: settings.recall || settings.withoutHints || learnedPreference ? true : nil)
        _settings = State(initialValue: settings)
        _draft = State(initialValue: settings)
        _follower = State(initialValue: ScoreFollower(score: score, bars: settings.bars, hands: settings.hands))
        _tempo = State(initialValue: settings.tempo)
        _recorder = State(initialValue: TakeRecorder(score: score))
    }

    private var canInspect: Bool { showInspector }
    /// Guided practice, and every way of playing a song whose takes are recorded.
    private var hasInspector: Bool { canInspect && (pilot != nil || PassageTeacher.teaches(score)) }
    /// The inspector stands beside the music on an iPad, and is a sheet on a phone or in a narrow window.
    private var showsDrawer: Bool { horizontalSizeClass == .regular && verticalSizeClass == .regular }
    private var hasPianoInput: Bool { midi.isConnected || microphone.isListening }
    private var showsFallingNotes: Bool { settings.view == .fallingNotes }

    var body: some View {
        HStack(spacing: 0) {
            practiceContent
            if inspecting && showsDrawer {
                inspector.frame(width: 290).padding(.trailing, 10)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isLandscape = $0 }
        .stage()
        .navigationTitle(score.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { titleView }
            if hasInspector {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Teacher decisions", systemImage: "stethoscope") { inspecting.toggle() }
                        .accessibilityIdentifier("teacher-toggle")
                }
            }
        }
        .sheet(isPresented: Binding(get: { inspecting && !showsDrawer }, set: { inspecting = $0 })) {
            inspector.padding().presentationDetents(verticalSizeClass == .compact ? [.large] : [.medium, .large])
        }
        .settingsButton { recorder.interrupt() }
        .sheet(isPresented: $showsSettings, onDismiss: applySettings) {
            SongSettingsView(score: score, settings: $draft)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-songPractice")
        .onNoteOn(startingAt: firstID) { handle($0) }
        .onRelease { shortcuts.release($0) }
        .onChange(of: adaptHints) { if !adaptHints { hideHints = false } }
        .onChange(of: canInspect) { if !canInspect { inspecting = false } }
        .onChange(of: midi.sources) { shortcuts.reset(); interrupt() }
        .onChange(of: scenePhase) { if scenePhase == .background { recorder.end(.background, usedHints: usedHints) } }
        .task(id: playedKeys?.lastStrike) {
            guard playedKeys != nil else { return }
            try? await Task.sleep(for: .milliseconds(600))
            // The next key cancels this, so only a pause is spoken and no old try is.
            guard !Task.isCancelled, let playedKeys else { return }
            showsPlayedKeys = false
            AccessibilityNotification.Announcement(playedKeys.announcement(in: score)).post()
        }
        .task(id: follower.isFinished) {
            guard follower.isFinished, settings.repeats, !settings.inTime else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { restart() }
        }
        .onAppear {
            recorder.load()
            earlier = pilot?.memory() ?? PhraseMemory()
            if traces.isEmpty { explainStart() }
            // After the last take of the song before is in the memory.
            Task {
                await recorder.settled()
                if recorder.take == nil && recorder.saves == 0 && !isBeatRunning { lookForWarning() }
            }
            // The screenshots and UI tests open a song by launch argument, with its settings open or not, and only once.
            guard isAdjustable, let screen = AppEnvironment.startScreen, screen == "song-setup" || screen == "song-practice" else { return }
            AppEnvironment.startScreen = nil
            if screen == "song-setup" { openSettings() }
        }
        .onDisappear {
            recorder.end(.left, usedHints: usedHints)
            skipCard()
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
            recorder.end(.finished, usedHints: usedHints)
            recordRun(cleanBars: follower.cleanBars(in: score), tempo: nil)
            show(paceReport)
        }
        .onChange(of: beatFollower?.isFinished == true) { _, isFinished in
            guard isFinished, let beatFollower else { return }
            let takeDate = recorder.take?.date
            recorder.end(.finished, usedHints: usedHints)
            recordRun(cleanBars: beatFollower.cleanBars(in: score), tempo: tempo)
            show(RunReport(bars: settings.bars, mistakes: beatFollower.mistakes(in: score), timing: beatFollower.summary,
                           worstSection: worstSection, declined: recorder.declinedBars()), beatTake: takeDate)
        }
    }

    private var practiceContent: some View {
        VStack(spacing: 0) {
            if let warning, report == nil, decision == nil {
                PlaceWarningCard(warning: warning) {
                    recorder.warningShown()
                } notHard: {
                    TeacherMemory.update(recorder.memoryFile) { $0.dismiss() }
                    self.warning = nil
                } close: {
                    self.warning = nil
                }
            }
            if let decision, let visibleReport {
                if showsFallingNotes { fallingNotes } else { sheet }
                GuidedResult(decision: decision, summary: resultCaption(visibleReport),
                             decline: decline,
                             faster: decision.fasterTempo.map { share in { playFaster(share) } },
                             focused: wholePassage != nil, timed: settings.inTime,
                             accept: { accept(decision.action) },
                             again: { accept(.repeatTake) }, changePace: {
                                 if settings.inTime {
                                     var free = settings
                                     free.inTime = false
                                     let original = wholePassage
                                     practise(free)
                                     wholePassage = original
                                     explainStart()
                                 } else { accept(.timed) }
                             },
                             listen: { player.isPlaying ? player.stop() : listen() },
                             listening: player.isPlaying, connect: { accept(.connect) },
                             finish: { dismiss() }, explain: canInspect ? { inspecting = true } : nil)
            } else if showsFallingNotes {
                transport
                fallingNotes
                keyboard.overlay(alignment: .bottom) {
                    if let visibleReport, isOneRow { reportCard(visibleReport) }
                }
                if let visibleReport, !isOneRow { reportCard(visibleReport) }
            } else {
                sheet
                transport
                if let visibleReport { reportCard(visibleReport) }
            }
        }.frame(maxWidth: .infinity)
    }

    private func resultCaption(_ result: RunReport) -> String {
        // The words for Au clair de la lune name the bar themselves.
        if let place = offer?.place, score.id != PilotPiece.starter {
            return place.caption(in: score) + (recorder.isElsewhere(place) ? " · Same tune" : "")
        }
        return offered ? shortPassage : resultSummary(result)
    }

    private func resultSummary(_ result: RunReport) -> String {
        if heardMicrophone { return shortPassage }
        if let timing = result.timing {
            return "\(timing.onTime) on time · \(timing.early) early · \(timing.late) late · \(timing.missed) missed"
        }
        return result.title
    }

    private var inspector: some View {
        TeacherInspector(traces: traces, passage: passage, input: inputName ?? "none yet",
                         evidence: liveEvidence,
                         recorder: PassageTeacher.teaches(score) ? recorder : nil, close: { inspecting = false })
    }

    private var liveEvidence: String {
        if !evidence.isEmpty { return evidence }
        if settings.inTime {
            guard let beatFollower else { return "Waiting for count-in" }
            let t = beatFollower.summary
            return "\(t.onTime) on time · \(t.early) early · \(t.late) late · \(t.missed) missed"
        }
        guard let current = follower.current else { return "Passage complete" }
        let notes = current.notes.sorted().map { Note.name($0) }.joined(separator: " + ")
        return "Bar \(score.bar(atBeat: current.start)) · \(notes) · \(follower.wrongNotesByMoment[follower.currentIndex]) wrong here"
    }

    private func trace(_ title: String, _ reason: String, at bar: Int) {
        guard settings.guided else { return }
        traces.insert(TeacherTrace(title: title, reason: reason, bar: bar), at: 0)
        if traces.count > 40 { traces.removeLast() }
    }

    private func explainStart() {
        if settings.recall && hideHints == true {
            trace("Try recall", "Returning on another day after a full run. Hints are available on request.", at: settings.bars.lowerBound)
            return
        }
        if hideHints == true && !settings.inTime {
            trace("Start with the score", settings.withoutHints ? "The previous recommendation was to try without key highlights." :
                  "Two different pieces were played cleanly without key hints. Show hints to change this preference.", at: settings.bars.lowerBound)
            return
        }
        trace(settings.inTime ? "Stay quiet" : "Follow the learner",
              settings.inTime ? "Let the pulse run. Evaluate after the final beat." :
              "Progress moves the score on. One slip waits for recovery. Two wrong keys at one position reveal a hint.",
              at: settings.bars.lowerBound)
    }

    private var finishedRun: TeacherRun {
        TeacherRun(settings: settings, moments: beatFollower?.moments ?? follower.moments,
                   wrong: beatFollower?.wrongNotesByMoment ?? follower.wrongNotesByMoment,
                   marks: beatFollower?.marks, microphone: heardMicrophone || (microphone.isListening && inputName == nil),
                   usedHints: usedHints)
    }

    private var paceReport: RunReport {
        RunReport(bars: settings.bars, mistakes: follower.mistakes(in: score), worstSection: worstSection, declined: recorder.declinedBars())
    }

    /// The section of the finished run to practise, also when the song is played without the teacher.
    private var worstSection: ClosedRange<Int>? {
        PilotPiece(score: score).flatMap { PracticeTeacher.worstSection(piece: $0, hands: settings.hands, run: finishedRun,
                                                                            declined: recorder.declinedBars()) }?.phrase.bars
    }

    /// A part of an imported song, picked on its page. It has no guided practice, so a card comes only with an offer.
    private var isImportedSection: Bool { score.importedAt != nil && settings.bars != 1...score.barCount }

    private func evaluate(offer place: Place?) {
        guard let pilot else {
            if let place, !finishedRun.uncertain { suggestExercise(place) }
            return
        }
        var run = finishedRun
        if !settings.inTime && !heardMicrophone {
            let replaced = PassageTeacher.replacedBeats(in: score, hands: settings.hands, inTime: false)
            for beat in flow.gaps.subtracting(replaced) where run.issues[beat] == nil { run.issues[beat] = .pause }
        }
        let previous = TeacherRun.previous(for: score.id)
        let focused = wholePassage != nil
        let comparable = previous.map { $0.hands == run.hands && $0.tempo == run.tempo && $0.sufficient } ?? false
        evidence = "\(run.matched)/\(run.total) matched · \(run.issues.count) flagged · " + (comparable ? "Prior take comparable" : "No comparable prior take")
        if let beat = run.issues.keys.sorted().first, let issue = run.issues[beat] {
            let bar = score.bar(atBeat: beat)
            let local = (beat - score.startBeat(ofBar: bar) + 1).formatted()
            evidence += " · First flag at bar \(bar), beat \(local) (\(issue.rawValue))"
        }
        if !focused {
            run.save(for: score.id)
            if adaptHints, settings.hands == .both, settings.bars == 1...score.barCount, settings.view == .sheetMusic,
               !settings.inTime, run.issues.isEmpty, !run.usedHints {
                var preference = HintPreference.read()
                preference.observe(scoreID: score.id, hintsVisible: false)
                preference.save()
            }
        }
        suggest(run, previous: previous, offer: place)
    }

    /// In an imported song: offers the exercise, or says what comes after it.
    private func suggestExercise(_ place: Place) {
        if wholePassage == nil {
            decision = PracticeTeacher.exercise(place, in: score)
            recorder.offered(place)
            offer = (place, finishedRun, nil)
            offered = true
        } else {
            decision = PracticeTeacher.afterExercise(finishedRun, offered: true)
            if decision?.action == .connect { recorder.exercised(place) }
        }
    }

    /// Picks the next step and keeps it for Home and the bookmark. "Not now" comes here again for the same take.
    private func suggest(_ run: TeacherRun, previous: TeacherRun?, offer place: Place?) {
        guard let pilot else { return }
        let declined = recorder.declinedBars()
        var beat = wholePassage == nil ? BeatTeacher.suggestion(after: beatRuns, in: score, offers: recorder.offers(), at: .now) : nil
        // "Done for today" is for the whole piece. After a part of it the teacher leads on as usual.
        if beat?.decision.action == .finish && settings.bars != 1...score.barCount { beat = nil }
        let recommendation = PracticeTeacher.next(piece: pilot, settings: settings, run: run, previous: previous,
                                                  focused: wholePassage != nil, offer: place, declined: declined,
                                                  beat: beat?.decision, playedTo: beatRuns.last?.playedTo ?? .infinity,
                                                  returnTempo: wholePassage.flatMap { $0.inTime ? $0.tempo : nil })
        decision = recommendation
        if let original = wholePassage {
            if recommendation.action == .connect {
                if let place, place.bars == settings.bars { recorder.exercised(place) }
                var journal = PieceJournal.read(score.id)
                journal.next = recommendation
                journal.offer = nil
                journal.from = original.bars.lowerBound
                journal.last = original.bars.upperBound
                journal.tempo = original.inTime ? original.tempo : nil
                journal.hands = original.hands.rawValue
                journal.savedAt = .now
                journal.restoreOriginal = true
                journal.save(score.id)
            }
        } else {
            let offers = place.map { recommendation == PracticeTeacher.exercise($0, in: score) } ?? false
            var journal = PieceJournal.read(score.id)
            let clean = beatFollower?.cleanBars(in: score) ?? follower.cleanBars(in: score)
            journal.record(settings, score: score, run: run, decision: recommendation, cleanBars: clean)
            let offeredPlace = offers ? place : recommendation == beat?.decision ? beat?.offer : nil
            if let offeredPlace {
                recorder.offered(offeredPlace)
                offer = (offeredPlace, run, previous)
                offered = true
                // Home checks `journal.offer` against the offers at my pace, so one with the beat stays out of it.
                journal.offer = offers ? place : nil
                // The bookmark must not suggest another place than the offer.
                var bookmark = pilot.memory()
                if bookmark.revisit != nil {
                    bookmark.revisit = nil
                    pilot.save(bookmark)
                }
            } else if let bar = PracticeTeacher.revisitBar(piece: pilot, hands: settings.hands, run: run, previous: previous,
                                                             declined: declined), settings.bars.upperBound == score.barCount,
               settings.hands == .both || (pilot.melodyFirst && settings.hands == .right) {
                var bookmark = pilot.memory()
                bookmark.start = max(1, bar - 1)
                bookmark.revisit = bar
                pilot.save(bookmark)
            }
            journal.save(score.id)
        }
        trace(recommendation.title, recommendation.reason, at: settings.bars.upperBound)
    }

    private var decline: (() -> Void)? {
        guard offer != nil else { return nil }
        return { declineOffer() }
    }

    private func declineOffer() {
        guard let shown = offer else { return }
        recorder.declined(shown.place)
        trace("Not now", "Declined by the learner. Silent for the rest of the day.", at: shown.place.bar)
        offer = nil
        if pilot == nil {
            decision = nil
            report = paceReport
        } else {
            suggest(shown.run, previous: shown.previous, offer: nil)
        }
    }

    private func isolate(_ line: PilotPhrase, hand: Hands) {
        saveGuidedAttempt()
        let original = settings
        var part = settings
        part.recall = false
        part.hands = hand
        part.bars = line.bars
        part.playsOtherHand = false
        part.repeats = false
        practise(part)
        wholePassage = original
        trace("Isolate phrase", "Requested by the learner. Restore the original passage afterwards.", at: line.bars.lowerBound)
    }

    private func accept(_ action: TeachingDecision.Action) {
        var next = settings
        next.recall = false
        next.withoutHints = false
        var returnTo = wholePassage
        switch action {
        case .repeatTake:
            if settings.inTime { startBeat() } else { restart() }
            return
        case .finish: dismiss(); return
        case .focus(let bars, let pulse):
            returnTo = wholePassage ?? settings
            next.bars = bars
            next.inTime = pulse
            if pulse { next.tempo = PracticeSettings.slower(than: wholePassage?.tempo ?? tempo); next.click = true }
        case .connect:
            if let wholePassage { next = wholePassage }
            else { next.bars = 1...score.barCount }
            returnTo = nil
        case .continueFrom(let bar): next.bars = bar...score.barCount
        case .addHand: next.hands = .both; next.playsOtherHand = false; next.inTime = false
        case .removeHints:
            next.withoutHints = true
            if hasPianoInput && inputName != "Screen" { next.view = .sheetMusic }
        case .timed: next.inTime = true; next.click = true
        case .slower:
            if tempo > PracticeSettings.slowestTempo { next.tempo = PracticeSettings.slower(than: tempo) }
            else { next.inTime = false }
        }
        practise(next.playable(in: score))
        wholePassage = returnTo
        hideHints = next.recall || next.withoutHints ? true : nil
        if next.inTime { startBeat() } else { explainStart() }
    }

    private func playFaster(_ share: Double) {
        var next = settings
        next.tempo = share
        practise(next)
        startBeat()
    }

    /// `beatTake` is the date of the take just finished with the beat.
    private func show(_ report: RunReport, beatTake: Date? = nil) {
        func reveal(offer: Place?) {
            showing = nil
            evaluate(offer: offer)
            withAnimation(.easeOut(duration: 0.2)) { self.report = report }
        }
        guard wholePassage == nil else { return reveal(offer: recorder.openOffer(practising: settings.bars)) }
        // shortcut: leaving before the takes are read keeps the next step without the beat helper. Judge at once if that happens.
        if let beatTake, pilot != nil {
            showing = Task {
                await recorder.settled()
                let file = recorder.takeFile
                let runs = await Task.detached { file.takes().compactMap { BeatTeacher.judge($0, score: file.score) } }.value
                guard !Task.isCancelled else { return }
                beatRuns = runs.last?.date == beatTake ? runs : []
                reveal(offer: nil)
            }
            return
        }
        // Nothing is offered in time or for one hand.
        guard PassageTeacher.teaches(score), pilot != nil || isImportedSection, !settings.inTime, settings.hands == .both else {
            return reveal(offer: nil)
        }
        showing = Task {
            await recorder.settled()
            if !Task.isCancelled { reveal(offer: recorder.dueOffer()) }
        }
    }

    /// The learner left or started again before the card came: the run still counts, its next step is kept, and an offer waits
    /// for the next result.
    private func skipCard() {
        guard let showing else { return }
        showing.cancel()
        self.showing = nil
        evaluate(offer: nil)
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

    /// Keep a single row of controls on a phone in landscape so a full system fits above them.
    private var transport: some View {
        VStack(spacing: 6) {
            if !isCompactHeight { phraseControls }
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
            if settings.inTime && !isCompactHeight && horizontalSizeClass == .compact {
                viewButton
            }
            HStack(spacing: 8) {
                if isCompactHeight { phraseControls }
                listenButton
                if settings.inTime {
                    if isCompactHeight || horizontalSizeClass == .regular { viewButton }
                    Button { isBeatRunning ? stopBeat() : startBeat() } label: {
                        Label(isBeatRunning ? "Stop" : "Start with count-in", systemImage: isBeatRunning ? "stop.fill" : "metronome")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("song-beat")
                } else {
                    Spacer(minLength: 0)
                    viewButton
                    Spacer(minLength: 0)
                    Button { restart() } label: {
                        transportLabel("Restart", icon: "arrow.counterclockwise")
                    }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("song-restart")
                }
            }
            .frame(maxWidth: isCompactHeight ? .infinity : 640)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, isCompactHeight ? 12 : 16)
        .padding(.bottom, isCompactHeight ? 6 : 10)
    }

    @ViewBuilder private var phraseControls: some View {
        if let pilot, !settings.inTime, report == nil, let current = follower.current {
            let bar = score.bar(atBeat: current.start)
            let line = pilot.phrase(at: bar)
            let cue = phraseCue(line, current: current)
            HStack {
                Menu {
                    ForEach(pilot.phrases, id: \.bars) { section in
                        Button("\(section.bars.lowerBound)–\(section.bars.upperBound)   \(section.title)") {
                            saveGuidedAttempt()
                            let plan = PiecePlan(piece: pilot, memory: pilot.memory(), selectedBar: section.bars.lowerBound)
                            var choice = plan.settings
                            choice.hands = score.playableHands(settings.hands, inBars: choice.bars)
                            choice.view = settings.view
                            practise(choice)
                            trace("Change section", "Chosen by the learner. Continue to the end without stopping.", at: section.bars.lowerBound)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if horizontalSizeClass == .regular, !needsHelp, let index = pilot.phrases.firstIndex(of: line) {
                            Text("\(index + 1)/\(pilot.phrases.count)").font(.caption.monospacedDigit()).foregroundStyle(Color.textSecondary)
                        }
                        Text(cue).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                            .lineLimit(isCompactHeight ? 1 : 2)
                        Image(systemName: "chevron.down").font(.caption2)
                    }.foregroundStyle(Color.textPrimary).frame(minHeight: 40)
                }
                .accessibilityLabel(cue)
                .accessibilityHint("Choose a section")
                .accessibilityIdentifier("pilot-cue")
                Spacer()
                Menu {
                    Button("Hear this change slowly") { listen(nearby: true) }
                    if !showsFallingNotes && !showNoteNames {
                        Button("Show note names") {
                            hideHints = false
                            showNoteNames = true
                        }
                    }
                    if wholePassage == nil {
                        Button("Practise bars \(line.bars.lowerBound)–\(line.bars.upperBound)") {
                            isolate(line, hand: settings.hands)
                        }
                        if settings.hands == .both && score.hasNotes(inBars: line.bars, hands: .left) && score.hasNotes(inBars: line.bars, hands: .right) {
                            Button("Right hand only") { isolate(line, hand: .right) }
                            Button("Left hand only") { isolate(line, hand: .left) }
                        }
                    } else {
                        Button("Back to the piece") { accept(.connect) }
                    }
                    Section("Playing tip") { Text(line.cue) }
                } label: {
                    Image(systemName: "questionmark.circle").frame(minWidth: 40, minHeight: 40)
                }
                .accessibilityLabel("Help with this phrase")
                .accessibilityIdentifier("teacher-help")
                Button(hintsHidden ? "Show hints" : "Hide hints") {
                    hideHints = !hintsHidden
                    showNoteNames = !hintsHidden
                    if !hintsHidden { HintPreference().save() }
                    trace(hintsHidden ? "Hide hints" : "Restore hints", "Changed by the learner.", at: bar)
                }
                .font(.subheadline).foregroundStyle(Color.accent)
                .frame(minHeight: 44)
                .accessibilityIdentifier("pilot-hints")
            }
            .frame(maxWidth: isCompactHeight ? .infinity : 640)
        }
    }

    private func phraseCue(_ line: PilotPhrase, current: ScoreMoment) -> String {
        if needsHelp, let lastCorrection { return lastCorrection }
        guard showNoteNames && !hintsHidden && !showsFallingNotes else { return line.title }
        let flats = score.keySignature(ofBar: score.bar(atBeat: current.start)).usesFlats
        let names = current.notes.sorted().map { Note.name($0, flats: flats) }
        return "Play " + names.joined(separator: " + ")
    }

    /// A change of display keeps the current note, including during a demonstration.
    private var viewButton: some View {
        Button {
            switchView(to: showsFallingNotes ? .sheetMusic : .fallingNotes)
        } label: {
            Label(showsFallingNotes ? "Sheet music" : "Play on screen", systemImage: showsFallingNotes ? "music.note.list" : "pianokeys")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier(showsFallingNotes ? "song-sheetMusic" : "song-screenKeys")
        .accessibilityHint(showsFallingNotes ? "Show the score" : "Switch to falling notes and the on-screen keys")
    }

    private var listenButton: some View {
        Button {
            player.isPlaying ? player.stop() : listen()
        } label: {
            transportLabel(player.isPlaying ? "Stop" : needsHelp ? "Hear change" : "Listen", icon: player.isPlaying ? "stop.fill" : "ear")
        }
        .buttonStyle(.secondary)
        .disabled(isBeatRunning)
        .accessibilityIdentifier("song-listen")
    }

    @ViewBuilder private func transportLabel(_ title: String, icon: String) -> some View {
        if settings.inTime || isCompactHeight {
            Label(title, systemImage: icon).labelStyle(.iconOnly)
        } else if horizontalSizeClass == .compact && !isLandscape {
            Label(title, systemImage: icon).labelStyle(.titleOnly)
        } else {
            Label(title, systemImage: icon)
        }
    }

    /// The sheet music on a page of its own.
    private var sheet: some View {
        GrandStaffView(score: score, focusBars: settings.bars, hands: settings.hands, cursor: cursor,
                       startLine: offer.map { $0.place.beat ?? score.startBeat(ofBar: $0.place.bar) }, playedBefore: playedBefore,
                       wrongNote: feedback.flash?.onSheet == true ? feedback.flash?.note(at: cursor) : nil, playedKeys: shownKeys, marks: marks,
                       circledBars: settings.guided ? [] : Set(visibleReport?.weakBars ?? []), showsChords: showsChords, showsFingers: showsFingers && !hintsHidden,
                       spacing: staffSpacing, barsPerLine: isCompactHeight ? 4 : horizontalSizeClass == .regular ? (isLandscape ? 6 : 4) : 3)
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
        FallingNotesView(score: score, bars: settings.bars, focusHands: settings.hands, range: keyboardRange, showsFingers: showsFingers && !hintsHidden,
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

    /// Cover the full song so the notes of both hands line up with their keys.
    private var keyboardRange: ClosedRange<Int> {
        PianoKeyboardView.wideRange(covering: score.events.flatMap(\.midi))
    }

    private var shownKeys: PlayedKeys? { showsPlayedKeys ? playedKeys : nil }

    private var keyboard: some View {
        let events = hintsHidden ? [] : targetMoment?.events ?? []
        return PianoKeyboardView(range: keyboardRange, targetNotes: hintsHidden ? [] : targetMoment?.notes ?? [], targetID: targetMoment?.start,
                                 leftHandNotes: Set(events.filter { $0.hand == .left }.flatMap(\.midi)),
                                 fingers: showsFingers ? fingers(of: events) : [:],
                                 wrongNotes: (shownKeys?.extras ?? []).union(feedback.flash?.note(at: cursor).map { [$0] } ?? []),
                                 matchedNotes: shownKeys?.matched ?? [], showLabels: true)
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
            } else if !report.reachesGoal && tempo > PracticeSettings.slowestTempo {
                Button("Slower", systemImage: "tortoise") {
                    tempo = PracticeSettings.slower(than: tempo)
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
        guard let beatFollower, !settings.guided || beatFollower.isFinished else { return [:] }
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
        interrupt()
        player.stop()
        stopBeat()
        draft = settings
        showsSettings = true
    }

    /// New choices are kept for the song and start the passage again with them. The same choices leave the practice as it was.
    private func applySettings() {
        guard isAdjustable, draft != settings else { return }
        var displayOnly = settings
        displayOnly.view = draft.view
        if displayOnly == draft {
            draft.save(for: score)
            switchView(to: draft.view)
            return
        }
        saveGuidedAttempt()
        draft.returnBars = nil
        draft.returnTempo = nil
        draft.save(for: score)
        practise(draft)
        explainStart()
    }

    private func switchView(to view: SongView) {
        settings.view = view
        wholePassage?.view = view
        interrupt()
    }

    /// Only before the first note, and only when the chosen bars have such a place.
    private func lookForWarning() {
        // One that is on screen stays as long as it still fits.
        if let warning, settings.bars.contains(warning.bar), settings.hands != .right { return }
        let memory = TeacherMemory.read(recorder.memoryFile)
        warning = PassageTeacher.teaches(score)
            ? memory.warningBar(for: score, bars: settings.bars, hands: settings.hands).map {
                PlaceWarning(bar: $0, songIDs: Set(memory.conclusion()?.warning.map(\.songID) ?? []))
            } : nil
    }

    /// Starts over with other settings, without keeping them for the song.
    private func practise(_ settings: PracticeSettings) {
        clearAttempt()
        hideHints = nil
        showNoteNames = false
        player.stop()
        accompaniment.stop()
        withAnimation(.easeOut(duration: 0.2)) {
            self.settings = settings
            tempo = settings.tempo
            beatFollower = nil
            report = nil
            wholePassage = nil
            follower = ScoreFollower(score: score, bars: settings.bars, hands: settings.hands)
        }
        // A take that ended means the learner already played here.
        if recorder.saves == 0 { lookForWarning() }
    }

    /// Only the bars that went wrong, a step slower in time. The choices kept for the song stay as they are.
    private func practiseWeakBars(_ bars: ClosedRange<Int>) {
        var whole = settings
        whole.tempo = tempo
        var part = whole
        part.bars = bars
        if part.inTime { part.tempo = PracticeSettings.slower(than: tempo) }
        practise(part)
        wholePassage = whole
        if part.inTime { startBeat() }
    }

    /// At my pace there is no tempo to use, so the music plays at its own speed.
    private func listen(nearby: Bool = false) {
        interrupt()
        if report == nil { usedHints = true }
        if nearby || needsHelp {
            trace("Demonstrate", "Learner requested a slow example with the surrounding notes.", at: score.bar(atBeat: follower.moments[follower.currentIndex].start))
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
            explainStart()
            if !settings.repeats { report = nil }
        }
    }

    private func startBeat() {
        warning = nil
        clearAttempt()
        explainStart()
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

    /// The learner stopped to do something else, so the next gap is not a hesitation.
    private func interrupt() {
        clearPlayedKeys()
        flow.interrupt()
        recorder.interrupt()
    }

    private func clearPlayedKeys() {
        feedback = PlayedKeys.Feedback()
        playedKeys = nil
        showsPlayedKeys = false
    }

    /// Also ends the open take: whatever starts a passage again comes through here.
    private func clearAttempt() {
        clearPlayedKeys()
        recorder.end(.restarted, usedHints: usedHints)
        skipCard()
        recorded = false
        flow = PhraseFlow()
        evidence = ""
        decision = nil
        offer = nil
        offered = false
        beatRuns = []
        heardMicrophone = false
        usedHints = false
        inputName = nil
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
        if heardMicrophone && !misses.isEmpty { return }
        if settings.inTime && memory.previousTempo != Int((tempo * 100).rounded()) {
            memory.previousMisses = []
        }
        memory.previousTempo = settings.inTime ? Int((tempo * 100).rounded()) : nil
        memory.record(piece: pilot, through: through, hands: settings.hands, misses: misses,
                      from: settings.bars.lowerBound, nextBar: nextBar, inTime: settings.inTime)
        pilot.save(memory)
        onSave?(memory)
        recorded = true
    }

    private func handle(_ noteOn: NoteInput.NoteOn) {
        let paused = report != nil && !settings.repeats && !showsSettings && !player.isPlaying && !isBeatRunning
        if let command = shortcuts.command(for: noteOn, score: score, isPaused: paused, input: input) {
            switch command {
            case .listen: listen()
            case .retry: settings.inTime ? startBeat() : restart()
            case .next: if let decision { accept(decision.action) }
            }
            return
        }
        guard !showsSettings, !(player.isPlaying && noteOn.source == .microphone) else { return }
        // Starting to play closes the warning, and it never comes up while the learner plays.
        warning = nil
        let note = noteOn.note
        if paused, settings.guided, !settings.inTime, noteOn.source == .midi,
           follower.moments.first?.notes.contains(note) == true {
            restart()
        }
        guard settings.inTime ? isBeatRunning : !follower.isFinished else {
            if PassageTeacher.teaches(score) && (visibleReport != nil || showing != nil) { input.keepForTake(noteOn) }
            return
        }
        record(noteOn)
        if settings.guided || PassageTeacher.teaches(score) {
            switch noteOn.source {
            case .screen: inputName = "Screen"
            case .microphone: inputName = "Microphone"; heardMicrophone = true
            case .midi: inputName = "MIDI"
            }
        }
        if !hintsHidden && (showsFallingNotes || showNoteNames || (showsFingers && targetMoment?.events.contains { $0.finger != nil } == true)) { usedHints = true }
        let wrongNote: Int?
        let wrongMoment: ScoreMoment?
        let previousMoment: ScoreMoment?
        if settings.inTime {
            guard let beatFollower, !beatFollower.isFinished else { return }
            let index = beatFollower.noteOn(note, at: noteOn.time)
            wrongNote = beatFollower.lastWrongNote
            wrongMoment = index.map { beatFollower.moments[$0] }
            previousMoment = index.flatMap { $0 > 0 ? beatFollower.moments[$0 - 1] : nil }
        } else {
            guard !follower.isFinished else { return }
            player.stop()
            let played = follower.current
            let wasHelping = needsHelp
            let previousIndex = follower.currentIndex
            withAnimation(.easeOut(duration: 0.2)) { follower.noteOn(note, held: noteOn.held, at: noteOn.time) }
            wrongNote = follower.lastWrongNote
            wrongMoment = follower.current
            previousMoment = nil
            if let played, noteOn.source != .microphone {
                playedKeys = PlayedKeys.after(noteOn, at: played, completed: follower.currentIndex != previousIndex, previous: playedKeys)
                showsPlayedKeys = true
            }
            if let played, let pilot {
                let bar = score.bar(atBeat: played.start)
                if follower.currentIndex != previousIndex {
                    if noteOn.source == .midi && follower.wrongNotesByMoment[previousIndex] == 0 {
                        flow.match(beat: played.start, at: noteOn.time, tempo: score.tempoMap())
                        if flow.gaps.contains(played.start) {
                            trace("Leave space", "Longer gap than the written interval at your recent pace. Only a repeated gap earns a suggestion.", at: bar)
                        }
                    } else { flow.interrupt() }
                    lastCorrection = nil
                    if wasHelping { trace("Withdraw hint", "The expected notes matched. Resume the score.", at: bar) }
                    if let current = follower.current {
                        let next = score.bar(atBeat: current.start)
                        if pilot.phrase(at: bar) != pilot.phrase(at: next) {
                            trace("Keep playing", hintsHidden ? "The phrase changed. Key hints are hidden for recall." : "A phrase boundary needs no confirmation.", at: next)
                        }
                    }
                } else if wrongNote == note && !played.notes.contains(note) {
                    let count = follower.wrongNotesByMoment[previousIndex]
                    let expected = played.notes.sorted().map { Note.name($0) }.joined(separator: " + ")
                    lastCorrection = heardMicrophone ? nil : "You played \(Note.name(note)). Try \(expected)."
                    if count <= 2 {
                        trace(heardMicrophone ? "Withhold judgment" : needsHelp ? "Show a hint" : "Wait for recovery",
                              heardMicrophone ? "The microphone may have misheard the note." :
                              "\(count) of 2 wrong keys at \(expected). " + (needsHelp ? "Show the target and offer a slow example." : "Let the learner self-correct."), at: bar)
                    }
                }
            }
            if let accompanyingHand, let played, follower.current != played {
                accompanyOnwards(from: played.start, hand: accompanyingHand)
            }
        }
        let heardSeveral = feedback.heardSeveral(noteOn)
        guard wrongNote == note, !(settings.guided && (settings.inTime || heardMicrophone)) else { return }
        Haptics.tap()
        guard let wrongMoment, let flash = PlayedKeys.Flash(strike: noteOn, at: wrongMoment, after: previousMoment,
                                                            inTime: settings.inTime, heardSeveral: heardSeveral) else { return }
        feedback.flash = flash
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if feedback.flash?.strike.id == noteOn.id { feedback.flash = nil }
        }
    }

    /// Keeps every key, also those the follower ignores.
    private func record(_ noteOn: NoteInput.NoteOn) {
        guard PassageTeacher.teaches(score) else { return }
        var new = Take(scoreID: score.id, date: noteOn.time, bars: settings.bars, hands: settings.hands,
                       tempo: settings.inTime ? tempo : nil, isExercise: wholePassage != nil)
        if settings.inTime { new.downbeat = beatFollower?.date(ofBeat: 0).map(new.milliseconds) }
        recorder.record(noteOn, from: input, opening: new)
    }
}

