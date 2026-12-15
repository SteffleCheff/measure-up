import SwiftUI
import Testing
@testable import MeasureUp

@MainActor
struct NoteInputTests {
    /// A chord over Bluetooth MIDI arrives as several note-ons in one turn of the main queue.
    @Test func viewHearsEveryNoteOfAChordThatArrivesAtOnce() async throws {
        let input = NoteInput()
        let heard = Heard()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Probe(heard: heard).environment(input))
        window.isHidden = false
        try await Task.sleep(for: .milliseconds(300))

        for note in [48, 60, 64, 67] { input.noteOn(note, source: .midi) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(heard.notes == [48, 60, 64, 67])

        input.noteOn(72, source: .midi)
        try await Task.sleep(for: .milliseconds(300))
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
        try await Task.sleep(for: .milliseconds(300))

        for note in [48, 60, 64] { input.noteOn(note, source: .midi) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(heard.helds == [[48], [48, 60], [48, 60, 64]])

        input.noteOff(60, source: .midi)
        input.noteOn(67, source: .midi)
        try await Task.sleep(for: .milliseconds(300))
        #expect(heard.helds.last == [48, 64, 67])
        window.isHidden = true
    }

    @Test func notesPlayedBeforeTheViewAppearedAreNotDelivered() async throws {
        let input = NoteInput()
        input.noteOn(60, source: .midi)
        input.noteOn(64, source: .midi)
        let heard = Heard()
        let window = try show(Probe(heard: heard).environment(input))
        try await Task.sleep(for: .milliseconds(300))
        #expect(heard.notes.isEmpty)

        input.noteOn(67, source: .midi)
        try await Task.sleep(for: .milliseconds(300))
        #expect(heard.notes == [67])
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

@MainActor
private final class Heard {
    var notes: [Int] = []
    var helds: [Set<Int>] = []
}

private struct Probe: View {
    let heard: Heard
    @Environment(NoteInput.self) private var input

    var body: some View {
        Color.clear
            .onNoteOn { heard.notes.append($0.note); heard.helds.append($0.held) }
    }
}
