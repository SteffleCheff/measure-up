import SwiftUI

/// How far the learner is from a song: the bars that need something new, what that is, and what can be played already.
struct SongDistanceView: View {
    let id: Score.ID
    @Environment(AppEnvironment.self) private var app
    @Environment(PathModel.self) private var path
    @Environment(PianoSound.self) private var sound
    @Environment(\.songbookHeader) private var songbookHeader
    @AppStorage("practice.goal") private var goalID = ""
    @State private var preview = ScorePlayer()
    @State private var showsRequirements: Bool?
    @State private var bookmark = PhraseMemory()
    @State private var play: MapPlay?
    @State private var saveFailed = false

    var body: some View {
        Group {
            if let song = path.song(id) {
                page(song.score, demands: song.demands, distance: path.distance(to: song))
            } else {
                ContentUnavailableView("This song is no longer in your songbook", systemImage: "music.note")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .mapCover($play)
        .onChange(of: play == nil, initial: true) { _, isVisible in
            if isVisible, let score = path.song(id)?.score, let piece = PilotPiece(score: score) {
                bookmark = piece.memory()
            }
        }
        .onDisappear { preview.stop() }
    }

    private func page(_ score: Score, demands: SongDemands, distance: SongDistance) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(score.title).font(.screenTitle).foregroundStyle(Color.textPrimary)
                    if !score.composer.isEmpty { Text(score.composer).foregroundStyle(Color.textSecondary) }
                }
                if let piece = PilotPiece(score: score) {
                    guided(score, piece: piece)
                    // The path opens on the skills to learn, the songbook on the music to play.
                    DisclosureGroup("What this song asks for", isExpanded: Binding {
                        showsRequirements ?? (songbookHeader == nil)
                    } set: { showsRequirements = $0 }) {
                        requirements(score, demands: demands, distance: distance).padding(.top, 12)
                    }
                    .foregroundStyle(Color.textPrimary)
                    .tint(.accent)
                } else {
                    requirements(score, demands: demands, distance: distance)
                    buttons(score, distance: distance)
                }
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-path-song")
    }

