import Foundation
import Observation

/// The one note stream of the app. MIDI, the microphone and the on-screen keyboard all feed it, so features never care where notes come from.
@Observable
final class NoteInput {
    nonisolated enum Source: String, Sendable, Codable { case midi, microphone, screen }

    struct NoteOn: Equatable, Sendable {
        let id: Int
        let note: Int
        let velocity: Int
        let source: Source
        /// The pressed notes right after this note went down (this note included).
        let held: Set<Int>
        /// When the key went down: the MIDI time stamp, the moment the microphone heard it, or the moment of the tap. Judge timing with this.
        let time: Date
    }

    /// A key let go, or the sustain pedal pressed or lifted. Touch judges how long keys are held and when the pedal changes.
    struct Release: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case noteOff(Int), pedal(down: Bool), pedalPosition(Int) }

        let id: Int
        let kind: Kind
        let time: Date
    }

    private static let keptNoteOns = 64

    private(set) var pressedNotes: Set<Int> = []
    /// Changes on every note-on. To react to every note, also when several arrive at once, use `.onNoteOn`.
    private(set) var lastNoteOn: NoteOn?
    @ObservationIgnored private var recentNoteOns: [NoteOn] = []
    /// Keys pressed where a take of the teacher piece starts from: Home and the result card of the piece.
    @ObservationIgnored private var leadIn: [NoteOn] = []
    private(set) var isPedalDown = false
    /// Changes on every note-off and pedal change. To react to every one, use `.onRelease`.
    private(set) var lastRelease: Release?
    @ObservationIgnored private var recentReleases: [Release] = []

    /// Plays notes from the on-screen keyboard. A real piano makes its own sound.
    var sound: PianoSound?

    func noteOn(_ note: Int, velocity: Int = 90, source: Source = .screen, at time: Date = .now) {
        pressedNotes.insert(note)
        let noteOn = NoteOn(id: (lastNoteOn?.id ?? 0) + 1, note: note, velocity: velocity, source: source, held: pressedNotes,
                            time: time)
        recentNoteOns.append(noteOn)
        if recentNoteOns.count > Self.keptNoteOns { recentNoteOns.removeFirst(recentNoteOns.count - Self.keptNoteOns) }
        lastNoteOn = noteOn
        if source == .screen { sound?.noteOn(note, velocity: velocity) }
    }

    /// Note-ons with an id above `id`, oldest first. Keeps the last 64.
    func noteOns(after id: Int) -> [NoteOn] {
        recentNoteOns.filter { $0.id > id }
    }

    func keepForTake(_ noteOn: NoteOn) {
        leadIn = leadIn.suffix(Self.keptNoteOns - 1) + [noteOn]
    }

    /// The keys kept for a take, which then belong to that take only.
    func takeLeadIn() -> [NoteOn] {
        defer { leadIn = [] }
        return leadIn
    }

    func noteOff(_ note: Int, source: Source = .screen, at time: Date = .now) {
        pressedNotes.remove(note)
        log(.noteOff(note), at: time)
        if source == .screen { sound?.noteOff(note) }
    }

    /// The sustain pedal of a MIDI keyboard.
    func pedal(down: Bool, at time: Date = .now) {
        guard down != isPedalDown else { return }
        isPedalDown = down
        log(.pedal(down: down), at: time)
    }

    /// The sustain pedal from 0 (up) to 127 (down). Many pianos send only these two.
    func pedal(position: Int, at time: Date = .now) {
        pedal(down: position >= 64, at: time)
        log(.pedalPosition(position), at: time)
    }

    /// Note-offs and pedal changes with an id above `id`, oldest first. Keeps the last 64.
    func releases(after id: Int) -> [Release] {
        recentReleases.filter { $0.id > id }
    }

    private func log(_ kind: Release.Kind, at time: Date) {
        let release = Release(id: (lastRelease?.id ?? 0) + 1, kind: kind, time: time)
        recentReleases.append(release)
        if recentReleases.count > Self.keptNoteOns { recentReleases.removeFirst(recentReleases.count - Self.keptNoteOns) }
        lastRelease = release
    }

    func releaseAll() {
        pressedNotes.forEach { noteOff($0) }
    }
}
