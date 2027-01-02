import SwiftUI

/// The small parts of the map's look: the tune of a stage, note heads, rows and a song's bars. Colours, sizes and
/// spacing of the map are set here and in the three pages, never in the rules.

/// The famous tune of a stage on a treble staff. Learned things fill in its notes from the left, the next one is brass.
struct TuneStaff: View, Animatable {
    let steps: [Int]
    /// How many notes are filled in. Between two numbers while a new note takes its ink.
    var filled: Double
    var showsNext = false
    var gap: CGFloat = 7

    var animatableData: Double {
        get { filled }
        set { filled = newValue }
    }

    private var above: CGFloat { max(CGFloat((steps.max() ?? 8) - 8) * gap / 2 + gap * 1.2, gap * 2.2) }
    private var below: CGFloat { max(CGFloat(-(steps.min() ?? 0)) * gap / 2 + gap * 1.2, gap * 2.2) }

    var body: some View {
        Canvas { context, size in
            let bottom = above + 4 * gap
            let y = { (step: Int) in bottom - CGFloat(step) * gap / 2 }
            func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> Path {
                Path { $0.move(to: CGPoint(x: x1, y: y1)); $0.addLine(to: CGPoint(x: x2, y: y2)) }
            }
            for step in stride(from: 0, through: 8, by: 2) {
                context.stroke(line(0, y(step), size.width, y(step)), with: .color(.textPrimary.opacity(0.28)), lineWidth: 1)
            }
            guard !steps.isEmpty else { return }
            // As big as home's clef, so its curl wraps the G line.
            context.draw(Text(verbatim: "𝄞").font(.system(size: gap * 8.6)).foregroundStyle(Color.textPrimary.opacity(0.85)),
                         at: CGPoint(x: gap * 1.7, y: y(4) - gap * 0.35))
            let left = gap * 4.1
            let slot = (size.width - left - gap * 0.6) / CGFloat(steps.count)
            // Many notes on a narrow screen get smaller heads, so they never touch.
            let width = min(gap * 1.3, slot * 0.85), height = width * 0.72
            // Neighbours keep their own ledger lines.
            let ledger = min(width * 0.9, slot * 0.42)
            for (index, step) in steps.enumerated() {
                let x = left + slot * (CGFloat(index) + 0.5)
                let ink = min(max(filled - Double(index), 0), 1)
                let isFilled = ink == 1, isNext = showsNext && Double(index) == filled
                let color: Color = isNext ? .accent : ink > 0 ? .textPrimary : .textSecondary.opacity(0.7)
                for ledgerStep in stride(from: -2, through: step, by: -2) {
                    context.stroke(line(x - ledger, y(ledgerStep), x + ledger, y(ledgerStep)), with: .color(.textPrimary.opacity(0.4)), lineWidth: 1)
                }
                for ledgerStep in stride(from: 10, through: step, by: 2) {
                    context.stroke(line(x - ledger, y(ledgerStep), x + ledger, y(ledgerStep)), with: .color(.textPrimary.opacity(0.4)), lineWidth: 1)
                }
                let isUp = step < 4
                let stem = isUp ? line(x + width * 0.46, y(step), x + width * 0.46, y(step) - gap * 2.9)
                    : line(x - width * 0.46, y(step), x - width * 0.46, y(step) + gap * 2.9)
                context.stroke(stem, with: .color(color), lineWidth: isFilled || isNext ? 1.3 : 1)
                let head = Path(ellipseIn: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
                    .applying(CGAffineTransform(rotationAngle: -0.38).concatenating(CGAffineTransform(translationX: x, y: y(step))))
                if isNext {
                    let halo = CGRect(x: x - gap * 1.1, y: y(step) - gap * 1.1, width: gap * 2.2, height: gap * 2.2)
                    context.fill(Path(ellipseIn: halo), with: .color(.accent.opacity(0.2)))
                }
                if isFilled || isNext {
                    context.fill(head, with: .color(color))
                } else {
                    context.stroke(head, with: .color(color), lineWidth: 1.2)
                }
                if ink > 0, ink < 1 {
                    // A new note takes its ink from the middle, in brass that turns to ink, with one ripple around it.
                    var fresh = context
                    fresh.translateBy(x: x, y: y(step))
                    fresh.scaleBy(x: ink, y: ink)
                    fresh.translateBy(x: -x, y: -y(step))
                    fresh.fill(head, with: .color(.accent))
                    fresh.fill(head, with: .color(.textPrimary.opacity(max(0, (ink - 0.5) * 2))))
                    let radius = gap * (1 + 1.6 * ink)
                    context.stroke(Path(ellipseIn: CGRect(x: x - radius, y: y(step) - radius, width: radius * 2, height: radius * 2)),
                                   with: .color(.accent.opacity(1 - ink)), lineWidth: 1.5)
                }
            }
        }
        .frame(height: above + 4 * gap + below)
        .accessibilityHidden(true)
    }
}

/// A round button that plays a tune or a phrase.
struct PlayButton: View {
    let isPlaying: Bool
    /// What it plays, for VoiceOver.
    let label: String
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 44

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                .foregroundStyle(Color.textPrimary)
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(Color.textSecondary.opacity(0.5)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "Stop" : label)
    }
}

