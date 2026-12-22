import SwiftUI

/// Home is one score. Each page is a day: today's practice as notes on the staff, the days before with what was played.
/// Swipe back through the days. Zoom in and the five lines of the staff spread into the strands of the path, one level
/// at a time, with Expression as a sixth line.
/// A note opens what it stands for, and when that closes, the note inks in with the result.
struct HomeView: View {
    @Environment(\.library) private var library
    @Environment(ProgressStore.self) private var progress
    @Environment(MIDIManager.self) private var midi
    @Environment(MicrophoneListener.self) private var microphone
    @AppStorage("song.last") private var lastSongID = ""
    /// A new key since the plan has lessons, so a plan made the same day before the update does not hide them.
    @AppStorage("today.planWithLessons") private var planRecord = ""
    @AppStorage("home.pinchShown") private var pinchShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    /// 0 shows the days, 1 the whole path, and anything between while pinching. `-screen mid-zoom` stops halfway, for screenshots.
    @State private var zoom: CGFloat = ["path": 1, "mid-zoom": 0.5][AppEnvironment.startScreen ?? ""] ?? 0
    @State private var zoomAtStart: CGFloat?
    /// The fingers' magnification when the pinch was recognised. The score starts from there, so the distance the
    /// fingers moved before the pinch was recognised never shows as a jump.
    @State private var magnificationAtStart: CGFloat = 1
    /// How fast the fingers last zoomed, in zoom per second, so letting go carries on at that speed.
    @State private var zoomVelocity: CGFloat = 0
    /// Resets by itself when a pinch is cancelled, so a cancelled pinch still settles and the next one starts afresh.
    @GestureState private var isPinching = false
    /// 0 shows today, 1 the day practised before, and so on. Between two pages while swiping.
    @State private var daysBack: CGFloat = 0
    @State private var daysBackAtStart: CGFloat?
    /// Today's results as drawn. They catch up after a screen closes, so the learner sees the note ink in.
    @State private var shownResults: [String: Double] = [:]
    /// The day home shows as today. Home stays open overnight (an iPad keeps the app for days), so it moves on by
    /// itself at midnight and when the app comes back, with a new plan and no results yet.
    @State private var day = Calendar.current.startOfDay(for: .now)
    /// The number of passed skills as the header shows it. It counts up after a note inks in.
    @State private var shownPassed: Int?
    /// Set from the start, so home is out of reach under it from the first frame.
    @State private var opened = Opened.atStart
    /// Whether the songbook card at the foot of home is pulled up over the whole screen.
    @State private var bookOpen = SongbookView.Shelf.atStart != nil
    @State private var shelf = SongbookView.Shelf.atStart ?? .songs
    @State private var showsSettings = false
    /// The note a game or song is about to grow out of. It fills with the stage colour first.
    @State private var openingSource: String?
    /// The notes home heard, to find the song they start, and when the last one came.
    @State private var heard: [Int] = []
    @State private var finder: SongFinder?
    @State private var lastHeard = Date.distantPast
    /// The first songs of the songbook, worked out here once, so switching shelves never analyses the songs again.
    @State private var songbookTop: [SongbookTop.Row] = []
    /// The songbook's switch row and its first song, growing with the text size.
    @ScaledMetric(relativeTo: .title2) private var switchRowHeight: CGFloat = 48
    @ScaledMetric(relativeTo: .body) private var firstRowHeight: CGFloat = 76
    /// The level the path shows: the learner's own until another is picked. Kept up to date with the songs and results,
    /// not worked out on every frame of a pinch.
    @State private var currentLevel = PathLevel.foundations
    @State private var pickedLevel: PathLevel?
    @State private var levelPieces: [PathLevel: LevelPiece] = [:]
    @Namespace private var zoomSpace

