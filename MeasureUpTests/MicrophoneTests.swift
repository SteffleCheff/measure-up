import AVFAudio
import Foundation
import Testing
@testable import MeasureUp

@MainActor
struct MicrophoneTapTests {
    let sampleRate = 48_000.0

    /// Piano-like notes struck together: a quick attack, a decay, eight overtones a little above whole multiples like a
    /// stiff string's, and a little room noise.
    func sound(_ notes: [Int], seconds: Double) -> [Float] {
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

    /// Feeds the samples in 4800-frame buffers like a tap delivers, all at once, and collects the events once the model is done.
    /// The stream catches up on sound that comes faster than the model looks, so no time needs to pass.
    func hear(_ samples: [Float], expecting expected: Set<Int> = []) async throws -> (events: [NoteRecognizer.Event], start: Date) {
        var heard: [NoteRecognizer.Event] = []
        let stream = ListeningStream(sampleRate: sampleRate, recognizer: try NoteRecognizer()) { heard += $0 }
        stream.expect(expected)
        let hostTime = mach_absolute_time()
        let start = MIDIManager.date(of: hostTime)
        for offset in stride(from: 0, to: samples.count, by: 4800) {
            stream.receive(Array(samples[offset..<min(offset + 4800, samples.count)]), hostTime: hostTime)
        }
        await withCheckedContinuation { continuation in stream.whenIdle { continuation.resume() } }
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
        #expect(notesOn(heard) == [64, 64, 67])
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

    /// A chord whose E4 is played much softer than the rest: without a song it goes unheard, with one it counts.
    @Test func hearsASoftNoteTheSongExpects() async throws {
        let chord = sound([48, 60, 67], seconds: 1.2), soft = sound([64], seconds: 1.2).map { $0 * 0.1 }
        let samples = sound([], seconds: 0.3) + zip(chord, soft).map(+) + sound([], seconds: 0.3)
        let without = notesOn(try await hear(samples).events), with = notesOn(try await hear(samples, expecting: [48, 60, 64, 67]).events)
        #expect(without.sorted() == [48, 60, 67])
        #expect(with.sorted() == [48, 60, 64, 67])
    }

    /// The learner leaves the E4 out: expecting it must not make it up.
    @Test func doesNotHearAnExpectedNoteThatWasNotPlayed() async throws {
        let samples = sound([], seconds: 0.3) + sound([48, 60, 67], seconds: 1.2) + sound([], seconds: 0.3)
        #expect(notesOn(try await hear(samples, expecting: [48, 60, 64, 67]).events).sorted() == [48, 60, 67])
    }

    /// With and without a song. The noise is new in every run, so listen a few times.
    @Test(arguments: [[], [48, 60, 64, 67]] as [Set<Int>], 1...5)
    func hearsNothingInAQuietRoom(expected: Set<Int>, run: Int) async throws {
        let events = try await hear(sound([], seconds: 4), expecting: expected).events
        #expect(events.isEmpty, "\(events)")
    }
}

struct ResamplerTests {
    /// Small buffers, like the microphone gives, come out as one sound of the right length: no samples added or lost.
    @Test(arguments: [480, 512, 1024, 4800])
    func keepsTheLengthOfTheSound(bufferSize: Int) {
        let resampler = Resampler(from: 48_000)
        let second = (0..<48_000).map { Float(sin(2 * Double.pi * 440 * Double($0) / 48_000)) }
        var output: [Float] = []
        for offset in stride(from: 0, to: second.count, by: bufferSize) {
            output += resampler.convert(Array(second[offset..<min(offset + bufferSize, second.count)]))
        }
        #expect(abs(output.count - 22_050) < 64, "\(output.count)")
    }
}
