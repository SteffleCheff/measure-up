import SwiftUI

struct GameView: View {
    @State var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @Environment(NoteInput.self) private var input
    @Environment(PianoSound.self) private var sound
    @Environment(ProgressStore.self) private var progress
    @Environment(MIDIManager.self) private var midi
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var report: RoundReport?
    @State private var flashingNotes: Set<Int> = []

    /// iPhone in landscape: little height, so everything gets tighter and the keyboard shorter.
    private var isShort: Bool { verticalSizeClass == .compact }

    var body: some View {
        VStack(spacing: isShort ? 8 : 16) {
            header
            if let report {
                ReportView(report: report, isShort: isShort, onPlayAgain: playAgain, onDone: { dismiss() })
            } else {
                if !isShort, !isLooking { points }
                Spacer(minLength: 0)
                // Written music takes the room it needs before the empty space around it does.
                QuestionView(session: session, isShort: isShort)
                    .layoutPriority(session.game.hasSheetMusic ? 1 : 0)
                Spacer(minLength: 0)
                if !isLooking { feedback }
                if needsKeyboard {
                    // A little room of keyBed around the keys, so they do not touch the screen edge.
                    // Key Finder asks for the names, so the keys do not show them.
                    PianoKeyboardView(range: keyboardRange, targetNotes: session.hintNotes, leftHandNotes: session.game == .leadSheet ? session.hintNotes : [],
                                      wrongNotes: flashingNotes, splitsHandsAt: session.game == .twoHandRhythm ? Note.middleC : nil, showLabels: session.game != .keyFinder)
                        .frame(height: isShort ? 100 : sizeClass == .regular ? 260 : 170)
                        .padding(8)
                        .background(Color.keyBed, in: RoundedRectangle(cornerRadius: .cornerRadius))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, isShort ? 8 : 16)
        .stage()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-game")
        .onAppear {
            begin()
        }
        .onDisappear { session.stop() }
        .onNoteOn { session.noteOn($0.note, velocity: $0.velocity, source: $0.source, pressed: $0.held, at: $0.time) }
        .onRelease { session.release($0.kind, at: $0.time) }
        .onChange(of: session.feedbackCount) {
            if session.feedback == .wrong { Haptics.error() } else { Haptics.tap() }
        }
        .task(id: session.feedbackCount) {
            flashingNotes = session.wrongNotes
            try? await Task.sleep(for: .seconds(0.6))
            flashingNotes = []
        }
        .onChange(of: session.isFinished) { _, finished in
            if finished { finish() }
        }
    }

    /// The learner looks at a new piece: nothing to play or count yet, so the music gets the room.
    private var isLooking: Bool { session.game == .sightReading && session.lookLeft > 0 }

    private var needsKeyboard: Bool {
        if case .ear(let ear) = session.question { return !ear.melody.isEmpty }
        if isLooking { return false }
        // On a phone on its side the music needs the room, and the learner plays on the piano.
        return !(isShort && session.game.hasSheetMusic && midi.isConnected)
    }

    private var keyboardRange: ClosedRange<Int> {
        if session.game == .noteReading, case .staff(let staff) = session.question {
            return Staff.keyboardRange(mode: session.level, clef: staff.clef)
        }
        let isWide = sizeClass == .regular || isShort
        switch session.question {
        case .chord(let chord, _) where chord.quality.isNinth && !isWide: return 48...76
        case .ear(let ear) where !isWide: return PianoKeyboardView.compactRange(covering: ear.melody + [53, 76])
        // All pieces of a song or a page, so the keys never move while the learner plays.
        case .run(let run) where run.keys == .asWritten || run.keys == .tuneAndChords: return PianoKeyboardView.wideRange(covering: run.score.events.flatMap(\.midi))
        case .run where !isWide: return 48...72
        case .improvise where !isWide: return 60...84
        default: return isWide ? 48...84 : 53...76
        }
    }

    /// The top bar is only for a running round. The report has its own Done button.
    @ViewBuilder
    private var header: some View {
        if report == nil {
            HStack(spacing: 16) {
                Button {
                    session.stop()
                    if session.score.correct > 0 { finish() } else { dismiss() }
                } label: {
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                        .background(Circle().fill(Color.surface))
                        .overlay(Circle().strokeBorder(Color.divider))
                }
                .foregroundStyle(Color.textPrimary)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("closeGame")

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(session.progressText).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Color.textSecondary)
                        Spacer(minLength: 8)
                        if session.score.combo >= 2 {
                            Text("\(session.score.combo) in a row")
                                .font(.caption.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(Color.accent)
                                .accessibilityIdentifier("combo")
                        }
                    }
                    // A timed round shows the time left, so the bar empties; a round of questions fills it.
                    ProgressBar(value: session.game.roundSeconds == nil ? session.roundProgress : 1 - session.roundProgress)
                }
                if isShort { points.frame(minWidth: 44, alignment: .trailing) }
            }
        }
    }

