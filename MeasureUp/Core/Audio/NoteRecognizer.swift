import CoreML
import Foundation

/// Hears the notes in the microphone sound, chords and both hands too, with Spotify's Basic Pitch model
/// (Bittner et al., "A Lightweight Instrument-Agnostic Model for Polyphonic Note Transcription", 2022; Apache 2.0, see Resources/BasicPitch).
/// The model sees two seconds at a time and is unsure about their last moments, because little sound follows them.
/// So it reads the notes `lookahead` before the end of the sound: the app hears a key that much later, but with the time it went down.
nonisolated final class NoteRecognizer {
    enum Event: Equatable { case on(Int, at: Date), off(Int) }

    static let sampleRate = 22_050.0
    static let windowLength = 43_844
    private static let framesPerSecond = sampleRate / 256
    private let lookahead: TimeInterval
    private let onsetThreshold: Float
    private let noteThreshold: Float
    /// A0, the model's first key.
    private static let lowestNote = 21
    /// The same note heard again this soon is the same key.
    private static let shortestRepeat: TimeInterval = 0.1

    private let model: MLModel
    private var sounding: Set<Int> = []
    private var lastOnset: [Int: Date] = [:]
    /// The notes before this time were read from an earlier window.
    private var readUntil = Date.distantPast

    init(lookahead: TimeInterval = 0.12, onsetThreshold: Float = 0.75, noteThreshold: Float = 0.5) throws {
        self.lookahead = lookahead
        self.onsetThreshold = onsetThreshold
        self.noteThreshold = noteThreshold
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
        let readFrom = max(readUntil, windowStart)
        readUntil = end.addingTimeInterval(-lookahead)
        var events: [Event] = []
        for frame in 1..<frames - 1 {
            let time = windowStart.addingTimeInterval(Double(frame) / Self.framesPerSecond)
            guard time >= readFrom, time < readUntil else { continue }
            for key in 0..<keys {
                let midi = Self.lowestNote + key
                let isNew = lastOnset[midi].map { time.timeIntervalSince($0) >= Self.shortestRepeat } ?? true
                let level = value(onsets, frame, key)
                let isStrike = level >= onsetThreshold && level >= value(onsets, frame - 1, key) && level >= value(onsets, frame + 1, key)
                if isStrike, isNew, value(notes, frame, key) >= noteThreshold {
                    if sounding.contains(midi) { events.append(.off(midi)) }
                    sounding.insert(midi)
                    lastOnset[midi] = time
                    events.append(.on(midi, at: time))
                } else if sounding.contains(midi), isNew, value(notes, frame, key) < noteThreshold {
                    sounding.remove(midi)
                    events.append(.off(midi))
                }
            }
        }
        return events
    }
}
