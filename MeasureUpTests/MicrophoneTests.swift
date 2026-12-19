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

    /// Feeds the samples in 4800-frame buffers like iOS delivers, and collects the events once the model is done.
    func hear(_ samples: [Float]) async throws -> (events: [NoteRecognizer.Event], start: Date) {
        var heard: [NoteRecognizer.Event] = []
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let queue = DispatchQueue(label: "NoteRecognizerTests")
        let tap = MicrophoneListener.makeTap(format: format, recognizer: try NoteRecognizer(), queue: queue) { heard += $0 }
        let start = MIDIManager.date(of: mach_absolute_time())
        for offset in stride(from: 0, to: samples.count, by: 4800) {
            let chunk = samples[offset..<min(offset + 4800, samples.count)]
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk.count)))
            buffer.frameLength = AVAudioFrameCount(chunk.count)
            for (index, sample) in chunk.enumerated() { buffer.floatChannelData![0][index] = sample }
            tap(buffer, AVAudioTime(hostTime: mach_absolute_time()))
        }
        // The queue is serial: once it reaches this block, the model has looked at every window, and each window's events
        // are already on the main queue ahead of the resume.
        await withCheckedContinuation { continuation in
            queue.async { DispatchQueue.main.async { continuation.resume() } }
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
        #expect(Set(onsets.filter { $0.1 >= 0.6 }.map(\.0)) == [43, 59, 62, 67])
        #expect(onsets.allSatisfy { abs($0.1 - ($0.1 < 0.6 ? 0.2 : 1.0)) < 0.06 })
    }
}
