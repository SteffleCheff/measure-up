import SwiftUI

/// Teaches one lesson at the keys: what to do on top, the phrase in the middle, the keyboard under the hands. After each
/// phrase the coach says what was right or names one spot and offers a drill of just that spot.
struct LessonView: View {
    @State var session: LessonSession
    /// Inside the lesson of the day: what happens in place of closing the screen.
    var onClose: (() -> Void)?
    /// Takes over at the end, without the result screen and without saving.
    var onFinish: ((LessonSession) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(NoteInput.self) private var input
    @Environment(PianoSound.self) private var sound
    @Environment(ProgressStore.self) private var progress
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var player = ScorePlayer()
    @State private var flashed: Int?
    @State private var checked: Set<String> = []

    /// iPhone in landscape: little height.
    private var isShort: Bool { verticalSizeClass == .compact }

    var body: some View {
        VStack(spacing: isShort ? 8 : 16) {
            header
            if session.phase == .finished {
                LessonResult(session: session, isShort: isShort, doneTitle: onClose == nil ? "Done" : "Go on", onDone: close)
            } else {
                ScrollView {
                    content
                        .frame(maxWidth: isBeside ? .infinity : 640)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                buttons
                keyboard
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, isShort ? 8 : 16)
        .stage()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-lesson")
        .onNoteOn { note in
            guard session.phase == .working || session.phase == .drilling else { return }
            // Playing ends the demonstration.
            if player.isPlaying { player.stop() }
            // The hands stay on the keys: any key starts the count-in. Not the microphone, which also hears a note that
            // still rings, and not in a proof, where the learner may look for the first key.
            if case .inTime = session.pace, !session.isBeatRunning, !session.isProof, note.source != .microphone { return startBeat() }
            session.noteOn(note.note, held: note.held, at: note.time)
        }
        .onRelease { release in
            // The microphone cannot tell a key let go from a note that fades.
            guard case .noteOff(let note) = release.kind, input.lastNoteOn?.source != .microphone else { return }
            session.noteOff(note, at: release.time)
        }
        .task(id: session.beat?.startDate) {
            while session.isBeatRunning, !Task.isCancelled {
                session.tick(at: .now)
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        .task(id: session.wrongCount) {
            guard session.wrongCount > 0 else { return }
            flashed = session.wrongKey
            Haptics.tap()
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { flashed = nil }
        }
        .task(id: session.phase == .stepDone) {
            // Right: on to the next step by itself, after time to read. VoiceOver needs longer, so there the learner taps.
            guard session.phase == .stepDone, !isVoiceOverOn else { return }
            try? await Task.sleep(for: .seconds(session.isAgain ? 4 : 1.8))
            if !Task.isCancelled, session.phase == .stepDone { session.next() }
        }
        .task(id: Demo(isProof: session.isProof, isClosingGaps: session.isClosingGaps, step: session.stepIndex)) {
            guard session.step.playsFirst, session.phase == .working else { return }
            // Time to read the title before the music starts.
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled, session.phase == .working, session.currentIndex ?? 0 == 0, !session.isBeatRunning { listen() }
        }
        .onChange(of: session.phase) { _, phase in
            guard phase == .finished else { return }
            if let onFinish { onFinish(session) } else { save() }
        }
        .onDisappear {
            player.stop()
            stopBeat()
        }
    }

    private struct Demo: Hashable {
        let isProof: Bool, isClosingGaps: Bool, step: Int
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 16) {
            Button(action: close) {
                Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                    .background(Circle().fill(Color.surface))
                    .overlay(Circle().strokeBorder(Color.divider))
            }
            .foregroundStyle(Color.textPrimary)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("closeLesson")
            VStack(alignment: .leading, spacing: 8) {
                Text("\(session.isProof ? (onFinish == nil ? "Show it again" : "Show it") : "Lesson \(session.lesson.number)"): \(session.lesson.title)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    ForEach(session.steps.indices, id: \.self) { index in
                        let isDone = session.done.contains(index)
                        Capsule()
                            .fill(isDone ? Color.accent : index == session.stepIndex ? Color.accent.opacity(0.5) : Color.divider)
                            .frame(height: 6)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Step \(session.stepIndex + 1) of \(session.steps.count)")
                .accessibilityIdentifier("lesson-step")
            }
        }
    }

    // MARK: Content

    /// With little height the staff stands beside the text, so both its hands are in view.
    private var isBeside: Bool {
        guard isShort else { return false }
        return switch session.step.task {
        case .read(_, _, let staff): staff != nil
        case .find: false
        case .play: session.score != nil && session.show.isStaff
        }
    }

    private var content: some View {
        let layout = isBeside ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: isShort ? 8 : 18))
        return layout {
            VStack(alignment: .leading, spacing: isShort ? 4 : 8) {
                Text(title)
                    .font(.system(isShort ? .title3 : .title, design: .serif).weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityIdentifier("lesson-title")
                Text(message)
                    .font(isShort ? .callout : .body)
                    .foregroundStyle(isAdvice ? Color.offBeat : Color.textPrimary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("lesson-text")
            }
            .frame(maxWidth: isBeside ? 270 : nil, alignment: .leading)
            switch session.step.task {
            case .read(_, let checks, let staff):
                if let staff { self.staff(staff) }
                ForEach(checks, id: \.self) { check in checkRow(check) }
            case .find(let find):
                HStack(spacing: 10) {
                    ForEach(0..<find.count, id: \.self) { index in
                        Circle()
                            .fill(index < session.found.count ? Color.onTime : .clear)
                            .strokeBorder(index < session.found.count ? .clear : Color.textSecondary, lineWidth: 1.5)
                            .frame(width: 22, height: 22)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("\(session.found.count) of \(find.count) found")
                .accessibilityIdentifier("lesson-found")
            case .play:
                if let score = session.score, session.show.isStaff {
                    self.staff(score)
                } else if let score = session.score {
                    PhraseLine(score: score, show: session.show, currentIndex: currentIndex, played: session.follower?.currentIndex ?? 0,
                               marks: session.beat?.marks ?? [], isShort: isShort)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, isShort ? 0 : 8)
    }

    /// The phrase on both staves, with the note to play now and the marks of a run in time.
    private func staff(_ score: Score) -> some View {
        let moments = session.moments
        let current = currentIndex.flatMap { moments.indices.contains($0) ? moments[$0].start : nil }
        let marks = zip(moments, session.beat?.marks ?? []).compactMap { moment, mark in mark.map { (moment.start, $0) } }
        // At 7 two bars fit on one line, also on the narrowest iPhone.
        let spacing: CGFloat = isShort ? 6 : sizeClass == .regular ? 11 : 7
        // Two lines of music when the phrase is long for a narrow screen. The rest of a longer one scrolls along.
        let lines: CGFloat = score.barCount > (sizeClass == .regular || isShort ? 4 : 2) ? 2 : 1
        return GrandStaffView(score: score, cursor: current, marks: Dictionary(marks) { first, _ in first },
                              showsFingers: session.show == .staffAndKeys || session.score == nil, spacing: spacing)
            .frame(height: spacing * 19.5 * (isShort ? 1 : lines))
            .padding(.horizontal, 6)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
    }

    private var isAdvice: Bool { if case .advice = session.phase { true } else { false } }

    private var title: String {
        switch session.phase {
        case .advice: "Nearly"
        case .drilling: "Just this spot"
        case .stepDone: "Right"
        default: session.isAgain ? "The whole phrase again" : session.step.title
        }
    }

    private var message: String {
        switch session.phase {
        case .advice(let advice): return session.text(for: advice)
        case .drilling:
            return session.pace == .waits ? "Three times, slowly. Speed comes by itself when the move is sure."
                : "The same phrase with a slower click."
        case .stepDone:
            if case .find = session.step.task { return "You found \(session.step.title.hasPrefix("Find ") ? "every one" : "it")." }
            return session.isAgain ? "That spot is better now. This is how practising works: find the hard spot, slow down, put it back."
                : "Every note right."
        default: return session.isAgain ? "Put it back together. Think of the spot you just practised." : session.step.text
        }
    }

    private func checkRow(_ check: String) -> some View {
        Button {
            if checked.remove(check) == nil { checked.insert(check) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: checked.contains(check) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked.contains(check) ? Color.onTime : Color.textSecondary)
                Text(check).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked.contains(check) ? .isSelected : [])
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: 12) {
            switch session.phase {
            case .advice:
                Button("Go on") { session.next() }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("lesson-goOn")
                wide("Practise this spot", id: "lesson-drill") { session.startDrill() }
            case .stepDone:
                if session.step.score != nil {
                    Button("Once more") { session.again() }
                        .buttonStyle(.secondary)
                        .accessibilityIdentifier("lesson-again")
                }
                if isVoiceOverOn { wide("Next", id: "lesson-next") { session.next() } }
            case .working, .drilling:
                working
            case .finished:
                EmptyView()
            }
        }
        .frame(maxWidth: 640)
        .frame(minHeight: 48)
    }

    @ViewBuilder private var working: some View {
        if session.stepIndex == 0, !session.isProof, !session.isClosingGaps, session.phase == .working, !session.isAgain, !session.isBeatRunning {
            Button("I know this") {
                player.stop()
                session.startProof()
            }
            .buttonStyle(.secondary)
            .accessibilityHint("Skips the lesson and lets you show it")
            .accessibilityIdentifier("lesson-know")
        }
        if session.score != nil, !session.isBeatRunning, !session.isProof || session.step.playsFirst {
            Button(player.isPlaying ? "Stop" : "Listen", systemImage: player.isPlaying ? "stop.fill" : "ear") {
                player.isPlaying ? player.stop() : listen()
            }
            .buttonStyle(.secondary)
            .accessibilityIdentifier("lesson-listen")
        }
        if case .read = session.step.task {
            wide("Next", id: "lesson-next") { session.next() }
        } else if case .inTime = session.pace {
            if session.isBeatRunning {
                // Beside the button, just above the keys, so it never covers the text.
                if let countIn = session.countIn {
                    Text("\(countIn)")
                        .font(.system(size: 40, design: .serif).monospacedDigit())
                        .foregroundStyle(Color.accent)
                        .frame(width: 72, height: 48)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
                        .accessibilityIdentifier("lesson-countIn")
                }
                wide("Stop", id: "lesson-start") { stopBeat() }
            } else {
                wide(session.isProof ? "Start" : "Start, or press any key", id: "lesson-start") { startBeat() }
            }
        } else {
            Spacer(minLength: 0)
        }
    }

    private func wide(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button { action() } label: { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(.primary)
            .accessibilityIdentifier(id)
    }

    // MARK: Keyboard

    private var currentIndex: Int? {
        player.isPlaying ? player.currentIndex : session.phase == .drilling || session.phase == .working ? session.currentIndex : nil
    }

    private var keyboard: some View {
        let keys = keys
        return PianoKeyboardView(range: range, targetNotes: keys.lit, targetID: keys.id, leftHandNotes: keys.left, fingers: keys.fingers,
                                 wrongNotes: flashed.map { [$0] } ?? [], showLabels: session.show.lightsKeys && session.score != nil)
            .frame(height: isShort ? 84 : sizeClass == .regular ? 260 : 170)
            .padding(8)
            .background(Color.keyBed, in: RoundedRectangle(cornerRadius: .cornerRadius))
    }

    private var keys: (lit: Set<Int>, left: Set<Int>, fingers: [Int: Int], id: Double?) {
        switch session.step.task {
        case .read(let lit, _, _): return (Set(lit.keys), [], lit.compactMapValues { $0 }, nil)
        case .find(let find):
            if session.phase != .working { return (session.found, [], [:], nil) }
            return (session.showsWhere ? Set(range.filter(find.accepts)).subtracting(session.found) : find.lit, [], [:], nil)
        case .play:
            // By ear, listening shows no keys either: finding them is the lesson.
            let demo = session.show == .nothing ? nil : player.current
            guard let moment = player.isPlaying ? demo : session.targets, session.phase == .working || session.phase == .drilling else { return ([], [], [:], nil) }
            let fingers = Dictionary(moment.events.compactMap { event in event.finger.map { (event.midi[0], $0) } }) { first, _ in first }
            return (moment.notes, Set(moment.events.filter { $0.hand == .left }.flatMap(\.midi)), fingers, moment.start)
        }
    }

    /// The same keys for the whole lesson, so the keyboard never jumps between steps.
    private var range: ClosedRange<Int> {
        let notes = (session.lesson.steps + session.lesson.proof).compactMap(\.score).flatMap(\.events).flatMap(\.midi)
        if notes.isEmpty { return 48...72 }
        return sizeClass == .regular || isShort ? PianoKeyboardView.wideRange(covering: notes) : PianoKeyboardView.compactRange(covering: notes)
    }

    // MARK: Actions

    private func listen() {
        guard let score = session.score else { return }
        let share: Double = if case .inTime(let share) = session.pace { share } else { 1 }
        player.play(score, bars: 1...score.barCount, hands: .both, tempo: share, sound: sound)
    }

    private func startBeat() {
        player.stop()
        // A short lead lets the audio engine start before the first click is due.
        guard let beat = session.startBeat(at: .now + 0.3) else { return }
        sound.playClicks(beat.clicks)
    }

    private func stopBeat() {
        guard session.isBeatRunning else { return }
        sound.stopAll()
        session.stopBeat()
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    private func save() {
        progress.recordLesson(session.lesson, learned: session.learnedShare, proof: session.result, provesSkill: session.provesSkill)
    }
}

/// The end of a lesson: what was learned and what comes next. After a proof, whether it stayed.
private struct LessonResult: View {
    let session: LessonSession
    let isShort: Bool
    let doneTitle: String
    let onDone: () -> Void

    private var isPassed: Bool {
        session.isProof ? (session.result ?? 0) >= LessonProgress.passShare : session.openSteps.isEmpty
    }

    private var title: String {
        guard session.isProof else { return isPassed ? "You learned it" : "Nearly there" }
        return isPassed ? "You kept it" : "Not quite yet"
    }

    private var message: String {
        if !session.isProof, !isPassed {
            let titles = session.openSteps.map { "\"\($0.title)\"" }.joined(separator: ", ")
            return "Still to practise: \(titles). The lesson stays open until \(session.openSteps.count > 1 ? "they work" : "it works")."
        }
        guard session.isProof else { return "\(session.lesson.goal). Another day I ask you to show it without help, because that is when it has stayed." }
        if isPassed { return "\(session.lesson.goal): you can do that now, without help." }
        return "\(session.weakSpot ?? "Some keys took more than one try.") Go through the lesson once more, it is quicker the second time."
    }

    var body: some View {
        VStack(spacing: isShort ? 12 : 20) {
            Spacer(minLength: 0)
            Image(systemName: isPassed ? "checkmark.circle.fill" : "arrow.counterclockwise.circle")
                .font(.system(size: isShort ? 36 : 56))
                .foregroundStyle(isPassed ? Color.onTime : Color.accent)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .accessibilityIdentifier("lesson-result")
            Text(message)
                .foregroundStyle(Color.textPrimary.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !isPassed {
                Button { session.isProof ? session.startLesson() : session.startOpenSteps() } label: {
                    Text(session.isProof ? "Do the lesson again" : "Practise only that").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("lesson-restart")
                Button("Later", action: onDone)
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("lesson-done")
            } else {
                Button { onDone() } label: { Text(doneTitle).frame(maxWidth: .infinity) }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("lesson-done")
            }
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }
}
