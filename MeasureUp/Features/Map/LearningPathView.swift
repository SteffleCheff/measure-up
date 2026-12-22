import SwiftUI

/// The whole path: eight stages, each a famous tune whose notes fill in as things are learned. The stage the learner is
/// in is open, with the next thing to learn, the others behind it and the songs of the stage. Nothing is locked.
/// On a wide screen the map stays on the left and the picked thing or song opens on the right.
struct LearningPathView: View {
    let close: () -> Void
    @Environment(\.library) private var library
    @Environment(ProgressStore.self) private var progress
    @Environment(PathModel.self) private var path
    @AppStorage("song.last") private var lastSongID = ""
    @State private var pages: [MapPage] = []
    /// The stages opened or closed by hand. The learner's own stage is open until closed.
    @State private var toggled: Set<Int> = []
    @State private var showsAll: Set<Int> = []
    /// The filled notes of each tune as drawn. They catch up when the map is in view again, so the learner sees a new note ink in.
    @State private var inked: [Int: Int] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What the right side shows until something is picked. It stays while the learner works on it.
    @State private var firstShown: Thing.ID?
    @State private var player = ScorePlayer()
    @State private var playingStage: Int?
    @Environment(PianoSound.self) private var sound

    /// How many things and songs a stage lists before "Show all".
    private static let shortList = 5

