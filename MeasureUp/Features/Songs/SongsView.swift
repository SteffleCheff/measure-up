import SwiftUI

/// All songs. Pick one to practise it straight away, or import songs from a sheet music PDF.
/// On a wide screen the practice of a tapped song takes the whole width, and the Songs button brings the list back
/// beside it. On iPhone it opens on top.
struct SongsView: View {
    @Environment(\.library) private var library
    @Environment(AppEnvironment.self) private var app
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var selectedID: Score.ID?
    /// Wide screens: the list hides while a tapped song is practised.
    @State private var isPractising = false
    @State private var isPickingPDF = false
    @State private var isEnteringLink = false
    @State private var link = ""
    @State private var failure: (title: String, message: String)?
    @State private var newSong: Score?
    @State private var songBook: [Result<Score, SheetMusicPDF.UnreadSong>]?
    @State private var isReading = false
    @State private var songToEdit: Score?
    @State private var songToDelete: Score?
    @State private var query = ""
    @State private var isEditing = false
    @State private var checkedIDs: Set<Score.ID> = []
    @State private var isSettingArtist = false
    @State private var newArtist = ""
    @State private var isDeletingChecked = false
    @AppStorage("songOrder") private var order = SongOrder.title
    @AppStorage("song.last") private var lastSongID = ""
    /// Worked out by home, so opening this shelf never analyses the songs.
    @Environment(\.songbookTop) private var topRows

