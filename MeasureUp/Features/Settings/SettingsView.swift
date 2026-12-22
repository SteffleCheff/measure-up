import SwiftUI

/// App settings, shown as a sheet: how MeasureUp hears the piano, and what the songs show while you play.
struct SettingsView: View {
    @Environment(MIDIManager.self) private var midi
    @Environment(MicrophoneListener.self) private var microphone
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var showsBluetooth = false
    @AppStorage("song.showsFingers") private var showsFingers = true
    @AppStorage("song.showsChords") private var showsChords = false
    @AppStorage("song.showsKeyboard") private var showsKeyboard = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(midi.sources) { source in
                        Label(source.name, systemImage: "pianokeys")
                    }
                    Button("Pair a Bluetooth piano", systemImage: "antenna.radiowaves.left.and.right") { showsBluetooth = true }
                        .accessibilityIdentifier("settings-pairBluetooth")
                } header: {
                    Text("Piano")
                } footer: {
                    Text(midi.isConnected
                         ? "MeasureUp listens to every connected piano."
                         : "No piano connected. A USB piano connects on its own; until then, play on the keyboard on screen.")
                        .accessibilityIdentifier("settings-pianoStatus")
                }
                .listRowBackground(Color.surface)

                Section {
                    Toggle("Listen with the microphone", systemImage: "mic", isOn: Binding(
                        get: { microphone.isListening },
                        set: { isOn in
                            if isOn { Task { await microphone.start() } } else { microphone.stop() }
                        }
                    ))
                    .accessibilityIdentifier("settings-microphone")
                } footer: {
                    Text(microphone.isDenied
                         ? "MeasureUp may not use the microphone. Allow it for MeasureUp in the Settings app."
                         : "For a piano without MIDI. MeasureUp hears one note at a time, so play chords one note after another.")
                }
                .listRowBackground(Color.surface)

                Section {
                    Toggle("Finger numbers", systemImage: "hand.raised", isOn: $showsFingers)
                        .accessibilityIdentifier("settings-fingers")
                    Toggle("Chord names", systemImage: "textformat", isOn: $showsChords)
                        .accessibilityIdentifier("settings-chords")
                    Toggle("Keyboard on screen", systemImage: "pianokeys", isOn: $showsKeyboard)
                        .accessibilityIdentifier("settings-keyboard")
                } header: {
                    Text("Songs")
                } footer: {
                    Text("Without a connected piano or the microphone, the keyboard stays on screen so you can play. It also stays with falling notes.")
                }
                .listRowBackground(Color.surface)

                Section {
                    Button("Show the onboarding", systemImage: "sparkles") {
                        dismiss()
                        // Home goes away under the onboarding, so the sheet on it closes first.
                        Task {
                            try? await Task.sleep(for: .seconds(0.6))
                            withAnimation(.easeInOut(duration: 0.35)) { environment.showOnboardingAgain() }
                        }
                    }
                    .accessibilityIdentifier("settings-showOnboarding")
                } header: {
                    Text("Test build")
                } footer: {
                    Text("Your progress stays as it is.")
                }
                .listRowBackground(Color.surface)
            }
            .scrollContentBackground(.hidden)
            // Switches that are on in brass: in ink they turn white on white in dark mode.
            .tint(.accent)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showsBluetooth) { BluetoothMIDIView() }
        }
        .accessibilityIdentifier("screen-settings")
    }
}

extension View {
    /// The gear in the top bar that opens Settings.
    func settingsButton() -> some View { modifier(SettingsButton()) }
}

private struct SettingsButton: ViewModifier {
    @State private var showsSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showsSettings = true }
                        .accessibilityIdentifier("openSettings")
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
    }
}