    var body: some View {
        GeometryReader { geometry in
            if geometry.size.width >= 1000 {
                HStack(spacing: 0) {
                    NavigationStack { mapPage(isWide: true) }
                    Divider().ignoresSafeArea()
                    NavigationStack(path: $pages) {
                        Group {
                            if let shown = firstShown ?? path.upNext.first?.id { ThingView(id: shown) } else { Color.appBackground }
                        }
                        .mapDestinations()
                    }
                    .frame(width: geometry.size.width * 0.44)
                }
            } else {
                NavigationStack(path: $pages) { mapPage(isWide: false).mapDestinations() }
            }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .onAppear {
            if firstShown == nil { firstShown = path.upNext.first?.id }
            if inked.isEmpty { inked = learnedByStage }
        }
        .task(id: InkState(learned: path.learnedCount, isCovered: !pages.isEmpty)) { await inkNewNotes() }
        .onDisappear { player.stop() }
        .onChange(of: progress.plays.count) { refresh() }
    }

    private struct InkState: Equatable {
        let learned: Int
        let isCovered: Bool
    }

    private var learnedByStage: [Int: Int] {
        Dictionary(uniqueKeysWithValues: path.map.stages.map { ($0.number, path.learnedCount(inStage: $0.number)) })
    }

    private func inkNewNotes() async {
        guard inked != learnedByStage else { return }
        // After the page over the map has moved away.
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 1)) { inked = learnedByStage }
    }

    private func refresh() {
        withAnimation(.easeOut(duration: 0.4)) { path.refresh(songs: library.songs, progress: progress, lastSongID: lastSongID) }
    }

    /// On the right the picked page takes the place of the one before, on a phone it opens over the map.
    private func open(_ page: MapPage) { pages = [page] }

    private func mapPage(isWide: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your path").font(.screenTitle).foregroundStyle(Color.textPrimary).padding(.bottom, 12)
                    ForEach(path.map.stages) { stage in
                        Divider()
                        section(stage).padding(.vertical, 18).id(stage.number)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            // The learner's own stage is in view, with what is done above it.
            .onAppear { if path.stage > 1, pages.isEmpty { proxy.scrollTo(path.stage, anchor: .top) } }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Your path")
        .navigationBarTitleDisplayMode(.inline)
        // In the bar, because the page opens at the learner's stage, with its title above that.
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("\(path.learnedCount) of \(path.map.things.count) things learned")
                    .font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Color.textPrimary)
                    .accessibilityIdentifier("path-count")
            }
        }
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .closeButton(close)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-path")
    }

    // MARK: A stage

    private func isOpen(_ stage: Int) -> Bool { (stage == path.stage) != toggled.contains(stage) }

    @ViewBuilder private func section(_ stage: LearningMap.Stage) -> some View {
        let things = path.map.things(inStage: stage.number)
        let learned = path.learnedCount(inStage: stage.number)
        let isHere = stage.number == path.stage
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Button { withAnimation(.easeInOut(duration: 0.25)) { toggled.formSymmetricDifference([stage.number]) } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(stage.number)").foregroundStyle(isHere ? Color.accent : Color.textSecondary)
                            Text(stage.title).foregroundStyle(Color.textPrimary)
                            Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary)
                                .rotationEffect(.degrees(isOpen(stage.number) ? 180 : 0))
                        }
                        .font(isHere ? .system(.title2, design: .serif).weight(.semibold) : .cardTitle)
                        Text(isOpen(stage.number) || things.isEmpty ? stage.summary : tuneText(stage.number, learned: learned, count: things.count))
                            .font(.subheadline).foregroundStyle(Color.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Stage \(stage.number), \(stage.title)")
                .accessibilityValue(things.isEmpty ? stage.summary : "\(learned) of \(things.count) things learned")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(isOpen(stage.number) ? "Closes the stage" : "Shows what the stage has")
                .accessibilityIdentifier("stage-\(stage.number)")
                if learned > 0 { playButton(stage.number, learned: learned) }
            }
            // Only where the learner is or has been: a stage ahead stays quiet, with its name and one line.
            if isHere || learned > 0, let tune = StageTune.all[stage.number] {
                VStack(alignment: .leading, spacing: 2) {
                    TuneStaff(steps: tune.steps, filled: Double(inked[stage.number] ?? learned), showsNext: isHere)
                    // The name alone tells what the notes are. The learner asked for no more text here.
                    if isHere {
                        Text(tune.title)
                            .font(.footnote).foregroundStyle(Color.textSecondary)
                            .accessibilityIdentifier("path-tune")
                    }
                }
            }
            if isOpen(stage.number) {
                if things.isEmpty {
                    ForEach(stage.goals ?? [], id: \.self) { Text($0).foregroundStyle(Color.textPrimary).padding(.vertical, 4) }
                } else {
                    if isHere, let next = path.upNext.first { nextCard(next) }
                    list(of: things, stage: stage.number, isHere: isHere)
                }
                songList(stage.number, isHere: isHere)
            }
        }
    }

    private func tuneText(_ stage: Int, learned: Int, count: Int) -> String {
        let title = StageTune.all[stage]?.title ?? ""
        if learned == 0 { return "\(count) things to learn" }
        if learned == count { return "\(title), complete" }
        return "\(count - learned) \(count - learned == 1 ? "note" : "notes") left of \(title)"
    }

    /// Plays the notes of the tune the learner has earned so far.
    private func playButton(_ stage: Int, learned: Int) -> some View {
        let isPlaying = playingStage == stage && player.isPlaying
        return PlayButton(isPlaying: isPlaying, label: "Hear your \(StageTune.all[stage]?.title ?? "tune") so far") {
            if isPlaying { player.stop(); return }
            guard let score = StageTune.all[stage]?.score(stage: stage), !score.events.isEmpty else { return }
            let last = score.events[min(learned, score.events.count) - 1]
            playingStage = stage
            player.play(score, bars: 1...score.barCount, hands: .right, beats: 0..<(last.start + last.beats), sound: sound)
        }
    }

    private func nextCard(_ thing: Thing) -> some View {
        let state = path.state(of: thing)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(thing.title).font(.system(.title2, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary)
                Text(thing.why).foregroundStyle(Color.textPrimary)
            }
            Button { open(.thing(thing.id)) } label: {
                Text(state.state == .new ? "Learn it" : "Go on").frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("path-next")
        }
        .padding(16)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
    }

    /// In the learner's stage what to learn next comes first, in every other stage the order of the map.
    private func list(of things: [Thing], stage: Int, isHere: Bool) -> some View {
        let isLong = showsAll.contains(stage)
        let next = path.upNext.first
        let short = isHere ? Array(path.upNext.filter { $0.id != next?.id && $0.stage == stage }.prefix(Self.shortList)) : Array(things.prefix(Self.shortList))
        let rows = isLong ? things : short
        return VStack(spacing: 0) {
            ForEach(rows) { thing in
                let state = path.state(of: thing)
                Button { open(.thing(thing.id)) } label: {
                    MapRow(look: isHere && thing.id == next?.id ? .next : state.look, title: thing.title, value: state.stateText ?? thing.area.title)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("thing-\(thing.id)")
                Divider()
            }
            if things.count > rows.count || isLong {
                Button { withAnimation(.easeInOut(duration: 0.25)) { showsAll.formSymmetricDifference([stage]) } } label: {
                    Text(isLong ? "Show fewer" : "Show all \(things.count)")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("stage-\(stage)-all")
            }
        }
    }

    @ViewBuilder private func songList(_ stage: Int, isHere: Bool) -> some View {
        let songs = path.songs(inStage: stage)
        if !songs.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Songs of this stage").font(.cardTitle).foregroundStyle(Color.textPrimary).padding(.top, 8)
                ForEach(songs, id: \.score.id) { song in
                    let distance = path.distance(to: song)
                    let isImport = song.score.importedAt != nil
                    Button { open(.song(song.score.id)) } label: {
                        MapRow(look: nil, title: song.score.title,
                               detail: isImport ? (song.score.composer.isEmpty ? "Your import" : "\(song.score.composer), your import") : song.score.composer,
                               value: distance.missing.isEmpty ? "Ready to play" : "\(distance.missing.count) to learn",
                               highlightsValue: distance.reach != .later)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("path-song-\(song.score.id)")
                    if song.score.id != songs.last?.score.id { Divider() }
                }
            }
        }
    }
}