/// How far a thing or a step is, as a note head: open, half full, full, or brass for the one to do now.
struct MapHead: View {
    enum Look { case open, half, full, next }

    let look: Look

    var body: some View {
        ZStack {
            switch look {
            case .open:
                Ellipse().strokeBorder(Color.textSecondary.opacity(0.7), lineWidth: 1.5)
            case .half:
                Ellipse().fill(Color.textPrimary).mask(alignment: .leading) { Rectangle().frame(width: 8.5) }
                Ellipse().strokeBorder(Color.textPrimary, lineWidth: 1.5)
            case .full:
                Ellipse().fill(Color.textPrimary)
            case .next:
                Circle().fill(Color.accent.opacity(0.2)).frame(width: 26, height: 26)
                Ellipse().fill(Color.accent).frame(width: 17, height: 12)
            }
        }
        .frame(width: 17, height: 12)
        .rotationEffect(.degrees(-22))
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

extension ThingProgress {
    var look: MapHead.Look {
        switch state {
        case .new: .open
        case .started, .resting: .half
        case .learned, .due: .full
        }
    }

    /// The state in words, nil for a thing not started.
    var stateText: String? {
        switch state {
        case .new: nil
        case .started: "Started"
        case .resting(let day): day <= .now ? "Show it again" : "Again on \(day.formatted(.dateTime.day().month(.abbreviated)))"
        case .learned: "Learned"
        case .due: "Show it again"
        }
    }
}

/// One line of a list on the map: a note head, a title with a line under it, and a word on the right.
struct MapRow: View {
    let look: MapHead.Look?
    let title: String
    var detail: String?
    var value: String?
    var isStrong = false
    /// The word on the right in brass.
    var highlightsValue = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let word = value.map { Text($0).font(.subheadline).foregroundStyle(highlightsValue ? Color.accent : Color.textSecondary) }
        // At the largest text sizes there is no room beside the title, so the word goes under it.
        let isBelow = dynamicTypeSize.isAccessibilitySize
        HStack(spacing: 12) {
            if let look { MapHead(look: look) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(isStrong ? .semibold : .regular).foregroundStyle(Color.textPrimary)
                if let detail { Text(detail).font(.footnote).foregroundStyle(Color.textSecondary) }
                if isBelow { word }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if !isBelow { word.multilineTextAlignment(.trailing) }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Every bar of a song, small, with the shape of its melody. The bars that need something new are brass.
struct BarMap: View {
    let score: Score
    let newBars: Set<Int>

    /// A long piece gets smaller bars, so it still fits in one look.
    private var columns: Int { score.barCount > 48 ? 16 : 8 }
    private var cellHeight: CGFloat { columns == 8 ? 42 : 24 }
    private var numberHeight: CGFloat { columns == 8 ? 16 : 0 }
    private var rows: Int { (score.barCount + columns - 1) / columns }

    var body: some View {
        let bars = Dictionary(grouping: score.events.filter { !$0.isTied }) { score.bar(atBeat: $0.start) }
        Canvas { context, size in
            let space: CGFloat = columns == 8 ? 5 : 3
            let width = (size.width - space * CGFloat(columns - 1)) / CGFloat(columns)
            for bar in 1...max(score.barCount, 1) {
                let origin = CGPoint(x: CGFloat((bar - 1) % columns) * (width + space),
                                     y: CGFloat((bar - 1) / columns) * (cellHeight + numberHeight + 4))
                let cell = CGRect(origin: origin, size: CGSize(width: width, height: cellHeight))
                let isNew = newBars.contains(bar)
                if isNew { context.fill(Path(roundedRect: cell, cornerRadius: 4), with: .color(.accent.opacity(0.18))) }
                let gap = cellHeight / 8
                for line in -2...2 {
                    let y = cell.midY + CGFloat(line) * gap
                    context.stroke(Path { $0.move(to: CGPoint(x: cell.minX, y: y)); $0.addLine(to: CGPoint(x: cell.maxX, y: y)) },
                                   with: .color(.textPrimary.opacity(0.2)), lineWidth: 0.75)
                }
                let dot = gap * 0.8
                // The right hand, or the left where it plays alone.
                let notes = bars[bar] ?? [], right = notes.filter { $0.hand == .right }
                // The middle line of its staff: B4, or D3 for the left hand.
                let middle = right.isEmpty ? 22 : 34
                for event in right.isEmpty ? notes : right {
                    guard let top = event.midi.max() else { continue }
                    let share = (event.start - score.startBeat(ofBar: bar)) / score.beatsPerBar(ofBar: bar)
                    let y = cell.midY - CGFloat(OpeningStaff.step(top) - middle) * gap / 2
                    let center = CGPoint(x: cell.minX + dot + CGFloat(share) * (width - dot * 1.6), y: min(max(y, cell.minY + dot / 2), cell.maxY - dot / 2))
                    context.fill(Path(ellipseIn: CGRect(x: center.x - dot / 2, y: center.y - dot / 2, width: dot, height: dot)),
                                 with: .color(isNew ? .accent : .textPrimary))
                }
                if isNew, numberHeight > 0 {
                    context.draw(Text(verbatim: "\(bar)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.accent),
                                 at: CGPoint(x: cell.midX, y: cell.maxY + 9))
                }
            }
        }
        .frame(height: CGFloat(rows) * (cellHeight + numberHeight + 4) - 4)
        .accessibilityElement()
        .accessibilityLabel(newBars.isEmpty ? "You know what every bar needs"
            : "\(newBars.count) of \(score.barCount) bars need something new: \(newBars.sorted().map(String.init).joined(separator: ", "))")
        .accessibilityIdentifier("path-song-bars")
    }
}

/// What the pages of the map open to play, over the whole screen.
enum MapPlay: Identifiable {
    case game(GameSession)
    case song(Score, PracticeSettings)

    var id: String {
        switch self {
        case .game(let session): "game:\(session.game.rawValue):\(session.level)"
        case .song(let score, let settings): "song:\(score.id):\(settings.bars)"
        }
    }

    init(_ practice: Practice) {
        switch practice {
        case .game(let game, let level):
            self = .game(GameSession(game: game, level: level))
        case .exercise(let score):
            // As the exercise has to be played to count: whole, both parts, in time.
            self = .song(score, PracticeSettings(bars: 1...score.barCount, hands: .both, tempo: PathTuning.songTempo, inTime: true,
                                                 click: true, view: .sheetMusic, repeats: false, playsOtherHand: false))
        }
    }
}

extension View {
    func mapCover(_ play: Binding<MapPlay?>) -> some View {
        fullScreenCover(item: play) { opened in
            switch opened {
            case .game(let session):
                GameView(session: session)
            case .song(let score, let settings):
                NavigationStack {
                    // The settings of an exercise are its test. In a song the learner can change them.
                    SongPracticeView(score: score, settings: settings, isAdjustable: Practice.exercises[score.id] == nil)
                        .closeButton { play.wrappedValue = nil }
                }
            }
        }
    }

    /// The page of the map a link opens.
    func mapDestinations() -> some View {
        navigationDestination(for: MapPage.self) { page in
            switch page {
            case .thing(let id): ThingView(id: id)
            case .song(let id): SongDistanceView(id: id)
            }
        }
    }
}

extension PathModel {
    func refresh(songs: [Score], progress: ProgressStore, lastSongID: Score.ID) {
        let learned = refresh(songs: songs, plays: progress.plays, passed: progress.skillsLastPassed, cleanRuns: progress.cleanRuns,
                              lastSongID: lastSongID) { score in
            PathProgress.isFinished(score, bests: progress.songBests(for: score.id), plays: progress.plays)
        }
        // Kept for good, so a later change of what a thing practises never takes it away.
        for thing in learned { progress.recordLearned([thing.id], at: thing.day) }
    }
}

/// A page the map opens.
enum MapPage: Hashable {
    case thing(Thing.ID)
    case song(Score.ID)
}
