import SwiftUI

/// `.onChange(of: input.lastNoteOn)` only sees the last of several note-ons that arrive in one turn of the main queue
/// (a chord over Bluetooth MIDI). This walks the log of note-ons instead, so none is lost.
private struct OnNoteOn: ViewModifier {
    let firstID: Int?
    let action: (NoteInput.NoteOn) -> Void
    @Environment(NoteInput.self) private var input
    @State private var lastSeenID = 0

    func body(content: Content) -> some View {
        content
            .onAppear {
                if let firstID, lastSeenID == 0 {
                    // Carry the opening note and any chord tones played during the cover animation.
                    for note in input.noteOns(after: firstID - 1) {
                        lastSeenID = note.id
                        action(note)
                    }
                } else {
                    lastSeenID = input.lastNoteOn?.id ?? 0
                }
            }
            .onChange(of: input.lastNoteOn?.id) {
                for noteOn in input.noteOns(after: lastSeenID) {
                    lastSeenID = noteOn.id
                    action(noteOn)
                }
            }
    }
}

extension View {
    /// Calls `action` once for every note-on, in order, also when several arrive at once.
    /// An explicit starting event lets practice include the note that opened it.
    func onNoteOn(startingAt firstID: Int? = nil, perform action: @escaping (NoteInput.NoteOn) -> Void) -> some View {
        modifier(OnNoteOn(firstID: firstID, action: action))
    }
}

/// Like `OnNoteOn`, for note-offs and pedal changes.
private struct OnRelease: ViewModifier {
    let action: (NoteInput.Release) -> Void
    @Environment(NoteInput.self) private var input
    @State private var lastSeenID = 0

    func body(content: Content) -> some View {
        content
            .onAppear { lastSeenID = input.lastRelease?.id ?? 0 }
            .onChange(of: input.lastRelease?.id) {
                for release in input.releases(after: lastSeenID) {
                    lastSeenID = release.id
                    action(release)
                }
            }
    }
}

extension View {
    /// Calls `action` once for every note-off and pedal change, in order.
    func onRelease(perform action: @escaping (NoteInput.Release) -> Void) -> some View {
        modifier(OnRelease(action: action))
    }
}
