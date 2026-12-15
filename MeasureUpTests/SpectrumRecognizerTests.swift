import AVFAudio
import Foundation
import Testing
@testable import MeasureUp

/// Piano-like notes struck together at `sampleRate`: a quick attack, a decay, eight overtones a little above whole
/// multiples like a stiff string's, and a little room noise.
private func sound(_ notes: [Int], seconds: Double, sampleRate: Double = 48_000) -> [Float] {
    (0..<Int(seconds * sampleRate)).map { index in
        let time = Double(index) / sampleRate
        let envelope = min(time / 0.005, 1) * exp(-time * 2)
        let tone = notes.reduce(0.0) { sum, midi in
            sum + (1...8).reduce(0.0) { sum, partial in
                let frequency = Note.frequency(midi) * Double(partial) * (1 + 0.0004 * Double(partial * partial)).squareRoot()
                return sum + 0.15 * envelope * exp(-time * Double(partial)) * sin(2 * Double.pi * frequency * time) / Double(partial)
            }
        }
        return Float(tone) + Float.random(in: -0.002...0.002)
    }
}

struct PitchTests {
    /// The window right after the attack, where the tap first hears the note.
    func window(_ notes: [Int], sampleRate: Double) -> [Float] {
        Array(sound(notes, seconds: 0.2, sampleRate: sampleRate).dropFirst(Int(0.02 * sampleRate)).prefix(Pitch.windowSize))
    }

    @Test(arguments: [36, 48, 60, 64, 69, 72, 84, 96])
    func hearsOneNote(note: Int) {
        for sampleRate in [48_000.0, 44_100] {
            #expect(Set(Pitch(sampleRate: sampleRate).notes(in: window([note], sampleRate: sampleRate)).keys) == [note], "\(sampleRate)")
        }
    }

    @Test(arguments: [[60, 64, 67], [48, 60, 64, 67], [43, 59, 62, 67], [57, 60, 64]])
    func hearsAChord(notes: [Int]) {
        #expect(Set(Pitch(sampleRate: 48_000).notes(in: window(notes, sampleRate: 48_000)).keys) == Set(notes))
    }

    @Test func noiseHasNoNotes() {
        let noise = (0..<Pitch.windowSize).map { _ in Float.random(in: -0.3...0.3) }
        #expect(Pitch(sampleRate: 48_000).notes(in: noise).isEmpty)
    }
}

struct NoteTrackerTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func aStruckNoteCountsOnceThreeWindowsHearIt() {
        var tracker = NoteTracker()
        #expect(tracker.update(notes: [60: 1], level: 0.1, at: start).isEmpty)
        #expect(tracker.update(notes: [60: 1], level: 0.1, at: start + 0.02).isEmpty)
        #expect(tracker.update(notes: [60: 1], level: 0.1, at: start + 0.04) == [.on(60, at: start)])
        #expect(tracker.current == [60])
    }

    @Test func aChordCountsAllItsNotes() {
        var tracker = NoteTracker()
        let chord: [Int: Float] = [60: 1, 64: 0.8, 67: 0.6]
        _ = tracker.update(notes: chord, level: 0.1, at: start)
        _ = tracker.update(notes: chord, level: 0.1, at: start + 0.02)
        #expect(tracker.update(notes: chord, level: 0.1, at: start + 0.04) == [.on(60, at: start), .on(64, at: start), .on(67, at: start)])
    }

    @Test func aGlitchOfOneWindowDoesNotCount() {
        var tracker = NoteTracker()
        _ = tracker.update(notes: [61: 1], level: 0.1, at: start)
        #expect(tracker.update(notes: [:], level: 0.1, at: start + 0.02).isEmpty)
        #expect(tracker.update(notes: [:], level: 0.1, at: start + 0.04).isEmpty)
        #expect(tracker.current.isEmpty)
    }

    @Test func aHeldNoteEndsOnceTwoWindowsMissIt() {
        var tracker = NoteTracker()
        for step in 0..<3 { _ = tracker.update(notes: [60: 1], level: 0.1, at: start + Double(step) * 0.02) }
        #expect(tracker.update(notes: [:], level: 0.1, at: start + 0.06).isEmpty)
        #expect(tracker.update(notes: [:], level: 0.1, at: start + 0.08) == [.off(60)])
    }

    @Test func silenceEndsEveryNote() {
        var tracker = NoteTracker()
        for step in 0..<3 { _ = tracker.update(notes: [60: 1, 64: 1], level: 0.1, at: start + Double(step) * 0.02) }
        #expect(tracker.update(notes: [:], level: 0.001, at: start + 0.06) == [.off(60), .off(64)])
        #expect(tracker.current.isEmpty)
    }

    @Test func theSameKeyStruckAgainCountsAgain() {
        var tracker = NoteTracker()
        for step in 0..<3 { _ = tracker.update(notes: [60: 1], level: 0.1, at: start + Double(step) * 0.02) }
        _ = tracker.update(notes: [60: 0.3], level: 0.05, at: start + 0.3)
        _ = tracker.update(notes: [60: 1], level: 0.1, at: start + 0.5)
        _ = tracker.update(notes: [60: 1], level: 0.1, at: start + 0.52)
        #expect(tracker.update(notes: [60: 1], level: 0.1, at: start + 0.54) == [.off(60), .on(60, at: start + 0.5)])
    }
}

