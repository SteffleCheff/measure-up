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

    /// Feeds the samples in 480-frame buffers as fast as a microphone gives them, and collects the events until the model is done.
    /// The model skips looks while it is busy, so sound that came faster than that would skip notes.
    func hear(_ samples: [Float]) async throws -> (events: [NoteRecognizer.Event], start: Date) {
        var heard: [NoteRecognizer.Event] = []
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        var longestDelay: TimeInterval = 0
        let tap = MicrophoneListener.makeTap(format: format, recognizer: try NoteRecognizer()) { events in
            heard += events
            for case .on(_, let time) in events { longestDelay = max(longestDelay, Date.now.timeIntervalSince(time)) }
        }
        // The sound starts when the first buffer goes in, which can be a moment after the loop starts.
        var start = Date.distantPast
        let clock = ContinuousClock()
        let started = clock.now
        for offset in stride(from: 0, to: samples.count, by: 480) {
            try await clock.sleep(until: started + .seconds(Double(offset) / sampleRate))
            let chunk = samples[offset..<min(offset + 480, samples.count)]
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk.count)))
            buffer.frameLength = AVAudioFrameCount(chunk.count)
            for (index, sample) in chunk.enumerated() { buffer.floatChannelData![0][index] = sample }
            let hostTime = mach_absolute_time()
            if offset == 0 { start = MIDIManager.date(of: hostTime) }
            tap(buffer, AVAudioTime(hostTime: hostTime))
        }
        var lastCount = -1
        while heard.count != lastCount {
            lastCount = heard.count
            try await Task.sleep(for: .seconds(1))
        }
        print("Longest time from a key going down to the app hearing it: \(Int(longestDelay * 1000)) ms")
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