    /// The points, big above the question, so the learner sees them grow while they play.
    private var points: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(session.score.points)").font(.system(isShort ? .title2 : .largeTitle, design: .serif).weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.textPrimary)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.2), value: session.score.points)
                .accessibilityIdentifier("score")
            if session.score.multiplier > 1 {
                Text("x\(session.score.multiplier)").font(.headline).foregroundStyle(Color.accent)
            }
        }
    }

    private var feedback: some View {
        Text(session.drift ?? session.message)
            .font(.title3)
            .foregroundStyle(session.drift != nil ? Color.offBeat : session.feedback == .wrong ? .wrongNote : .onTime)
            .multilineTextAlignment(.center)
            .frame(minHeight: 30)
            .accessibilityIdentifier("feedback")
    }

    private func finish() {
        guard report == nil else { return }
        let key = session.game.usesKey ? session.key.name : nil
        let best = progress.bestGameScore(game: session.game, level: session.level, key: key)
        report = RoundReport(game: session.game, score: session.score, mistakes: session.mistakes, previousBest: best)
        progress.recordGameScore(session.score, game: session.game, level: session.level, key: key)
        // Only a round played to its end counts as done on home.
        if session.isFinished {
            progress.logPlay(TodayItem.warmUp(session.game, level: session.level).key, result: session.score.accuracy)
        }
        progress.recordSkillPasses(PathProgress.skillsPassed(byRound: session.score, game: session.game, level: session.level))
        progress.recordPracticeDay()
    }

    /// A new round of the same game, level and key.
    private func playAgain() {
        session = GameSession(game: session.game, level: session.level, key: session.key)
        report = nil
        begin()
    }

    /// What is new in a level is shown first, until the learner has reached its goal once.
    private func begin() {
        session.sound = sound
        session.introducesNew = progress.bestAccuracy(game: session.game, level: session.level, key: nil) < RoundReport.goal
        session.start()
    }
}

/// A brass bar for the round. The round clock moves it once a second, so it eases between steps.
private struct ProgressBar: View {
    let value: Double

    var body: some View {
        Capsule().fill(Color.divider)
            .frame(height: 10)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule().fill(Color.accent)
                        .frame(width: geometry.size.width * min(max(value, 0), 1))
                }
            }
            .animation(.linear(duration: 1), value: value)
            .accessibilityHidden(true)
    }
}

struct QuestionView: View {
    let session: GameSession
    var isShort = false
    /// On the setup screen: small, and without the buttons.
    var isExample = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize: CGFloat = 88

