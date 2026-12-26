import SwiftUI

/// The skills for the current piece, followed by the stage and its songs.
/// On a wide screen the stage stays on the left and the picked thing or song opens on the right.
struct LearningPathView: View {
    let close: () -> Void
    @Environment(\.openSongbook) private var openSongbook
    @Environment(\.library) private var library
    @Environment(ProgressStore.self) private var progress
    @Environment(PathModel.self) private var path
    @AppStorage("song.last") private var lastSongID = ""
    @AppStorage("practice.goal") private var goalID = ""
    @AppStorage("practice.starter") private var starter: Bool?
    @State private var showsSkills = false
    @State private var pages: [MapPage] = []
    /// The stage picked in the strip. nil follows the learner.
    @State private var picked: Int?
    @State private var openArea: Thing.Area?
    /// The room left and right of a stage's page, which is at most `pageWidth` wide.
    @State private var margin: CGFloat = 20
    /// The filled notes of each tune as drawn. They catch up when the map is in view again, so the learner sees a new note ink in.
    @State private var inked: [Int: Int] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What the right side shows until something is picked. It stays while the learner works on it.
    @State private var firstShown: Thing.ID?
    @State private var player = ScorePlayer()
    @Environment(PianoSound.self) private var sound

    @ScaledMetric(relativeTo: .body) private var songCardWidth: CGFloat = 200
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// How many songs a stage shows before the songbook has the rest.
    private static let songCount = 4
    nonisolated private static let pageWidth: CGFloat = 680

    private var stage: Int { picked ?? path.stage }
    private var currentID: Score.ID { goalID.isEmpty && starter == true ? PilotPiece.starter : goalID }
    private var goal: MapProgress.DemandingSong? { path.song(currentID) }

    private var next: Thing? {
        guard let goal else { return path.upNext.first }
        let missing = path.distance(to: goal).missing
        let started = missing.first { path.states[$0.thing]?.state == .started }
        return (started ?? missing.first).flatMap { path.map.thing($0.thing) }
    }

