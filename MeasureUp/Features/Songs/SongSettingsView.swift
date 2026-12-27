import SwiftUI

extension PracticeSettings {
    /// The same choices, with both hands when the picked hand has no notes in the picked bars.
    func playable(in score: Score) -> PracticeSettings {
        var settings = self
        settings.hands = score.playableHands(hands, inBars: bars)
        return settings
    }

    /// The choices kept for a song, so it opens where the last practice left off.
    /// A song never practised opens whole, with both hands, at the learner's own pace, and at 60% when they switch to in time.
    static func saved(for score: Score, in defaults: UserDefaults = .standard) -> PracticeSettings {
        let key = { (name: String) in Self.key(name, of: score) }
        func value<T>(_ name: String, _ fallback: T) -> T { defaults.object(forKey: key(name)) as? T ?? fallback }
        // Kept inside the score in case it got shorter.
        let last = min(max(value("lastBar", score.barCount), 1), score.barCount)
        let first = min(max(value("firstBar", 1), 1), last)
        let defaultView: SongView = defaults.bool(forKey: "song.prefersFallingNotes") ? .fallingNotes : .sheetMusic
        return PracticeSettings(bars: first...last,
                                hands: Hands(rawValue: value("hands", "")) ?? .both,
                                tempo: value("tempo", 0.6),
                                inTime: value("withMetronome", false),
                                click: value("click", true),
                                view: SongView(rawValue: value("view", "")) ?? defaultView,
                                repeats: value("repeats", false),
                                playsOtherHand: value("playsOtherHand", false))
    }

    /// Counts the saves, so a list of songs can show new settings as soon as they are kept.
    static let savedVersionKey = "song.settingsSaved"

    /// The settings a song opens with, like "Bars 5 to 12, right hand, in time at 80%", once the learner changed any.
    /// nil for a song never set up, which opens whole.
    static func savedSummary(for score: Score, in defaults: UserDefaults = .standard) -> String? {
        guard defaults.object(forKey: key("firstBar", of: score)) != nil else { return nil }
        return saved(for: score, in: defaults).summary(barCount: score.barCount)
    }