    var body: some View {
        switch session.question {
        case .chord(let chord, let prompt):
            VStack(spacing: 8) {
                Eyebrow(text: session.isIntroduction ? "New. Play the lit keys" : session.game == .chordFamilies ? "Play in \(session.key.name)" : "Play")
                bigText(prompt)
                    .accessibilityIdentifier("prompt")
                if session.isIntroduction {
                    Text(chord.noteNames.joined(separator: "  ")).font(.callout).foregroundStyle(Color.textSecondary)
                } else if session.game == .chordFamilies {
                    Text(numerals.joined(separator: "  ")).font(.callout.monospaced()).foregroundStyle(Color.textSecondary)
                }
                Text("Any inversion. Tap the notes one by one, or hold them.")
                    .font(.footnote).foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .opacity(chord.quality == .major && session.questionNumber < 2 ? 1 : 0)
            }
        case .staff(let staff):
            VStack(spacing: isShort ? 8 : 16) {
                Eyebrow(text: session.isIntroduction ? "New. Play the lit key" : staff.clef == .treble ? "Treble clef" : "Bass clef")
                StaffView(question: staff)
                    .frame(maxWidth: 420, minHeight: isShort ? 110 : 180, maxHeight: isShort ? 140 : 260)
            }
        case .ear(let ear):
            VStack(spacing: isShort ? 12 : 24) {
                Text(ear.prompt).font(.system(.title2, design: .serif).weight(.semibold)).multilineTextAlignment(.center)
                Button { session.playQuestion() } label: {
                    Label("Play again", systemImage: "speaker.wave.2.fill")
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("replay")
                // Four answers in a row only fit the width of a phone in landscape.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: verticalSizeClass == .compact ? 4 : 2), spacing: 12) {
                    ForEach(ear.choices, id: \.self) { choice in
                        let isWrong = session.wrongChoices.contains(choice)
                        Button { session.choose(choice) } label: {
                            Text(choice).font(.cardTitle)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: isShort ? 48 : 64)
                                .padding(.horizontal, 8)
                                .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
                                .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(isWrong ? Color.wrongNote : .divider))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(isWrong ? Color.wrongNote : .textPrimary)
                        .opacity(isWrong ? 0.5 : 1)
                        .disabled(isWrong)
                        .accessibilityIdentifier("choice-\(choice)")
                    }
                }
                .frame(maxWidth: isShort ? 760 : 520)
            }
        case .progression:
            VStack(spacing: isShort ? 8 : 12) {
                if session.countIn > 0 {
                    Eyebrow(text: "Get ready…")
                    bigText("\(session.countIn)")
                } else {
                    Eyebrow(text: session.isIntroduction ? "Learn it first. Play the lit keys" : "Now")
                    // Name and numeral side by side when the screen is short.
                    let numeral = session.currentNumeral
                    if isShort {
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            bigText(session.currentChord?.name ?? "")
                            Text(numeral).font(.cardTitle).foregroundStyle(Color.accent)
                        }
                    } else {
                        bigText(session.currentChord?.name ?? "")
                        Text(numeral).font(.cardTitle).foregroundStyle(Color.accent)
                    }
                }
                HStack(spacing: 12) {
                    ForEach(0..<Progression.beatsPerBar, id: \.self) { beat in
                        let isCurrent = beat == session.beat && session.countIn == 0
                        Circle().fill(isCurrent ? Color.accent : .divider)
                            .frame(width: 16, height: 16)
                    }
                }
                .padding(.vertical, isShort ? 0 : 8)
                if let next = session.nextChord {
                    Text("Next: \(next.name)").font(.headline).foregroundStyle(Color.textSecondary)
                }
            }
        case .rhythm(let rhythm):
            RhythmQuestionView(session: session, rhythm: rhythm, isShort: isShort)
        case .run(let run):
            RunQuestionView(session: session, run: run, isShort: isShort, isExample: isExample)
        case .findKey(let key):
            VStack(spacing: isShort ? 4 : 12) {
                Eyebrow(text: session.isIntroduction ? "New. Play one of the lit keys" : "Find this key, high or low")
                Text(Note.name(pitchClass: key))
                    .font(.system(size: isShort ? bigSize * 0.6 : bigSize * 1.6, weight: .medium, design: .serif))
                    .foregroundStyle(Color.textPrimary)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .accessibilityIdentifier("prompt")
                if !isShort { BlackKeyGroups() }
            }
        case .tune(let tune):
            TuneQuestionView(session: session, tune: tune, isShort: isShort)
        case .transpose(let question):
            TransposeQuestionView(session: session, question: question, isShort: isShort)
        case .improvise(let band):
            ImproviseQuestionView(session: session, band: band, isShort: isShort, isExample: isExample)
        case .touch(let touch):
            VStack(spacing: 8) {
                Eyebrow(text: "Play")
                bigText(touch.prompt)
                    .italic(touch.prompt.count <= 6)
                    .accessibilityIdentifier("prompt")
                Text(touch.detail).font(.callout).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                if let picture = session.touchPicture { LoudnessView(picture: picture, isShort: isShort).padding(.top, isShort ? 4 : 12) }
            }
        case nil:
            EmptyView()
        }
    }

    /// The chords of the family. The first levels show all seven of the key.
    private var numerals: [String] {
        let family = ChordFamilies.levels[session.level]
        return session.level < 3 ? session.key.numerals : family.degrees.map { family.numeral(degree: $0, in: session.key) }
    }

    private func bigText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: isShort ? bigSize * 0.6 : bigSize, weight: .medium, design: .serif))
            .foregroundStyle(Color.textPrimary)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
    }
}