    var body: some View {
        let shown = library.songs(matching: query, in: order)
        let mine = shown.filter { library.importedIDs.contains($0.id) }
        // Only the songs the search shows, so a hidden song is never changed by surprise.
        let checked = mine.filter { checkedIDs.contains($0.id) }
        // The practice gets the whole width, so the list hides while it shows.
        NavigationSplitView(columnVisibility: .constant(isPractising ? .detailOnly : .all)) {
            songList(shown: shown, mine: mine, checked: checked)
        } detail: {
            if let score = library.songs.first(where: { $0.id == selectedID }) {
                NavigationStack {
                    SongPracticeView(score: score)
                        .toolbar {
                            if isWide {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button("Songs", systemImage: isPractising ? "sidebar.left" : "arrow.up.left.and.arrow.down.right") {
                                        withAnimation { isPractising.toggle() }
                                    }
                                    .accessibilityLabel(isPractising ? "Show Songs" : "Practise Full Screen")
                                    .accessibilityIdentifier("songs-toggleList")
                                }
                            }
                        }
                }
                // A new song starts with its own settings and without the practice of the last one.
                .id(score.id)
            } else {
                ContentUnavailableView("No Song Selected", systemImage: "music.note.list")
            }
        }
        .navigationSplitViewStyle(.balanced)
        .showsSongbookHeader(isWide && !isPractising)
        .background(Color.appBackground.ignoresSafeArea())
        // A large iPhone in landscape has a regular width, but is too short for the list beside the practice.
        .environment(\.horizontalSizeClass, isWide ? .regular : .compact)
        // Set here, not on the pushed screens: inside the split view a hidden tab bar asked for there stays on iPhone.
        // On iPad the tabs float at the top and stay, because the navigation bars slide under them when they come back.
        // While editing the tab bar would cover the bar with the actions.
        .toolbar(isEditing || !isWide && selectedID != nil ? .hidden : .visible, for: .tabBar)
        .onChange(of: isWide, initial: true) {
            if isWide, selectedID == nil { selectedID = mine.first?.id ?? shown.first?.id }
            if !isWide { isPractising = false }
        }
        // A song the learner taps gets the whole width. The first song, picked so the screen is not empty, stays beside the list.
        .onChange(of: selectedID) { old, new in
            if isWide, old != nil, new != nil { withAnimation { isPractising = true } }
        }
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
        .sheet(item: $newSong) { SongDetailsView(score: $0, isNew: true) { selectedID = $0.id } }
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
            selectedID = song.id
        }
        // While a song is practised the songbook gives it the whole screen and cannot be pulled down.
        .preference(key: SongbookBusyKey.self, value: isPractising || !isWide && selectedID != nil)
        .accessibilityIdentifier("screen-songs")
    }

    private func songList(shown: [Score], mine: [Score], checked: [Score]) -> some View {
        List(selection: $selectedID) {
            // The song practised last, so picking up where the learner left off is one tap. Its settings are kept.
            // The same rows as at the foot of home, so the songbook opens where home left off.
            // They stay while searching too: rows going away above the search field would take its focus.
            let top = !isEditing ? topRows : []
            // Always there, also when empty, so the search row under it keeps its place.
            Section {
                ForEach(top) { row in
                    NavigationLink(value: row.score.id) { SongRow(score: row.score, detail: row.detail) }
                        .listRowBackground(RoundedRectangle(cornerRadius: .cornerRadius).fill(selectedID == row.id && isWide ? Color.accentSoft : .clear).padding(.horizontal, 8))
                        .listRowSeparatorTint(Color.divider)
                }
            }
            // Search, sort and import sit with the songs, under the rows of home, not in a bar: the songbook's header is
            // the same on both shelves.
            if !isEditing {
                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary)
                        TextField("Title or artist", text: $query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .foregroundStyle(Color.textPrimary)
                            .accessibilityIdentifier("songs-search")
                        if !query.isEmpty {
                            Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    .font(.body)
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                    Menu {
                        Picker("Sort by", selection: $order) {
                            ForEach(SongOrder.allCases, id: \.self) { Text($0.rawValue) }
                        }
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down").labelStyle(.iconOnly)
                    }
                    .accessibilityLabel("Sort, by \(order.rawValue.lowercased())")
                    .accessibilityIdentifier("songs-sort")
                    Menu {
                        Button("From Files", systemImage: "folder") { isPickingPDF = true }
                        Button("From a Link", systemImage: "link") { isEnteringLink = true }
                    } label: {
                        Label("Import", systemImage: "square.and.arrow.down").labelStyle(.iconOnly)
                    }
                    .disabled(isReading)
                    .accessibilityLabel("Import Sheet Music")
                    .accessibilityIdentifier("import-song")
                }
                .imageScale(.large)
                .tint(Color.accent)
                .buttonStyle(.borderless)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .selectionDisabled()
            }
            let last: Score? = top.isEmpty ? nil : top[0].score
            section("My Songs", mine, isEditable: true)
            // Without imported songs there is nothing to tell apart, unless the Continue row sits above. Built-in songs cannot be changed.
            if !isEditing {
                section(!mine.isEmpty ? "Built-in" : last != nil ? "All Songs" : nil, shown.filter { !library.importedIDs.contains($0.id) })
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if isReading {
                ProgressView("Reading sheet music…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            } else if !query.isEmpty, shown.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        // On iPhone a song's practice is pushed over the list and the header goes with it. Beside the practice on a wide screen
        // it is above both, see body.
        .showsSongbookHeader(!isWide)
        .pullsDownToCloseSongbook()
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Songs")
        // The songbook's header is the bar of the list.
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(removing: .sidebarToggle)
        .navigationSplitViewColumnWidth(min: 320, ideal: 380)
        .toolbar { if isEditing { editToolbar(mine: mine, checked: checked) } }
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
        if app.library.importedIDs.isEmpty { isEditing = false }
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

    @ViewBuilder
    private func section(_ title: String?, _ songs: [Score], isEditable: Bool = false) -> some View {
        // While editing the header stays, so Done can be tapped even when the search hides all songs.
        if !songs.isEmpty || isEditable && isEditing {
            Section {
                ForEach(songs) { score in
                    if isEditable && isEditing {
                        checkableRow(score)
                    } else {
                        NavigationLink(value: score.id) { SongRow(score: score) }
                            .listRowBackground(RoundedRectangle(cornerRadius: .cornerRadius).fill(selectedID == score.id && isWide ? Color.accentSoft : .clear).padding(.horizontal, 8))
                            .listRowSeparatorTint(Color.divider)
                            .contextMenu {
                                if isEditable {
                                    Button("Edit Details", systemImage: "pencil") { songToEdit = score }
                                    Button("Delete", systemImage: "trash", role: .destructive) { songToDelete = score }
                                }
                            }
                            .swipeActions {
                                if isEditable {
                                    Button("Delete", systemImage: "trash") { songToDelete = score }.tint(.red)
                                }
                            }
                    }
                }
            } header: {
                HStack {
                    if let title { Eyebrow(text: title) }
                    if isEditable {
                        Spacer()
                        Button {
                            isEditing.toggle()
                            checkedIDs = []
                        } label: {
                            if isEditing { Text("Done").bold() } else { Image(systemName: "pencil") }
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(isEditing ? "Done" : "Edit My Songs")
                        .accessibilityIdentifier("mySongs-edit")
                    }
                }
                // The header stays at the top while its songs scroll: on paper, so no song shows through it.
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.appBackground)
                .listRowInsets(EdgeInsets())
            }
        }
    }

    private func checkableRow(_ score: Score) -> some View {
        let isChecked = checkedIDs.contains(score.id)
        let toggle = { if isChecked { checkedIDs.remove(score.id) } else { checkedIDs.insert(score.id) } }
        return HStack(spacing: 12) {
            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isChecked ? Color.accent : Color.textSecondary)
            SongRow(score: score)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(Color.divider)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.title)
        .accessibilityAddTraits(isChecked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { toggle() }
        .accessibilityIdentifier("select-\(score.id)")
    }
}

/// A song in the list: its title, a grey line "artist · key · time" and how far the learner is.
private struct SongRow: View {
    let score: Score
    /// Said under the title in place of the artist, such as "Next on your path".
    var detail: String? = nil
    @Environment(ProgressStore.self) private var progress
    @State private var showsDetails = false

    var body: some View {
        let songProgress = progress.songProgress(for: score)
        let total = songProgress.total
        let artist = score.composer.isEmpty ? "Unknown artist" : score.composer
        // Rounded down, so 100% only shows for a full ring.
        let percent = Int(total * 100)
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(score.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                // A long artist name gets cut, the key and the time stay.
                HStack(spacing: 0) {
                    if let detail {
                        Text(detail).lineLimit(1)
                    } else {
                        Text(artist).lineLimit(1)
                        Text(" · \(score.key) · \(score.timeSignature[0])/\(score.timeSignature[1])").fixedSize()
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(score.title), \(artist), \(total > 0 ? "\(percent)% learned" : "new")")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(detail == nil ? "song-\(score.id)" : "top-\(score.id)")
            // A ring of empty progress on every new song says nothing, so a new song shows its length instead.
            if total > 0 {
                Button { showsDetails = true } label: {
                    VStack(spacing: 4) {
                        ProgressRing(value: total)
                        Text("\(percent)%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.textSecondary)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                // Borderless, so a tap on the ring does not open the song.
                .buttonStyle(.borderless)
                .accessibilityLabel("Progress details")
                .accessibilityIdentifier("songProgress-\(score.id)")
                .popover(isPresented: $showsDetails) {
                    ProgressDetails(progress: songProgress)
                        .presentationCompactAdaptation(.popover)
                }
            } else {
                Text("^[\(score.barCount) bar](inflect: true)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.textSecondary)
                    // The row already says the song is new.
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        // Keeps the row one element of its own, also when a new song has no ring button beside it.
        .accessibilityElement(children: .contain)
    }
}

/// What the progress of a song is made of, so the percentage is not a mystery.
private struct ProgressDetails: View {
    let progress: SongProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            part("Right hand", progress.right)
            part("Left hand", progress.left)
            part("Both hands", progress.both)
            Text("100% is the whole song with both hands, at full speed, with no wrong notes.")
                .font(.footnote)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 280)
    }

    @ViewBuilder
    private func part(_ title: String, _ value: Double?) -> some View {
        if let value {
            HStack(spacing: 12) {
                Text(title).frame(width: 90, alignment: .leading)
                ProgressView(value: value).tint(.accent)
                Text("\(Int(value * 100))%").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            .font(.subheadline)
            .foregroundStyle(Color.textPrimary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(Int(value * 100))%")
        }
    }
}
