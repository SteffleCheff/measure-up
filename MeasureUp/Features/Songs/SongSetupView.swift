import SwiftUI

/// Picks what to practise of a song and how: bars, hands, pace, tempo, click, view, repeat and the other hand. Then starts it.
/// The choices are kept per song, so the next practice starts where the last one left off.
struct SongSetupView: View {
    let score: Score
    @AppStorage private var firstBar: Int
    @AppStorage private var lastBar: Int
    @AppStorage private var hands: Hands
    @AppStorage private var inTime: Bool
    @AppStorage private var tempo: Double
    @AppStorage private var click: Bool
    @AppStorage private var view: SongView
    @AppStorage private var repeats: Bool
    @AppStorage private var playsOtherHand: Bool
    @AppStorage("song.showsFingers") private var showsFingers = true
    @Binding var isPlaying: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(ProgressStore.self) private var progress
    @State private var isLandscape = false

    /// iPhone landscape is too short for a bottom bar: the start button moves up into the navigation bar.
    private var isShort: Bool { verticalSizeClass == .compact }
    /// Landscape: the music and the settings side by side, so the music stays in view.
    private var isSideBySide: Bool { isLandscape }
    private var contentWidth: CGFloat { isSideBySide ? 1100 : 640 }

    init(score: Score, isPlaying: Binding<Bool>) {
        self.score = score
        _isPlaying = isPlaying
        _firstBar = AppStorage(wrappedValue: 1, "song.\(score.id).firstBar")
        _lastBar = AppStorage(wrappedValue: score.barCount, "song.\(score.id).lastBar")
        _hands = AppStorage(wrappedValue: .both, "song.\(score.id).hands")
        _inTime = AppStorage(wrappedValue: false, "song.\(score.id).withMetronome")
        _tempo = AppStorage(wrappedValue: 0.6, "song.\(score.id).tempo")
        _click = AppStorage(wrappedValue: true, "song.\(score.id).click")
        _view = AppStorage(wrappedValue: .sheetMusic, "song.\(score.id).view")
        _repeats = AppStorage(wrappedValue: false, "song.\(score.id).repeats")
        _playsOtherHand = AppStorage(wrappedValue: false, "song.\(score.id).playsOtherHand")
    }

    /// The saved bars, kept inside the score in case it got shorter.
    private var bars: ClosedRange<Int> {
        let last = min(max(lastBar, 1), score.barCount)
        return min(max(firstBar, 1), last)...last
    }

    /// The choices kept for a song, so home can start it straight away.
    static func savedSettings(for score: Score) -> PracticeSettings {
        SongSetupView(score: score, isPlaying: .constant(false)).settings
    }

