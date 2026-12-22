import SwiftUI

struct PracticeView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var path: [PracticeGame] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: horizontalSizeClass == .regular ? 3 : 2), spacing: 16) {
                    ForEach(PracticeGame.allCases) { game in
                        GameTile(game: game)
                    }
                }
                .padding(20)
            }
            .showsSongbookHeader()
            // Bounces even while the tiles fit, so pulling them down closes the songbook, as on the songs shelf.
            .pullsDownToCloseSongbook()
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("Games")
            // The songbook's header is the bar of the list.
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: PracticeGame.self) { GameSetupView(game: $0) }
        }
        // A game has its own bar, and the songbook stays open under it.
        .preference(key: SongbookBusyKey.self, value: !path.isEmpty)
        .accessibilityIdentifier("screen-games")
    }
}

private struct GameTile: View {
    let game: PracticeGame
    @Environment(ProgressStore.self) private var progress
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        let best = game.levels.indices.map { progress.bestGameScore(game: game, level: $0, key: nil) }.max() ?? 0
        NavigationLink(value: game) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    GamePreview(game: game)
                        .frame(maxWidth: .infinity, minHeight: horizontalSizeClass == .regular ? 110 : 52, maxHeight: horizontalSizeClass == .regular ? 110 : 52)
                    // One line keeps the tiles short, so most games fit on one iPhone screen.
                    Text(game.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    // A game not played yet shows nothing here; the space stays, so the tiles keep one height.
                    Text("Best \(best)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentSoft, in: Capsule())
                        .opacity(best > 0 ? 1 : 0)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: .cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(best > 0 ? "\(game.title), best \(best)" : "\(game.title), not played")
        .accessibilityIdentifier("game-\(game.rawValue)")
    }
}

/// What a game asks, drawn small: the learner sees the task instead of an icon.
private struct GamePreview: View {
    let game: PracticeGame

    var body: some View {
        Group {
            switch game {
            case .chordSprint:
                PianoKeyboardView(range: 60...71, targetNotes: [60, 64, 67], isInteractive: false)
            case .chordFamilies:
                serif("I  IV  V  vi")
            case .earTraining:
                HStack(spacing: 8) {
                    ForEach(["Major", "Minor"], id: \.self) { choice in
                        Text(choice).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .overlay(Capsule().strokeBorder(Color.textPrimary.opacity(0.3)))
                    }
                }
            case .noteReading:
                Canvas { context, size in
                    let gap = size.height / 6
                    for line in 1...5 {
                        context.fill(Path(CGRect(x: 0, y: gap * CGFloat(line), width: size.width, height: 1)), with: .color(.textPrimary.opacity(0.5)))
                    }
                    // A note head on the middle line.
                    context.fill(Path(ellipseIn: CGRect(x: size.width * 0.45, y: gap * 2.5, width: gap * 1.4, height: gap)), with: .color(.accent))
                }
            case .progression:
                VStack(alignment: .leading, spacing: 8) {
                    serif("C   G   Am   F")
                    HStack(spacing: 8) {
                        ForEach(0..<4) { Circle().fill($0 == 0 ? Color.accent : .divider).frame(width: 9, height: 9) }
                    }
                }
            case .rhythmTap:
                serif("\u{2669}  \u{2669}  \u{266B}  \u{2669}")
            case .touch:
                serif("p  <  f").italic()
            case .sightReading:
                HStack(spacing: 10) {
                    Image(systemName: "eye").foregroundStyle(Color.accent)
                    serif("\u{2669}  \u{266B}  \u{2669}")
                }
                .font(.title2)
            case .keyFinder:
                PianoKeyboardView(range: 60...71, targetNotes: [65], isInteractive: false)
            case .pulse:
                HStack(spacing: 8) {
                    ForEach(0..<8) { beat in
                        // The click stops half way.
                        Circle().fill(beat < 4 ? Color.accent : .clear).overlay(Circle().strokeBorder(Color.accent, lineWidth: 1.5))
                            .frame(width: 12, height: 12)
                    }
                }
            case .playByEar:
                HStack(alignment: .center, spacing: 7) {
                    ForEach(Array([0, 0, 4, 4, 5, 5, 4].enumerated()), id: \.offset) { index, step in
                        Circle().fill(index < 4 ? Color.accent : .clear).overlay(Circle().strokeBorder(Color.accent, lineWidth: 1.5))
                            .frame(width: 12, height: 12)
                            .offset(y: index < 4 ? CGFloat(10 - step * 4) : 0)
                    }
                }
            case .leadSheet:
                serif("C   F   G7")
            case .twoHandRhythm:
                VStack(alignment: .leading, spacing: 8) {
                    dots([0, 1, 2], of: 3, .accent)
                    dots([0, 1], of: 2, .leftHand)
                }
            case .transpose:
                serif("C \u{2192} G")
            case .improvise:
                serif("C7   F7   ?")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .clipped()
        .accessibilityHidden(true)
    }

    /// `beats` dots spread over a bar of `count` equal parts.
    private func dots(_ beats: [Int], of count: Int, _ color: Color) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.divider).frame(width: 110, height: 2)
            ForEach(beats, id: \.self) { beat in
                Circle().fill(color).frame(width: 12, height: 12).offset(x: 110 / CGFloat(count) * CGFloat(beat))
            }
        }
    }