    var body: some View {
        let states = PathProgress.states(lastPassed: progress.skillsLastPassed)
        let plan = todayPlan(states: states)
        let pages = [DayPage(day: day, notes: todayNotes(plan: plan))] + pastPages()
        let next = plan.first { shownResults[$0.key] == nil }
        let page = min(max(Int(daysBack.rounded()), 0), pages.count - 1)
        Group {
            if dynamicTypeSize.isAccessibilitySize && zoom == 0 {
                accessibleToday(notes: pages[0].notes, next: next, states: states)
            } else {
                score(pages: pages, page: page, plan: plan, next: next, states: states)
                    // The path is a map of small notes, with no room for larger labels.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .background(Color.homePaper.ignoresSafeArea())
        // Under a screen home opened, home is out of reach, so lookups find only that screen.
        .accessibilityElement(children: opened == nil && !bookOpen ? .contain : .ignore)
        .accessibilityIdentifier("screen-home")
        // Under the open songbook home is out of reach, also for VoiceOver and its hit test.
        .accessibilityHidden(bookOpen)
        .overlay { songbookCard.environment(\.songbookTop, songbookTop) }
        .fullScreenCover(item: $opened, onDismiss: inkNewResults) { opened in
            cover(opened).navigationTransition(.zoom(sourceID: opened.source, in: zoomSpace))
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .onNoteOn { note in
            // Only a real piano or the microphone: a tap on screen keys elsewhere never counts.
            guard note.source != .screen, opened == nil, !bookOpen, zoom == 0, daysBack == 0 else { return }
            hear(note)
        }
        .task(id: library.songs.count) {
            progress.recordSkillPasses(PathProgress.skillsPassedEarlier(songs: PathProgress.analyse(library.songs),
                                                                         bests: { progress.songBests(for: $0.id) },
                                                                         passed: Set(progress.skillsLastPassed.keys)))
        }
        .onAppear {
            startDay()
            clearStartScreen()
            refreshPeek()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in startDay() }
        .onChange(of: scenePhase) { if scenePhase == .active { startDay() } }
        .onChange(of: library.songs.count) { refreshPeek() }
        .onChange(of: lastSongID) { refreshPeek() }
        .onChange(of: opened == nil) {
            guard opened == nil else { return }
            // The note lightens while the screen shrinks back into it, not after.
            withAnimation(.easeOut(duration: 0.3)) { openingSource = nil }
            refreshPeek()
            // Lessons shown in the meantime leave the plan.
            keepPlan()
        }
        .task { await showPinch() }
        // A cancelled pinch has no speed to carry.
        .onChange(of: isPinching) { if !isPinching { settleZoom(velocity: 0) } }
    }

    private func score(pages: [DayPage], page: Int, plan: [TodayItem], next: TodayItem?, states: [String: PathProgress.State]) -> some View {
        GeometryReader { geometry in
            HomeScore(zoom: zoom, daysBack: daysBack, size: geometry.size, pages: pages, next: next, states: states, planCount: plan.count,
                      nextDetail: next.map { $0.detail(lastSongID: lastSongID, hands: songHands($0)) } ?? "",
                      startHint: midi.isConnected || microphone.isListening ? "Tap the note, or play a song's first notes." : "Tap the note to start.",
                      pickedSkill: plan.lazy.compactMap { if case .test(let id) = $0 { id } else { nil } }.first,
                      openingSource: openingSource,
                      level: pickedLevel ?? currentLevel, levelPiece: levelPieces[pickedLevel ?? currentLevel],
                      zoomSpace: zoomSpace, open: { open($0, from: $1) }, openSkill: { opened = .skill($0, from: "skill-\($0.id)") })
                .contentShape(Rectangle())
                .gesture(swipe(width: geometry.size.width, lastPage: pages.count - 1))
        }
        .safeAreaInset(edge: .top, spacing: 0) { header(page: pages[page], isToday: page == 0, states: states) }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        // Over the header and the footer too: fingers that start apart to pinch back to today often start there.
        .contentShape(Rectangle())
        .simultaneousGesture(pinch)
    }

    // MARK: Largest text sizes

    /// At the accessibility text sizes the score has no room for its labels. Today becomes a small staff and a plain
    /// list, and the buttons go under the title.
    private func accessibleToday(notes: [DayNote], next: TodayItem?, states: [String: PathProgress.State]) -> some View {
        let passed = shownPassed ?? states.values.filter(\.isPassed).count
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Today").font(.screenTitle).foregroundStyle(Color.textPrimary)
                HStack(spacing: 12) {
                    RoundButton(title: "Songbook", systemImage: "book") { bookOpen = true }
                        .accessibilityIdentifier("openSongbook")
                    RoundButton(title: "Settings", systemImage: "gearshape") { showsSettings = true }
                        .accessibilityIdentifier("openSettings")
                }
                Text(Date.now.dayLine(withWeekday: true)).font(.subheadline).foregroundStyle(Color.textSecondary)
                Button("Lessons, \(lessonsLearned) of \(Lesson.all.count)") { opened = .lessons(from: Self.lessonsSource) }
                    .font(.subheadline.weight(.medium))
                    .accessibilityIdentifier("home-lessons")
                Button("\(passed) of \(Skill.all.count) skills") { withAnimation(.spring(duration: 0.7, bounce: 0.1)) { zoom = 1 } }
                    .font(.subheadline.weight(.medium))
                    .accessibilityLabel("Your path, \(passed) of \(Skill.all.count) skills")
                    .accessibilityIdentifier("home-path")
                CompactStaff(notes: notes, next: next)
                ForEach(notes) { note in
                    let source = DayPage.source(page: 0, key: note.item.key)
                    Button { open(note.item, from: source) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(note.item.title).font(.cardTitle).foregroundStyle(note.item == next ? Color.accent : Color.textPrimary)
                            Text(note.item.detail(lastSongID: lastSongID, hands: songHands(note.item))).font(.subheadline).foregroundStyle(Color.textSecondary)
                            if let resultText = note.resultText {
                                Text(resultText).font(.system(.subheadline, design: .serif)).foregroundStyle(Color.textPrimary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: source, in: zoomSpace)
                    .accessibilityValue(note.accessibilityValue(isNext: note.item == next))
                    .accessibilityIdentifier("today-\(note.item.key)")
                    Divider()
                }
            }
            .padding(20)
        }
    }

    // MARK: Header and footer

    private func header(page: DayPage, isToday: Bool, states: [String: PathProgress.State]) -> some View {
        let passed = shownPassed ?? states.values.filter(\.isPassed).count
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                zoomSwap {
                    Text(page.title).id(page.title).transition(.opacity)
                } path: {
                    Text("Your path")
                }
                .font(.screenTitle)
                .foregroundStyle(Color.textPrimary)
                Spacer()
                RoundButton(title: "Settings", systemImage: "gearshape") { showsSettings = true }
                    .accessibilityIdentifier("openSettings")
            }
            zoomSwap {
                Text(page.day.dayLine(withWeekday: isToday))
            } path: {
                Text("\(passed) of \(Skill.all.count) skills passed")
            }
            .font(.subheadline)
            .foregroundStyle(Color.textSecondary)
            zoomSwap {
                HStack(spacing: 8) {
                    Button { opened = .lessons(from: Self.lessonsSource) } label: {
                        chip { Text("Lessons \(lessonsLearned) of \(Lesson.all.count)").monospacedDigit() }
                    }
                    .matchedTransitionSource(id: Self.lessonsSource, in: zoomSpace) { $0.clipShape(RoundedRectangle(cornerRadius: 16)) }
                    .accessibilityLabel("Lessons, \(lessonsLearned) of \(Lesson.all.count) learned")
                    .accessibilityIdentifier("home-lessons")
                    Button { withAnimation(.spring(duration: 0.7, bounce: 0.1)) { zoom = 1 } } label: {
                        chip {
                            Text("\(passed) of \(Skill.all.count) skills")
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(passed)))
                        }
                    }
                    .accessibilityLabel("Your path, \(passed) of \(Skill.all.count) skills")
                    .accessibilityIdentifier("home-path")
                }
            } path: {
                Button { withAnimation(.spring(duration: 0.7, bounce: 0.1)) { zoom = 0 } } label: {
                    Label("Back to today", systemImage: "chevron.left")
                }
                .accessibilityIdentifier("home-today")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.textPrimary)
            .frame(minHeight: 44)
        }
        .animation(.easeInOut(duration: 0.2), value: page.title)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private func chip(@ViewBuilder _ text: () -> some View) -> some View {
        HStack(spacing: 6) {
            text().lineLimit(1)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .overlay(Capsule().strokeBorder(Color.divider))
    }

    private static let lessonsSource = "lessons"

    private var lessonsLearned: Int {
        LessonProgress.states(plays: progress.plays).values.filter { !$0.isToLearn }.count
    }

    private var cardHeaderHeight: CGFloat { SongbookCard.grabberStrip + switchRowHeight }

    /// The closed songbook card's height above the bottom safe area: its switch and its first song.
    private var closedCardHeight: CGFloat { cardHeaderHeight + firstRowHeight }

    /// Room at the foot of today for the closed songbook card and, while a piano listens, the notes it heard. Pinching
    /// to the path slides the card down and the path's hint shows here. The room stays the same, so the score never
    /// changes size while it zooms.
    private var footer: some View {
        let isListening = midi.isConnected || microphone.isListening
        return VStack(spacing: 0) {
            if isListening {
                // The notes heard so far, in brass. The song that they start grows out of them.
                HStack(spacing: 8) {
                    Circle().fill(Color.accent).frame(width: 7, height: 7)
                        .opacity(heard.isEmpty ? 0.5 : 1)
                    OpeningStaff(notes: heard, lineGap: 4, ink: .accent)
                        .frame(width: CGFloat(max(heard.count, 1)) * 16 + 30, height: 34)
                        .opacity(heard.isEmpty ? 0 : 1)
                        .matchedTransitionSource(id: Self.heardSource, in: zoomSpace) { $0.clipShape(RoundedRectangle(cornerRadius: 8)) }
                    Spacer()
                }
                .font(.footnote)
                .foregroundStyle(Color.textSecondary)
                .padding(.horizontal, 20)
                .frame(maxWidth: 760)
                .frame(height: 40)
                .opacity(max(0, 1 - zoom * 2))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(heard.isEmpty ? "Listening for the first notes of a song" : "Heard ^[\(heard.count) note](inflect: true)")
                .accessibilityIdentifier("home-listening")
            }
            VStack(alignment: .leading, spacing: 10) {
                levelPicker
                Text("Tap a note to see its test. Pinch to go back to today.")
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
            }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .modifier(ZoomFade(zoom: zoom, isPath: true))
                .allowsHitTesting(zoom >= 0.5)
                .accessibilityHidden(zoom < 0.5)
        }
        .frame(height: closedCardHeight + (isListening ? 40 : 0))
    }

    /// The songbook card over home, from the bottom edge of the screen up to under the status bar.
    private var songbookCard: some View {
        GeometryReader { proxy in
            let bottom = proxy.safeAreaInsets.bottom
            SongbookCard(isOpen: $bookOpen, shelf: $shelf,
                         closedHeight: closedCardHeight + bottom, headerHeight: cardHeaderHeight, openHeight: proxy.size.height + bottom,
                         statusBarHeight: proxy.safeAreaInsets.top)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .offset(y: zoom * (closedCardHeight + bottom + 40))
                .allowsHitTesting(zoom < 0.5)
                .accessibilityHidden(zoom >= 0.5)
                // Under the status bar by padding, not by the safe area: inside the card nothing ever sees the status
                // bar's inset, so no list inside takes it as content inset, however the card moves or a screen is
                // pushed and popped.
                .padding(.top, proxy.safeAreaInsets.top)
                .ignoresSafeArea(edges: [.top, .bottom])
        }
        .onChange(of: bookOpen) { if !bookOpen { refreshPeek() } }
    }

    /// Called when the songs or the results may have changed.
    private func refreshPeek() {
        finder = SongFinder(songs: library.songs)
        songbookTop = SongbookTop.rows(songs: library.songs, lastSongID: lastSongID, progress: progress,
                                       todaySongID: todaySongID())
        refreshLevels()
    }

    /// The song on today's plan, if there is one: the songbook's first row then is the next song on the path, not the same song twice.
    private func todaySongID() -> String? {
        let plan = todayPlan(states: PathProgress.states(lastPassed: progress.skillsLastPassed))
        return plan.lazy.compactMap { if case .song(let score) = $0 { score.id } else { nil } }.first
    }

    /// The learner's level, and the piece that ends each level: a finished song of it, else the next piece, else its
    /// easiest song.
    private func refreshLevels() {
        let songs = PathProgress.analyse(library.songs)
        let states = PathProgress.states(lastPassed: progress.skillsLastPassed)
        currentLevel = PathProgress.currentLevel(states: states, songs: songs, finished: isFinished)
        let piece = PathProgress.nextPiece(songs: songs, states: states, bests: { progress.songBests(for: $0.id) }, finished: isFinished)
        levelPieces = [:]
        for level in PathLevel.allCases {
            let levelSongs = songs.filter { PathLevel(difficulty: $0.analysis.difficulty) == level }
                .sorted { $0.analysis.difficulty < $1.analysis.difficulty }.map(\.score)
            let finished = levelSongs.first(where: isFinished)
            let next = levelSongs.first { $0.id == piece?.score.id }
            if let song = finished ?? next ?? levelSongs.first { levelPieces[level] = LevelPiece(title: song.title, isFinished: finished != nil) }
        }
    }

    /// The three levels of the path, the one on show in brass.
    private var levelPicker: some View {
        HStack(spacing: 8) {
            ForEach(PathLevel.allCases) { level in
                let isShown = level == (pickedLevel ?? currentLevel)
                Button { withAnimation(.easeInOut(duration: 0.25)) { pickedLevel = level } } label: {
                    Text(level.title)
                        .font(.subheadline.weight(isShown ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(isShown ? Color.accent : Color.textPrimary)
                        .overlay(Capsule().strokeBorder(isShown ? Color.accent : Color.divider))
                }
                .accessibilityAddTraits(isShown ? .isSelected : [])
                .accessibilityIdentifier("path-level-\(level.rawValue)")
            }
        }
    }

    // MARK: Play to open

    /// A note from the piano or the microphone. Once the notes played so far start only one song, that song opens.
    /// A pause starts over, and notes that start no song fall away from the front.
    private func hear(_ note: NoteInput.NoteOn) {
        if note.time.timeIntervalSince(lastHeard) > 2.5 { heard = [] }
        lastHeard = note.time
        guard let finder else { return }
        var notes = heard + [note.note]
        while notes.count > 1, finder.candidates(for: notes).isEmpty { notes.removeFirst() }
        withAnimation(.easeOut(duration: 0.15)) { heard = Array(notes.suffix(8)) }
        guard let id = finder.match(for: notes), let score = library.songs.first(where: { $0.id == id }) else { return }
        // No pause: the song grows out of the notes just heard, while the last one is still drawing in. They clear
        // once the song closes, after it has shrunk back into them.
        openOnStage(.song(score, from: Self.heardSource))
    }

    private static let heardSource = "heard"

    /// The days' version of a text and the path's, in one place. They swap with the zoom and never show together.
    private func zoomSwap(@ViewBuilder _ day: () -> some View, @ViewBuilder path: () -> some View) -> some View {
        ZStack(alignment: .leading) {
            day().modifier(ZoomFade(zoom: zoom, isPath: false)).allowsHitTesting(zoom < 0.5).accessibilityHidden(zoom >= 0.5)
            path().modifier(ZoomFade(zoom: zoom, isPath: true)).allowsHitTesting(zoom >= 0.5).accessibilityHidden(zoom < 0.5)
        }
    }

    // MARK: Gestures

    /// Swipe right for the days before, left back to today. Pages snap, and the edges give a little.
    private func swipe(width: CGFloat, lastPage: Int) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard zoom == 0 else { return }
                let start = daysBackAtStart ?? daysBack
                daysBackAtStart = start
                let wanted = start + value.translation.width / width
                let clamped = min(max(wanted, 0), CGFloat(lastPage))
                daysBack = clamped + (wanted - clamped) * 0.25
            }
            .onEnded { value in
                guard let start = daysBackAtStart else { return }
                daysBackAtStart = nil
                let flung = (start + value.predictedEndTranslation.width / width).rounded()
                let target = min(max(flung, start - 1, 0), start + 1, CGFloat(lastPage))
                withAnimation(.settle(from: daysBack, to: target, velocity: value.velocity.width / width, duration: 0.45, bounce: 0.12)) {
                    daysBack = target
                }
            }
    }

    /// Spread the fingers to zoom into the path, pinch them together to come back to today. The score follows the
    /// fingers; let go and it settles on the nearer end.
    private var pinch: some Gesture {
        MagnifyGesture()
            .updating($isPinching) { _, pinching, _ in pinching = true }
            .onChanged { value in
                let start = zoomAtStart ?? zoom
                if zoomAtStart == nil {
                    zoomAtStart = start
                    magnificationAtStart = max(value.magnification, 0.01)
                    if daysBack != 0 { withAnimation(.spring(duration: 0.4)) { daysBack = 0 } }
                }
                zoom = min(max(start + log2(value.magnification / magnificationAtStart), 0), 1)
                // How fast log2(magnification) changes.
                zoomVelocity = value.velocity / (max(value.magnification, 0.01) * log(2))
            }
            .onEnded { _ in settleZoom(velocity: zoomVelocity) }
    }

    private func settleZoom(velocity: CGFloat) {
        guard let start = zoomAtStart else { return }
        zoomAtStart = nil
        zoomVelocity = 0
        // A small pinch is enough to switch.
        let target: CGFloat = start < 0.5 ? (zoom > 0.2 ? 1 : 0) : (zoom < 0.8 ? 0 : 1)
        withAnimation(.settle(from: zoom, to: target, velocity: velocity, duration: 0.55, bounce: 0.12)) { zoom = target }
    }

    /// On the first launch the staff opens a little and closes again by itself, so the learner sees it can be pinched.
    private func showPinch() async {
        guard !pinchShown, !AppEnvironment.isUITesting, !reduceMotion, zoom == 0 else { return }
        try? await Task.sleep(for: .seconds(1.2))
        withAnimation(.spring(duration: 0.6, bounce: 0.1)) { zoom = 0.15 }
        try? await Task.sleep(for: .seconds(0.7))
        withAnimation(.spring(duration: 0.7, bounce: 0.3)) { zoom = 0 }
        pinchShown = true
    }

    // MARK: Today

    /// Made once a day and kept, so the plan does not change under the learner's hands.
    private func todayPlan(states: [String: PathProgress.State]) -> [TodayItem] {
        let lessons = LessonProgress.states(plays: progress.plays)
        if let saved = savedPlan(lessons: lessons) { return saved }
        let piece = PathProgress.nextPiece(songs: PathProgress.analyse(library.songs), states: states,
                                           bests: { progress.songBests(for: $0.id) }, finished: isFinished)
        let song = library.songs.first { $0.id == lastSongID } ?? firstSong(states: states)
        return TodayPlan.lessonItems(lessons, states: states, song: piece?.score ?? song)
            ?? TodayPlan.items(states: states, piece: piece, song: song)
    }

    private func savedPlan(lessons: [Lesson.ID: LessonProgress.State]) -> [TodayItem]? {
        guard let saved = TodayPlan.saved(planRecord, songs: library.songs) else { return nil }
        let today = progress.plays.filter { Calendar.current.isDateInToday($0.date) }
        return TodayPlan.isOutdated(saved, lessons: lessons, plays: today) ? nil : saved
    }

    /// Saves today's plan when there is none yet, or when the saved one no longer fits.
    private func keepPlan() {
        guard savedPlan(lessons: LessonProgress.states(plays: progress.plays)) == nil else { return }
        planRecord = TodayPlan.record(todayPlan(states: PathProgress.states(lastPassed: progress.skillsLastPassed)))
    }

    private func isFinished(_ score: Score) -> Bool {
        PathProgress.isFinished(score, bests: progress.songBests(for: score.id), plays: progress.plays)
    }

    /// A song of today is learned right hand first, then with both hands. An exercise is always both parts.
    private func hands(for score: Score) -> Hands {
        TechniqueExercise.allCases.contains { $0.score.id == score.id } ? .both
            : PathProgress.pieceHands(score, bests: progress.songBests(for: score.id), bars: PracticeSettings.saved(for: score).bars)
    }

    private func songHands(_ item: TodayItem) -> Hands? {
        if case .song(let score) = item { hands(for: score) } else { nil }
    }

    /// Before any song is played: a song that trains one of the next skills of the path.
    private func firstSong(states: [String: PathProgress.State]) -> Score? {
        let songs = PathProgress.analyse(library.songs)
        return Skill.all.lazy.filter { states[$0.id] == .next }.compactMap { PathProgress.songs(for: $0, in: songs).first }.first
    }

    /// Keeps today's plan and draws today's results as they are, when home appears and again whenever the day has
    /// changed since: yesterday's plan and notes never stay on screen as today's.
    private func startDay() {
        let today = Calendar.current.startOfDay(for: .now)
        let isNewDay = today != day
        day = today
        let states = PathProgress.states(lastPassed: progress.skillsLastPassed)
        let plan = todayPlan(states: states)
        keepPlan()
        guard isNewDay || shownPassed == nil else { return }
        shownResults = todayResults(plan: plan)
        shownPassed = states.values.filter(\.isPassed).count
        daysBack = 0
    }

    /// The result of each plan item done today, and of everything else played today.
    private func todayResults(plan: [TodayItem]) -> [String: Double] {
        let calendar = Calendar.current
        let plays = progress.plays.filter { calendar.isDateInToday($0.date) }
        let passedToday = Set(progress.skillsLastPassed.filter { calendar.isDateInToday($0.value) }.keys)
        var results = Dictionary(plays.map { ($0.item, $0.result) }, uniquingKeysWith: max)
        for item in plan { results[item.key] = TodayPlan.result(of: item, plays: plays, passedToday: passedToday) }
        return results
    }

    /// The plan, then whatever else was played today in the order it was last played, as far as it is drawn yet.
    private func todayNotes(plan: [TodayItem]) -> [DayNote] {
        let covered = Set(plan.map(\.key) + plan.compactMap(\.skill).compactMap(\.gameKey))
        let played = progress.plays.filter { Calendar.current.isDateInToday($0.date) }.map(\.item)
        let lastPlayed = Dictionary(played.enumerated().map { ($1, $0) }, uniquingKeysWith: max)
        let extras = shownResults.keys.filter { !covered.contains($0) }
            .sorted { (lastPlayed[$0] ?? .max, $0) < (lastPlayed[$1] ?? .max, $1) }
            .compactMap { TodayItem(key: $0, songs: library.songs) }
        return (plan + extras).map { note($0, on: .now, result: shownResults[$0.key]) }
    }

    /// The days practised before today, newest first, each with the best result of everything played that day.
    private func pastPages() -> [DayPage] {
        let calendar = Calendar.current
        let byDay = Dictionary(grouping: progress.plays.filter { !calendar.isDateInToday($0.date) }) { calendar.startOfDay(for: $0.date) }
        let days = Set(byDay.keys).union(progress.practiceDays.filter { !calendar.isDateInToday($0) })
        return days.sorted(by: >).prefix(60).map { day in
            var notes: [DayNote] = []
            for play in byDay[day] ?? [] {
                if let index = notes.firstIndex(where: { $0.item.key == play.item }) {
                    notes[index].result = max(notes[index].result ?? 0, play.result)
                } else if let item = TodayItem(key: play.item, songs: library.songs) {
                    notes.append(note(item, on: day, result: play.result))
                }
            }
            return DayPage(day: day, notes: notes)
        }
    }

    /// A note for an item played or planned on `day`, with the skill it stands for: the one its game or test checks,
    /// or for a song the first skill it trains that was not passed before that day.
    private func note(_ item: TodayItem, on day: Date, result: Double?) -> DayNote {
        let passedThatDay = Set(progress.skillsLastPassed.filter { Calendar.current.isDate($0.value, inSameDayAs: day) }.keys)
        let skill = item.skill ?? {
            guard case .song(let score) = item else { return nil }
            let analysis = SongAnalysis(score: score)
            return Skill.all.first { (progress.skillsLastPassed[$0.id] == nil || passedThatDay.contains($0.id)) && $0.trainedBy?(analysis) == true }
        }()
        return DayNote(item: item, skill: skill, result: result, passesSkill: skill.map { passedThatDay.contains($0.id) } ?? false)
    }

    private func inkNewResults() {
        heard = []
        let states = PathProgress.states(lastPassed: progress.skillsLastPassed)
        let results = todayResults(plan: todayPlan(states: states))
        let passed = states.values.filter(\.isPassed).count
        guard results != shownResults || shownPassed != passed else { return }
        Task { @MainActor in
            // After the screen has shrunk back into its note.
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.spring(duration: 0.6, bounce: 0.3)) { shownResults = results }
            // The skill count follows once the note has inked in.
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.spring(duration: 0.5)) { shownPassed = passed }
        }
    }

    // MARK: Screens

    private enum Opened: Identifiable {
        case game(GameSession, from: String)
        case song(Score, hands: Hands? = nil, from: String)
        case skill(Skill, from: String)
        case lesson(LessonSession, from: String)
        case lessons(from: String)
        /// Today's plan as one lesson.
        case today(TodayRun, from: String)

        var id: String { source }

        static var atStart: Opened? {
            switch AppEnvironment.startScreen {
            default: nil
            }
        }

        /// The view the screen grows out of, and shrinks back into.
        var source: String {
            switch self {
            case .game(_, let from), .song(_, _, let from), .skill(_, let from), .lesson(_, let from), .lessons(let from), .today(_, let from): from
            }
        }
    }

    private func open(_ item: TodayItem, from source: String) {
        // A note of today's plan that is not done yet starts the plan there: the rest follows by itself.
        let plan = todayPlan(states: PathProgress.states(lastPassed: progress.skillsLastPassed))
        if source == DayPage.source(page: 0, key: item.key), plan.contains(item), shownResults[item.key] == nil,
           let run = TodayRun(first: item, plan: plan, isDone: { shownResults[$0.key] != nil }) {
            if case .test = item { opened = .today(run, from: source) } else { openOnStage(.today(run, from: source)) }
            return
        }
        switch item {
        case .warmUp(let game, let level): openOnStage(.game(GameSession(game: game, level: level), from: source))
        case .song(let score): openOnStage(.song(score, hands: hands(for: score), from: source))
        case .test(let id): if let skill = Skill.all.first(where: { $0.id == id }) { opened = .skill(skill, from: source) }
        case .lesson(let id): if let lesson = Lesson.with(id: id) { openOnStage(.lesson(LessonSession(lesson: lesson), from: source)) }
        case .proof(let id): if let lesson = Lesson.with(id: id) { openOnStage(.lesson(LessonSession(lesson: lesson, isProof: true), from: source)) }
        }
    }

    /// Games and songs play on the dark stage. Its colour first fills the note, so the screen grows out of a dark note
    /// instead of cutting from paper to black.
    private func openOnStage(_ screen: Opened) {
        // In the same moment, not before: the note darkens while the screen grows out of it, without a pause.
        withAnimation(.easeIn(duration: 0.12)) { openingSource = screen.source }
        opened = screen
    }

    @ViewBuilder private func cover(_ opened: Opened) -> some View {
        switch opened {
        case .game(let session, _):
            GameView(session: session)
        case .song(let score, let hands, _):
            NavigationStack {
                SongPracticeView(score: score, settings: settings(for: score, hands: hands), isAdjustable: true).closeButton { self.opened = nil }
            }
        case .skill(let skill, _):
            NavigationStack { SkillView(skill: skill).closeButton { self.opened = nil } }
        case .lesson(let session, _):
            LessonView(session: session)
        case .lessons:
            NavigationStack { LessonsView().closeButton { self.opened = nil } }
        case .today(let run, _):
            TodayRunView(run: run, onLeave: { self.opened = nil }) { screen, close in
                switch screen {
                case .game(let session):
                    GameView(session: session, onClose: close)
                case .song(let score):
                    NavigationStack {
                        SongPracticeView(score: score, settings: settings(for: score, hands: hands(for: score)), isAdjustable: true).closeButton(close)
                    }
                case .test(let skill):
                    NavigationStack { SkillView(skill: skill).closeButton(close) }
                case .lesson(let session):
                    LessonView(session: session, onClose: close)
                }
            }
        }
    }

    /// The settings kept for the song, with today's hands when home picked them.
    private func settings(for score: Score, hands: Hands?) -> PracticeSettings {
        var settings = PracticeSettings.saved(for: score)
        if let hands {
            settings.hands = hands
            settings.playsOtherHand = settings.playsOtherHand && hands != .both
        }
        return settings
    }

    /// The screenshots and UI tests open a screen by launch argument, and only once.
    private func clearStartScreen() {
        // The songs screen opens the song itself and clears the start screen then.
        if AppEnvironment.startScreen?.hasPrefix("song-") == false { AppEnvironment.startScreen = nil }
    }
}

