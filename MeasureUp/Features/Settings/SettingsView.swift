import SwiftUI

/// App settings, shown as a sheet: how MeasureUp hears the piano, and what the songs show while you play.
struct SettingsView: View {
    @Environment(MIDIManager.self) private var midi
    @Environment(MicrophoneListener.self) private var microphone
    @Environment(\.dismiss) private var dismiss
    @State private var showsBluetooth = false
    @AppStorage("teacher.adaptHints") private var adaptHints = true
    @AppStorage("song.showsFingers") private var showsFingers = true
    @AppStorage("song.showsChords") private var showsChords = false
    @AppStorage("song.prefersFallingNotes") private var prefersFallingNotes = false
    @AppStorage("teacher.showInspector") private var showInspector = false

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
                         : "No piano connected. A USB piano connects automatically. To use the on-screen keys, tap Play on screen in practice.")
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
                    Toggle("Start new songs with falling notes", systemImage: "pianokeys", isOn: $prefersFallingNotes)
                        .accessibilityIdentifier("settings-fallingNotes")
                } header: {
                    Text("Songs")
                } footer: {
                    Text("Falling notes include the on-screen keys. You can switch views as you play.")
                }
                .listRowBackground(Color.surface)

                Section {
                    Toggle("Adapt hints", systemImage: "lightbulb", isOn: $adaptHints)
                        .accessibilityIdentifier("settings-adaptHints")
                        .onChange(of: adaptHints) { if !adaptHints { HintPreference().save() } }
                } header: {
                    Text("Practice")
                } footer: {
                    Text("Help goes away in a phrase after two clean takes of it. Play two different pieces cleanly without hints and new pieces can start with just the score. Tap Show hints to bring them back.")
                }
                .listRowBackground(Color.surface)

                Section {
                    NavigationLink { SongCreditsView() } label: { Label("Song credits", systemImage: "text.book.closed") }
                        .accessibilityIdentifier("settings-songCredits")
                }
                .listRowBackground(Color.surface)

                Section("Developer") {
                    Toggle("Teacher decisions", systemImage: "stethoscope", isOn: $showInspector)
                        .accessibilityIdentifier("settings-teacherInspector")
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
    func settingsButton(onOpen: @escaping () -> Void = {}) -> some View { modifier(SettingsButton(onOpen: onOpen)) }
}

private struct SettingsButton: ViewModifier {
    let onOpen: () -> Void
    @State private var showsSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { onOpen(); showsSettings = true }
                        .accessibilityIdentifier("openSettings")
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
    }
}