    private var settings: PracticeSettings {
        PracticeSettings(bars: bars, hands: hands, tempo: tempo, inTime: inTime, click: click, view: view, repeats: repeats,
                         playsOtherHand: playsOtherHand && hands != .both)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                let layout = isSideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(spacing: 20))
                layout {
                    preview
                        // An upright iPhone shows one line of music, so the settings fit above Start. An iPad has room for more.
                        .frame(height: isShort ? 220 : isSideBySide ? 440 : horizontalSizeClass == .regular ? 210 : 128)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
                    settingsCard
                }
                if !TechniqueExercise.allCases.contains(where: { $0.score.id == score.id }) { finishLine }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .frame(maxWidth: contentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isLandscape = $0 }
        .background(Color.appBackground.ignoresSafeArea())
        // The main action stays at the bottom, in reach of the thumb.
        .safeAreaInset(edge: .bottom) {
            if !isShort {
                Button { isPlaying = true } label: {
                    Text("Start").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("startSong")
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: contentWidth)
                .frame(maxWidth: .infinity)
                .background(Color.appBackground)
            }
        }
        .toolbar {
            if isShort {
                ToolbarItem(placement: .primaryAction) {
                    Button("Start") { isPlaying = true }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accent)
                        .accessibilityIdentifier("startSong")
                }
            }
        }
        .navigationTitle(score.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The composer under the title, where a reader looks for it.
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(score.title).font(.system(.headline, design: .serif).bold())
                    if !score.composer.isEmpty {
                        Text(score.composer).font(.caption).foregroundStyle(Color.textSecondary)
                    }
                }
                .lineLimit(1)
            }
        }
        .navigationDestination(isPresented: $isPlaying) { SongPracticeView(score: score, settings: settings) }
        .onAppear {
            guard AppEnvironment.startScreen == "song-practice" else { return }
            AppEnvironment.startScreen = nil
            isPlaying = true
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-songSetup")
    }

    /// Finished, or what the song still needs: every bar clean in time with both hands at full tempo, on two days.
    private var finishLine: some View {
        let finish = PathProgress.finish(score, bests: progress.songBests(for: score.id), plays: progress.plays)
        let missing = [finish.barsLeft > 0 ? "\(finish.barsLeft) \(finish.barsLeft == 1 ? "bar" : "bars") clean in time with both hands at full tempo" : nil,
                       finish.daysLeft > 0 ? "a run with \(Int((PathTuning.songCleanShare * 100).rounded()))% clean on \(finish.daysLeft) more \(finish.daysLeft == 1 ? "day" : "days")" : nil]
            .compactMap { $0 }
        return Label(finish.isFinished ? "Finished" : "To finish: \(missing.joined(separator: ", and "))",
                     systemImage: finish.isFinished ? "checkmark.seal.fill" : "flag.checkered")
            .font(.footnote)
            .foregroundStyle(finish.isFinished ? Color.textPrimary : Color.textSecondary)
            .accessibilityIdentifier("song-finish")
    }

    private var settingsCard: some View {
        Card {
            VStack(spacing: 0) {
                barPicker
                Divider()
                row("Hands") {
                    Picker("Hands", selection: $hands) {
                        Text("Both").tag(Hands.both)
                        Text("Left").tag(Hands.left)
                        Text("Right").tag(Hands.right)
                    }
                    .fixedSize()
                    .accessibilityIdentifier("hands")
                }
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    row("Pace") {
                        Picker("Pace", selection: $inTime) {
                            Text("At my pace").tag(false)
                            Text("In time").tag(true)
                        }
                        .fixedSize()
                        .accessibilityIdentifier("pace")
                    }
                    Text(inTime ? "The music keeps going. Play each note on time." : "The music waits for each note you play.")
                        .font(.footnote).foregroundStyle(Color.textSecondary)
                        .padding(.bottom, 12)
                }
                Divider()
                if inTime {
                    row("Tempo \(Int((tempo * 100).rounded()))%") {
                        Slider(value: $tempo, in: 0.4...1, step: 0.1)
                            .frame(minWidth: 140, maxWidth: 280)
                            .accessibilityIdentifier("tempo")
                    }
                    Divider()
                    Toggle("Click", isOn: $click)
                        .frame(minHeight: 52)
                        .accessibilityIdentifier("click")
                    Divider()
                }
                // Beside its name like the others, or on a line of its own where the long choices do not fit.
                ViewThatFits(in: .horizontal) {
                    row("View") { viewPicker.fixedSize() }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("View")
                        viewPicker
                    }
                    .padding(.vertical, 14)
                }
                Divider()
                Toggle("Repeat", isOn: $repeats)
                    .frame(minHeight: 52)
                    .accessibilityIdentifier("repeat")
                if hands != .both {
                    Divider()
                    Toggle("Play the other hand", isOn: $playsOtherHand)
                        .frame(minHeight: 52)
                        .accessibilityIdentifier("otherHand")
                }
            }
            .pickerStyle(.segmented)
            .tint(.accent)
            .foregroundStyle(Color.textPrimary)
        }
    }

    /// The start of the passage as it will show: sheet music, or falling notes onto the keys.
    @ViewBuilder
    private var preview: some View {
        if view == .fallingNotes {
            let range = PianoKeyboardView.wideRange(covering: score.events.flatMap(\.midi))
            VStack(spacing: 0) {
                FallingNotesView(score: score, bars: bars, focusHands: hands, range: range, showsFingers: showsFingers,
                                 position: score.startBeat(ofBar: bars.lowerBound))
                    .padding(.horizontal, 4)
                PianoKeyboardView(range: range, isInteractive: false)
                    .frame(height: 36)
                    .accessibilityHidden(true)
            }
        } else {
            GrandStaffView(score: score, focusBars: bars, hands: hands, showsFingers: showsFingers, spacing: 7)
        }
    }

    private var viewPicker: some View {
        Picker("View", selection: $view) {
            Text("Sheet music").tag(SongView.sheetMusic)
            Text("Falling notes").tag(SongView.fallingNotes)
        }
        .accessibilityIdentifier("view")
    }

    private var barPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(bars.count == 1 ? "Bar \(bars.lowerBound)" : "Bars \(bars.lowerBound) to \(bars.upperBound)")
                    .monospacedDigit()
                Spacer()
                if bars != 1...score.barCount {
                    Button("Whole song") {
                        firstBar = 1
                        lastBar = score.barCount
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(.accent)
                    .accessibilityIdentifier("bars-whole")
                }
            }
            .frame(minHeight: 32)
            RangeSlider(range: Binding { bars } set: { firstBar = $0.lowerBound; lastBar = $0.upperBound },
                        bounds: 1...score.barCount, labels: ("From bar", "To bar"), id: "bars")
        }
        .padding(.vertical, 8)
    }

    /// A setting: its name on the left, its control on the right.
    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 16) {
            Text(title).monospacedDigit()
            Spacer(minLength: 0)
            control()
        }
        .frame(minHeight: 52)
    }
}
