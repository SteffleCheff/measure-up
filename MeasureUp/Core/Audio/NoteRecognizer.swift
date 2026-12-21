import CoreML
import Foundation

/// Hears the notes in the microphone sound, chords and both hands too, with Spotify's Basic Pitch model
/// (Bittner et al., "A Lightweight Instrument-Agnostic Model for Polyphonic Note Transcription", 2022; Apache 2.0, see Resources/BasicPitch).
/// The model sees two seconds at a time and is unsure about their last moments, because little sound follows them.
/// So it reads the notes `lookahead` before the end of the sound: the app hears a key that much later, but with the time it went down.
/// Near the end the model still misses a key now and then, so it looks at each moment again after each of `laterLooks`,
/// with more sound after it, and adds the keys it missed, also with the time they went down.
nonisolated final class NoteRecognizer {
    enum Event: Equatable { case on(Int, at: Date), off(Int) }

    static let sampleRate = 22_050.0
    static let windowLength = 43_844
    private static let framesPerSecond = sampleRate / 256
    let lookahead: TimeInterval
    private let onsetThreshold: Float
    private let noteThreshold: Float
    /// Longer than `lookahead`, shortest first.
    let laterLooks: [TimeInterval]
    /// A0, the model's first key.
    private static let lowestNote = 21
    /// The same note heard again this soon is the same key.
    private static let shortestRepeat: TimeInterval = 0.1

    private let model: MLModel
    private var sounding: Set<Int> = []
    /// Whether the model hears any key down after the last look.
    var isSounding: Bool { !sounding.isEmpty }
    private var lastOnset: [Int: Date] = [:]
    /// The notes before this time were read from an earlier window.
    private var readUntil = Date.distantPast
    /// The same for each later look.
    private var laterReadUntil: [Date]

    /// The defaults won ListeningBenchmark on real piano recordings: a key is heard about 110 ms after it went down,
    /// and the look 150 ms after it catches nearly every key the first look missed.
    init(lookahead: TimeInterval = 0.07, laterLooks: [TimeInterval] = [0.15, 0.5], onsetThreshold: Float = 0.6, noteThreshold: Float = 0.4) throws {
        self.lookahead = lookahead
        self.onsetThreshold = onsetThreshold
        self.noteThreshold = noteThreshold
        self.laterLooks = laterLooks.sorted()
        laterReadUntil = laterLooks.map { _ in .distantPast }
        let configuration = MLModelConfiguration()
        // The Neural Engine is quickest, and it leaves the graphics chip free to draw the app.
        configuration.computeUnits = .cpuAndNeuralEngine
        model = try MLModel(contentsOf: Bundle(for: NoteRecognizer.self).url(forResource: "BasicPitch", withExtension: "mlmodelc")!,
                            configuration: configuration)
    }

    /// The note-ons and note-offs in `window`: the last `windowLength` samples at `sampleRate`, the newest one heard at `end`.
    func events(in window: [Float], endingAt end: Date) throws -> [Event] {
        let input = try MLMultiArray(shape: [1, NSNumber(value: Self.windowLength), 1], dataType: .float32)
        input.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in _ = buffer.update(from: window) }
        let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_2": input]))
        // Read once into plain arrays: looking up each value in an `MLMultiArray` is slow.
        let onsetArray = MLShapedArray<Float>(converting: output.featureValue(for: "Identity_2")!.multiArrayValue!)
        let noteArray = MLShapedArray<Float>(converting: output.featureValue(for: "Identity_1")!.multiArrayValue!)
        let (frames, keys) = (onsetArray.shape[1], onsetArray.shape[2])
        let onsets = onsetArray.scalars, notes = noteArray.scalars
        let value = { (scalars: [Float], frame: Int, key: Int) in scalars[frame * keys + key] }

        let windowStart = end.addingTimeInterval(-Double(Self.windowLength) / Self.sampleRate)
        let time = { (frame: Int) in windowStart.addingTimeInterval(Double(frame) / Self.framesPerSecond) }
        let isStrike = { (frame: Int, key: Int) in
            let level = value(onsets, frame, key)
            return level >= self.onsetThreshold && level >= value(onsets, frame - 1, key) && level >= value(onsets, frame + 1, key)
                && value(notes, frame, key) >= self.noteThreshold
        }
        // Not this key again within `shortestRepeat`, and not before a strike of it that was heard already.
        let isNew = { (midi: Int, time: Date) in self.lastOnset[midi].map { time.timeIntervalSince($0) >= Self.shortestRepeat } ?? true }
        var events: [Event] = []
        let strike = { (midi: Int, time: Date) in
            if self.sounding.contains(midi) { events.append(.off(midi)) }
            self.sounding.insert(midi)
            self.lastOnset[midi] = time
            events.append(.on(midi, at: time))
        }

        // The oldest moments first, so that the strikes come in order.
        for (index, later) in laterLooks.enumerated().reversed() {
            let readFrom = max(laterReadUntil[index], windowStart)
            laterReadUntil[index] = end.addingTimeInterval(-later)
            for frame in 1..<frames - 1 where time(frame) >= readFrom && time(frame) < laterReadUntil[index] {
                for key in 0..<keys where isStrike(frame, key) && isNew(Self.lowestNote + key, time(frame)) {
                    strike(Self.lowestNote + key, time(frame))
                }
            }
        }

        let readFrom = max(readUntil, windowStart)
        readUntil = end.addingTimeInterval(-lookahead)
        for frame in 1..<frames - 1 where time(frame) >= readFrom && time(frame) < readUntil {
            for key in 0..<keys {
                let midi = Self.lowestNote + key
                guard isNew(midi, time(frame)) else { continue }
                if isStrike(frame, key) {
                    strike(midi, time(frame))
                } else if sounding.contains(midi), value(notes, frame, key) < noteThreshold {
                    sounding.remove(midi)
                    events.append(.off(midi))
                }
            }
        }
        return events
    }
}
