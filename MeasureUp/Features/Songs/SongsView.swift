import SwiftUI

/// The learner's goal or a choice of first songs, followed by the songs within reach.
struct SongsView: View {
    @Environment(\.library) private var library
    @Environment(AppEnvironment.self) private var app
    @Environment(PathModel.self) private var path
    @Environment(ProgressStore.self) private var progress
    @Environment(PianoSound.self) private var sound
    @Environment(\.songbookHeader) private var songbookHeader
    @Environment(SongbookPlace.self) private var place
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var preview = ScorePlayer()
    @State private var isPickingPDF = false
    @State private var isEnteringLink = false
    @State private var link = ""
    @State private var failure: (title: String, message: String)?
    @State private var newSong: Score?
    @State private var songBook: [Result<Score, SheetMusicPDF.UnreadSong>]?
    @State private var isReading = false
    @State private var songToEdit: Score?
    @State private var songToDelete: Score?
    @State private var isEditing = false
    @State private var checkedIDs: Set<Score.ID> = []
    @State private var isSettingArtist = false
    @State private var newArtist = ""
    @State private var isDeletingChecked = false
    /// The groups as they were when a page opened over them. They catch up when the list is in view again, so the
    /// learner sees the bars turn to ink and the songs move up.
    @State private var held: SongShelves?
    /// 0 shows the bars that were just learned in brass, 1 in ink.
    @State private var ink = 0.0
    /// The songs on their way from "Nearly there" to "Ready to play".
    @State private var movingUp: Set<Score.ID> = []
    @State private var showsAllReady = false
    @State private var scroll = ScrollPosition(edge: .top)
    @FocusState private var isSearchFocused: Bool
    @Namespace private var songSpace
    @AppStorage("song.last") private var lastSongID = ""
    @AppStorage("practice.goal") private var goalID = ""

    /// How many ready songs show before "Show all": two rows of cards, and on a phone "Nearly there" stays close.
    private static let readyCount = 6
    private enum Page: Hashable { case guided }

