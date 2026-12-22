import AVFAudio
import Foundation
import Testing
@testable import MeasureUp

/// Measures how quickly and how well the microphone listening hears real piano recordings, for a few ways of listening.
/// It runs only when there are recordings (m4a) in `build/recordings` of the checkout, which git ignores,
/// and writes `build/recordings/benchmark.txt`.
///
/// The sound goes in as a microphone gives it, in 10 ms buffers, on a clock of its own: a look takes as long as the
/// model really needs, and no other look starts meanwhile. The best the model can hear, the reference, is what it hears
/// with a whole second of sound after each moment.
nonisolated struct ListeningBenchmark {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("build/recordings")
    static var recordings: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "m4a" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    struct Way {
        let name: String
        let lookahead: TimeInterval
        let laterLooks: [TimeInterval]
        let planner: LookPlanner

        init(_ name: String, lookahead: TimeInterval, laterLooks: [TimeInterval] = [0.5], planner: LookPlanner? = nil) {
            self.name = name
            self.lookahead = lookahead
            self.laterLooks = laterLooks
            self.planner = planner ?? LookPlanner(lookahead: lookahead, laterLooks: laterLooks)
        }
    }

    static let ways: [Way] = [
        Way("before: every 50 ms, lookahead 120 ms", lookahead: 0.12, planner: .everyHop),
        Way("planner, lookahead 90 ms", lookahead: 0.09),
        Way("planner, lookahead 60 ms, again at 120 ms", lookahead: 0.06, laterLooks: [0.12, 0.5]),
        Way("planner, lookahead 70 ms, again at 120 ms", lookahead: 0.07, laterLooks: [0.12, 0.5]),
        Way("planner, lookahead 60 ms, again at 100 ms", lookahead: 0.06, laterLooks: [0.1, 0.5]),
        Way("planner, lookahead 50 ms, again at 100 ms", lookahead: 0.05, laterLooks: [0.1, 0.5]),
        Way("planner, lookahead 70 ms, again at 150 ms", lookahead: 0.07, laterLooks: [0.15, 0.5]),
    ]

    struct Onset { let note: Int; let time: Double; let heardAt: Double }
    struct Run { var onsets: [Onset] = []; var looks = 0; var modelSeconds = 0.0 }

    static func samples(of url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: input)
        let format = AVAudioFormat(standardFormatWithSampleRate: NoteRecognizer.sampleRate, channels: 1)!
        let converter = AVAudioConverter(from: file.processingFormat, to: format)!
        converter.downmix = true
        let capacity = AVAudioFrameCount(Double(file.length) * NoteRecognizer.sampleRate / file.processingFormat.sampleRate) + 1024
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)!
        let given = Flag()
        converter.convert(to: output, error: nil) { _, status in
            status.pointee = given.isSet ? .endOfStream : .haveData
            defer { given.isSet = true }
            return given.isSet ? nil : input
        }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    final class Flag: @unchecked Sendable { var isSet = false }

    /// Plays `sound` through a recognizer and planner like `ListeningStream` does, on a clock of its own.
    static func run(_ sound: [Float], lookahead: TimeInterval, laterLooks: [TimeInterval], planner: LookPlanner) throws -> Run {
        let recognizer = try NoteRecognizer(lookahead: lookahead, laterLooks: laterLooks)
        var planner = planner
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let rate = NoteRecognizer.sampleRate
        let padded = sound + [Float](repeating: 0, count: Int(rate * 1.5))
        var run = Run()
        var heard = 0, lookedUntil = 0
        var busyUntil = 0.0
        while heard < padded.count {
            let chunk = Array(padded[heard..<min(heard + Int(rate / 100), padded.count)])
            heard += chunk.count
            planner.add(chunk)
            let now = Double(heard) / rate
            guard now >= busyUntil,
                  planner.shouldLook(heard: heard, lookedUntil: lookedUntil, isSounding: recognizer.isSounding) else { continue }
            let end = min(heard, lookedUntil + ListeningStream.longestStep)
            lookedUntil = end
            let from = end - NoteRecognizer.windowLength
            let window = [Float](repeating: 0, count: max(0, -from)) + padded[max(0, from)..<end]
            let clock = Date()
            let strikes = planner.recentStrikes?.map { start.addingTimeInterval(Double($0) / rate) }
            let events = try autoreleasepool {
                try recognizer.events(in: window, endingAt: start.addingTimeInterval(Double(end) / rate), strikes: strikes)
            }
            let took = Date().timeIntervalSince(clock)
            run.looks += 1
            run.modelSeconds += took
            busyUntil = now + took
            for case .on(let note, let at) in events {
                run.onsets.append(Onset(note: note, time: at.timeIntervalSince(start), heardAt: now + took))
            }
        }
        return run
    }

    /// The value `fraction` of the way up, in whole milliseconds, or "-" when there are none.
    static func milliseconds(_ values: [Double], _ fraction: Double) -> String {
        guard !values.isEmpty else { return "-" }
        let sorted = values.sorted()
        return "\(Int(sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * fraction + 0.5))] * 1000))"
    }

    @Test(.enabled(if: !recordings.isEmpty, "needs recordings in build/recordings"))
    func compareWaysOfListening() throws {
        let rate = NoteRecognizer.sampleRate
        var inputs = try Self.recordings.map { ($0.lastPathComponent, try Self.samples(of: $0)) }
        // Ten seconds of a quiet room, to see what listening costs while nobody plays.
        inputs.append(("quiet room (10 s)", (0..<Int(10 * rate)).map { _ in Float.random(in: -0.001...0.001) }))
        var report = "Listening benchmark, \(Date())\n"
        var totals: [String: (heard: Int, matched: Int, reference: Int, latencies: [Double], late: Int, looks: Int, model: Double, seconds: Double)] = [:]
        for (name, sound) in inputs {
            let seconds = Double(sound.count) / rate
            let reference = try Self.run(sound, lookahead: 1.0, laterLooks: [], planner: .everyHop).onsets
            report += "\n=== \(name), \(String(format: "%.1f", seconds)) s, reference \(reference.count) notes\n"
            for way in Self.ways {
                let run = try Self.run(sound, lookahead: way.lookahead, laterLooks: way.laterLooks, planner: way.planner)
                var unmatched = reference
                var latencies: [Double] = []
                for onset in run.onsets {
                    if let index = unmatched.firstIndex(where: { $0.note == onset.note && abs($0.time - onset.time) < 0.07 }) {
                        unmatched.remove(at: index)
                        latencies.append(onset.heardAt - onset.time)
                    }
                }
                let matched = latencies.count
                let late = latencies.filter { $0 > 0.3 }.count
                report += "-- \(way.name): \(run.onsets.count) notes, \(matched) of the reference's \(reference.count)"
                    + ", latency median \(Self.milliseconds(latencies, 0.5)) ms, 90% \(Self.milliseconds(latencies, 0.9)) ms"
                    + ", \(late) late (>300 ms), \(run.looks) looks, model \(String(format: "%.1f", run.modelSeconds / seconds * 100))% of the time\n"
                var total = totals[way.name] ?? (0, 0, 0, [], 0, 0, 0, 0)
                total.heard += run.onsets.count; total.matched += matched; total.reference += reference.count
                total.latencies += latencies; total.late += late; total.looks += run.looks; total.model += run.modelSeconds; total.seconds += seconds
                totals[way.name] = total
            }
        }
        report += "\n=== All recordings and the quiet room\n"
        for way in Self.ways {
            guard let total = totals[way.name] else { continue }
            let mean = total.latencies.isEmpty ? "-" : "\(Int(total.latencies.reduce(0, +) / Double(total.latencies.count) * 1000))"
            report += "-- \(way.name): heard \(total.matched)/\(total.reference) reference notes, \(total.heard - total.matched) extra"
                + ", latency mean \(mean) ms, median \(Self.milliseconds(total.latencies, 0.5)) ms"
                + ", 90% \(Self.milliseconds(total.latencies, 0.9)) ms, \(total.late) late"
                + ", \(total.looks) looks, model busy \(String(format: "%.1f", total.model / total.seconds * 100))% of the time\n"
        }
        print(report)
        try report.write(to: Self.folder.appendingPathComponent("benchmark.txt"), atomically: true, encoding: .utf8)
    }
}
