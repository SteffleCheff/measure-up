import SwiftUI

/// What the learner plays on. It decides how MeasureUp hears the notes.
enum Instrument: String, CaseIterable, Identifiable {
    case bluetooth, usb, acoustic, screen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bluetooth: "A piano with Bluetooth"
        case .usb: "A piano with a USB cable"
        case .acoustic: "An acoustic piano"
        case .screen: "No piano yet"
        }
    }

    var detail: String {
        switch self {
        case .bluetooth: "Pair it once, and MeasureUp follows every key."
        case .usb: "Plug it in, and it connects on its own."
        case .acoustic: "MeasureUp listens with the microphone. This also works for a keyboard you cannot connect."
        case .screen: "Play on the keys on screen."
        }
    }

    var systemImage: String {
        switch self {
        case .bluetooth: "antenna.radiowaves.left.and.right"
        case .usb: "cable.connector"
        case .acoustic: "mic"
        case .screen: "hand.tap"
        }
    }

    /// What to try when no note arrives.
    var help: String {
        switch self {
        case .bluetooth: "Is the piano on, with Bluetooth on? Pair it here, not in the Settings app."
        case .usb: "Is the piano on, and the cable in its USB port to a computer? Some cables only charge."
        case .acoustic: "Put the device close to the piano and play one key firmly."
        case .screen: "Tap a key on the screen."
        }
    }
}

/// The first launch: one question per screen, each putting a first setting in place. It ends on home.
struct OnboardingView: View {
    /// In the order they are asked. Each step is a view that calls `onDone` once and has its own Skip.
    private enum Step: Int, CaseIterable { case instrument, soundCheck, played }

    let onDone: () -> Void
    @State private var step = Step.instrument
    @State private var instrument: Instrument?

    var body: some View {
        ZStack {
            switch step {
            case .instrument:
                InstrumentStep { picked in
                    instrument = picked
                    finish(.instrument)
                }
                .transition(.opacity)
            case .soundCheck:
                if let instrument {
                    SoundCheckStep(instrument: instrument, onChange: { go(to: .instrument) }, onDone: { finish(.soundCheck) })
                        .transition(.opacity)
                }
            case .played:
                PlayedBeforeStep { finish(.played) }
                    .transition(.opacity)
            }
        }
        .background(Color.homePaper.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen-onboarding")
    }

    private func finish(_ done: Step) {
        var next = Step(rawValue: done.rawValue + 1)
        // Without an instrument there is no sound to check.
        if next == .soundCheck, instrument == nil { next = Step(rawValue: Step.soundCheck.rawValue + 1) }
        if let next { go(to: next) } else { onDone() }
    }

    private func go(to next: Step) {
        withAnimation(.easeInOut(duration: 0.25)) { step = next }
    }
}

/// The frame of a step: Skip at the top, a title, and what the step asks.
struct OnboardingPage<Content: View>: View {
    let title: String
    let onSkip: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(title)
                    .font(.screenTitle)
                    .foregroundStyle(Color.textPrimary)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("onboarding-title")
                content
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Spacer()
                Button("Skip", action: onSkip)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.textSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("onboarding-skip")
            }
            .padding(.horizontal, 20)
            .background(Color.homePaper)
        }
    }
}

/// "What do you play on?" Calls `onDone` with nil when skipped.
private struct InstrumentStep: View {
    let onDone: (Instrument?) -> Void

    var body: some View {
        OnboardingPage(title: "What do you play on?", onSkip: { onDone(nil) }) {
            VStack(spacing: 12) {
                ForEach(Instrument.allCases) { instrument in
                    Button { onDone(instrument) } label: {
                        Card {
                            HStack(spacing: 16) {
                                Image(systemName: instrument.systemImage)
                                    .font(.title3)
                                    .foregroundStyle(Color.accent)
                                    .frame(width: 32)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(instrument.title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                                    Text(instrument.detail).font(.subheadline).foregroundStyle(Color.textSecondary)
                                }
                                .multilineTextAlignment(.leading)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: .cornerRadius))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("instrument-\(instrument.rawValue)")
                }
            }
            Text("You can change this later in Settings.")
                .font(.footnote)
                .foregroundStyle(Color.textSecondary)
        }
    }
}

/// "Have you played before?" A learner who has shows it with a few short things to play, so the lessons start at the right place.
private struct PlayedBeforeStep: View {
    let onDone: () -> Void
    @Environment(ProgressStore.self) private var progress
    @State private var placement: Placement?

    var body: some View {
        OnboardingPage(title: "Have you played before?", onSkip: onDone) {
            VStack(spacing: 12) {
                answer("No, I am new to the piano", "Your lessons start with finding the keys.", id: "played-no", action: onDone)
                answer("Yes, a little or a lot", "Play a few short things, and your lessons start where you need them.", id: "played-yes") {
                    placement = Placement(states: progress.lessonStates)
                }
            }
        }
        .fullScreenCover(item: $placement, onDismiss: onDone) { PlacementView(placement: $0) }
    }

    private func answer(_ title: String, _ detail: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.cardTitle).foregroundStyle(Color.textPrimary)
                    Text(detail).font(.subheadline).foregroundStyle(Color.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            }
            .contentShape(RoundedRectangle(cornerRadius: .cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
