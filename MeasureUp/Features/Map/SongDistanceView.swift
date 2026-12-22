import SwiftUI

/// How far the learner is from a song: the bars that need something new, what that is, and what can be played already.
struct SongDistanceView: View {
    let id: Score.ID
    @Environment(AppEnvironment.self) private var app
    @Environment(PathModel.self) private var path
    @State private var play: MapPlay?
    @State private var showsKnown = false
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
    }

    private func page(_ score: Score, demands: SongDemands, distance: SongDistance) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(score.title).font(.screenTitle).foregroundStyle(Color.textPrimary)
                    if !score.composer.isEmpty { Text(score.composer).foregroundStyle(Color.textSecondary) }
                    if score.importedAt == nil { Text(stageText(demands)).foregroundStyle(Color.textSecondary) } else { stageMenu(score, demands: demands) }
                }
                Text(sentence(distance)).font(.system(.title3, design: .serif)).foregroundStyle(Color.textPrimary)
                    .accessibilityIdentifier("path-song-distance")
                BarMap(score: score, newBars: distance.newBars)
                if !distance.missing.isEmpty {
                    let known = score.barCount - distance.newBars.count
                    Text(known == 0 ? "Every bar needs something new."
                         : "You already know all you need for \(known) of \(score.barCount) bars. The bars in brass need something new.")
                        .foregroundStyle(Color.textPrimary)
                }
                VStack(spacing: 0) {
                    ForEach(distance.missing, id: \.thing) { row($0, barCount: score.barCount) }
                    if !distance.known.isEmpty {
                        Button { withAnimation(.easeInOut(duration: 0.25)) { showsKnown.toggle() } } label: {
                            MapRow(look: .full, title: "\(distance.known.count) \(distance.known.count == 1 ? "thing" : "things") you know", value: showsKnown ? "Hide" : "Show")
                        }
                        .buttonStyle(.plain)
                        if showsKnown { ForEach(distance.known, id: \.thing) { row($0, barCount: score.barCount) } }
                    }
                }
                buttons(score, distance: distance)
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-path-song")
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
        case 0: "You know everything this piece asks for."
        case 1: "One thing to learn, and then the whole piece is within reach."
        default: "\(distance.missing.count) things to learn, and then the whole piece is within reach."
        }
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
                Button { open(score, bars: 1...score.barCount) } label: { Text("Play the whole song").frame(maxWidth: .infinity) }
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