// MARK: - The score

/// A day of the score and what was played on it.
private struct DayPage: Identifiable {
    let day: Date
    let notes: [DayNote]
    var id: Date { day }

    var title: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide))
    }

    static func source(page: Int, key: String) -> String { "page\(page)-\(key)" }
}

/// The song that ends a level, as the path shows it.
private struct LevelPiece {
    let title: String
    let isFinished: Bool
}

private struct DayNote: Identifiable {
    enum Ink { case planned, played, reachedGoal, passedSkill }

    let item: TodayItem
    let skill: Skill?
    var result: Double?
    /// The item passed its skill that day.
    let passesSkill: Bool
    var id: String { item.key }

    var ink: Ink {
        guard let result else { return .planned }
        if passesSkill { return .passedSkill }
        return result >= item.goal ? .reachedGoal : .played
    }

    /// The result in words, such as "75%", or "Passed" for a passed test.
    var resultText: String? {
        if case .test = item, passesSkill { return "Passed" }
        if case .lesson = item, let result { return result >= item.goal ? "Learned" : "Not finished" }
        return result?.formatted(.percent.precision(.fractionLength(0)))
    }

    /// The staff line of the note's strand, top line first, like the strands of the path. Reading when it trains none.
    /// A day has five lines, so Expression, the path's sixth, shares the line of technique.
    var line: Int {
        let strand = item.lesson?.strand ?? skill?.strand ?? .reading
        return Strand.allCases.firstIndex(of: strand == .expression ? .technique : strand) ?? 0
    }
}

