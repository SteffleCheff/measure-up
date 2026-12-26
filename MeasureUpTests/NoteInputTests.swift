import SwiftUI
import Testing
@testable import MeasureUp

// The tests wait for the view to report, not for a time; a view that never reports fails here instead of hanging the run.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct NoteInputTests {
    /// A chord over Bluetooth MIDI arrives as several note-ons in one turn of the main queue.
    @Test func viewHearsEveryNoteOfAChordThatArrivesAtOnce() async throws {
        let input = NoteInput()
        let heard = Heard()
        let window = try show(Probe(heard: heard).environment(input))
        await heard.until { heard.hasAppeared }

        for note in [48, 60, 64, 67] { input.noteOn(note, source: .midi) }
        await heard.until { heard.notes.count >= 4 }
        #expect(heard.notes == [48, 60, 64, 67])

        input.noteOn(72, source: .midi)
        await heard.until { heard.notes.count >= 5 }
        #expect(heard.notes == [48, 60, 64, 67, 72])
        window.isHidden = true
    }

    @Test func noteOffsAndPedalChangesAreLoggedWithTheirTime() {
        let input = NoteInput()
        let start = Date(timeIntervalSince1970: 1_000)
        input.noteOn(60, source: .midi, at: start)
        input.pedal(down: true, at: start)
        input.pedal(down: true, at: start.addingTimeInterval(0.1))
        input.noteOff(60, source: .midi, at: start.addingTimeInterval(0.4))
        input.pedal(down: false, at: start.addingTimeInterval(0.5))
        #expect(input.releases(after: 0).map(\.kind) == [.pedal(down: true), .noteOff(60), .pedal(down: false)], "a pedal that stays down logs once")
        #expect(input.releases(after: 1).first?.time == start.addingTimeInterval(0.4))
        #expect(!input.isPedalDown)
    }

    @Test func everyNoteOnOfABatchCarriesTheKeysDownAtItsMoment() async throws {
        let input = NoteInput()
        let heard = Heard()
        let window = try show(Probe(heard: heard).environment(input))
        await heard.until { heard.hasAppeared }

        for note in [48, 60, 64] { input.noteOn(note, source: .midi) }
        await heard.until { heard.helds.count >= 3 }
        #expect(heard.helds == [[48], [48, 60], [48, 60, 64]])

        input.noteOff(60, source: .midi)
        input.noteOn(67, source: .midi)
        await heard.until { heard.helds.count >= 4 }
        #expect(heard.helds.last == [48, 64, 67])
        window.isHidden = true
    }

    @Test func notesPlayedBeforeTheViewAppearedAreNotDelivered() async throws {
        let input = NoteInput()
        input.noteOn(60, source: .midi)
        input.noteOn(64, source: .midi)
        let heard = Heard()
        let window = try show(Probe(heard: heard).environment(input))
        await heard.until { heard.hasAppeared }
        #expect(heard.notes.isEmpty)

        // Notes are delivered in order, so 60 and 64 would come before 67 if they were delivered at all.
        input.noteOn(67, source: .midi)
        await heard.until { !heard.notes.isEmpty }
        #expect(heard.notes == [67])
        window.isHidden = true
    }

    @Test func theOpeningGestureCountsOnceIncludingNotesDuringPresentation() async throws {
        let input = NoteInput()
        let heard = Heard()
        input.noteOn(36, source: .midi)
        input.noteOff(36, source: .midi)
        input.noteOn(60, source: .midi)
        let first = try #require(input.lastNoteOn?.id)
        input.noteOn(64, source: .midi)
        let window = try show(Probe(heard: heard, firstID: first).environment(input))
        await heard.until { heard.hasAppeared }
        input.noteOn(67, source: .midi)
        await heard.until { heard.notes.contains(67) }
        #expect(heard.notes == [60, 64, 67])
        window.isHidden = true
    }

    @Test func noteOnsAfterAnIdKeepOnlyTheLast64InOrder() {
        let input = NoteInput()
        for note in 1...100 { input.noteOn(note, source: .midi) }
        #expect(input.lastNoteOn?.id == 100)
        #expect(input.noteOns(after: 0).map(\.id) == Array(37...100))
        #expect(input.noteOns(after: 0).map(\.note) == Array(37...100))
        #expect(input.noteOns(after: 98).map(\.note) == [99, 100])
        #expect(input.noteOns(after: 100).isEmpty)
    }

    @Test func noteOnKeepsTheTimeTheKeyWentDown() {
        let input = NoteInput()
        let played = Date(timeIntervalSince1970: 1_000)
        input.noteOn(60, source: .midi, at: played)
        #expect(input.lastNoteOn?.time == played)
    }

    /// The MIDI time stamp is host time; the note gets the moment it was played, not the moment the app saw it.
    @Test func midiTimeStampBecomesTheDateItWasPlayed() {
        let now = Date(timeIntervalSince1970: 1_000)
        let hostNow = mach_absolute_time()
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let quarterSecond = UInt64(250_000_000 * Double(timebase.denom) / Double(timebase.numer))
        let played = MIDIManager.date(of: hostNow - quarterSecond, now: now, hostNow: hostNow)
        #expect(abs(played.timeIntervalSince(now) + 0.25) < 0.001)
        #expect(MIDIManager.date(of: 0, now: now, hostNow: hostNow) == now, "0 means now")
        #expect(MIDIManager.date(of: hostNow + quarterSecond, now: now, hostNow: hostNow) == now)
    }

    private func show(_ view: some View) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        return window
    }
}

/// What the probe view reported, and a way to wait for it instead of guessing how long SwiftUI takes.
@MainActor
private final class Heard {
    private(set) var notes: [Int] = []
    private(set) var helds: [Set<Int>] = []
    private(set) var hasAppeared = false
    private var waiting: [(isReady: () -> Bool, resume: CheckedContinuation<Void, Never>)] = []

    func record(_ noteOn: NoteInput.NoteOn) {
        notes.append(noteOn.note)
        helds.append(noteOn.held)
        wakeReady()
    }

    func appeared() {
        hasAppeared = true
        wakeReady()
    }

    /// Returns once `isReady` is true, checked each time the view reports something.
    func until(_ isReady: @escaping () -> Bool) async {
        guard !isReady() else { return }
        await withCheckedContinuation { waiting.append((isReady, $0)) }
    }

    private func wakeReady() {
        let ready = waiting.filter { $0.isReady() }
        waiting.removeAll { $0.isReady() }
        ready.forEach { $0.resume.resume() }
    }
}

private struct Probe: View {
    let heard: Heard
    var firstID: Int? = nil
    @Environment(NoteInput.self) private var input

    var body: some View {
        Color.clear
            .onNoteOn(startingAt: firstID) { heard.record($0) }
            // On the next turn of the main queue, so every onAppear of this view, also the one of onNoteOn, has run.
            .onAppear { Task { heard.appeared() } }
    }
}
