import SwiftUI

/// Shortcut keys are shared across songs. Check the whole score each time, including the other hand.
final class PianoShortcuts {
    enum Command: String, CaseIterable {
        case listen, retry, next

        var title: String {
            switch self {
            case .listen: "Listen"
            case .retry: "Retry"
            case .next: "Next"
            }
        }
        var key: String { "song.pianoShortcuts.\(rawValue)" }
    }

    static let enabledKey = "song.pianoShortcuts.enabled"
    private let defaults: UserDefaults
    private var held: [Int: Date] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func outsideScore(_ note: Int, in score: Score) -> Bool {
        let notes = score.events.flatMap(\.midi)
        guard let lowest = notes.min(), let highest = notes.max() else { return false }
        return note < lowest || note > highest
    }

    func command(for event: NoteInput.NoteOn, score: Score, isPaused: Bool, input: NoteInput? = nil) -> Command? {
        guard event.source == .midi, event.velocity > 0 else { return nil }
        let note = event.note
        if let pressed = held[note] {
            // Bluetooth can deliver down, up and down before SwiftUI calls either observer.
            guard input?.releases(after: 0).contains(where: {
                $0.kind == .noteOff(note) && $0.time > pressed && $0.time <= event.time
            }) == true else { return nil }
        }
        held[note] = event.time
        guard isPaused, event.held == [note], defaults.bool(forKey: Self.enabledKey) else { return nil }
        let matches = Command.allCases.filter { defaults.object(forKey: $0.key) as? Int == note }
        guard matches.count == 1, Self.outsideScore(note, in: score) else { return nil }
        return matches.first
    }

    func release(_ event: NoteInput.Release) {
        guard case let .noteOff(note) = event.kind, let pressed = held[note], event.time >= pressed else { return }
        held[note] = nil
    }

    func reset() {
        held.removeAll()
    }
}

struct PianoShortcutsView: View {
    private typealias Command = PianoShortcuts.Command
    let score: Score
    @Environment(MIDIManager.self) private var midi
    @AppStorage(PianoShortcuts.enabledKey) private var enabled = false
    @AppStorage(PianoShortcuts.Command.listen.key) private var listen = -1
    @AppStorage(PianoShortcuts.Command.retry.key) private var retry = -1
    @AppStorage(PianoShortcuts.Command.next.key) private var next = -1
    @State private var learning: Command?
    @State private var message: String?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("MIDI shortcuts", isOn: $enabled)
                    .accessibilityIdentifier("piano-shortcuts")
                if enabled {
                    Text("After a run, play one shortcut key on its own. Choose keys outside the song’s range.")
                        .font(.footnote)
                        .foregroundStyle(Color.textSecondary)
                    ForEach(Command.allCases, id: \.self) { action in
                        row(action)
                    }
                    if !midi.isConnected {
                        Text("Connect a MIDI piano to assign keys.")
                            .font(.footnote)
                            .foregroundStyle(Color.textSecondary)
                    } else if let message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
        }
        .onNoteOn { event in
            guard enabled, let learning, event.source == .midi, event.velocity > 0 else { return }
            guard event.held == [event.note] else {
                message = "Release the other keys and try again."
                return
            }
            guard PianoShortcuts.outsideScore(event.note, in: score) else {
                message = "Choose a key below the lowest or above the highest note in this song."
                return
            }
            if let other = Command.allCases.first(where: { $0 != learning && key(for: $0) == event.note }) {
                message = "That key already controls \(other.title). Choose another."
                return
            }
            switch learning {
            case .listen: listen = event.note
            case .retry: retry = event.note
            case .next: next = event.note
            }
            cancel()
        }
        .onChange(of: enabled) { cancel() }
        .onChange(of: midi.sources) { cancel() }
        .onDisappear { cancel() }
    }

    private func key(for action: Command) -> Int {
        switch action {
        case .listen: listen
        case .retry: retry
        case .next: next
        }
    }

    private func row(_ action: Command) -> some View {
        let note = key(for: action)
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(action.title)
                if action == .next {
                    Text("Follow the teacher’s recommendation after a guided run.")
                        .font(.footnote)
                        .foregroundStyle(Color.textSecondary)
                }
                if note >= 0 {
                    Text(PianoShortcuts.outsideScore(note, in: score) ? Note.name(note) : "\(Note.name(note)) is in this song’s range")
                        .font(.footnote)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            Spacer()
            Button(learning == action ? "Cancel" : note < 0 ? "Assign" : "Change") {
                if learning == action {
                    cancel()
                } else {
                    learning = action
                    message = "Play a key for \(action.title)."
                }
            }
            .buttonStyle(.secondary)
            .disabled(!midi.isConnected)
            .accessibilityIdentifier("piano-shortcuts-\(action.rawValue)")
        }
    }

    private func cancel() {
        learning = nil
        message = nil
    }
}
