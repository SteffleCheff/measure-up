import SwiftUI

/// A song in the "Ready to play" group: its title, the composer or what to do with it, and how far the learner is.
struct ReadySongRow: View {
    let item: SongShelves.Item
    let open: () -> Void
    @Environment(ProgressStore.self) private var progress
    @State private var showsDetails = false
    /// Changes whenever a song's settings are saved, so the row shows the new ones.
    @AppStorage(PracticeSettings.savedVersionKey) private var settingsVersion = 0

    var body: some View {
        let _ = settingsVersion
        let songProgress = progress.songProgress(for: item.score)
        let percent = Int(songProgress.total * 100)
        HStack(spacing: 12) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.score.title).font(.cardTitle).foregroundStyle(Color.textPrimary).lineLimit(2)
                    Text(item.readyLine).font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                // Keeps a title of two lines off the heading.
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.readyLabel(percent: percent))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("song-\(item.id)")
            // A ring of empty progress on every new song says nothing.
            if percent > 0 {
                Button { showsDetails = true } label: {
                    HStack(spacing: 8) {
                        Text("\(percent)%").font(.subheadline.monospacedDigit()).foregroundStyle(Color.textSecondary)
                        ProgressRing(value: songProgress.total, size: 24)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Progress details")
                .accessibilityIdentifier("songProgress-\(item.id)")
                .popover(isPresented: $showsDetails) {
                    ProgressDetails(progress: songProgress).presentationCompactAdaptation(.popover)
                }
            } else if item.mark == .new {
                NewForYou()
            }
        }
        .overlay(alignment: .bottom) { RowLine() }
    }
}

/// iPad: a song that is ready, as a card. Its first notes give each song a face.
struct ReadySongCard: View {
    let item: SongShelves.Item
    let open: () -> Void
    @Environment(ProgressStore.self) private var progress
    /// Changes whenever a song's settings are saved, so the card shows the new ones.
    @AppStorage(PracticeSettings.savedVersionKey) private var settingsVersion = 0

    var body: some View {
        let _ = settingsVersion
        let total = progress.songProgress(for: item.score).total
        let percent = Int(total * 100)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                // Only a few note heads, not the sheet music: drawing that for every card takes too much memory.
                OpeningStaff(notes: SongFinder.opening(of: item.score), lineGap: 5)
                    .frame(height: 58)
                    .clipped()
                    .accessibilityHidden(true)
                // The title has the whole width of the card.
                Text(item.score.title).font(.cardTitle).foregroundStyle(Color.textPrimary).lineLimit(1)
                HStack(spacing: 12) {
                    Text(item.readyLine).font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if percent > 0 {
                        HStack(spacing: 8) {
                            Text("\(percent)%").font(.subheadline.monospacedDigit()).foregroundStyle(Color.textSecondary)
                            ProgressRing(value: total, size: 24)
                        }
                        .fixedSize()
                    } else if item.mark == .new {
                        NewForYou()
                    }
                }
                // As high as the ring, so all cards have one height.
                .frame(minHeight: 24)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .contentShape(RoundedRectangle(cornerRadius: .cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.readyLabel(percent: percent))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("song-\(item.id)")
    }
}

private struct NewForYou: View {
    var body: some View {
        Text("New for you").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accent).fixedSize()
    }
}

/// A song that needs a few things first: how many bars are ready, which bars are not, and what there is to learn.
struct NearSongRow: View {
    let item: SongShelves.Item
    /// The bars that need something new as of now. Fewer than the song's own once the learner comes back from learning.
    let newBars: Set<Int>
    /// 0 shows the bars that were just learned in brass, 1 in ink.
    let ink: Double
    let map: LearningMap
    var isCard = false
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Counts up when the bars take their ink, not before.
        let shownBars = ink == 0 ? item.readyBarCount : item.score.barCount - newBars.count
        let count = "\(shownBars) of \(item.score.barCount) bars ready"
        let title = Text(item.score.title).font(.system(.title3, design: .serif)).foregroundStyle(Color.textPrimary)
        let bars = Text(count).font(.subheadline.monospacedDigit()).foregroundStyle(Color.textSecondary)
        let markText: String? = switch item.mark {
        case .playing: "Keep going"
        case .next: "Next on your path"
        case .new, nil: nil
        }
        let mark = markText.map { Text($0).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accent) }
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                // The title keeps its line on a phone, so the bars go under it when both are long.
                if dynamicTypeSize.isAccessibilitySize {
                    title.lineLimit(2)
                    mark
                    bars
                } else if isCard {
                    // The title has the whole width of the card.
                    title.lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        mark
                        bars
                    }
                    .padding(.top, 2)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        title.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        bars.fixedSize()
                    }
                    mark
                }
                BarStrip(barCount: item.score.barCount, newBars: newBars, justLearned: item.newBars.subtracting(newBars), ink: ink)
                    .padding(.top, 7)
                    .padding(.bottom, 8)
                Text(item.needsText(map: map)).font(.subheadline).foregroundStyle(Color.textSecondary)
                    // New words replace the old ones at once, never both.
                    .contentTransition(.identity)
                    .fixedSize(horizontal: false, vertical: true)
                if isCard { Spacer(minLength: 0) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: isCard ? .infinity : nil, alignment: .topLeading)
            .padding(isCard ? 16 : 0)
            .padding(.top, isCard ? 0 : 13)
            .padding(.bottom, isCard ? 0 : 15)
            .background(isCard ? Color.surface : .clear, in: RoundedRectangle(cornerRadius: .cornerRadius))
            .overlay(alignment: .bottom) { if !isCard { RowLine() } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.score.title, markText, count, item.needsText(map: map)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("song-\(item.id)")
    }
}

