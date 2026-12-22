import SwiftUI

/// "Play any key": proves that MeasureUp hears the learner's instrument. The note played shows on the staff.
/// When nothing arrives, it helps with the instrument picked or lets the learner pick another.
struct SoundCheckStep: View {
    let instrument: Instrument
    /// Back to the question of what the learner plays on.
    let onChange: () -> Void
    let onDone: () -> Void

    @Environment(MIDIManager.self) private var midi
    @Environment(MicrophoneListener.self) private var microphone
    @Environment(\.openURL) private var openURL
    @State private var heard: Int?
    @State private var showsHelp = false
    @State private var showsPairing = false

    private static let secondsBeforeHelp = 8.0

    var body: some View {
        OnboardingPage(title: heard == nil ? "Play any key" : "I hear you", onSkip: onDone) {
            Text(status)
                .foregroundStyle(Color.textSecondary)
                .accessibilityIdentifier("soundCheck-status")
            staff
            if instrument == .screen {
                PianoKeyboardView(range: 60...76, showLabels: true)
                    .frame(height: 170)
                    .padding(8)
                    .background(Color.keyBed, in: RoundedRectangle(cornerRadius: .cornerRadius))
            }
            if heard == nil, showsHelp { help.transition(.opacity) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if heard != nil {
                Button { onDone() } label: { Text("Continue").frame(maxWidth: .infinity) }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("soundCheck-continue")
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Color.homePaper)
                    .transition(.opacity)
            }
        }
        .onNoteOn { note in
            if heard == nil { AccessibilityNotification.Announcement("I hear you").post() }
            withAnimation(.easeOut(duration: 0.2)) { heard = note.note }
        }
        .sheet(isPresented: $showsPairing) { BluetoothMIDIView() }
        // Again after the pairing sheet closes, so the time to pair does not count as silence.
        .task(id: showsPairing) { await listen() }
        .onAppear { if instrument == .bluetooth, !midi.isConnected { showsPairing = true } }
    }

    private var status: String {
        if let heard { return "That was \(Note.name(pitchClass: heard)). MeasureUp follows what you play." }
        switch instrument {
        case .bluetooth, .usb:
            return midi.sources.first.map { "Connected to \($0.name)." } ?? "Waiting for your piano."
        case .acoustic:
            return microphone.isListening ? "Listening with the microphone." : "MeasureUp needs the microphone to hear your piano."
        case .screen:
            return "The keys on screen are your piano for now."
        }
    }

    /// The staff keeps its place while it waits, so nothing jumps when the note comes.
    private var staff: some View {
        let clef: Clef = (heard ?? Note.middleC) >= Note.middleC ? .treble : .bass
        let question = heard.map { StaffQuestion(clef: clef, midi: $0) }
        return ZStack {
            RoundedRectangle(cornerRadius: .cornerRadius).fill(Color.surface)
                .overlay(RoundedRectangle(cornerRadius: .cornerRadius).strokeBorder(Color.divider))
            if heard == nil { CountInHalo(size: 44) }
            // The highest and lowest keys need more ledger lines than there is room for; their name is enough.
            if let question, Staff.ledgerSteps(for: question.step).count <= 3 {
                StaffView(question: question).transition(.opacity)
            }
        }
        .frame(maxWidth: 420)
        .frame(height: 180)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private var help: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Nothing yet").font(.cardTitle).foregroundStyle(Color.textPrimary)
                Text(isMicrophoneDenied ? "MeasureUp may not use the microphone. Allow it for MeasureUp in the Settings app." : instrument.help)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityIdentifier("soundCheck-help")
                if instrument == .bluetooth {
                    Button("Pair a Bluetooth piano") { showsPairing = true }.buttonStyle(.secondary)
                }
                if isMicrophoneDenied, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open the Settings app") { openURL(settings) }.buttonStyle(.secondary)
                }
                Button("Choose something else") {
                    // The microphone was only for this choice.
                    if microphone.isListening { microphone.stop() }
                    onChange()
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("soundCheck-change")
            }
        }
    }

    private var isMicrophoneDenied: Bool { instrument == .acoustic && microphone.isDenied }

    /// Turns on what the instrument needs, then offers help when no note came for a while.
    private func listen() async {
        guard !showsPairing else { return }
        if instrument == .acoustic { await microphone.start() }
        if !isMicrophoneDenied { try? await Task.sleep(for: .seconds(Self.secondsBeforeHelp)) }
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.25)) { showsHelp = true }
    }
}
