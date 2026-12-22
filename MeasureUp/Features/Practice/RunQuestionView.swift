import SwiftUI

/// The games in time that are not Rhythm Tap: a piece to read, a lead sheet, a steady beat or two rhythms at once.
struct RunQuestionView: View {
    let session: GameSession
    let run: TimedRun
    var isShort = false
    var isExample = false

    private var isPlaying: Bool { session.rhythmFollower?.isFinished == false }

    private var prompt: String {
        if isPlaying {
            if session.countIn > 0 { return "Get ready… \(session.countIn)" }
            return session.isClickSilent ? "No click now. Keep the beat" : session.game == .pulse ? "Play with the click" : "Keep going, whatever happens"
        }
        if session.rhythmPlayer.isPlaying { return "Listen" }
        if session.lookLeft > 0 { return "Look first. It starts in \(session.lookLeft)" }
        return run.title.isEmpty ? run.score.title : run.title
    }

    var body: some View {
        VStack(spacing: isShort ? 8 : 16) {
            Eyebrow(text: prompt)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("rhythmPrompt")
            switch session.game {
            case .pulse: PulseBars(session: session, run: run)
            case .twoHandRhythm: TwoHandLanes(session: session, run: run)
            default: music
            }
            if !isExample { buttons }
        }
        .frame(maxWidth: .infinity)
    }

    private var music: some View {
        VStack(alignment: .leading, spacing: 12) {
            GrandStaffView(score: run.score, hands: run.hands, cursor: session.runBeat ?? session.rhythmPlayer.current?.start, marks: session.rhythmMarks,
                           showsChords: !run.score.chords.isEmpty, showsBass: run.keys != .tuneAndChords && run.score.events.contains { $0.hand == .left },
                           spacing: isShort ? 7 : 9)
                .frame(maxHeight: isExample ? 170 : .infinity)
                .frame(minHeight: isExample ? 170 : nil)
            // What a good reader looks at before the first note.
            if session.lookLeft > 0, session.game == .sightReading, !isShort {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(SightReading.lookAt(run.score), id: \.self) { line in
                        Label(line, systemImage: "eye").labelStyle(.titleAndIcon)
                    }
                }
                .font(.callout)
                .foregroundStyle(Color.textSecondary)
                .accessibilityIdentifier("lookFirst")
            }
        }
        .padding(12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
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
                Label(session.canStartRhythm && session.rhythmFollower != nil ? "Try again" : "Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("playRhythm")
        }
        .disabled(!session.canStartRhythm)
        .frame(maxWidth: 420)
    }
}

/// Four beats for each bar. In the bars without a click they are rings, so the learner sees the silence coming.
private struct PulseBars: View {
    let session: GameSession
    let run: TimedRun

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            ForEach(Array(run.bars), id: \.self) { bar in
                let isSilent = run.silentBars.contains(bar)
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { beat in
                        let color = session.rhythmMarks[Double((bar - 1) * 4 + beat)]?.color ?? (isSilent ? Color.textSecondary : .accent)
                        Circle().fill(isSilent ? Color.clear : color)
                            .overlay(Circle().strokeBorder(color, lineWidth: 2))
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: 16)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(bar == session.bar ? Color.accentSoft : .surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.divider))
            }
        }
        .frame(maxWidth: 520)
        .accessibilityElement()
        .accessibilityLabel("\(run.score.barCount) bars, \(run.silentBars.count) without a click")
        .accessibilityIdentifier("pulseBars")
    }
}

/// One line for each hand, with a dot where it plays, and the order of the hands as words to say.
private struct TwoHandLanes: View {
    let session: GameSession
    let run: TimedRun

    private var isSwapped: Bool {
        run.score.events.filter { $0.hand == .left }.count > run.score.events.filter { $0.hand == .right }.count
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 20) {
                lane(.right, color: .accent)
                lane(.left, color: .leftHand)
            }
            .padding(20)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
            if run.hands == .both {
                Text("Say: \(TwoHandRhythm.saying(level: session.level, isSwapped: isSwapped))")
                    .font(.system(.title3, design: .serif))
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: 520)
        .accessibilityIdentifier("twoHandLanes")
    }

    private func lane(_ hand: ScoreEvent.Hand, color: Color) -> some View {
        let isPlayed = run.hands == .both || (run.hands == .right) == (hand == .right)
        let events = run.score.events.filter { $0.hand == hand }
        let length = run.score.startBeat(ofBar: run.score.barCount + 1)
        return HStack(spacing: 12) {
            Text(hand == .right ? "Right" : "Left").font(.footnote).foregroundStyle(Color.textSecondary).frame(width: 40, alignment: .leading)
            GeometryReader { geometry in
                let width = geometry.size.width - 18
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.divider).frame(height: 2)
                    ForEach(events, id: \.start) { event in
                        Circle().fill(session.rhythmMarks[event.start]?.color ?? color)
                            .frame(width: 18, height: 18)
                            .offset(x: width * event.start / length)
                    }
                    if let beat = session.runBeat {
                        Capsule().fill(Color.textPrimary).frame(width: 2, height: 30).offset(x: 8 + width * beat / length)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 30)
        }
        .opacity(isPlayed ? 1 : 0.25)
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
