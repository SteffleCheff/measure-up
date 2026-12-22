import SwiftUI

/// A note head, tilted like on a staff: filled when passed, brass with a halo when it is next, hollow while waiting.
struct NoteHead: View {
    let state: PathProgress.State
    /// Only the next skill today's plan picked is brass. The next skills of the other strands are a firm outline.
    var isPicked = true

    var body: some View {
        let head = Ellipse().frame(width: 17, height: 12).rotationEffect(.degrees(-22))
        ZStack {
            switch state {
            case .passed:
                head.foregroundStyle(Color.textPrimary)
            case .checkAgain:
                head.foregroundStyle(Color.textPrimary.opacity(0.35))
                Image(systemName: "arrow.clockwise").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.textPrimary)
                    .offset(x: 12, y: -10)
            case .next where !isPicked:
                Ellipse().strokeBorder(Color.textPrimary, lineWidth: 2).background(Ellipse().fill(Color.surface))
                    .frame(width: 17, height: 12).rotationEffect(.degrees(-22))
            case .next:
                CountInHalo(size: 36)
                head.foregroundStyle(Color.accent)
            case .waiting:
                Ellipse().strokeBorder(Color.textSecondary.opacity(0.5), lineWidth: 1.5).background(Ellipse().fill(Color.surface))
                    .frame(width: 17, height: 12).rotationEffect(.degrees(-22))
            }
        }
    }
}

/// The brass halo of the note to play next. It pulses four times at 60 bpm, like a count-in, then rests, so it calls
/// once without pulsing for ever.
struct CountInHalo: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beat: CGFloat = 0

    var body: some View {
        // See-through, so the staff line under the next note on home is never cut.
        Circle().fill(Color.accent.opacity(0.2))
            .frame(width: size, height: size)
            .scaleEffect(0.88 + beat * 0.24)
            .task {
                guard !reduceMotion else { return }
                // shortcut: counts in again 20 s after the last count-in, touched or not. Track touches if that feels busy.
                while (try? await countIn()) != nil {
                    try? await Task.sleep(for: .seconds(20))
                }
            }
    }

    private func countIn() async throws {
        for _ in 0..<4 {
            withAnimation(.easeOut(duration: 0.12)) { beat = 1 }
            try await Task.sleep(for: .milliseconds(120))
            withAnimation(.easeIn(duration: 0.88)) { beat = 0 }
            try await Task.sleep(for: .milliseconds(880))
        }
    }
}

extension PathProgress.State {
    var accessibilityLabel: String {
        switch self {
        case .passed: "Passed"
        case .checkAgain: "Passed, check again"
        case .next: "Next"
        case .waiting: "Not passed yet"
        }
    }
}

/// A lesson that a game, an exercise or a song checks: how it works, what to play, and when it is learned.
struct SkillView: View {
    let skill: Skill
    @Environment(\.library) private var library
    @Environment(ProgressStore.self) private var progress
    @State private var game: GameSession?
    @State private var songTest: SongTest?

    struct SongTest: Hashable, Identifiable {
        let score: Score
        let settings: PracticeSettings
        var id: Self { self }
    }

