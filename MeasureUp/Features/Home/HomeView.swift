import SwiftUI

/// The learner chooses the piece. Starting a lesson or playing a favourite never changes it.
struct HomeView: View {
    @Environment(\.library) private var library
    @Environment(ProgressStore.self) private var progress
    @Environment(AppEnvironment.self) private var app
    @Environment(MIDIManager.self) private var midi
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("song.last") private var lastSongID = ""
    @AppStorage("practice.goal") private var goalID = ""
    @AppStorage("lesson.firstTune") private var finishedFirstTune = false
    @State private var path = PathModel()
    @State private var bookOpen = SongbookView.Shelf.atStart != nil
    @State private var shelf = SongbookView.Shelf.atStart ?? .songs
    @State private var place = SongbookPlace()
    @State private var opened = Destination.atStart
    @State private var sheet: Sheet?
    @State private var selectedBar: Int?
    @State private var memory = PhraseMemory()

    private enum Sheet: String, Identifiable {
        case settings, progress
        var id: String { rawValue }
    }

    private enum Destination: Identifiable {
        case practice(Score, PracticeSettings, Int?)
        case firstLesson(Score)
        case lessons
        case skill(Thing.ID)

        var id: String {
            switch self {
            case .practice(let score, _, _): "practice-" + score.id
            case .firstLesson: "firstLesson"
            case .lessons: "lessons"
            case .skill(let id): "skill-" + id
            }
        }

        static var atStart: Self? {
            guard let screen = AppEnvironment.startScreen else { return nil }
            if screen == "path" { return .lessons }
            if screen.hasPrefix("thing-") { return .skill(String(screen.dropFirst(6))) }
            return nil
        }
    }

    private var piece: PilotPiece? {
        library.songs.first { $0.id == goalID }.flatMap(PilotPiece.init(score:))
    }

