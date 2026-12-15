import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct TouchTests {
    static let start = Date(timeIntervalSince1970: 1_000)
    static func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    /// C D E F G, a note every half second, each held `held` seconds.
    static func fiveNotes(held: Double, velocities: [Int] = [70, 70, 70, 70, 70]) -> [Touch.Played] {
        zip([60, 62, 64, 65, 67], velocities).enumerated().map { index, note in
            Touch.Played(note: note.0, velocity: note.1, on: at(Double(index) * 0.5), off: at(Double(index) * 0.5 + held))
        }
    }

    @Test func softAndLoudAgainstTheUsualTouch() {
        #expect(Touch.median([60, 80, 70, 64]) == 67)
        #expect(Touch.isDynamic(90, loud: true, median: 70))
        #expect(!Touch.isDynamic(75, loud: true, median: 70), "a little louder is not forte")
        #expect(Touch.isDynamic(50, loud: false, median: 70))
        #expect(!Touch.isDynamic(90, loud: false, median: 70))
    }

    @Test func legatoJoinsAndStaccatoLetsGo() {
        #expect(Touch.isLegato(Self.fiveNotes(held: 0.6)))
        #expect(!Touch.isLegato(Self.fiveNotes(held: 0.4)), "a gap before the next note")
        #expect(!Touch.isLegato(Self.fiveNotes(held: 1.0)), "keys held too long blur")
        #expect(Touch.isStaccato(Self.fiveNotes(held: 0.15)))
        #expect(!Touch.isStaccato(Self.fiveNotes(held: 0.4)))
    }

    @Test func crescendoNeedsEachNoteLouder() {
        #expect(Touch.isCrescendo(Self.fiveNotes(held: 0.4, velocities: [40, 50, 60, 70, 80])))
        #expect(!Touch.isCrescendo(Self.fiveNotes(held: 0.4, velocities: [40, 50, 50, 70, 80])))
    }

    @Test func pedalChangesAfterTheNewChord() {
        let chord = Self.at(2)
        #expect(Touch.isPedalChange(after: chord, pedal: [(true, Self.at(0)), (false, Self.at(2.1)), (true, Self.at(2.3))]))
        #expect(!Touch.isPedalChange(after: chord, pedal: [(true, Self.at(0)), (false, Self.at(1.9)), (true, Self.at(2.3))]),
                "lifted before the chord blurs nothing but leaves a gap")
        #expect(!Touch.isPedalChange(after: chord, pedal: [(false, Self.at(2.1)), (true, Self.at(3.5))]), "too late")
    }

    @Test func theMelodyIsLouderThanTheChord() {
        #expect(Touch.isBalanced(melody: 90, accompaniment: [60, 70]))
        #expect(!Touch.isBalanced(melody: 70, accompaniment: [60, 70]))
        #expect(!Touch.isBalanced(melody: 90, accompaniment: []))
    }

    /// Calibration first, then soft or loud against the median of those notes.
    @Test func aRoundOfSoftAndLoud() throws {
        let session = GameSession(game: .touch, level: 0)
        session.start()
        defer { session.stop() }
        #expect(session.question == .touch(Touch.calibration))
        for _ in 0..<PathTuning.touchCalibrationNotes { session.noteOn(60, velocity: 70, source: .midi, pressed: [60]) }
        guard case .touch(let touch) = session.question else { Issue.record("no question"); return }
        #expect(touch != Touch.calibration)
        session.noteOn(60, velocity: touch.isLoud ? 100 : 40, source: .midi, pressed: [60])
        #expect(session.score.correct == 1)
    }

    @Test func aStaccatoOrLegatoQuestionIsJudgedWhenTheLastKeyIsLetGo() {
        let session = GameSession(game: .touch, level: 1)
        session.start()
        defer { session.stop() }
        guard case .touch(let touch) = session.question else { Issue.record("no question"); return }
        for note in Self.fiveNotes(held: touch.isLegato ? 0.6 : 0.15) {
            session.noteOn(note.note, velocity: note.velocity, source: .midi, pressed: [note.note], at: note.on)
        }
        #expect(session.feedback == nil)
        for note in Self.fiveNotes(held: touch.isLegato ? 0.6 : 0.15) { session.release(.noteOff(note.note), at: note.off!) }
        #expect(session.score.correct == 1)
    }

    @Test func aWrongNoteStartsTheFiveNotesAgain() {
        let session = GameSession(game: .touch, level: 2)
        session.start()
        defer { session.stop() }
        session.noteOn(60, source: .midi, pressed: [60])
        session.noteOn(64, source: .midi, pressed: [64])
        #expect(session.feedback == .wrong)
        for (index, note) in [60, 62, 64, 65, 67].enumerated() { session.noteOn(note, velocity: 40 + index * 10, source: .midi, pressed: [note]) }
        #expect(session.feedback == .correct(points: 0), "right on the retry")
    }

    @Test func aPedalChangeAfterTheSecondChord() {
        let session = GameSession(game: .touch, level: 3)
        session.start()
        defer { session.stop() }
        guard case .touch(let touch) = session.question else { Issue.record("no question"); return }
        session.release(.pedal(down: true), at: Self.at(0))
        for (index, chord) in touch.chords.enumerated() {
            let notes = Set(chord.midiNotes)
            for note in chord.midiNotes { session.noteOn(note, source: .midi, pressed: notes, at: Self.at(Double(index))) }
        }
        session.release(.pedal(down: false), at: Self.at(1.1))
        session.release(.pedal(down: true), at: Self.at(1.3))
        #expect(session.score.correct == 1)
    }
}
