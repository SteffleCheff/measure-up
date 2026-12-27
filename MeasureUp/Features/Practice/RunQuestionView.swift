import SwiftUI

/// The games in time that are not Rhythm Tap: a piece to read, a lead sheet, a steady beat or two rhythms at once.
struct RunQuestionView: View {
    let session: GameSession
    let run: TimedRun
    var isShort = false
    var isExample = false

    private var isPlaying: Bool { session.rhythmFollower?.isFinished == false }

    private var title: String {
        if isPlaying {
            if session.countIn > 0 { return "Get ready… \(session.countIn)" }
            switch session.game {
            case .pulse: return session.isClickSilent ? "No click now" : "Play with the click"
            case .twoHandRhythm: return run.title
            default: return session.isIntroduction ? "Play the lit chords" : "Keep going, whatever happens"
            }
        }
        if session.rhythmPlayer.isPlaying { return "Listen" }
        return run.title.isEmpty ? run.score.title : run.title
    }

    var body: some View {
        VStack(spacing: isShort ? 8 : 18) {
            if session.game == .sightReading, session.lookLeft > 0, !isExample {
                LookFirst(session: session, run: run, isShort: isShort)
            } else {
                Text(title)
                    .font(.system(isShort ? .headline : .title2, design: .serif).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("rhythmPrompt")
                question
                if !isExample { buttons }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var question: some View {
        switch session.game {
        case .pulse:
            PulseBars(session: session, run: run, isShort: isShort)
            if !isShort { hint("Any key. A dot left of its line came early.") }
        case .twoHandRhythm:
            TwoHandLanes(session: session, run: run)
            if !isShort { hint(run.hands == .both ? "Say the words as you play. Blue keys for the left hand, brass keys for the right." : "Any key of this hand.") }
        default:
            RunMusic(session: session, run: run, isShort: isShort, isExample: isExample)
            if let chord = session.leadSheetChord, !isExample { chordNow(chord) }
            if session.game == .sightReading, !isShort, !isExample {
                HStack(spacing: 16) {
                    MarkLegend(title: "Right", color: .onTime)
                    MarkLegend(title: "Another key", color: .offBeat)
                    MarkLegend(title: "Missed", color: .missedNote)
                }
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
    }

    /// The chord to play now. Its notes are named only while the chords are new.
    private func chordNow(_ chord: Chord) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(chord.name).font(.system(isShort ? .title2 : .largeTitle, design: .serif).weight(.semibold)).foregroundStyle(Color.accent)
            Text(session.isIntroduction ? "\(chord.noteNames.joined(separator: " ")), in any order" : "in any order, left hand")
                .font(.callout).foregroundStyle(Color.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chordNow")
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            // Hearing a new piece first would take the reading away.
            if session.game != .sightReading {
                Button { session.listenToRhythm() } label: {
                    Label("Listen", systemImage: "speaker.wave.2.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("listenRhythm")
            }
            Button { session.playRhythm() } label: {
                Label(playLabel, systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("playRhythm")
        }
        .disabled(!session.canStartRhythm)
        .frame(maxWidth: 420)
    }

    private var playLabel: String {
        if session.canStartRhythm, session.rhythmFollower != nil { return "Try again" }
        return session.lookLeft > 0 ? "Play, or wait \(session.lookLeft)" : "Play"
    }
}

/// Time to look at a new piece: the music, and what a good reader looks at before the first note.
private struct LookFirst: View {
    let session: GameSession
    let run: TimedRun
    let isShort: Bool
    @State private var width: CGFloat = 0

    /// On an iPad on its side and on a phone on its side, the music and the notes on it stand next to each other.
    private var isWide: Bool { width > (isShort ? 500 : 900) }

    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .center, spacing: 28)) : AnyLayout(VStackLayout(spacing: 16))
        layout {
            if !isWide { title }
            RunMusic(session: session, run: run, isShort: isShort)
            VStack(alignment: .leading, spacing: isShort ? 6 : 18) {
                if isWide { title }
                if !isShort { looks }
                Button { session.playRhythm() } label: { Text("I am ready").frame(maxWidth: .infinity) }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("playRhythm")
            }
            .frame(maxWidth: isWide ? (isShort ? 200 : 330) : .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Look first").font(.system(isShort ? .title3 : .title, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary)
                .accessibilityIdentifier("rhythmPrompt")
            Spacer(minLength: 8)
            Text("It starts in \(session.lookLeft)").font(.subheadline.monospacedDigit()).foregroundStyle(Color.textSecondary)
        }
    }

    private var looks: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 9) {
            ForEach(SightReading.lookAt(run.score), id: \.self) { look in
                GridRow {
                    Text(look.title).font(.system(.callout, design: .serif).weight(.semibold)).foregroundStyle(Color.accent)
                    Text(look.text).font(.callout).foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lookFirst")
    }
}

/// The written music of a piece or a lead sheet, on a card.
private struct RunMusic: View {
    let session: GameSession
    let run: TimedRun
    var isShort = false
    var isExample = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The room for the card, which does not depend on what is in it.
    @State private var room: CGSize = .zero
    /// The whole piece at each size, the largest size first.
    @State private var choices: [MusicFit] = []

    private static let padding: CGFloat = 12
    private static let noteHeight: CGFloat = 26
    private var spacing: CGFloat { isShort || isExample ? 7 : sizeClass == .regular ? 12 : 8 }
    private var isLooking: Bool { session.lookLeft > 0 && !isExample }

    private func staff(size: CGFloat) -> GrandStaffView {
        GrandStaffView(score: run.score, hands: run.hands, cursor: session.runBeat ?? session.rhythmPlayer.current?.start, marks: session.rhythmMarks,
                       showsChords: run.keys == .tuneAndChords, showsBass: run.keys != .tuneAndChords && run.score.events.contains { $0.hand == .left },
                       spacing: spacing * size, showsWholeLines: true)
    }

    private var fit: MusicFit? {
        let height = (isExample ? 284 : room.height) - 2 * Self.padding
        guard let fit = MusicFit.best(of: choices, room: height), !fit.showsAll, isLooking else { return MusicFit.best(of: choices, room: height) }
        return MusicFit.best(of: choices, room: height - Self.noteHeight)
    }

    var body: some View {
        let fit = fit, exampleHeight = (fit?.height ?? 146) + 2 * Self.padding
        Color.clear
            .frame(minHeight: isExample ? exampleHeight : nil,
                   maxHeight: isExample ? exampleHeight : (choices.first?.height ?? 146) + 2 * Self.padding)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { room = $0 }
            .onChange(of: [room.width.description, spacing.description, run.score.id], initial: true) { measure() }
            .overlay {
                if let fit {
                    VStack(spacing: 0) {
                        staff(size: fit.size)
                            .frame(height: fit.height)
                            .padding(Self.padding)
                            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
                            .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
                        if isLooking, !fit.showsAll {
                            Text("Swipe up to see the rest").font(.footnote).foregroundStyle(Color.textSecondary)
                                .frame(height: Self.noteHeight, alignment: .bottom)
                        }
                    }
                }
            }
    }

    private func measure() {
        let width = room.width - 2 * Self.padding
        guard width > 0 else { return }
        choices = [1, 0.9, 0.8].map { size in
            let heights = staff(size: size).lineHeights(width: width)
            return MusicFit(size: size, lineCount: heights.count, lineHeight: heights.max() ?? 0)
        }
    }
}

/// A line for each click and a dot for each beat the learner played, left of the line when it came early. The bars without a
/// click are only outlined, so the learner sees the silence coming.
private struct PulseBars: View {
    let session: GameSession
    let run: TimedRun
    let isShort: Bool

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: isShort ? 4 : 2), spacing: isShort ? 8 : 12) {
            ForEach(Array(run.bars), id: \.self) { bar in
                let isSilent = run.silentBars.contains(bar), shape = RoundedRectangle(cornerRadius: 12)
                VStack(alignment: .leading, spacing: 4) {
                    Text(isSilent ? "No click" : "Click").font(.caption).foregroundStyle(Color.textSecondary)
                    HStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { beat in
                            PulseBeat(offset: session.beatOffsets[(bar - 1) * 4 + beat], isMissed: session.rhythmMarks[Double((bar - 1) * 4 + beat)] == .missed, isSilent: isSilent)
                        }
                    }
                    .frame(height: isShort ? 26 : 40)
                    .padding(.horizontal, 6)
                    .background(isSilent ? Color.clear : .surface, in: shape)
                    .background(bar == session.bar ? Color.accentSoft : .clear, in: shape)
                    .overlay {
                        shape.strokeBorder(bar == session.bar ? Color.accent : isSilent ? .textSecondary : .divider,
                                           style: StrokeStyle(lineWidth: 1, dash: isSilent ? [4, 5] : []))
                    }
                }
            }
        }
        .frame(maxWidth: isShort ? 760 : 520)
        .accessibilityElement()
        .accessibilityLabel("\(run.score.barCount) bars, \(run.silentBars.count) without a click")
        .accessibilityIdentifier("pulseBars")
    }
}

private struct PulseBeat: View {
    /// How early or late the beat came, in seconds. nil until it is played.
    let offset: TimeInterval?
    let isMissed: Bool
    let isSilent: Bool

    var body: some View {
        GeometryReader { geometry in
            // A dot at its furthest still stands clear of the edge of the card.
            let reach = max(geometry.size.width / 2 - 9, 0)
            ZStack {
                Rectangle().fill(Color.textPrimary.opacity(isSilent ? 0.25 : 0.7)).frame(width: isSilent ? 1 : 2)
                    .padding(.vertical, 5)
                if let offset {
                    Circle().fill(abs(offset) <= BeatFollower.onTimeBand ? Color.onTime : .offBeat)
                        .frame(width: 14, height: 14)
                        // As far to the side as the ear can hear it, and never into the next beat.
                        .offset(x: reach * min(max(offset / BeatFollower.closeBand, -1), 1))
                } else if isMissed {
                    Circle().strokeBorder(Color.missedNote, lineWidth: 2).frame(width: 14, height: 14)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// One bar: a line for each hand with a dot where it plays, and the word to say at each dot.
private struct TwoHandLanes: View {
    let session: GameSession
    let run: TimedRun

    private var isSwapped: Bool {
        run.score.events.filter { $0.hand == .left }.count > run.score.events.filter { $0.hand == .right }.count
    }

    var body: some View {
        // Every bar is the same, so the picture stays and only the marks start again.
        let bar = max(session.bar, 1), start = run.score.startBeat(ofBar: bar), length = run.score.beatsPerBar(ofBar: bar)
        VStack(spacing: 14) {
            lane(.right, from: start, length: length, color: .accent)
            lane(.left, from: start, length: length, color: .leftHand)
        }
        .overlay {
            if let beat = session.runBeat {
                GeometryReader { geometry in
                    Capsule().fill(Color.textPrimary).frame(width: 2.5)
                        .offset(x: x((beat - start) / length, in: geometry.size.width) - 1)
                }
                .padding(.vertical, 20)
            }
        }
        .padding(18)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
        .frame(maxWidth: 520)
        .accessibilityElement()
        .accessibilityLabel(run.hands == .both ? "\(run.title). Say: \(TwoHandRhythm.saying(level: session.level, isSwapped: isSwapped))" : run.title)
        .accessibilityIdentifier("twoHandLanes")
    }

    private func x(_ share: Double, in width: CGFloat) -> CGFloat { 22 + (width - 44) * share }

    private func lane(_ hand: ScoreEvent.Hand, from start: Double, length: Double, color: Color) -> some View {
        let isPlayed = run.hands == .both || (run.hands == .right) == (hand == .right)
        let events = run.score.events.filter { $0.hand == hand && $0.start >= start - 0.001 && $0.start < start + length - 0.001 }
        return GeometryReader { geometry in
            let lineY: CGFloat = hand == .right ? 46 : 20
            ZStack {
                Capsule().fill(color.opacity(0.4)).frame(height: 2)
                    .position(x: geometry.size.width / 2, y: lineY)
                ForEach(events, id: \.start) { event in
                    let isFirst = event.start == start, place = x((event.start - start) / length, in: geometry.size.width)
                    Circle().fill(session.rhythmMarks[event.start]?.color ?? color)
                        .frame(width: isFirst ? 32 : 26, height: isFirst ? 32 : 26)
                        .position(x: place, y: lineY)
                    // The hands meet on the first beat: one word for both, over the right hand.
                    if !(isFirst && run.hands == .both && hand == .left) {
                        Text(isFirst && run.hands == .both ? "both" : hand == .right ? "right" : "left")
                            .font(.system(.body, design: .serif).weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                            .fixedSize()
                            .position(x: place, y: hand == .right ? 14 : 52)
                    }
                }
            }
        }
        .frame(height: 66)
        .opacity(isPlayed ? 1 : 0.2)
    }
}

/// What a colour on the notes means.
struct MarkLegend: View {
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(title)
        }
        .font(.footnote)
        .foregroundStyle(Color.textSecondary)
    }
}

private extension BeatFollower.Mark {
    var color: Color {
        switch self {
        case .onTime: .onTime
        case .early, .late: .offBeat
        case .missed: .missedNote
        }
    }
}