    var body: some View {
        GeometryReader { geo in
            let short = geo.size.height < 500 && geo.size.width > 575 && !type.isAccessibilitySize
            ScrollView {
                VStack(spacing: 0) {
                    HStack {
                        Text("MeasureUp").font(.system(.title2, design: .serif).weight(.bold))
                        Spacer()
                        RoundButton(title: "Settings", systemImage: "gearshape") { sheet = .settings }
                            .accessibilityIdentifier("openSettings")
                    }
                    .padding(.vertical, 8)
                    Divider()
                    let layout = short ? AnyLayout(HStackLayout(spacing: 36)) : AnyLayout(VStackLayout(spacing: 0))
                    layout {
                        feature(short: short)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.vertical, short ? 10 : 24)
                        index
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 12)
                    }
                    .frame(maxHeight: .infinity)
                }
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: short ? 1100 : 680, minHeight: geo.size.height)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.homePaper.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-home")
        .accessibilityHidden(bookOpen || opened != nil)
        .overlay {
            SongbookCard(isOpen: $bookOpen, shelf: $shelf)
                .environment(path).environment(place)
                .environment(\.closeSongbook, closeBook)
        }
        .fullScreenCover(item: $opened, onDismiss: refresh) { destination in
            cover(destination)
                .environment(path)
                .environment(\.openSongbook) { stage in
                    place.show(stage: stage)
                    shelf = .songs
                    bookOpen = true
                    opened = nil
                }
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .settings: SettingsView()
            case .progress:
                PlayingHistory(piece: piece, memory: memory, learned: path.learnedCount) { bar in
                    selectedBar = bar
                    sheet = nil
                }
            }
        }
        .task(id: library.songs) {
            await path.read(library.songs)
            refresh()
        }
        .onAppear {
            if AppEnvironment.startScreen?.hasPrefix("song-") == false { AppEnvironment.startScreen = nil }
            refresh()
        }
        .onChange(of: goalID) { selectedBar = nil; refresh() }
        .onChange(of: bookOpen) { if !bookOpen { refresh() } }
        .onChange(of: scenePhase) { if scenePhase == .active { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refresh() }
    }

    @ViewBuilder private func feature(short: Bool) -> some View {
        if let piece {
            PieceToday(piece: piece, memory: memory, selectedBar: selectedBar, short: short,
                       isCovered: bookOpen || opened != nil || sheet != nil) { settings, firstID in
                guard opened == nil else { return }
                selectedBar = nil
                opened = .practice(piece.score, settings, firstID)
            }
        } else if (finishedFirstTune || progress.hasPractised), let next = path.upNext.first {
            invitation("Next lesson", title: next.title, detail: next.why, action: "Start lesson") {
                opened = .skill(next.id)
            }
        } else if let starter = library.songs.first(where: { $0.id == PilotPiece.starter }) {
            invitation("First lesson", title: "Play your first tune",
                       detail: "Use three white keys to play a French folk tune. No need to read music.",
                       action: "Start first lesson") { opened = .firstLesson(starter) }
        }
    }

    private func invitation(_ label: String, title: String, detail: String, action: String,
                            start: @escaping () -> Void) -> some View {
        VStack(spacing: 16) {
            MusicHeading(label: label, title: title)
            Text(detail).foregroundStyle(Color.textSecondary).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home-next")
            Button(action, action: start)
                .buttonStyle(.primary)
                .accessibilityIdentifier("start-lesson")
                .padding(.top, 6)
        }
        .frame(maxWidth: 380)
        .multilineTextAlignment(.center)
    }

    private var index: some View {
        VStack(spacing: 0) {
            row("Songbook", piece == nil ? "Choose a piece to learn or play" : "Choose another piece or play a favourite", "openSongbook") {
                place.pages = NavigationPath()
                place.endSearch()
                place.look = .forYou
                shelf = .songs
                bookOpen = true
            }
            row("Lessons", "Build skills, one short lesson at a time", "home-path") { opened = .lessons }
            if piece != nil || progress.hasPractised || finishedFirstTune {
                row("My progress", "Review lessons and recent practice", "home-progress") { sheet = .progress }
            }
        }
    }

    private func row(_ title: String, _ detail: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Divider()
            Button(action: action) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.cardTitle)
                        Text(detail).font(.subheadline).foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Color.accent)
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 15)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier)
        }
    }

    private func closeBook() {
        bookOpen = false
        place.pages = NavigationPath()
    }

    private func refresh() {
        memory = piece?.memory() ?? PhraseMemory()
        path.refresh(songs: library.songs, progress: progress, lastSongID: piece?.score.id ?? lastSongID)
    }

    @ViewBuilder private func cover(_ destination: Destination) -> some View {
        switch destination {
        case .practice(let score, let settings, let firstID):
            afterSetup {
                NavigationStack {
                    SongPracticeView(score: score, settings: initialSettings(settings, for: score),
                                     isAdjustable: true, firstID: firstID, onSave: { memory = $0 })
                        .closeButton { opened = nil }
                }
            }
        case .firstLesson(let score):
            afterSetup {
                FirstTune(score: score, close: { opened = nil }, learn: {
                    goalID = score.id
                    opened = .practice(score, .lesson(score, from: 1, hands: .both), nil)
                }, choose: {
                    opened = nil
                    shelf = .songs
                    bookOpen = true
                })
            }
        case .lessons:
            LearningPathView { opened = nil }
        case .skill(let id):
            NavigationStack { ThingView(id: id).mapDestinations().closeButton { opened = nil } }
        }
    }

    // Onboarding may have selected the on-screen piano after the plan was made.
    private func initialSettings(_ plan: PracticeSettings, for score: Score) -> PracticeSettings {
        guard !plan.recall, !plan.withoutHints else { return plan }
        var settings = plan
        settings.view = PracticeSettings.saved(for: score).view
        return settings
    }

    @ViewBuilder private func afterSetup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if app.showsOnboarding && !midi.isConnected {
            OnboardingView { app.finishOnboarding() }
        } else {
            content()
        }
    }
}

private struct RoundButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 44

    @ViewBuilder var body: some View {
        let button = Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(.body.weight(.medium))
            .foregroundStyle(Color.textPrimary)
            .frame(width: size, height: size)
        // The look of the round buttons in the songbook's bar, so both screens share one button style.
        if #available(iOS 26, *) {
            button.glassEffect(.regular.interactive(), in: .circle)
        } else {
            button.background(Color.surface, in: Circle()).overlay(Circle().strokeBorder(Color.divider))
        }
    }
}

extension TodayItem {
    /// The result that counts as a good round: the pass mark of its skill, the clean bars a song test asks for, or a
    /// passed test. A game without a skill asks 80%.
    var goal: Double {
        switch self {
        // Its exercises ask for less than its games. Only passing them counts on the map.
        case .thing: PathTuning.songCleanShare
        case .warmUp: skill == nil ? 0.8 : PathTuning.gameAccuracy
        case .song: PathTuning.songCleanShare
        // A test reaches its goal only by passing, which the note shows as a passed skill.
        case .test: .infinity
        }
    }

    var title: String {
        switch self {
        case .warmUp(let game, _): game.title
        case .song(let score): score.title
        case .test(let id): Skill.all.first { $0.id == id }?.shortName ?? ""
        case .thing(let id): LearningMap.bundled.thing(id)?.title ?? ""
        }
    }

}

private extension SongbookView.Shelf {
    /// The screenshots and UI tests open the songbook by launch argument.
    static var atStart: Self? {
        switch AppEnvironment.startScreen {
        case "songs", "song-setup", "song-practice": .songs
        case "games": .games
        default: nil
        }
    }
}