/// Where everything sits, for a zoom between the days (0) and the path (1), and a scroll position through the days.
private struct HomeLayout {
    let size: CGSize
    let zoom: CGFloat
    let daysBack: CGFloat
    var level = PathLevel.foundations
    /// The height of the labels under the notes, and of the next item's detail under them.
    var labelsHeight: CGFloat = 0
    var detailHeight: CGFloat = 0
    /// Room at the left of each day for the names of the staff's lines.
    var lineNamesWidth: CGFloat = 0

    /// The notes and the path stay in a column this wide on iPad; the staff lines run across the whole screen.
    var content: (minX: CGFloat, width: CGFloat) {
        let width = min(size.width, 760)
        return ((size.width - width) / 2, width)
    }

    var dayGap: CGFloat { min(max(min(size.width, size.height) * 0.065, 20), 48) }
    /// The staff's middle line at a third of the height, or higher when what goes under it would not fit.
    private var dayTop: CGFloat { max(min(size.height / 3 - 2 * dayGap, size.height - 4 * dayGap - belowStaff), dayGap) }
    var dayBottom: CGFloat { dayTop + 4 * dayGap }
    var labelsTop: CGFloat { dayBottom + dayGap * 1.2 }
    var detailTop: CGFloat { labelsTop + labelsHeight + 12 }
    private var belowStaff: CGFloat { dayGap * 1.2 + labelsHeight + 12 + detailHeight }
    /// The strands keep a readable distance and do not stretch over a tall iPad screen. Room under the last for the level piece.
    private var pathGap: CGFloat { min((size.height - 100) / CGFloat(Strand.allCases.count - 1), 120) }
    private var pathTop: CGFloat { max(40, (size.height - 40 - CGFloat(Strand.allCases.count - 1) * pathGap) * 0.4) }
    /// Under the last strand: the level piece.
    var levelPieceY: CGFloat { lineY(Strand.allCases.count - 1) + 40 }
    var pathMargin: CGFloat { 24 }