    var body: some View {
        let songs = PathProgress.songs(for: skill, in: PathProgress.analyse(library.songs))
        let unseen = songs.first { progress.songBests(for: $0.id).isEmpty }
        let isMissingSong = switch skill.test {
        case .song: songs.isEmpty
        case .reading: unseen == nil
        default: false
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("How it works").font(.cardTitle).foregroundStyle(Color.textPrimary)
                    Text(skill.how).foregroundStyle(Color.textPrimary.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                    Text(skill.why).foregroundStyle(Color.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                if case .exercises(let exercises) = skill.test {
                    ForEach(exercises, id: \.self) { exercise in
                        VStack(alignment: .leading, spacing: 6) {
                            if exercises.count > 1 { Text(exercise.title).font(.cardTitle).foregroundStyle(Color.textPrimary) }
                            GrandStaffView(score: exercise.score, showsFingers: true, spacing: 7)
                                .frame(height: 230)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
                                .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
                        }
                    }
                }
                goal(songs: songs)
                if skill.strand == .expression {
                    Label("Touch needs a MIDI keyboard: only it tells how hard a key is pressed and when the pedal moves.", systemImage: "pianokeys")
                        .font(.footnote).foregroundStyle(Color.textSecondary)
                } else if needsMIDI {
                    Label("Chords and both hands need a MIDI piano or the on-screen keys. The microphone hears one note at a time.",
                          systemImage: "pianokeys")
                        .font(.footnote).foregroundStyle(Color.textSecondary)
                }
                if !songs.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Songs to practise it with").font(.cardTitle).foregroundStyle(Color.textPrimary)
                        Card {
                            VStack(spacing: 0) {
                                ForEach(songs) { song in
                                    NavigationLink { SongPracticeView(score: song) } label: { songRow(song) }
                                        .buttonStyle(.plain)
                                    if song.id != songs.last?.id { Divider() }
                                }
                            }
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.appBackground.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button { startTest(songs: songs, unseen: unseen) } label: {
                    Text("Start").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                .disabled(isMissingSong)
                .accessibilityIdentifier("startTest")
                if isMissingSong {
                    Text("No new song for this lesson yet. Import sheet music to add one.")
                        .font(.footnote).foregroundStyle(Color.textSecondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .background(Color.appBackground)
        }
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle(skill.name)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $game) { GameView(session: $0) }
        .navigationDestination(item: $songTest) { SongPracticeView(score: $0.score, settings: $0.settings) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-skill")
    }

    /// The pass mark large, and the learner's best so far as a bar with the mark on it.
    private func goal(songs: [Score]) -> some View {
        let best = best(songs: songs)
        let mark = if case .game = skill.test { PathTuning.gameAccuracy } else { PathTuning.songCleanShare }
        let lastPassed = progress.skillsLastPassed[skill.id]
        return VStack(alignment: .leading, spacing: 10) {
            Text("You know it when you play").font(.eyebrow).foregroundStyle(Color.textSecondary)
            Text(skill.goal).font(.system(.title, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary)
            Text("\(skill.goalDetail) Try as often as you like: the best one counts.").font(.footnote).foregroundStyle(Color.textSecondary)
            if let best {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.divider)
                        Capsule().fill(Color.textPrimary).frame(width: geometry.size.width * min(best, 1))
                        Rectangle().fill(Color.textSecondary).frame(width: 2, height: 14).offset(x: geometry.size.width * mark - 1)
                    }
                }
                .frame(height: 8)
                .padding(.top, 4)
                .accessibilityHidden(true)
                Text("Your best: \(Int((best * 100).rounded()))%").font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityIdentifier("skill-best")
            }
            if let lastPassed {
                Label("Learned on \(lastPassed.formatted(date: .abbreviated, time: .omitted))", systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Color.textPrimary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
    }

    /// The learner's best toward the pass mark, or nil when there is nothing to show yet.
    private func best(songs: [Score]) -> Double? {
        let value: Double = switch skill.test {
        case .game(let game, let level): progress.bestAccuracy(game: game, level: level, key: nil)
        case .song: songs.map { PathProgress.bestShare($0, bests: progress.songBests(for: $0.id), skill: skill) }.max() ?? 0
        // Every exercise is needed, so the weakest one counts.
        case .exercises(let exercises): exercises.map { PathProgress.bestShare($0.score, bests: progress.songBests(for: $0.score.id), bothHands: true) }.min() ?? 0
        case .reading: 0
        }
        return value > 0 ? value : nil
    }

    private var needsMIDI: Bool {
        switch skill.test {
        case .song(let bothHands): bothHands
        case .exercises, .game: skill.strand == .chords || skill.strand == .technique
        case .reading: false
        }
    }

    private func startTest(songs: [Score], unseen: Score?) {
        func inTime(_ score: Score, hands: Hands) -> SongTest {
            SongTest(score: score, settings: PracticeSettings(bars: 1...score.barCount, hands: hands, tempo: PathTuning.songTempo, inTime: true,
                                                               click: true, view: .sheetMusic, repeats: false, playsOtherHand: false))
        }
        switch skill.test {
        case .game(let game, let level):
            self.game = GameSession(game: game, level: level)
        case .exercises(let exercises):
            // The first exercise that does not pass yet.
            let exercise = exercises.first { !PathProgress.bestsPass($0.score, bests: progress.songBests(for: $0.score.id), bothHands: true) } ?? exercises[0]
            songTest = inTime(exercise.score, hands: .both)
        case .song:
            if let song = songs.first { songTest = inTime(song, hands: PathProgress.testHands(for: skill, in: song)) }
        case .reading:
            guard let song = unseen else { return }
            let bars = 1...min(8, song.barCount)
            songTest = SongTest(score: song, settings: PracticeSettings(bars: bars, hands: song.playableHands(.right, inBars: bars), tempo: 1, inTime: false,
                                                                        click: false, view: .sheetMusic, repeats: false, playsOtherHand: false,
                                                                        showsKeys: false))
        }
    }

    private func songRow(_ song: Score) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).foregroundStyle(Color.textPrimary)
                if !song.composer.isEmpty { Text(song.composer).font(.footnote).foregroundStyle(Color.textSecondary) }
            }
            Spacer(minLength: 8)
            ProgressRing(value: progress.songProgress(for: song).total, size: 24)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}


extension GameSession: Identifiable {}
