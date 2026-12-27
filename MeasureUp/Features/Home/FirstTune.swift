import SwiftUI

/// A six-note invitation. A learner with an instrument can play straight through it.
struct FirstTune: View {
    let score: Score
    let close: () -> Void
    let learn: () -> Void
    let choose: () -> Void
    @Environment(PianoSound.self) private var sound
    @Environment(MIDIManager.self) private var midi
    @Environment(MicrophoneListener.self) private var microphone
    @AppStorage("lesson.firstTune") private var completed = false
    @AppStorage("song.prefersFallingNotes") private var screen = false
    @State private var player = ScorePlayer()
    @State private var index = 0
    @State private var misses = 0
    @State private var found = false

    private var notes: [Int] { score.events(inBars: 1...2, hands: .right).flatMap(\.midi) }
    private var finished: Bool { index == notes.count }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 22) {
                        if finished {
                            MusicHeading(label: "First lesson", title: "You played a melody")
                            Text("Those notes open Au clair de la lune. Keep learning this tune or choose another piece.")
                            Button("Learn the whole tune", action: learn).buttonStyle(.primary)
                                .accessibilityIdentifier("learn-tune")
                            Button("Choose another piece", action: choose).frame(minHeight: 44)
                        } else {
                            MusicHeading(label: "Right hand", title: found ? "Play it back" : "Find middle C")
                            Text(found ? "Keep your thumb on C. Rest your next two fingers on the white keys beside it, D and E."
                                       : "Near the middle of your piano, find two black keys together. Play the white key just to their left with your right thumb.")
                            if found {
                                HStack(spacing: 14) {
                                    ForEach(notes.indices, id: \.self) { i in
                                        Text(Note.name(pitchClass: notes[i]))
                                            .font(.screenTitle)
                                            .foregroundStyle(i == index ? Color.accent : i < index ? Color.textSecondary : Color.textPrimary)
                                            .underline(i == index)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                                .minimumScaleFactor(0.65)
                            }
                            if misses >= 2 {
                                Text("Try \(Note.name(notes[index])).").foregroundStyle(Color.accent)
                            }
                            Button(player.isPlaying ? "Stop" : "Listen", systemImage: player.isPlaying ? "stop.fill" : "ear") {
                                if player.isPlaying { player.stop() }
                                else { player.play(score, bars: 1...2, hands: .right, beats: 0..<(found ? 8 : 1), sound: sound) }
                            }
                            .frame(minHeight: 44)
                            if screen && !midi.isConnected && !microphone.isListening {
                                PianoKeyboardView(range: 60...71, showLabels: true)
                                    .frame(height: 154).padding(5).background(Color.keyBed)
                            } else if !midi.isConnected && !microphone.isListening {
                                Button(found ? "I played it" : "I found C") {
                                    player.stop()
                                    if found { index = notes.count; completed = true }
                                    else { found = true }
                                }.buttonStyle(.primary)
                            }
                        }
                    }
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.textPrimary)
                    .padding(22)
                    .frame(maxWidth: 540, minHeight: geo.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color.homePaper.ignoresSafeArea())
            .navigationTitle("First lesson").navigationBarTitleDisplayMode(.inline)
            .closeButton(close)
        }
        .onNoteOn { event in
            guard !finished, !player.isPlaying else { return }
            guard event.note == notes[index] else { misses += 1; return }
            misses = 0
            found = true
            index += 1
            if finished { completed = true }
        }
        .onDisappear { player.stop() }
    }
}