    func lineY(_ line: Int) -> CGFloat { mix(dayLineY(line), pathTop + CGFloat(line) * pathGap) }

    func dayLineY(_ line: Int) -> CGFloat { dayTop + CGFloat(line) * dayGap }

    func pageX(_ page: Int) -> CGFloat { (daysBack - CGFloat(page)) * size.width }

    /// From the left of the column to the bar line that opens a day.
    var barOffset: CGFloat { max(content.width * 0.06, lineNamesWidth) }

    func barX(page: Int) -> CGFloat { pageX(page) + content.minX + barOffset }

    /// The clef sits between the bar line and the first note.
    func clefX(page: Int) -> CGFloat { barX(page: page) + dayGap * 1.4 }

    private var notesMinX: CGFloat { barOffset + dayGap * 3 }

    func slotWidth(count: Int) -> CGFloat { (content.width * 0.98 - notesMinX) / CGFloat(max(count, 1)) }

    /// How many notes a day's bar holds with room for their heads and two lines of label each: four on iPhone and iPad.
    var noteRoom: Int { max(1, Int((content.width * 0.98 - notesMinX) / (dayGap * 2.3))) }

    func dayNote(page: Int, index: Int, count: Int, line: Int) -> CGPoint {
        CGPoint(x: pageX(page) + content.minX + notesMinX + slotWidth(count: count) * (CGFloat(index) + 0.5), y: dayLineY(line))
    }