private struct RhythmQuestionView: View {
    let session: GameSession
    let rhythm: Score
    var isShort = false

    private var prompt: String {
        guard let follower = session.rhythmFollower, !follower.isFinished else { return session.rhythmPlayer.isPlaying ? "Listen" : "Read the rhythm" }
        return session.countIn > 0 ? "Get ready… \(session.countIn)" : "Tap now"
    }

    var body: some View {
        // The staff gets the width of its bars and the header, and the height of a treble staff, in staff spaces.
        let spaces = 10.5 + ScoreLayout(score: rhythm).weights.reduce(0, +)
        VStack(spacing: isShort ? 8 : 16) {
            Eyebrow(text: prompt)
                .accessibilityIdentifier("rhythmPrompt")
            GeometryReader { geometry in
                GrandStaffView(score: rhythm, hands: .right, cursor: session.rhythmPlayer.current?.start, marks: session.rhythmMarks,
                               showsFingers: false, showsBass: false, spacing: geometry.size.width / spaces)
            }
            .aspectRatio(spaces / 10.5, contentMode: .fit)
            .frame(maxWidth: 12 * spaces)
            .padding(12)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
            HStack(spacing: 16) {
                MarkLegend(title: "On time", color: .onTime)
                MarkLegend(title: "Early or late", color: .offBeat)
                MarkLegend(title: "Missed", color: .missedNote)
            }
            HStack(spacing: 12) {
                Button { session.listenToRhythm() } label: {
                    Label("Listen", systemImage: "speaker.wave.2.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("listenRhythm")
                Button { session.playRhythm() } label: {
                    Label(session.canStartRhythm && session.rhythmFollower != nil ? "Try again" : "Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("playRhythm")
            }
            .disabled(!session.canStartRhythm)
            .frame(maxWidth: 420)
        }
    }
}

/// The end of a round: the share that was right first time, large, on a bar with the goal marked, and what went wrong
/// most. The star is only for a round that reached the goal.
private struct ReportView: View {
    let report: RoundReport
    var isShort = false
    let onPlayAgain: () -> Void
    let onDone: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var percentSize: CGFloat = 88

    var body: some View {
        VStack(spacing: isShort ? 8 : 16) {
            // Scrolls only when large text needs it.
            GeometryReader { geometry in
                ScrollView {
                    summary
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 12) {
                Button { onPlayAgain() } label: {
                    Text("Play again").font(.headline).padding(.vertical, 2).frame(maxWidth: .infinity)
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("playAgain")
                Button { onDone() } label: {
                    Text("Done").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("doneGame")
            }
            .frame(maxWidth: 520)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("gameResult")
    }

    private var summary: some View {
        VStack(spacing: isShort ? 10 : 24) {
            VStack(spacing: 0) {
                Text("\(report.percent)%")
                    .font(.system(size: isShort ? percentSize * 0.6 : percentSize, weight: .semibold, design: .serif).monospacedDigit())
                    .foregroundStyle(Color.textPrimary)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .accessibilityIdentifier("finalPercent")
                Text(report.measure).font(.system(.title3, design: .serif)).foregroundStyle(Color.textSecondary)
            }
            VStack(spacing: 10) {
                GoalBar(value: Double(report.percent) / 100, goal: RoundReport.goal, reachesGoal: report.reachesGoal)
                Group {
                    if report.reachesGoal {
                        Label(report.goalText, systemImage: "star.fill").foregroundStyle(Color.accent)
                    } else {
                        Text(report.goalText).foregroundStyle(Color.textSecondary)
                    }
                }
                .font(.headline)
                .accessibilityIdentifier("goalResult")
            }
            Text(report.mistakesText)
                .font(.system(.title3, design: .serif))
                .foregroundStyle(Color.textPrimary)
                .accessibilityIdentifier("roundMistakes")
            Text(report.pointsText)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Color.textSecondary)
                .accessibilityIdentifier("finalScore")
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}