@MainActor
struct SpectrumTapTests {
    let sampleRate = 48_000.0

    /// Feeds the samples in 4800-frame buffers like iOS delivers, and collects the events until the tap is done.
    func hear(_ samples: [Float]) async throws -> (events: [NoteRecognizer.Event], start: Date) {
        var heard: [NoteRecognizer.Event] = []
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let tap = MicrophoneListener.makeSpectrumTap(sampleRate: sampleRate) { heard += $0 }
        let start = MIDIManager.date(of: mach_absolute_time())
        for offset in stride(from: 0, to: samples.count, by: 4800) {
            let chunk = samples[offset..<min(offset + 4800, samples.count)]
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk.count)))
            buffer.frameLength = AVAudioFrameCount(chunk.count)
            for (index, sample) in chunk.enumerated() { buffer.floatChannelData![0][index] = sample }
            // Only the first buffer's time counts; later ones follow it sample by sample.
            tap(buffer, AVAudioTime(hostTime: mach_absolute_time()))
        }
        var lastCount = -1
        while heard.count != lastCount {
            lastCount = heard.count
            try await Task.sleep(for: .milliseconds(500))
        }
        return (heard, start)
    }

    func notesOn(_ events: [NoteRecognizer.Event]) -> [Int] {
        events.compactMap { if case .on(let note, _) = $0 { note } else { nil } }
    }

    /// E4, a short rest, E4 again, then G4 right after it.
    @Test func hearsTheNotesOfAPlayedPassage() async throws {
        let samples = sound([64], seconds: 0.4) + sound([], seconds: 0.15) + sound([64], seconds: 0.4)
            + sound([67], seconds: 0.4) + sound([], seconds: 0.5)
        let heard = try await hear(samples).events
        #expect(notesOn(heard) == [64, 64, 67], "\(heard)")
        #expect(heard.last == .off(67))
    }

    /// A C major chord with a bass C, both hands together, then a G major chord.
    @Test func hearsChords() async throws {
        let samples = sound([], seconds: 0.2) + sound([48, 60, 64, 67], seconds: 0.8) + sound([43, 59, 62, 67], seconds: 0.8)
            + sound([], seconds: 0.5)
        let (heard, start) = try await hear(samples)
        let onsets = heard.compactMap { if case .on(let note, let at) = $0 { (note, at.timeIntervalSince(start)) } else { nil } }
        #expect(Set(onsets.filter { $0.1 < 0.6 }.map(\.0)) == [48, 60, 64, 67], "\(onsets)")
        #expect(Set(onsets.filter { $0.1 >= 0.6 }.map(\.0)) == [43, 59, 62, 67], "\(onsets)")
        #expect(onsets.allSatisfy { abs($0.1 - ($0.1 < 0.6 ? 0.2 : 1.0)) < 0.06 }, "\(onsets)")
    }
}