    /// Where a skill of the level on show sits, or nil for a skill of another level.
    func skillNote(_ skill: Skill) -> CGPoint? {
        guard skill.level == level else { return nil }
        let skills = Skill.all.filter { $0.strand == skill.strand && $0.level == level }
        let index = skills.firstIndex { $0.id == skill.id } ?? 0
        let width = content.width - 2 * pathMargin
        return CGPoint(x: content.minX + pathMargin + width * (CGFloat(index) + 0.5) / CGFloat(skills.count),
                       y: lineY(Strand.allCases.firstIndex(of: skill.strand) ?? 0))
    }

    func mix(_ day: CGFloat, _ path: CGFloat) -> CGFloat { day + (path - day) * zoom }

    func mix(_ day: CGPoint, _ path: CGPoint) -> CGPoint { CGPoint(x: mix(day.x, path.x), y: mix(day.y, path.y)) }
}

/// The score drawn for one zoom and scroll position. Both are animatable, so a snap after a pinch or a swipe moves
/// every line and note together, frame by frame.
private struct HomeScore: View, Animatable {
    var zoom: CGFloat
    var daysBack: CGFloat
    let size: CGSize
    let pages: [DayPage]
    let next: TodayItem?
    let states: [String: PathProgress.State]
    /// The first notes of today that are its plan. They always keep their place in the bar.
    let planCount: Int
    let nextDetail: String
    let startHint: String
    /// The skill today's plan tests.
    let pickedSkill: Skill.ID?
    let openingSource: String?
    let level: PathLevel
    let levelPiece: LevelPiece?
    let zoomSpace: Namespace.ID
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .footnote) private var labelsHeight: CGFloat = 58
    @ScaledMetric(relativeTo: .body) private var largeLabelsHeight: CGFloat = 76
    @ScaledMetric(relativeTo: .subheadline) private var detailHeight: CGFloat = 92
    @ScaledMetric(relativeTo: .body) private var largeDetailHeight: CGFloat = 108
    @ScaledMetric(relativeTo: .caption2) private var lineNamesWidth: CGFloat = 64
    /// On iPad the staff is bigger, and so is its text.
    private var isLarge: Bool { sizeClass == .regular }
    let open: (TodayItem, String) -> Void
    let openSkill: (Skill) -> Void

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(zoom, daysBack) }
        set { (zoom, daysBack) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let layout = HomeLayout(size: size, zoom: zoom, daysBack: daysBack, level: level, labelsHeight: isLarge ? largeLabelsHeight : labelsHeight,
                                detailHeight: isLarge ? largeDetailHeight : detailHeight, lineNamesWidth: lineNamesWidth * (isLarge ? 1.4 : 1))
        let visible = pages.indices.filter { abs(daysBack - CGFloat($0)) < 1.5 }
        let dayOpacity = max(0, 1 - zoom * 2)
        let today = notes(of: 0, layout: layout)
        ZStack(alignment: .topLeading) {
            staff(layout, visible: visible)
            ForEach(visible, id: \.self) { page in
                lineNames(page: page, layout: layout).opacity(dayOpacity)
                // A treble clef, so each day reads as a whole bar. Its curl wraps the G line, the second from the bottom.
                Text("\u{1D11E}")
                    .font(.system(size: layout.dayGap * 8.6))
                    .foregroundStyle(Color.textPrimary)
                    .position(x: layout.clefX(page: page), y: layout.dayLineY(2) - layout.dayGap * 0.35)
                    .opacity(dayOpacity)
                    .accessibilityHidden(true)
                let dayNotes = notes(of: page, layout: layout)
                ForEach(Array(dayNotes.enumerated()), id: \.element.id) { index, note in
                    dayNote(note, page: page, index: index, count: dayNotes.count, layout: layout)
                }
                detail(page: page, layout: layout).opacity(dayOpacity)
                if page + 1 < pages.count, let last = notes(of: page + 1, layout: layout).last {
                    // The end of the day before shows at the left margin, so the learner sees there is more that way.
                    DayNoteHead(height: layout.dayGap * 0.95, ink: last.ink, isNext: false, isOpening: false)
                        .position(x: layout.barX(page: page) - layout.dayGap * 1.1, y: layout.dayLineY(last.line))
                        .opacity(0.5 * max(0, 1 - abs(daysBack - CGFloat(page)) * 3) * dayOpacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            if let next, let index = today.firstIndex(where: { $0.item == next }) {
                let note = layout.dayNote(page: 0, index: index, count: today.count, line: today[index].line)
                Capsule()
                    .fill(Color.accent)
                    .frame(width: 3, height: 6 * layout.dayGap)
                    .position(x: note.x - layout.dayGap * 1.8, y: layout.lineY(2))
                    .opacity(dayOpacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if zoom > 0 { path(layout) }
        }
        .frame(width: size.width, height: size.height)
    }

    /// The notes of a day that fit in its bar: today's plan, then the latest of what else was played.
    private func notes(of page: Int, layout: HomeLayout) -> [DayNote] {
        TodayPlan.fitting(pages[page].notes, room: layout.noteRoom, keepingFirst: page == 0 ? planCount : 0)
    }

    /// Under the staff: what the next note of today is and how to start it, or how to use a day before.
    private func detail(page: Int, layout: HomeLayout) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if page > 0 {
                Text(pages[page].notes.isEmpty ? "You practised this day. What you play is kept from now on." : "Tap a note to play it again.")
            } else if let next {
                Text(next.title)
                    .font(.cardTitle)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityIdentifier("home-next")
                Text(nextDetail)
                HStack(spacing: 8) {
                    Circle().fill(Color.accent).frame(width: 7, height: 7)
                    Text(startHint)
                }
                .padding(.top, 6)
            } else {
                Text("All done for today. The songbook has the rest.")
                    .accessibilityIdentifier("home-next")
            }
        }
        .font(isLarge ? .body : .subheadline)
        .foregroundStyle(Color.textSecondary)
        .frame(width: layout.content.width - 40, alignment: .leading)
        .offset(x: layout.pageX(page) + layout.content.minX + 20, y: layout.detailTop)
        .accessibilityHidden(abs(daysBack - CGFloat(page)) > 0.5 || zoom > 0.5)
    }

    /// Each line of the staff is a strand of the path, so it says which: a note on it trains that strand.
    private func lineNames(page: Int, layout: HomeLayout) -> some View {
        ForEach(Array(Strand.allCases.filter { $0 != .expression }.enumerated()), id: \.element) { line, strand in
            Text(strand.lineName)
                .font(.system(isLarge ? .footnote : .caption2, design: .serif))
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 3)
                // The line stops for its name, as a staff line stops for a clef.
                .background(Color.homePaper)
                .frame(width: layout.barOffset - 12, alignment: .trailing)
                .position(x: layout.pageX(page) + layout.content.minX + 4 + (layout.barOffset - 8) / 2, y: layout.dayLineY(line))
                .accessibilityHidden(true)
        }
    }

    // MARK: Staff

    private func staff(_ layout: HomeLayout, visible: [Int]) -> some View {
        Canvas { context, size in
            var lines = Path()
            for line in 0..<5 {
                lines.move(to: CGPoint(x: 0, y: layout.lineY(line)))
                lines.addLine(to: CGPoint(x: size.width, y: layout.lineY(line)))
            }
            context.stroke(lines, with: .color(Color.textPrimary.opacity(0.28)), lineWidth: 1)
            // Expression, the sixth strand, is a line of the path only.
            var expression = Path()
            expression.move(to: CGPoint(x: 0, y: layout.lineY(5)))
            expression.addLine(to: CGPoint(x: size.width, y: layout.lineY(5)))
            context.stroke(expression, with: .color(Color.textPrimary.opacity(0.28 * zoom)), lineWidth: 1)

            // A bar line opens each day.
            var bars = Path()
            for page in visible {
                bars.move(to: CGPoint(x: layout.barX(page: page), y: layout.lineY(0)))
                bars.addLine(to: CGPoint(x: layout.barX(page: page), y: layout.lineY(4)))
            }
            context.opacity = max(0, 1 - zoom * 2)
            context.stroke(bars, with: .color(Color.textPrimary.opacity(0.4)), lineWidth: 1.2)

            // The path: each strand is ink as far as its skills are passed in a row.
            context.opacity = zoom
            for strand in Strand.allCases {
                let skills = Skill.all.filter { $0.strand == strand && $0.level == level }
                let passedInARow = skills.prefix { states[$0.id]?.isPassed == true }
                guard let first = passedInARow.first.flatMap(layout.skillNote), let last = passedInARow.last.flatMap(layout.skillNote) else { continue }
                var ink = Path()
                ink.move(to: first)
                ink.addLine(to: last)
                context.stroke(ink, with: .color(Color.textPrimary), lineWidth: 2.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Days

    private func dayNote(_ note: DayNote, page: Int, index: Int, count: Int, layout: HomeLayout) -> some View {
        let onDay = layout.dayNote(page: page, index: index, count: count, line: note.line)
        // Today's notes fly to their skill on the path; a note without one fades.
        let landing = page == 0 ? note.skill.flatMap(layout.skillNote) : nil
        let point = landing.map { layout.mix(onDay, $0) } ?? onDay
        let isNext = page == 0 && note.item == next
        let headHeight = layout.dayGap * 0.95
        let source = DayPage.source(page: page, key: note.item.key)
        let slot = layout.slotWidth(count: count) - 8
        let isInView = abs(daysBack - CGFloat(page)) < 0.5 && zoom < 0.5
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 3) {
                Text(note.item.title)
                    .font(.system(isLarge ? .body : .footnote, design: .serif).weight(.semibold))
                    .foregroundStyle(isNext ? Color.accent : Color.textPrimary)
                    .lineLimit(2)
                if let resultText = note.resultText {
                    Text(resultText)
                        .font(.system(isLarge ? .body : .footnote, design: .serif).monospacedDigit())
                        .foregroundStyle(note.ink == .passedSkill ? Color.accent : Color.textPrimary)
                        .transition(.opacity)
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: slot, alignment: .top)
            .offset(x: onDay.x - slot / 2, y: layout.labelsTop)
            .opacity(max(0, 1 - zoom * 3))
            .accessibilityHidden(true)

            Button { open(note.item, source) } label: {
                DayNoteHead(height: headHeight, ink: note.ink, isNext: isNext, isOpening: openingSource == source)
                    .frame(width: headHeight * 1.6, height: headHeight * 1.6)
                    .frame(width: 64, height: 64)
                    // The screen grows out of the note's place and shrinks back into it. The source is an empty
                    // circle under the note, so the note, its halo and the staff lines are never cut or copied.
                    .background {
                        Color.clear
                            .frame(width: headHeight * 1.6, height: headHeight * 1.6)
                            .matchedTransitionSource(id: source, in: zoomSpace) { $0.clipShape(RoundedRectangle(cornerRadius: headHeight * 0.8)) }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .scaleEffect(layout.mix(1, 12 / headHeight))
            .position(point)
            .opacity(landing == nil ? max(0, 1 - zoom * 2) : 1 - zoom * zoom)
            .accessibilityLabel("\(note.item.title), \(note.item.detail(lastSongID: ""))")
            .accessibilityValue(note.accessibilityValue(isNext: isNext))
            .accessibilityIdentifier(page == 0 ? "today-\(note.item.key)" : "day-\(note.item.key)")
            .accessibilityHidden(!isInView)
        }
        .allowsHitTesting(isInView)
    }

    // MARK: Path

    private func path(_ layout: HomeLayout) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Strand.allCases) { strand in
                let skills = Skill.all.filter { $0.strand == strand && $0.level == level }
                HStack {
                    Text(strand.title)
                    Spacer()
                    Text("\(skills.filter { states[$0.id]?.isPassed == true }.count) of \(skills.count)").monospacedDigit()
                }
                .font(.system(.headline, design: .serif))
                .foregroundStyle(Color.textPrimary)
                .frame(width: layout.content.width - 2 * layout.pathMargin)
                .offset(x: layout.content.minX + layout.pathMargin, y: layout.lineY(Strand.allCases.firstIndex(of: strand) ?? 0) - 34)
                .opacity(max(0, zoom * 2 - 1))
                .accessibilityHidden(true)
            }
            // The next skill of each strand says its name; the one today's plan tests is in brass.
            ForEach(Skill.all.filter { states[$0.id] == .next && $0.level == level }) { skill in
                let note = layout.skillNote(skill) ?? .zero
                Text(skill.shortName)
                    .font(.system(.caption, design: .serif).weight(.semibold))
                    .foregroundStyle(skill.id == pickedSkill ? Color.accent : Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 170, alignment: .leading)
                    .position(x: note.x + 70, y: note.y + 24)
                    .opacity(max(0, zoom * 2 - 1))
                    .accessibilityHidden(true)
            }
            if let levelPiece {
                HStack(spacing: 8) {
                    Image(systemName: levelPiece.isFinished ? "checkmark.seal.fill" : "flag.checkered")
                    Text("Level piece: \(levelPiece.title)").lineLimit(1)
                    Spacer()
                    Text(levelPiece.isFinished ? "Finished" : "Not finished yet").foregroundStyle(Color.textSecondary)
                }
                .font(.system(.subheadline, design: .serif))
                .foregroundStyle(levelPiece.isFinished ? Color.textPrimary : Color.textSecondary)
                .frame(width: layout.content.width - 2 * layout.pathMargin)
                .offset(x: layout.content.minX + layout.pathMargin, y: layout.levelPieceY)
                .opacity(max(0, zoom * 2 - 1))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("path-levelPiece")
            }
            ForEach(Skill.all.filter { $0.level == level }) { skill in
                let state = states[skill.id] ?? .waiting
                Button { openSkill(skill) } label: {
                    NoteHead(state: state, isPicked: skill.id == pickedSkill)
                        .frame(width: 30, height: 30)
                        .matchedTransitionSource(id: "skill-\(skill.id)", in: zoomSpace)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .scaleEffect(layout.mix(1.8, 1))
                .position(layout.skillNote(skill) ?? .zero)
                .opacity(zoom)
                .accessibilityLabel("\(skill.name), \(state.accessibilityLabel)")
                .accessibilityIdentifier("skill-\(skill.id)")
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(zoom > 0.5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-path")
    }
}

/// A note of a day, inked by its result: a dashed outline while planned, an open head when played below its goal,
/// filled when it reached the goal, and filled with a brass ring burst when it passed a skill. The next note is brass.
private struct DayNoteHead: View {
    let height: CGFloat
    let ink: DayNote.Ink
    let isNext: Bool
    let isOpening: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ripple: CGFloat = 1

    var body: some View {
        let isFilled = ink == .reachedGoal || ink == .passedSkill
        ZStack {
            if isNext {
                CountInHalo(size: height * 2.2)
            }
            Group {
                Ellipse()
                    .stroke(isNext ? Color.accent : Color.textPrimary.opacity(ink == .planned ? 0.45 : 1),
                            style: StrokeStyle(lineWidth: isNext ? 2.5 : ink == .planned ? 1.5 : 2, dash: ink == .planned && !isNext ? [3, 3] : []))
                Ellipse().fill(Color.textPrimary).scaleEffect(isFilled ? 1 : 0.2).opacity(isFilled ? 1 : 0)
                Ellipse().fill(Color.keyBed).opacity(isOpening ? 1 : 0)
            }
            .frame(width: height * 1.38, height: height)
            .rotationEffect(.degrees(-22))
            .scaleEffect(isOpening ? 1.3 : 1)
            // The ripple of fresh ink, in brass when a skill is passed.
            Ellipse()
                .stroke(ink == .passedSkill ? Color.accent : Color.textPrimary, lineWidth: ink == .passedSkill ? 3 : 1.5)
                .frame(width: height * 1.38, height: height)
                .rotationEffect(.degrees(-22))
                .scaleEffect(1 + ripple * (ink == .passedSkill ? 2.4 : 1.4))
                .opacity(1 - ripple)
        }
        .onChange(of: ink) { _, ink in
            guard ink != .planned, !reduceMotion else { return }
            withTransaction(Transaction(animation: nil)) { ripple = 0 }
            withAnimation(.easeOut(duration: ink == .passedSkill ? 1.2 : 0.9).delay(0.1)) { ripple = 1 }
        }
    }
}

/// Today's notes on a small staff, each on its strand's line, for the largest text sizes. The list under it carries
/// the titles and the taps.
private struct CompactStaff: View {
    let notes: [DayNote]
    let next: TodayItem?

    var body: some View {
        let gap: CGFloat = 12
        GeometryReader { geometry in
            let slot = (geometry.size.width - 2 * gap) / CGFloat(max(notes.count, 1))
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    var lines = Path()
                    for line in 0..<5 {
                        lines.move(to: CGPoint(x: 0, y: gap * CGFloat(line + 1)))
                        lines.addLine(to: CGPoint(x: size.width, y: gap * CGFloat(line + 1)))
                    }
                    context.stroke(lines, with: .color(Color.textPrimary.opacity(0.28)), lineWidth: 1)
                }
                ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                    DayNoteHead(height: gap * 0.95, ink: note.ink, isNext: note.item == next, isOpening: false)
                        .position(x: 2 * gap + slot * (CGFloat(index) + 0.5), y: gap * CGFloat(note.line + 1))
                }
            }
        }
        .frame(height: gap * 6)
        .accessibilityHidden(true)
    }
}

/// Fades with the zoom, not with time: what belongs to the days is gone by half the zoom, and only then what belongs
/// to the path comes in.
private struct ZoomFade: ViewModifier, Animatable {
    var zoom: CGFloat
    let isPath: Bool

    var animatableData: CGFloat {
        get { zoom }
        set { zoom = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(isPath ? max(0, zoom * 2 - 1) : max(0, 1 - zoom * 2))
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

extension DayNote {
    func accessibilityValue(isNext: Bool) -> String {
        guard let resultText else { return isNext ? "Next" : "" }
        if case .lesson = item { return resultText }
        switch ink {
        case .planned: return ""
        case .played: return "\(resultText), below the goal of \(item.goal.formatted(.percent.precision(.fractionLength(0))))"
        case .reachedGoal: return "\(resultText), goal reached"
        case .passedSkill: return "\(resultText), skill passed"
        }
    }
}

extension TodayItem {
    /// The result that counts as a good round: the pass mark of its skill, the clean bars a song test asks for, or a
    /// passed test. A game without a skill asks 80%.
    var goal: Double {
        switch self {
        case .warmUp: skill == nil ? 0.8 : PathTuning.gameAccuracy
        case .song: PathTuning.songCleanShare
        // A test reaches its goal only by passing, which the note shows as a passed skill.
        case .test: .infinity
        case .lesson: 1
        case .proof: LessonProgress.passShare
        }
    }

    var title: String {
        switch self {
        case .warmUp(let game, _): game.title
        case .song(let score): score.title
        case .test(let id): Skill.all.first { $0.id == id }?.shortName ?? ""
        case .lesson(let id), .proof(let id): Lesson.with(id: id)?.title ?? ""
        }
    }

    func detail(lastSongID: String, hands: Hands? = nil) -> String {
        switch self {
        case .warmUp(let game, let level):
            return "Warm-up, \(game.levels[level])"
        case .song(let score):
            let bars = PracticeSettings.saved(for: score).bars
            let start = hands == .right ? "Right hand first, bars" : score.id == lastSongID ? "Go on with bars" : "A first song, bars"
            return "\(start) \(bars.lowerBound) to \(bars.upperBound)"
        case .test(let id):
            return Skill.all.first { $0.id == id }?.goal ?? ""
        case .lesson(let id):
            return Lesson.with(id: id).map { "Lesson \($0.number): \($0.goal)" } ?? ""
        case .proof:
            return "Show it again, without help"
        }
    }
}

extension Date {
    /// The one way home writes a day, such as "Saturday, 12 December". The year only shows when it is not this year.
    func dayLine(withWeekday: Bool) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.wide)
        if withWeekday { style = style.weekday(.wide) }
        if !Calendar.current.isDate(self, equalTo: .now, toGranularity: .year) { style = style.year() }
        return formatted(style)
    }
}

private extension Strand {
    /// The strand's name where a staff line has little room for it.
    var lineName: String { self == .chords ? "Chords" : title }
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