    private func guided(_ score: Score, piece: PilotPiece) -> some View {
        let phrase = piece.phrase(at: bookmark.revisit ?? bookmark.start)
        let hands: Hands = piece.melodyFirst && !bookmark.melodyPlayed ? .right : .both
        let chosen = goalID == score.id
        return VStack(alignment: .leading, spacing: 16) {
            Text(piece.reason).foregroundStyle(Color.textPrimary)
            Button {
                goalID = chosen ? "" : score.id
            } label: {
                Label(chosen ? "Remove my goal" : "Make this my goal", systemImage: chosen ? "checkmark.circle.fill" : "target")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .font(.headline)
            .foregroundStyle(Color.accent)
            .accessibilityIdentifier("path-song-goal")
            if chosen {
                Text("Your goal on Home").font(.subheadline).foregroundStyle(Color.textSecondary)
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text(phrase.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                    Text(phrase.cue).foregroundStyle(Color.textSecondary)
                    Button { practise(piece, from: bookmark.start) } label: {
                        Text("Practise from bar \(bookmark.start)").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("path-song-phrase-\(phrase.bars.lowerBound)")
                    Button {
                        if preview.isPlaying {
                            preview.stop()
                        } else {
                            preview.play(score, bars: bookmark.start...phrase.bars.upperBound, hands: hands, sound: sound)
                        }
                    } label: {
                        Label(preview.isPlaying ? "Stop" : "Listen to this phrase", systemImage: preview.isPlaying ? "stop.fill" : "ear")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("path-song-listen")
                }
            }
            Button { practise(piece, from: nil) } label: {
                Text("Play the whole song").frame(maxWidth: .infinity)
            }
            .buttonStyle(.secondary)
            .accessibilityIdentifier("path-song-play")
            DisclosureGroup("Other phrases") {
                ForEach(piece.phrases.filter { $0.bars != phrase.bars }, id: \.bars) { other in
                    Button { practise(piece, from: other.bars.lowerBound) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(other.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                                Text("Bars \(other.bars.lowerBound)–\(other.bars.upperBound)").font(.subheadline)
                                    .foregroundStyle(Color.textSecondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(Color.textSecondary)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 60)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("path-song-phrase-\(other.bars.lowerBound)")
                    Divider()
                }
            }
            .foregroundStyle(Color.textPrimary)
            .tint(.accent)
        }
    }

    private func practise(_ piece: PilotPiece, from bar: Int?) {
        preview.stop()
        let hands: Hands = bar != nil && piece.melodyFirst && !bookmark.melodyPlayed ? .right : .both
        play = .song(piece.score, .lesson(piece.score, from: bar ?? 1, hands: hands))
    }

    private func requirements(_ score: Score, demands: SongDemands, distance: SongDistance) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if score.importedAt == nil {
                Text(stageText(demands)).foregroundStyle(Color.textSecondary)
            } else {
                stageMenu(score, demands: demands)
            }
            Text(sentence(distance)).font(.system(.title2, design: .serif)).foregroundStyle(Color.textPrimary)
                .accessibilityIdentifier("path-song-distance")
            BarMap(score: score, newBars: distance.newBars)
            if !distance.missing.isEmpty {
                let known = score.barCount - distance.newBars.count
                Text(known == 0 ? "Every bar needs something new."
                     : "\(known) of \(score.barCount) bars are ready. The ones in brass need something new.")
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
            }
            let stages = distance.missingByStage(map: path.map)
            ForEach(stages) { missing($0, isFirst: $0.id == stages.first?.id, barCount: score.barCount) }
            if !distance.missing.isEmpty, !distance.known.isEmpty {
                Text("You already know \(distance.known.count) of the \(distance.known.count + distance.missing.count) things it needs.")
                    .foregroundStyle(Color.textSecondary)
                    .padding(.top, 6)
            }
        }
    }

    private func stageText(_ demands: SongDemands) -> String {
        demands.stageSource == .estimate ? "About stage \(demands.stage)" : "Stage \(demands.stage)"
    }

    /// The learner knows an imported song better than an estimate does, so its stage can be changed.
    private func stageMenu(_ score: Score, demands: SongDemands) -> some View {
        Menu {
            Picker("Stage", selection: Binding(get: { score.stage ?? 0 }, set: { stage in
                var song = score
                song.stage = stage == 0 ? nil : stage
                do { try app.saveImportedSong(song) } catch { saveFailed = true }
            })) {
                Text("Let the app decide").tag(0)
                ForEach(path.map.stages) { Text("\($0.number)  \($0.title)").tag($0.number) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(stageText(demands))
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .foregroundStyle(Color.accent)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .accessibilityHint("Changes the stage")
        .accessibilityIdentifier("path-song-stage")
        .alert("The stage was not saved", isPresented: $saveFailed) {} message: { Text("There may be no room left on this device.") }
    }

    private func sentence(_ distance: SongDistance) -> String {
        switch distance.missing.count {
        case 0: return "You know everything this song asks for."
        case 1: return "One thing to learn, and then the whole song is ready."
        case let count:
            let stages = distance.missingByStage(map: path.map).count
            return stages > 1 ? "\(count) things to learn, from \(stages) stages." : "\(count) things to learn, and then the whole song is ready."
        }
    }

    /// What one stage still has to give. Only the first stage is a list to begin with: the later ones are for later, so
    /// they are only named.
    private func missing(_ group: MissingStage, isFirst: Bool, barCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(group.stage)").foregroundStyle(group.stage == path.stage ? Color.accent : Color.textSecondary)
                Text(path.map.stages.first { $0.number == group.stage }?.title ?? "").foregroundStyle(Color.textPrimary)
                Spacer(minLength: 0)
                Text("\(group.demands.count) to learn").font(.subheadline).foregroundStyle(Color.textSecondary)
            }
            .font(.cardTitle)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Stage \(group.stage), \(path.map.stages.first { $0.number == group.stage }?.title ?? ""), \(group.demands.count) to learn")
            .accessibilityAddTraits(.isHeader)
            if isFirst {
                VStack(spacing: 0) { ForEach(group.demands, id: \.thing) { row($0, barCount: barCount) } }
            } else {
                let things = group.demands.compactMap { path.map.thing($0.thing) }
                Text(([things.first?.title] + things.dropFirst().map(\.nameInSentence)).compactMap { $0 }.joined(separator: ", ") + ".")
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityIdentifier("path-song-stage-\(group.stage)")
            }
        }
        .padding(.top, 6)
    }

    @ViewBuilder private func row(_ demand: SongDemands.Demand, barCount: Int) -> some View {
        if let thing = path.map.thing(demand.thing) {
            let state = path.state(of: thing)
            NavigationLink(value: MapPage.thing(thing.id)) {
                MapRow(look: state.look, title: thing.title, detail: state.stateText, value: SongDistance.text(for: demand.bars, of: barCount))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("path-song-thing-\(thing.id)")
            Divider()
        }
    }

    private func buttons(_ score: Score, distance: SongDistance) -> some View {
        VStack(spacing: 10) {
            // The demands are in the order of the map, so the first is the one to begin with.
            if let first = distance.missing.first.flatMap({ path.map.thing($0.thing) }) {
                NavigationLink(value: MapPage.thing(first.id)) { Text("Learn “\(first.title)”").frame(maxWidth: .infinity) }
                    .buttonStyle(.primary)
                if let bars = distance.knownBars(of: score.barCount) {
                    Button { open(score, bars: bars) } label: {
                        Text(bars.count == 1 ? "Play bar \(bars.lowerBound), which you know" : "Play bars \(bars.lowerBound) to \(bars.upperBound), which you know")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.secondary)
                }
                Button { open(score, bars: 1...score.barCount) } label: { Text("Play it anyway").frame(maxWidth: .infinity) }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("path-song-play")
            } else {
                Button { open(score, bars: 1...score.barCount) } label: { Text("Play it").frame(maxWidth: .infinity) }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("path-song-play")
            }
        }
    }

    private func open(_ score: Score, bars: ClosedRange<Int>) {
        var settings = PracticeSettings.saved(for: score)
        settings.bars = bars
        play = .song(score, settings)
    }
}