/// One small block for each bar of a song: ink where the learner knows all it needs, brass where something is new.
struct BarStrip: View {
    let barCount: Int
    let newBars: Set<Int>
    var justLearned: Set<Int> = []
    var ink: Double = 0

    var body: some View {
        ZStack {
            blocks(.textPrimary) { !newBars.contains($0) }
            blocks(.accent) { newBars.contains($0) }
            // Over their ink, so the brass gives way to it.
            if !justLearned.isEmpty { blocks(.accent) { justLearned.contains($0) }.opacity(1 - ink) }
        }
        .frame(height: 8)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .accessibilityHidden(true)
    }

    private func blocks(_ color: Color, where isShown: @escaping (Int) -> Bool) -> some View {
        Canvas { context, size in
            let slot = size.width / CGFloat(max(barCount, 1))
            // A long piece has thin blocks, and still a gap to tell them apart.
            let gap = min(1.5, slot * 0.3)
            var path = Path()
            for bar in 1...max(barCount, 1) where isShown(bar) {
                path.addRect(CGRect(x: CGFloat(bar - 1) * slot, y: 0, width: slot - gap, height: size.height))
            }
            context.fill(path, with: .color(color))
        }
    }
}

/// A song in a plain list: its title, a line under it, and whether it is ready.
struct PlainSongRow: View {
    let item: SongShelves.Item
    /// With the stage after the composer, where the list is not one stage.
    let showsStage: Bool
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let detail = showsStage ? "\(item.artist), \(item.stageText.lowercased())" : item.artist
        let state = Text(item.stateText)
            .font(.subheadline.weight(item.isReady || item.isNear ? .semibold : .regular))
            .foregroundStyle(item.isReady || item.isNear ? Color.accent : Color.textSecondary)
        let isBelow = dynamicTypeSize.isAccessibilitySize
        Button(action: open) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.score.title).font(.system(.title3, design: .serif)).foregroundStyle(Color.textPrimary).lineLimit(isBelow ? 2 : 1)
                    Text(detail).font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(1)
                    if isBelow { state }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isBelow { state.fixedSize() }
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 60)
            .overlay(alignment: .bottom) { RowLine() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.score.title), \(detail), \(item.stateText)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("song-\(item.id)")
    }
}

/// The line under a song. In the stack a divider lies flat; alone in the label of a button that is a row, it stands upright.
struct RowLine: View {
    var body: some View { VStack(spacing: 0) { Divider() } }
}

/// What the progress of a song is made of, so the percentage is not a mystery.
struct ProgressDetails: View {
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

extension SongShelves.Item {
    var artist: String { score.composer.isEmpty ? "Unknown artist" : score.composer }

    /// Under the title of a song that is ready.
    fileprivate var readyLine: String {
        switch mark {
        // With the settings it opens with, so the learner knows where they will start.
        case .playing: ["Keep going", PracticeSettings.savedSummary(for: score)].compactMap { $0 }.joined(separator: ". ")
        case .next: "Next on your path"
        case .new, nil: artist
        }
    }

    fileprivate func readyLabel(percent: Int) -> String {
        let state = percent > 0 ? "\(percent)% learned" : mark == .new ? "new for you" : "ready to play"
        return [score.title, artist, mark == .playing || mark == .next ? readyLine : nil, state].compactMap { $0 }.joined(separator: ", ")
    }
}