    private func serif(_ text: String) -> some View {
        Text(text).font(.system(.title, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary)
            .lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// Picks the level and key of a game, then starts it.
struct GameSetupView: View {
    let game: PracticeGame
    @AppStorage private var level: Int
    @AppStorage private var keyTonic: Int
    @State private var isPlaying = false
    /// Made again only when the level or key changes, so tapping the picked level keeps the same example.
    @State private var exampleSession: GameSession?
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(ProgressStore.self) private var progress
    @Environment(MIDIManager.self) private var midi

    /// Touch judges velocity and the pedal, which only a MIDI keyboard sends.
    private var needsMIDI: Bool { game == .touch && !midi.isConnected }

    /// iPhone landscape is too short for a bottom bar: the start button moves up into the navigation bar.
    private var isShort: Bool { verticalSizeClass == .compact }

    private var safeLevel: Int { game.levels.indices.contains(level) ? level : game.levelOrder[0] }
    private var key: Key { game.key(major: keyTonic, level: safeLevel) }

    init(game: PracticeGame) {
        self.game = game
        // A learner who opens the game the first time starts with its easiest level.
        _level = AppStorage(wrappedValue: game.levelOrder[0], "practice.level.\(game.rawValue)")
        _keyTonic = AppStorage(wrappedValue: 0, "practice.key.\(game.rawValue)")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                about

                ChoiceChips(title: game.levelTitle, options: game.levelOrder.map { ($0, game.levels[$0]) }, columns: 2, selection: $level) { "level-\($0)" }
                if game.usesKey {
                    ChoiceChips(title: "Key", options: Key.allMajor.map { ($0.tonic, game.key(major: $0.tonic, level: safeLevel).name) }, columns: 6, selection: $keyTonic) { "key-\($0)" }
                }
                if let exampleSession { example(exampleSession) }
                if game == .touch, level == 7, !needsMIDI {
                    Label("Half pedal needs a pedal that sends its position. A simple pedal only sends up and down.", systemImage: "pianokeys")
                        .font(.footnote).foregroundStyle(Color.textSecondary)
                }
                if needsMIDI {
                    Label("Touch needs a MIDI keyboard. The on-screen keys and the microphone cannot tell soft from loud or hear the pedal.",
                          systemImage: "pianokeys")
                        .font(.footnote).foregroundStyle(Color.textSecondary)
                        .accessibilityIdentifier("touch-needsMIDI")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.appBackground.ignoresSafeArea())
        // The main action stays at the bottom, in reach of the thumb, however long the lists are.
        .safeAreaInset(edge: .bottom) {
            if !isShort {
                Button { isPlaying = true } label: {
                    Text("Start").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                .disabled(needsMIDI)
                .accessibilityIdentifier("startGame")
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .background(Color.appBackground)
            }
        }
        .toolbar {
            if isShort {
                ToolbarItem(placement: .primaryAction) {
                    Button("Start") { isPlaying = true }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accent)
                        .disabled(needsMIDI)
                        .accessibilityIdentifier("startGame")
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle(game.title)
        .onChange(of: [level, keyTonic], initial: true) {
            exampleSession = .preview(game: game, level: safeLevel, key: key)
        }
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $isPlaying) {
            GameView(session: GameSession(game: game, level: safeLevel, key: key))
        }
    }

    /// A question of the picked level and key, as the game shows it, with its answer on the keys where it has one.
    private func example(_ session: GameSession) -> some View {
        let answer: [Int] = switch session.question {
        case .chord(let chord, _): chord.midiNotes
        case .staff(let staff): staff.notes
        default: []
        }
        return VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Example")
            QuestionView(session: session, isShort: true, isExample: true)
                .frame(maxWidth: .infinity)
                .disabled(true)
                .accessibilityIdentifier("game-example")
            if let low = answer.min(), let high = answer.max() {
                let range = PianoKeyboardView.compactRange(covering: [low, high])
                PianoKeyboardView(range: range, targetNotes: Set(answer), showLabels: true, isInteractive: false)
                    // A new keyboard for new keys, so the keys do not slide from their old places.
                    .id(range)
                    .frame(height: 110)
                    .padding(.top, 8)
                    .accessibilityHidden(true)
            }
        }
    }

    /// What the game is and why it helps, for a learner who opens it the first time, with the round length and best score.
    private var about: some View {
        let best = progress.bestGameScore(game: game, level: safeLevel, key: game.usesKey ? key.name : nil)
        return VStack(alignment: .leading, spacing: 6) {
            Text(game.subtitle).font(.cardTitle).foregroundStyle(Color.textPrimary)
            Text(game.why).foregroundStyle(Color.textSecondary)
            HStack(spacing: 16) {
                Label(game.roundLength(level: safeLevel), systemImage: "timer")
                Label(best > 0 ? "Best \(best)" : "Not played yet", systemImage: "trophy")
                    .accessibilityIdentifier("game-best")
            }
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.textSecondary)
            .labelStyle(.titleAndIcon)
        }
    }
}