    /// "Whole song, both hands" or "Bars 5 to 12, right hand, in time at 80%".
    func summary(barCount: Int) -> String {
        let passage = bars == 1...barCount ? "Whole song" : bars.count == 1 ? "Bar \(bars.lowerBound)" : "Bars \(bars.lowerBound) to \(bars.upperBound)"
        let hand = switch hands {
        case .both: "both hands"
        case .right: "right hand"
        case .left: "left hand"
        }
        return [passage, hand, inTime ? "in time at \(Int((tempo * 100).rounded()))%" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// Where a choice for the song is kept, like "song.ode-to-joy.firstBar".
    private static func key(_ name: String, of score: Score) -> String { "song.\(score.id).\(name)" }

    /// Keeps the choices for the song, under the same keys the setup screen used, so nothing a learner picked before is lost.
    func save(for score: Score, in defaults: UserDefaults = .standard) {
        let key = { (name: String) in Self.key(name, of: score) }
        defaults.set(bars.lowerBound, forKey: key("firstBar"))
        defaults.set(bars.upperBound, forKey: key("lastBar"))
        defaults.set(hands.rawValue, forKey: key("hands"))
        defaults.set(tempo, forKey: key("tempo"))
        defaults.set(inTime, forKey: key("withMetronome"))
        defaults.set(click, forKey: key("click"))
        defaults.set(view.rawValue, forKey: key("view"))
        defaults.set(repeats, forKey: key("repeats"))
        defaults.set(playsOtherHand, forKey: key("playsOtherHand"))
        defaults.set(defaults.integer(forKey: Self.savedVersionKey) + 1, forKey: Self.savedVersionKey)
    }
}

/// What to practise of a song and how: bars, hands, pace, tempo, click, view, repeat and the other hand.
/// It opens over the practice at any time, and the practice takes the new choices when it closes.
/// Listen plays the picked bars, so the learner hears that they are in the right place.
struct SongSettingsView: View {
    let score: Score
    @Binding var settings: PracticeSettings
    @AppStorage("song.showsFingers") private var showsFingers = true
    @Environment(PianoSound.self) private var sound
    @Environment(ProgressStore.self) private var progress
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dismiss) private var dismiss
    @State private var player = ScorePlayer()
    /// The hands the learner picked. They come back when new bars have notes for them again, as while dragging the bars.
    @State private var pickedHands: Hands?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    preview
                        .frame(height: verticalSizeClass == .compact ? 150 : horizontalSizeClass == .regular ? 210 : 128)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: .cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
                    settingsCard
                    if Practice.exercises[score.id] == nil { PianoShortcutsView(score: score) }
                    if Practice.exercises[score.id] == nil { finishLine }
                }
                .padding(20)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("Practice Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("songSettings-done")
                }
            }
        }
        // Other bars or hands than the ones playing: the old passage stops, so the learner never hears the wrong place.
        .onChange(of: settings.bars) {
            player.stop()
            settings.hands = score.playableHands(pickedHands ?? settings.hands, inBars: settings.bars)
        }
        .onChange(of: settings.hands) { player.stop() }
        .onAppear { pickedHands = settings.hands }
        .onDisappear { player.stop() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-songSettings")
    }

    /// Finished, or what the song still needs: every bar clean in time with both hands at full tempo,
    /// and good runs of the whole song like that on two days.
    private var finishLine: some View {
        let finish = PathProgress.finish(score, bests: progress.songBests(for: score.id), plays: progress.plays)
        let missing = [finish.barsLeft > 0 ? "\(finish.barsLeft) \(finish.barsLeft == 1 ? "bar" : "bars") clean in time with both hands at full tempo" : nil,
                       finish.daysLeft > 0 ? "a run of the whole song in time with both hands at full tempo, \(Int((PathTuning.songCleanShare * 100).rounded()))% clean, on \(finish.daysLeft) more \(finish.daysLeft == 1 ? "day" : "days")" : nil]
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
                    HandsPicker(selection: Binding { settings.hands } set: { hands in
                        pickedHands = hands
                        settings.hands = hands
                    }, isEnabled: { $0 == .both || score.hasNotes(inBars: settings.bars, hands: $0) })
                    .fixedSize()
                    .accessibilityIdentifier("hands")
                }
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    row("Pace") {
                        Picker("Pace", selection: $settings.inTime) {
                            Text("At my pace").tag(false)
                            Text("In time").tag(true)
                        }
                        .fixedSize()
                        .accessibilityIdentifier("pace")
                    }
                    Text(settings.inTime ? "The music keeps going. Play each note on time." : "The music waits for each note you play.")
                        .font(.footnote).foregroundStyle(Color.textSecondary)
                        .padding(.bottom, 12)
                }
                Divider()
                if settings.inTime {
                    row("Tempo \(Int((settings.tempo * 100).rounded()))%") {
                        Slider(value: $settings.tempo, in: 0.4...1, step: 0.1)
                            .frame(minWidth: 140, maxWidth: 280)
                            .accessibilityIdentifier("tempo")
                    }
                    Divider()
                    Toggle("Click", isOn: $settings.click)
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
                Text(settings.view == .sheetMusic ? "Play a connected piano or use the microphone." : "Play on the screen or use your piano.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.footnote).foregroundStyle(Color.textSecondary)
                    .padding(.bottom, 12)
                Divider()
                Toggle("Repeat", isOn: $settings.repeats)
                    .frame(minHeight: 52)
                    .accessibilityIdentifier("repeat")
                if settings.hands != .both {
                    Divider()
                    Toggle("Play the other hand", isOn: $settings.playsOtherHand)
                        .frame(minHeight: 52)
                        .accessibilityIdentifier("otherHand")
                }
            }
            .pickerStyle(.segmented)
            .tint(.accent)
            .foregroundStyle(Color.textPrimary)
        }
    }

    /// The passage as it will show, with the cursor on the note heard while Listen plays.
    @ViewBuilder
    private var preview: some View {
        let start = score.startBeat(ofBar: settings.bars.lowerBound)
        if settings.view == .fallingNotes {
            let range = PianoKeyboardView.wideRange(covering: score.events.flatMap(\.midi))
            VStack(spacing: 0) {
                FallingNotesView(score: score, bars: settings.bars, focusHands: settings.hands, range: range, showsFingers: showsFingers,
                                 position: player.current?.start ?? start, timing: player.timing)
                    .padding(.horizontal, 4)
                PianoKeyboardView(range: range, targetNotes: player.current?.notes ?? [], isInteractive: false)
                    .frame(height: 36)
                    .accessibilityHidden(true)
            }
        } else {
            GrandStaffView(score: score, focusBars: settings.bars, hands: settings.hands, cursor: player.current?.start,
                           showsFingers: showsFingers, spacing: 7)
        }
    }

    private var viewPicker: some View {
        Picker("View", selection: $settings.view) {
            Text("Sheet music").tag(SongView.sheetMusic)
            Text("Falling notes").tag(SongView.fallingNotes)
        }
        .accessibilityIdentifier("view")
    }

    private var barPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text(settings.bars.count == 1 ? "Bar \(settings.bars.lowerBound)" : "Bars \(settings.bars.lowerBound) to \(settings.bars.upperBound)")
                    .monospacedDigit()
                Spacer()
                if settings.bars != 1...score.barCount {
                    Button("Whole song") { settings.bars = 1...score.barCount }
                        .font(.subheadline.weight(.semibold))
                        .tint(.accent)
                        .accessibilityIdentifier("bars-whole")
                }
                Button(player.isPlaying ? "Stop" : "Listen", systemImage: player.isPlaying ? "stop.fill" : "play.fill") {
                    player.isPlaying ? player.stop() : listen()
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("bars-listen")
            }
            .frame(minHeight: 32)
            RangeSlider(range: $settings.bars, bounds: 1...score.barCount, labels: ("From bar", "To bar"), id: "bars")
        }
        .padding(.vertical, 8)
    }

    /// The picked bars as the practice will sound: with the other hand when the app plays it, at the tempo in time,
    /// and at the music's own speed at the learner's pace.
    private func listen() {
        let hands = settings.playsOtherHand && settings.hands != .both ? Hands.both : settings.hands
        player.play(score, bars: settings.bars, hands: hands, tempo: settings.inTime ? settings.tempo : 1, sound: sound)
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

/// Both, Left or Right, looking like the other segmented pickers. A hand without notes in the picked bars is dimmed.
/// A segmented `Picker` of SwiftUI cannot dim a single choice, so this is the UIKit control.
private struct HandsPicker: UIViewRepresentable {
    private static let choices: [(hands: Hands, title: String)] = [(.both, "Both"), (.left, "Left"), (.right, "Right")]

    @Binding var selection: Hands
    let isEnabled: (Hands) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl(items: Self.choices.map(\.title))
        control.addTarget(context.coordinator, action: #selector(Coordinator.pick), for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        for (index, choice) in Self.choices.enumerated() {
            control.setEnabled(isEnabled(choice.hands), forSegmentAt: index)
            if choice.hands == selection, control.selectedSegmentIndex != index { control.selectedSegmentIndex = index }
        }
    }

    @MainActor final class Coordinator: NSObject {
        var selection: Binding<Hands>

        init(selection: Binding<Hands>) { self.selection = selection }

        @objc func pick(_ control: UISegmentedControl) {
            selection.wrappedValue = HandsPicker.choices[control.selectedSegmentIndex].hands
        }
    }
}
