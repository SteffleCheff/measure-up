import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct PianoShortcutsTests {
    private let input = NoteInput()
    private let defaults = UserDefaults(suiteName: "PianoShortcutsTests.\(UUID().uuidString)")!
    private let score = Score(id: "song", title: "Song", composer: "", arranger: nil, source: "", key: "C",
                              timeSignature: [4, 4], tempo: 100, events: [
                                  ScoreEvent(start: 0, beats: 1, midi: [48], hand: .left, finger: nil),
                                  ScoreEvent(start: 1, beats: 1, midi: [60, 72], hand: .right, finger: nil)
                              ])

    private func configured() -> PianoShortcuts {
        defaults.set(true, forKey: PianoShortcuts.enabledKey)
        defaults.set(21, forKey: PianoShortcuts.Command.listen.key)
        defaults.set(108, forKey: PianoShortcuts.Command.retry.key)
        return PianoShortcuts(defaults: defaults)
    }

    private func press(_ note: Int, source: NoteInput.Source = .midi, at time: Date = .now) -> NoteInput.NoteOn {
        input.noteOn(note, source: source, at: time)
        return input.lastNoteOn!
    }

    @Test func optInAndOnlyAtAPause() {
        let shortcuts = configured()
        defaults.removeObject(forKey: PianoShortcuts.enabledKey)
        #expect(shortcuts.command(for: press(21), score: score, isPaused: true) == nil)
        input.releaseAll()
        shortcuts.reset()
        defaults.set(true, forKey: PianoShortcuts.enabledKey)
        #expect(shortcuts.command(for: press(21), score: score, isPaused: false) == nil)
        #expect(shortcuts.command(for: press(21), score: score, isPaused: true) == nil)
        input.releaseAll()
        shortcuts.release(input.lastRelease!)
        #expect(shortcuts.command(for: press(21), score: score, isPaused: true) == .listen)
        #expect(shortcuts.command(for: press(21), score: score, isPaused: true) == nil)
    }

    @Test func onlyASingleMIDIKeyCanTrigger() {
        let shortcuts = configured()
        for source in [NoteInput.Source.screen, .microphone] {
            #expect(shortcuts.command(for: press(108, source: source), score: score, isPaused: true) == nil)
            input.releaseAll()
        }
        input.noteOn(60, source: .midi)
        #expect(shortcuts.command(for: press(108), score: score, isPaused: true) == nil)
        input.releaseAll()
        shortcuts.reset()
        #expect(shortcuts.command(for: press(108), score: score, isPaused: true) == .retry)
    }

    @Test func theWholeScoreRangeAndDuplicateAssignmentsAreReserved() {
        let shortcuts = configured()
        for note in [48, 55, 72, 108] {
            defaults.set(note, forKey: PianoShortcuts.Command.listen.key)
            #expect(shortcuts.command(for: press(note), score: score, isPaused: true) == nil)
            input.releaseAll()
        }
    }

    @Test func nextRequiresItsOwnAssignmentAndKeepsExistingShortcuts() {
        let shortcuts = configured()
        #expect(shortcuts.command(for: press(24), score: score, isPaused: true) == nil)
        input.releaseAll()
        shortcuts.release(input.lastRelease!)
        defaults.set(24, forKey: PianoShortcuts.Command.next.key)
        #expect(shortcuts.command(for: press(24), score: score, isPaused: true) == .next)
        input.releaseAll()
        #expect(shortcuts.command(for: press(21), score: score, isPaused: true) == .listen)
        input.releaseAll()
        #expect(shortcuts.command(for: press(108), score: score, isPaused: true) == .retry)
    }

    @Test func nextCannotShareEitherExistingKeyOrUseTheScoreRange() {
        let shortcuts = configured()
        for note in [21, 108, 55] {
            defaults.set(note, forKey: PianoShortcuts.Command.next.key)
            #expect(shortcuts.command(for: press(note), score: score, isPaused: true) == nil)
            input.releaseAll()
        }
    }

    @Test func aReleaseBetweenTwoPressesInOneBatchRearmsTheKey() {
        let shortcuts = configured()
        let start = Date(timeIntervalSince1970: 100)
        let first = press(21, at: start)
        input.noteOff(21, source: .midi, at: start.addingTimeInterval(0.1))
        let second = press(21, at: start.addingTimeInterval(0.2))
        #expect(shortcuts.command(for: first, score: score, isPaused: true, input: input) == .listen)
        #expect(shortcuts.command(for: second, score: score, isPaused: true, input: input) == .listen)
        shortcuts.release(input.lastRelease!)
        #expect(shortcuts.command(for: press(21), score: score, isPaused: true, input: input) == nil)
    }
}