    var body: some View {
        GeometryReader { geometry in
            if geometry.size.width >= 1000 {
                HStack(spacing: 0) {
                    NavigationStack { mapPage(isWide: true) }
                    Divider().ignoresSafeArea()
                    NavigationStack(path: $pages) {
                        Group {
                            if let shown = firstShown ?? next?.id {
                                ThingView(id: shown).id(shown)
                            } else if let goal {
                                SongDistanceView(id: goal.score.id)
                            } else {
                                Color.appBackground
                            }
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
        .simultaneousGesture(MagnifyGesture().onEnded { value in
            if pages.isEmpty && value.magnification < 0.72 { close() }
        })
        .onAppear {
            if inked.isEmpty { inked = learnedByStage }
        }
        // Not before the songs were read, because they change what comes next.
        .onChange(of: path.isReady, initial: true) { if path.isReady, firstShown == nil { firstShown = next?.id } }
        .onChange(of: currentID) {
            showsSkills = false
            refresh()
            firstShown = next?.id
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
        withAnimation(.easeOut(duration: 0.4)) { path.refresh(songs: library.songs, progress: progress, lastSongID: currentID.isEmpty ? lastSongID : currentID) }
    }

    /// On the right the picked page takes the place of the one before, on a phone it opens over the map.
    private func open(_ page: MapPage) {
        // The map waits at this stage, also when the last thing of it was learned on the page.
        picked = stage
        pages = [page]
    }

    private func show(_ stage: Int) {
        player.stop()
        withAnimation(.easeInOut(duration: 0.2)) {
            picked = stage
            openArea = nil
        }
    }

    private func mapPage(isWide: Bool) -> some View {
        VStack(spacing: 0) {
            StageStrip(stage: Binding { stage } set: { show($0) })
                .padding(.horizontal, 12)
                .frame(maxWidth: 720)
            Divider()
            if let shown = path.map.stages.first(where: { $0.number == stage }) {
                ScrollViewReader { proxy in
                    ScrollView {
                        page(shown, isWide: isWide)
                            .padding(.horizontal, margin)
                            .padding(.top, 22)
                            .padding(.bottom, 24)
                    }
                    // A group near the foot of the screen opens in view, not below it.
                    .onChange(of: openArea) { if let openArea { withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(openArea) } } }
                }
                .onGeometryChange(for: CGFloat.self) { max(20, ($0.size.width - Self.pageWidth) / 2) } action: { margin = $0 }
                // Each stage starts at its top.
                .id(stage)
                .transition(.opacity)
            }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Your path")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("\(path.learnedCount) of \(path.map.things.count) skills learned")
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

    // MARK: The current piece

    private func goalSection(_ goal: MapProgress.DemandingSong, isWide: Bool) -> some View {
        let distance = path.distance(to: goal)
        let missing = distance.missing.count
        var shown = Set(goal.demands.things)
        let lessons = PilotPiece(score: goal.score)?.phrases.filter { shown.insert($0.skill).inserted } ?? []
        return VStack(alignment: .leading, spacing: 12) {
            Button { open(.song(goal.score.id)) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(goalID.isEmpty ? "Your first piece" : "Your goal")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Color.accent)
                        Text(goal.score.title).font(.screenTitle).foregroundStyle(Color.textPrimary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Color.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("path-goal")
            if let next {
                nextCard(next, isWide: isWide, location: goalLocation(next.id))
            }
            DisclosureGroup(isExpanded: $showsSkills) {
                ForEach(distance.missing + distance.known, id: \.thing) { demand in
                    skillRow(demand.thing, location: goalLocation(demand.thing))
                }
                if !lessons.isEmpty {
                    Text("More to try in this piece")
                        .font(.headline).foregroundStyle(Color.textPrimary).padding(.top, 12)
                    ForEach(lessons, id: \.bars) { phrase in
                        skillRow(phrase.skill, location: "Bars \(phrase.bars.lowerBound)–\(phrase.bars.upperBound)")
                    }
                }
            } label: {
                Text(missing == 0 ? "You know all the skills for this piece" :
                    "\(distance.known.count) of \(goal.demands.things.count) skills ready")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.textPrimary)
                    .frame(minHeight: 44)
            }
            .tint(.accent)
            .accessibilityIdentifier("path-goal-skills")
            Divider().padding(.vertical, 12)
        }
    }

    @ViewBuilder private func skillRow(_ id: Thing.ID, location: String?) -> some View {
        if let thing = path.map.thing(id) {
            let state = path.state(of: thing)
            Button { open(.thing(id)) } label: {
                MapRow(look: state.look, title: thing.title, detail: location, value: state.stateText ?? "To learn")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("path-goal-skill-\(id)")
            Divider()
        }
    }

    // MARK: A stage

    private func page(_ stage: LearningMap.Stage, isWide: Bool) -> some View {
        let things = path.map.things(inStage: stage.number)
        let learned = path.learnedCount(inStage: stage.number)
        let isHere = stage.number == path.stage
        return VStack(alignment: .leading, spacing: 0) {
            if isHere, let goal { goalSection(goal, isWide: isWide) }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(stage.title)
                        .font(.system(.largeTitle, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("path-stage")
                    Text(stage.summary).foregroundStyle(Color.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if learned > 0 { playButton(stage.number, learned: learned) }
            }
            if !isHere {
                Button("Back to my stage") { show(path.stage) }
                    .fontWeight(.semibold).foregroundStyle(Color.accent)
                    .frame(minHeight: 44)
                    .padding(.top, 6)
                    .accessibilityIdentifier("path-back")
            }
            // Only where the learner is or has been: a stage ahead stays quiet.
            if isHere || learned > 0, let tune = StageTune.all[stage.number] {
                TuneStaff(steps: tune.steps, filled: Double(inked[stage.number] ?? learned), showsNext: isHere, gap: 8)
                    .padding(.top, 14)
                // The name alone tells what the notes are. The learner asked for no more text here.
                Text(tune.title).font(.footnote).foregroundStyle(Color.textSecondary).accessibilityIdentifier("path-tune")
            }
            if isHere, goal == nil, let next { nextCard(next, isWide: isWide).padding(.top, 20) }
            ForEach(stage.goals ?? [], id: \.self) { goal in
                Text(goal).font(.system(.title3, design: .serif)).foregroundStyle(Color.textPrimary).padding(.vertical, 14)
                Divider()
            }
            VStack(spacing: 0) {
                ForEach(ThingGroup.groups(of: things)) { group in
                    row(of: group, isHere: isHere).id(group.area)
                    Divider()
                }
            }
            .padding(.top, 12)
            songShelf(stage.number)
            if let following = path.map.stages.first(where: { $0.number == stage.number + 1 }) { followingStage(following) }
        }
    }

    /// Plays the notes of the tune the learner has earned so far.
    private func playButton(_ stage: Int, learned: Int) -> some View {
        PlayButton(isPlaying: player.isPlaying, label: "Hear your \(StageTune.all[stage]?.title ?? "tune") so far") {
            if player.isPlaying { player.stop(); return }
            guard let score = StageTune.all[stage]?.score(stage: stage), !score.events.isEmpty else { return }
            let last = score.events[min(learned, score.events.count) - 1]
            player.play(score, bars: 1...score.barCount, hands: .right, beats: 0..<(last.start + last.beats), sound: sound)
        }
    }

    /// The one thing to do now, larger than all else. On a wide screen it is open on the right already, so there the card
    /// itself leads back to it and the page has one brass button only.
    @ViewBuilder private func nextCard(_ thing: Thing, isWide: Bool, location: String? = nil) -> some View {
        let text = VStack(alignment: .leading, spacing: 6) {
            if let location {
                Text(location).font(.subheadline.weight(.medium)).foregroundStyle(Color.accent)
            }
            Text(thing.title).font(.system(.title, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary)
            Text(thing.why).foregroundStyle(Color.textPrimary)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        let card = RoundedRectangle(cornerRadius: .cornerRadius)
        if isWide {
            Button { open(.thing(thing.id)) } label: { text.padding(20).background(Color.surface, in: card).contentShape(card) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("path-next")
        } else {
            VStack(alignment: .leading, spacing: 16) {
                text
                Button { open(.thing(thing.id)) } label: {
                    Text(path.state(of: thing).state == .new ? "Learn it" : "Go on").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("path-next")
            }
            .padding(20)
            .background(Color.surface, in: card)
        }
    }

    // MARK: The things, by area

    /// A row for each area, with a note head for each of its things. It opens to show them by name.
    private func row(of group: ThingGroup, isHere: Bool) -> some View {
        let isOpen = openArea == group.area
        let next = isHere ? self.next?.id : nil
        return VStack(spacing: 0) {
            Button { withAnimation(.easeInOut(duration: 0.25)) { openArea = isOpen ? nil : group.area } } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.area.title).fontWeight(.semibold).foregroundStyle(Color.textPrimary)
                        if !isOpen {
                            Text(group.summary(path.states, next: next))
                                .font(.subheadline).foregroundStyle(Color.textSecondary)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                        }
                        if dynamicTypeSize.isAccessibilitySize { heads(of: group, next: next) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !dynamicTypeSize.isAccessibilitySize { heads(of: group, next: next) }
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 10)
                .frame(minHeight: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(group.area.title)
            .accessibilityValue("\(group.learnedCount(path.states)) of \(group.things.count) learned")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(isOpen ? "Hides its things" : "Shows its things")
            .accessibilityIdentifier("area-\(group.area.rawValue)")
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(group.things) { thing in
                        let isNext = thing.id == next
                        Button { open(.thing(thing.id)) } label: {
                            MapRow(look: isNext ? .next : path.state(of: thing).look, title: thing.title, detail: goalLocation(thing.id),
                                   value: isNext ? "Next" : path.state(of: thing).stateText, isStrong: isNext, highlightsValue: isNext)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("thing-\(thing.id)")
                    }
                }
                .padding(.bottom, 10)
                .transition(.opacity)
            }
        }
    }

    private func goalLocation(_ id: Thing.ID) -> String? {
        guard let goal else { return nil }
        let bars = goal.demands.bars(for: id)
        guard let first = bars.first, let last = bars.last else { return nil }
        if last - first + 1 != bars.count { return "First in bar \(first)" }
        return SongDistance.text(for: bars, of: goal.score.barCount)
    }

    /// Learned ones first, so the row reads as how much is done.
    private func heads(of group: ThingGroup, next: Thing.ID?) -> some View {
        let order: [MapHead.Look] = [.full, .half, .next, .open]
        let looks = group.things.map { $0.id == next ? MapHead.Look.next : path.state(of: $0).look }
        let sorted = order.flatMap { look in looks.filter { $0 == look } }
        return HStack(spacing: -5) {
            ForEach(Array(sorted.enumerated()), id: \.offset) { MapHead(look: $1) }
        }
        .fixedSize()
    }

    // MARK: Songs

    /// The nearest songs as small cards with their first notes, so they never look like things to learn.
    @ViewBuilder private func songShelf(_ stage: Int) -> some View {
        let songs = path.songs(inStage: stage)
        if !songs.isEmpty {
            Text("Songs").font(.system(.title2, design: .serif).weight(.semibold)).foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 30)
                .padding(.bottom, 12)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(songs.prefix(Self.songCount), id: \.score.id, content: songCard)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .scrollIndicators(.hidden)
            // The cards slide under the edge of the screen, not under the edge of the text.
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .padding(.horizontal, -margin)
            Button { openSongbook?(stage) } label: {
                Text(songs.count == 1 ? "Show it in the songbook" : "All \(songs.count) songs of this stage")
                    .fontWeight(.medium).foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("path-songbook")
        }
    }

    private func songCard(_ song: MapProgress.DemandingSong) -> some View {
        let distance = path.distance(to: song)
        let isImport = song.score.importedAt != nil
        return Button { open(.song(song.score.id)) } label: {
            VStack(alignment: .leading, spacing: 2) {
                OpeningStaff(notes: SongFinder.opening(of: song.score)).frame(height: 56).accessibilityHidden(true)
                Text(song.score.title).font(.system(.headline, design: .serif)).foregroundStyle(Color.textPrimary).lineLimit(2)
                Text(isImport ? (song.score.composer.isEmpty ? "Your import" : "\(song.score.composer), your import") : song.score.composer)
                    .font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
                Spacer(minLength: 0)
                Text(distance.missing.isEmpty ? "Ready to play" : "\(distance.missing.count) to learn")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(distance.reach == .later ? Color.textSecondary : Color.accent)
                    .padding(.top, 6)
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            // As high as the highest card of the shelf.
            .frame(width: songCardWidth, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("path-song-\(song.score.id)")
    }

    /// At the foot of a stage, like turning the page.
    private func followingStage(_ stage: LearningMap.Stage) -> some View {
        Button { show(stage.number) } label: {
            HStack(spacing: 12) {
                Text("\(stage.number)").foregroundStyle(stage.number == path.stage ? Color.accent : Color.textSecondary)
                Text(stage.title).foregroundStyle(Color.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary)
            }
            .font(.system(.title3, design: .serif))
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Divider() }
        .padding(.top, 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stage \(stage.number), \(stage.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("path-following")
    }
}
