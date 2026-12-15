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
    private static let lookahead: TimeInterval = 0.12
    private static let onsetThreshold: Float = 0.75
    private static let noteThreshold: Float = 0.5
    /// A0, the model's first key.
    private static let lowestNote = 21
    /// The same note heard again this soon is the same key.
    private static let shortestRepeat: TimeInterval = 0.1

    private let model: MLModel
    private var sounding: Set<Int> = []
    private var lastOnset: [Int: Date] = [:]
    /// The notes before this time were read from an earlier window.
    private var readUntil = Date.distantPast

    init() throws {
        model = try MLModel(contentsOf: Bundle(for: NoteRecognizer.self).url(forResource: "BasicPitch", withExtension: "mlmodelc")!)
    }

    /// The note-ons and note-offs in `window`: the last `windowLength` samples at `sampleRate`, the newest one heard at `end`.
    func events(in window: [Float], endingAt end: Date) throws -> [Event] {
        let input = try MLMultiArray(shape: [1, NSNumber(value: Self.windowLength), 1], dataType: .float32)
        input.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in _ = buffer.update(from: window) }
        let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_2": input]))
        let onset = output.featureValue(for: "Identity_2")!.multiArrayValue!
        let note = output.featureValue(for: "Identity_1")!.multiArrayValue!
        let value = { (array: MLMultiArray, frame: Int, key: Int) in array[[0, frame, key] as [NSNumber]].floatValue }

        let windowStart = end.addingTimeInterval(-Double(Self.windowLength) / Self.sampleRate)
        let readFrom = max(readUntil, windowStart)
        readUntil = end.addingTimeInterval(-Self.lookahead)
        var events: [Event] = []
        for frame in 1..<onset.shape[1].intValue - 1 {
            let time = windowStart.addingTimeInterval(Double(frame) / Self.framesPerSecond)
            guard time >= readFrom, time < readUntil else { continue }
            for key in 0..<onset.shape[2].intValue {
                let midi = Self.lowestNote + key
                let isNew = lastOnset[midi].map { time.timeIntervalSince($0) >= Self.shortestRepeat } ?? true
                let level = value(onset, frame, key)
                let isStrike = level >= Self.onsetThreshold && level >= value(onset, frame - 1, key) && level >= value(onset, frame + 1, key)
                if isStrike, isNew, value(note, frame, key) >= Self.noteThreshold {
                    if sounding.contains(midi) { events.append(.off(midi)) }
                    sounding.insert(midi)
                    lastOnset[midi] = time
                    events.append(.on(midi, at: time))
                } else if sounding.contains(midi), isNew, value(note, frame, key) < Self.noteThreshold {
                    sounding.remove(midi)
                    events.append(.off(midi))
                }
            }
        }
        return events
    }
}