    var body: some View {
        @Bindable var place = place
        // Only the songs the search shows, so a hidden song is never changed by surprise.
        let checked = found.filter { checkedIDs.contains($0.id) }.map(\.score)
        NavigationStack(path: $place.pages) {
            songList(checked: checked)
                .navigationDestination(for: Score.ID.self) { id in
                    if let score = library.songs.first(where: { $0.id == id }) { SongPracticeView(score: score) }
                }
                .navigationDestination(for: Page.self) { _ in guidedSongs }
                .mapDestinations()
        }
        .background(Color.appBackground.ignoresSafeArea())
        // A large iPhone in landscape has a regular width, but is too short for the cards.
        .environment(\.horizontalSizeClass, isWide ? .regular : .compact)
        // Set here, not on the pushed screens: a hidden tab bar asked for there stays on iPhone.
        // On iPad the tabs float at the top and stay, because the navigation bars slide under them when they come back.
        // While editing the tab bar would cover the bar with the actions.
        .toolbar(isEditing || !isWide && !place.pages.isEmpty ? .hidden : .visible, for: .tabBar)
        .fileImporter(isPresented: $isPickingPDF, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { importSong(from: url) }
        }
        .alert("Import from a Link", isPresented: $isEnteringLink) {
            TextField("https://example.com/song.pdf", text: $link)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Import") {
                if let url = URL(string: link.trimmingCharacters(in: .whitespaces)) { importSong(fromWeb: url) }
            }
        } message: {
            Text("The link to a sheet music PDF.")
        }
        // A PDF opened in MeasureUp from Files or the share sheet.
        .onOpenURL { importSong(from: $0) }
        .sheet(item: $newSong) { SongDetailsView(score: $0, isNew: true) { push($0.id) } }
        .sheet(item: $songToEdit) { SongDetailsView(score: $0, isNew: false) }
        .sheet(isPresented: Binding { songBook != nil } set: { if !$0 { songBook = nil } }) {
            SongBookImportView(songs: songBook ?? [])
        }
        .deleteSongDialog(for: $songToDelete) { score in
            do {
                try app.deleteImportedSong(score)
            } catch {
                failure = ("MeasureUp could not delete this song", error.localizedDescription)
            }
        }
        .alert(failure?.title ?? "", isPresented: Binding { failure != nil } set: { _ in failure = nil }) {
            Button("OK") {}
        } message: {
            Text(failure?.message ?? "")
        }
        .onAppear {
            guard let screen = AppEnvironment.startScreen, screen.hasPrefix("song-"),
                  let song = library.songs.first(where: { $0.id == "ode-to-joy" }) else { return }
            // The practice clears the start screen, after it opened its settings for "song-setup".
            place.pages = NavigationPath([song.id])
        }
        // With the last import gone there is nothing left to show or edit.
        .onChange(of: library.importedIDs.isEmpty) {
            guard library.importedIDs.isEmpty, place.showsImports else { return }
            stopEditing()
            place.endSearch()
        }
        .onChange(of: songbookHeader?.isOpen) { if songbookHeader?.isOpen == false { preview.stop() } }
        .onChange(of: place.look) { preview.stop() }
        .onChange(of: place.isSearching) { preview.stop() }
        .onDisappear { preview.stop() }
        .task(id: place.pages.isEmpty) { if place.pages.isEmpty { await catchUp() } }
        // While a song is practised the songbook gives it the whole screen and cannot be pulled down.
        .preference(key: SongbookBusyKey.self, value: !place.pages.isEmpty)
        .accessibilityIdentifier("screen-songs")
    }

    // MARK: The list

    /// The songs of the search, or nothing while no search is on.
    private var found: [SongShelves.Item] {
        guard isFiltered else { return [] }
        return path.shelves.songs(matching: place.query).filter { !place.showsImports || library.importedIDs.contains($0.id) }
    }

    private var isFiltered: Bool { place.isSearching && (place.showsImports || !place.query.trimmingCharacters(in: .whitespaces).isEmpty) }

    private func songList(checked: [Score]) -> some View {
        ScrollView {
            // The row on top keeps its place whatever is under it, so the search field keeps its focus.
            VStack(alignment: .leading, spacing: 0) {
                Group { if place.isSearching { searchRow } else { switchRow } }
                    .frame(height: Self.topRowHeight)
                if isFiltered {
                    results
                } else {
                    switch place.look {
                    case .forYou: forYou
                    case .stages: byStage
                    case .titles: plainList(path.shelves.all, showsStage: true).padding(.top, 8)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($scroll)
        .scrollDismissesKeyboard(.immediately)
        // Reading what the songs ask for takes a moment after launch.
        .animation(.easeOut(duration: 0.2), value: path.isReady)
        .overlay {
            if isReading {
                ProgressView("Reading sheet music…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            } else if isFiltered, found.isEmpty, !isEditing {
                ContentUnavailableView.search(text: place.query)
            }
        }
        // A song's practice is pushed over the songs and the header goes with it.
        .showsSongbookHeader()
        .pullsDownToCloseSongbook()
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Songs")
        // The songbook's header is the bar of the list.
        .toolbar(.hidden, for: .navigationBar)
        .toolbar { if isEditing { editToolbar(mine: found.map(\.score), checked: checked) } }
        .onChange(of: place.look) { scroll.scrollTo(edge: .top) }
        .onChange(of: place.stage) { scroll.scrollTo(edge: .top) }
        .alert("Set Artist", isPresented: $isSettingArtist) {
            TextField("Unknown artist", text: $newArtist)
            Button("Cancel", role: .cancel) {}
            Button("Save") { setArtist(of: checked) }
        } message: {
            Text("For ^[\(checked.count) song](inflect: true). Leave it empty for no artist.")
        }
        .confirmationDialog(Text("Delete ^[\(checked.count) song](inflect: true)?"), isPresented: $isDeletingChecked, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete(checked) }
                .accessibilityIdentifier("mySongs-confirmDelete")
        } message: {
            Text("You can import the PDFs again to get them back.")
        }
    }

    /// Keep a shortcut to saved practice on the ready shelf. Browsing a bundled piece opens its sections.
    private func open(_ item: SongShelves.Item) {
        if item.isReady, item.id != goalID, !PilotPiece.ids.contains(item.id) {
            push(item.id)
        } else {
            push(MapPage.song(item.id))
        }
    }

    private func push(_ page: some Hashable) {
        preview.stop()
        isSearchFocused = false
        held = path.shelves
        ink = 0
        movingUp = []
        place.pages.append(page)
    }

    /// Back in the list, the bars that were brass turn to ink, then the songs move to where they belong now.
    private func catchUp() async {
        guard let before = held else { return }
        if let thing = AppEnvironment.learnsWhenBack {
            AppEnvironment.learnsWhenBack = nil
            progress.recordLearned([thing])
        }
        path.refresh(songs: library.songs, progress: progress, lastSongID: goalID.isEmpty ? lastSongID : goalID)
        let hasLearned = before.near.contains { item in path.shelves.item(item.id).map { $0.newBars != item.newBars } ?? false }
        guard hasLearned, place.look == .forYou, !place.isSearching, !reduceMotion else {
            held = nil
            return
        }
        // After the page over the list has moved away.
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        // Known before they move, so each song leaves its old place in the moment it sets off from there.
        movingUp = Set(before.near.map(\.id)).intersection(path.shelves.ready.map(\.id))
        withAnimation(.easeOut(duration: 0.7)) { ink = 1 }
        try? await Task.sleep(for: .milliseconds(1000))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.55, bounce: 0.08)) { held = nil }
    }

    // MARK: The row on top

    static let topRowHeight: CGFloat = 52

    /// Which songs to show, search and import. They sit with the songs, not in a bar: the songbook's header is the same on
    /// both shelves.
    private var switchRow: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(SongbookPlace.Look.allCases) { look in
                    let isShown = look == place.look
                    Button { place.look = look } label: {
                        Text(look.rawValue)
                            .font(.subheadline.weight(isShown ? .semibold : .regular))
                            .foregroundStyle(isShown ? Color.textPrimary : Color.textSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(isShown ? Color.surface : .clear, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(isShown ? .isSelected : [])
                    .accessibilityIdentifier("songs-look-\(look.rawValue)")
                }
            }
            // The words of the switch start where the songs start.
            .padding(.leading, -12)
            Spacer(minLength: 0)
            Button {
                place.isSearching = true
                isSearchFocused = true
            } label: { icon("magnifyingglass") }
                .accessibilityLabel("Search songs")
                .accessibilityIdentifier("songs-startSearch")
            Menu {
                Button("From Files", systemImage: "folder") { isPickingPDF = true }
                Button("From a Link", systemImage: "link") { isEnteringLink = true }
            } label: { icon("square.and.arrow.down") }
                .disabled(isReading)
                .accessibilityLabel("Import Sheet Music")
                .accessibilityIdentifier("import-song")
                .padding(.trailing, -10)
        }
        .buttonStyle(.plain)
        // Three words and two icons side by side have no room for the largest text.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("songs-looks")
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.title3).foregroundStyle(Color.accent).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private var searchRow: some View {
        @Bindable var place = place
        return HStack(spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary)
                TextField("Title or artist", text: $place.query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isSearchFocused)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityIdentifier("songs-search")
                if !place.query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { place.query = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
            if !library.importedIDs.isEmpty {
                Button("My imports") {
                    place.showsImports.toggle()
                    // The keyboard would cover the songs and the bar that edits them.
                    isSearchFocused = false
                    stopEditing()
                }
                .fontWeight(.medium)
                .foregroundStyle(place.showsImports ? Color.accent : Color.textPrimary)
                .fixedSize()
                .accessibilityAddTraits(place.showsImports ? .isSelected : [])
                .accessibilityIdentifier("songs-imports")
            }
            Button("Done") {
                place.endSearch()
                stopEditing()
            }
            .fontWeight(.semibold)
            .foregroundStyle(Color.accent)
            .fixedSize()
            .accessibilityIdentifier("songs-endSearch")
        }
        .font(.subheadline)
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // The keyboard comes with the field.
        .onAppear { isSearchFocused = true }
    }

    // MARK: For you

    /// A phone shows one list. A song that becomes ready stays the same row in it and only takes another place, so it is
    /// drawn once all the way up. The cards of an iPad are in two grids.
    private var forYou: some View {
        let shelves = held ?? path.shelves
        let firstSongs = goalID.isEmpty && path.learnedCount == 0
        let starting = firstSongs ? Array(guidedItems(in: shelves).prefix(2)) : shelves.all.filter { $0.id == goalID }
        let featured = Set(starting.map(\.id))
        let allReady = shelves.ready.filter { !featured.contains($0.id) }
        let ready = showsAllReady ? allReady : Array(allReady.prefix(Self.readyCount))
        let near = shelves.near.filter { !featured.contains($0.id) }
        let laterCount = shelves.all.count - starting.count - allReady.count - near.count
        return VStack(alignment: .leading, spacing: 0) {
            if let item = starting.first, let piece = PilotPiece(score: item.score) {
                heading(firstSongs ? "Start here" : "Your goal", offersGuided: true)
                recommendation(item, piece: piece)
                ForEach(starting.dropFirst()) { other in guidedRow(other, showsReason: false, showsStage: false) }
            }
            if isWide {
                if !ready.isEmpty {
                    readyHeading(offersGuided: starting.isEmpty).padding(.bottom, 10)
                    LazyVGrid(columns: columns(3), spacing: 16) {
                        ForEach(ready) { item in movingCard(item) { ReadySongCard(item: item) { open(item) } } }
                    }
                    // The songs that move up pass over the ones below.
                    .zIndex(1)
                    if allReady.count > Self.readyCount { allReadyLine(allReady.count) }
                }
                if !near.isEmpty {
                    nearHeading(shelves, count: near.count, offersGuided: starting.isEmpty && ready.isEmpty).padding(.bottom, 10)
                    LazyVGrid(columns: columns(3), alignment: .leading, spacing: 16) {
                        ForEach(near) { item in movingCard(item) { nearRow(item) } }
                    }
                }
            } else {
                ForEach(ForYouLine.lines(ready: ready, near: near, foldsReady: allReady.count > Self.readyCount)) { line in
                    switch line {
                    case .readyHeading: readyHeading(offersGuided: starting.isEmpty)
                    case .allReady: allReadyLine(allReady.count)
                    case .nearHeading: nearHeading(shelves, count: near.count, offersGuided: starting.isEmpty && ready.isEmpty)
                    case .song(let item, let isReady): row(item, isReady: isReady)
                    }
                }
            }
            if laterCount > 0 {
                line(laterCount == 1 ? "1 more song for later" : "\(laterCount) more songs for later", detail: "See by stage") { place.look = .stages }
                    .padding(.top, 12)
                    .accessibilityIdentifier("songs-later")
            }
        }
    }

    /// One line of the list on a phone. A song has the same id in both groups, so it moves from one to the other.
    private enum ForYouLine: Identifiable {
        case readyHeading, allReady, nearHeading
        case song(SongShelves.Item, isReady: Bool)

        var id: String {
            switch self {
            case .readyHeading: "heading:ready"
            case .allReady: "line:all"
            case .nearHeading: "heading:near"
            case .song(let item, _): "song:\(item.id)"
            }
        }

        static func lines(ready: [SongShelves.Item], near: [SongShelves.Item], foldsReady: Bool) -> [ForYouLine] {
            var lines: [ForYouLine] = []
            if !ready.isEmpty { lines += [.readyHeading] + ready.map { .song($0, isReady: true) } }
            if foldsReady { lines.append(.allReady) }
            if !near.isEmpty { lines += [.nearHeading] + near.map { .song($0, isReady: false) } }
            return lines
        }
    }

    private func guidedItems(in shelves: SongShelves) -> [SongShelves.Item] {
        PilotPiece.ids.compactMap { id in
            guard let item = shelves.item(id), PilotPiece(score: item.score) != nil else { return nil }
            return item
        }
    }

    private func recommendation(_ item: SongShelves.Item, piece: PilotPiece) -> some View {
        let plan = PiecePlan(piece: piece, memory: piece.memory())
        return HStack(spacing: 12) {
            Button { push(MapPage.song(item.id)) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.score.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                    Text(item.id == goalID ? plan.title : piece.reason)
                        .font(.subheadline).foregroundStyle(Color.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("song-\(item.id)")
            Button {
                if preview.isPlaying {
                    preview.stop()
                } else {
                    preview.play(item.score, bars: plan.previewBars, hands: plan.hands, sound: sound)
                }
            } label: {
                Text(preview.isPlaying ? "Stop" : "Listen")
                    .font(.eyebrow).foregroundStyle(Color.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("songs-listen")
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { RowLine() }
        .onDisappear { preview.stop() }
    }

    private var guidedSongs: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(guidedItems(in: path.shelves)) { item in
                    guidedRow(item, showsReason: true, showsStage: false)
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Guided songs")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func guidedRow(_ item: SongShelves.Item, showsReason: Bool, showsStage: Bool) -> some View {
        Button { push(MapPage.song(item.id)) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.score.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                    if showsReason, let piece = PilotPiece(score: item.score) {
                        Text(piece.reason).font(.subheadline).foregroundStyle(Color.textSecondary)
                    } else {
                        Text(showsStage ? "\(item.artist), \(item.stageText.lowercased())" : item.artist)
                            .font(.subheadline).foregroundStyle(Color.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !showsReason {
                    Text(item.id == goalID ? "Your goal" : item.stateText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accent)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            .frame(minHeight: 64)
            .overlay(alignment: .bottom) { RowLine() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("song-\(item.id)")
    }

    private func row(_ item: SongShelves.Item, isReady: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            if isReady { ReadySongRow(item: item) { open(item) } } else { nearRow(item) }
        }
        // On its way up a song changes its look at once, without a fade that would show both. Only its place is animated:
        // the group keeps what is inside in step with it. Before it sets off its bars still take their ink slowly.
        .transaction { if held == nil, movingUp.contains(item.id) { $0.animation = nil } }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // On paper, over the songs it passes.
        .background(movingUp.contains(item.id) ? Color.appBackground : .clear)
        .geometryGroup()
        .contextMenu { rowActions(item) }
        .zIndex(movingUp.contains(item.id) ? 1 : 0)
    }

    private func nearRow(_ item: SongShelves.Item) -> some View {
        NearSongRow(item: item, newBars: path.shelves.item(item.id)?.newBars ?? item.newBars, ink: ink, map: path.map, isCard: isWide) { open(item) }
    }

    /// A card that becomes ready moves from its old place to its new one.
    private func movingCard(_ item: SongShelves.Item, @ViewBuilder content: () -> some View) -> some View {
        content()
            // The words of a card stay inside it while it moves.
            .geometryGroup()
            // By the top edge: the two looks of a song differ in height, and its title should not jump.
            .matchedGeometryEffect(id: item.id, in: songSpace, properties: .position, anchor: .topLeading)
            .contextMenu { rowActions(item) }
            // One look takes over from the other at once: fading, both would show, a little apart.
            .transition(movingUp.contains(item.id) ? .asymmetric(insertion: .identity, removal: .opacity.animation(nil)) : .opacity)
    }

    private func readyHeading(offersGuided: Bool) -> some View {
        heading("Ready to play", offersGuided: offersGuided, identifier: "songs-ready")
    }

    private func allReadyLine(_ count: Int) -> some View {
        line(showsAllReady ? "Show fewer" : "Show all \(count) songs you can play", detail: nil) { showsAllReady.toggle() }
            .accessibilityIdentifier("songs-allReady")
    }

    private func nearHeading(_ shelves: SongShelves, count: Int, offersGuided: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(shelves.hasNear ? "Nearly there" : "Nearest to you", offersGuided: offersGuided, identifier: "songs-near")
            if count == shelves.near.count, let most = shelves.mostNeeded, let thing = path.map.thing(most.thing) {
                tip(thing, count: most.count, of: count)
            }
        }
        .padding(.top, shelves.ready.isEmpty ? 0 : 20)
        .geometryGroup()
    }

    private func heading(_ title: String, offersGuided: Bool = false, identifier: String? = nil) -> some View {
        HStack {
            Text(title)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .padding(.top, 14)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier ?? title)
            if offersGuided {
                Spacer(minLength: 8)
                Button { push(Page.guided) } label: {
                    Text("Guided songs")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accent)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("songs-guided")
            }
        }
    }

    /// What to learn to bring the most songs within reach.
    private func tip(_ thing: Thing, count: Int, of all: Int) -> some View {
        Button { push(MapPage.thing(thing.id)) } label: {
            HStack(spacing: 8) {
                MapHead(look: .next)
                Text("\(count == all ? count == 2 ? "Both" : "All \(count)" : "\(count) of these \(all)") need \(thing.nameInSentence)")
                    .font(.subheadline)
                    // New words replace the old ones at once, never both.
                    .contentTransition(.identity)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.leading)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it to learn")
        .accessibilityIdentifier("songs-tip")
    }

    private func line(_ title: String, detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title).fontWeight(.medium).foregroundStyle(Color.textPrimary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let detail {
                    Text(detail).font(.subheadline).foregroundStyle(Color.textSecondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.textSecondary)
                }
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: By stage, A to Z and the search

    private var byStage: some View {
        let shown = place.stage ?? path.stage
        let songs = path.shelves.songs(inStage: shown)
        let ready = songs.filter(\.isReady).count
        let count = songs.count == 1 ? "1 song" : "\(songs.count) songs"
        return VStack(alignment: .leading, spacing: 0) {
            StageStrip(stage: Binding { shown } set: { place.stage = $0 }).padding(.horizontal, -8).padding(.top, 4)
            Divider()
            if let stage = path.map.stages.first(where: { $0.number == shown }) {
                VStack(alignment: .leading, spacing: 3) {
                    heading(stage.title, identifier: "songs-stage")
                    Text(songs.isEmpty ? stage.summary : ready > 0 ? "\(count), \(ready) ready to play" : count)
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.bottom, 4)
            }
            if songs.isEmpty {
                Text("The songbook has no songs for this stage yet. Import your own sheet music to add one.")
                    .foregroundStyle(Color.textPrimary)
                    .padding(.top, 14)
            } else {
                plainList(songs, showsStage: false)
            }
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                heading(place.showsImports ? "My imports" : "Found")
                Spacer()
                if place.showsImports, !found.isEmpty || isEditing {
                    Button {
                        if isEditing { stopEditing() } else { isEditing = true }
                    } label: {
                        Group { if isEditing { Text("Done").bold() } else { Image(systemName: "pencil") } }
                            .foregroundStyle(Color.accent)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isEditing ? "Done" : "Edit my imports")
                    .accessibilityIdentifier("mySongs-edit")
                }
            }
            if isEditing {
                LazyVGrid(columns: columns(2), spacing: 0) { ForEach(found, content: checkableRow) }
            } else {
                plainList(found, showsStage: true)
            }
        }
    }

    private func plainList(_ songs: [SongShelves.Item], showsStage: Bool) -> some View {
        LazyVGrid(columns: columns(2), spacing: 0) {
            ForEach(songs) { item in
                if item.score.importedAt == nil {
                    guidedRow(item, showsReason: false, showsStage: showsStage)
                        .contextMenu { practiceActions(item) }
                } else {
                    PlainSongRow(item: item, showsStage: showsStage) { open(item) }.contextMenu { importActions(item) }
                }
            }
        }
    }

    @ViewBuilder private func rowActions(_ item: SongShelves.Item) -> some View {
        if item.score.importedAt == nil { practiceActions(item) } else { importActions(item) }
    }

    @ViewBuilder private func practiceActions(_ item: SongShelves.Item) -> some View {
        if item.isReady { Button("Practise", systemImage: "pianokeys") { push(item.id) } }
        Button("Sections and goal") { push(MapPage.song(item.id)) }
    }

    @ViewBuilder private func importActions(_ item: SongShelves.Item) -> some View {
        if library.importedIDs.contains(item.id) {
            Button("Edit Details", systemImage: "pencil") { songToEdit = item.score }
            Button("Delete", systemImage: "trash", role: .destructive) { songToDelete = item.score }
        }
    }

    private func columns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: count == 2 ? 32 : 16, alignment: .top), count: isWide ? count : 1)
    }

    private func stopEditing() {
        isEditing = false
        checkedIDs = []
    }

    // MARK: Imports

    private var isWide: Bool { horizontalSizeClass == .regular && verticalSizeClass == .regular }

    /// One song opens its details, a song book the list of its songs.
    private func importSong(from url: URL) {
        // A PDF opened from Files can arrive while another one is still being read.
        guard !isReading else { return }
        isReading = true
        Task {
            // A song book has hundreds of pages, so it is read off the main thread.
            let read = await Task.detached {
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                return Result { try AppEnvironment.readSongs(from: url) }
            }.value
            isReading = false
            do {
                let songs = try read.get()
                if songs.count == 1 {
                    newSong = try songs[0].mapError(\.error).get()
                } else {
                    songBook = songs
                }
            } catch {
                failure = ("MeasureUp could not import this song", error.localizedDescription)
            }
        }
    }

    /// Downloads the PDF, then imports it like one from Files.
    private func importSong(fromWeb url: URL) {
        guard url.scheme == "https" else {
            failure = ("MeasureUp could not import this song", "The link must start with https://.")
            return
        }
        isReading = true
        Task {
            do {
                let (download, response) = try await URLSession.shared.download(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw SheetMusicPDF.ReadError("MeasureUp could not download the PDF from this link.")
                }
                // The file name becomes the source of the song, so it keeps the name the server gives it.
                let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
                    .appending(path: response.suggestedFilename ?? "Sheet music.pdf")
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: download, to: file)
                isReading = false
                link = ""
                importSong(from: file)
            } catch {
                isReading = false
                failure = ("MeasureUp could not import this song", error.localizedDescription)
            }
        }
    }

    private func setArtist(of songs: [Score]) {
        do {
            for var song in songs {
                song.composer = newArtist.trimmingCharacters(in: .whitespaces)
                try app.saveImportedSong(song)
            }
        } catch {
            failure = ("MeasureUp could not change the songs", error.localizedDescription)
        }
    }

    private func delete(_ songs: [Score]) {
        do {
            for song in songs { try app.deleteImportedSong(song) }
        } catch {
            failure = ("MeasureUp could not delete the songs", error.localizedDescription)
        }
        checkedIDs.subtract(songs.map(\.id))
    }

    @ToolbarContentBuilder
    private func editToolbar(mine: [Score], checked: [Score]) -> some ToolbarContent {
        // Acts on the songs the search shows, so the learner can search and pick a group at once.
        ToolbarItemGroup(placement: .bottomBar) {
            if !mine.isEmpty, checked.count == mine.count {
                Button("Deselect All") { checkedIDs = [] }
            } else {
                Button("Select All") { checkedIDs.formUnion(mine.map(\.id)) }
                    .accessibilityIdentifier("mySongs-selectAll")
            }
            Spacer()
            Button("Set Artist") {
                // Songs that share an artist start with it, so a typo is quick to fix.
                newArtist = Set(checked.map(\.composer)).count == 1 ? checked[0].composer : ""
                isSettingArtist = true
            }
            .disabled(checked.isEmpty)
            .accessibilityIdentifier("mySongs-setArtist")
            Spacer()
            Button("Delete", systemImage: "trash", role: .destructive) { isDeletingChecked = true }
                .disabled(checked.isEmpty)
                .accessibilityIdentifier("mySongs-delete")
        }
    }

    private func checkableRow(_ item: SongShelves.Item) -> some View {
        let isChecked = checkedIDs.contains(item.id)
        let toggle = { if isChecked { checkedIDs.remove(item.id) } else { checkedIDs.insert(item.id) } }
        return HStack(spacing: 12) {
            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isChecked ? Color.accent : Color.textSecondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.score.title).font(.system(.title3, design: .serif)).foregroundStyle(Color.textPrimary).lineLimit(1)
                Text(item.artist).font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { RowLine() }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.score.title)
        .accessibilityAddTraits(isChecked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { toggle() }
        .accessibilityIdentifier("select-\(item.id)")
    }
}
