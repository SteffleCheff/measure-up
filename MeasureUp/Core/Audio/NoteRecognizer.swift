import CoreML
import Foundation

/// Hears the notes in the microphone sound, chords and both hands too, with Spotify's Basic Pitch model
/// (Bittner et al., "A Lightweight Instrument-Agnostic Model for Polyphonic Note Transcription", 2022; Apache 2.0, see Resources/BasicPitch).
/// The model sees two seconds at a time and is unsure about their last moments, because little sound follows them.
/// So it reads the notes `lookahead` before the end of the sound: the app hears a key that much later, but with the time it went down.
/// Near the end the model still misses a key now and then, so it looks at each moment again after each of `laterLooks`,
/// with more sound after it, and adds the keys it missed, also with the time they went down.
/// In a quiet room it sometimes makes up a low note, so a note only counts near a strike in the sound,
/// unless the model is certain of it.
///
/// While a song is practised, the app knows which notes come next. Of those, the model needs to be less sure:
/// it often half hears the inner notes of a chord. All other notes must be clearer than without a song,
/// and may not be a mere overtone of a lower key, so a right note does not bring a wrong one with it.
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
    /// How sure the model must be of a note the song expects next, and of a new strike of one that still rings.
    private static let expectedOnsetThreshold: Float = 0.3
    private static let expectedNoteThreshold: Float = 0.2
    private static let ringingOnsetThreshold: Float = 0.5
    /// How sure it must be of any other note while a song expects notes.
    private static let unexpectedOnsetThreshold: Float = 0.65
    private static let unexpectedNoteThreshold: Float = 0.45
    /// A note counts only this close to a strike in the sound.
    private static let strikeDistance: TimeInterval = 0.05
    /// A note this clear counts without a strike: `LookPlanner` misses one in fifty.
    private static let certainOnsetThreshold: Float = 0.8
    private static let certainNoteThreshold: Float = 0.6
    /// An expected note the model is unsure of must last this many frames.
    private static let expectedFrames = 4
    /// The distance in keys from a string to its overtones, the second to the eighth.
    private static let overtones = [12, 19, 24, 28, 31, 36]
    /// A lower key this likely struck at the same time can be the source of an overtone.
    private static let overtoneSourceThreshold: Float = 0.4
    /// A0, the model's first key.
    private static let lowestNote = 21
    /// The same note heard again this soon is the same key.
    private static let shortestRepeat: TimeInterval = 0.1

    private let model: MLModel
    /// The keys down, each with the note level below which it counts as let go.
    private var sounding: [Int: Float] = [:]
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
    /// `expected` are the notes the song has next, empty without a song, and `strikes` the times something was struck lately, nil when nothing listens for strikes.
    func events(in window: [Float], endingAt end: Date, expecting expected: Set<Int> = [], strikes: [Date]? = nil) throws -> [Event] {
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
        let highest = { (scalars: [Float], frames: Range<Int>, key: Int) -> Float in
            frames.reduce(0) { max($0, value(scalars, $1, key)) }
        }
        // Whether a lower key struck at the same time sounds louder than this one, with this one among its overtones.
        let isOvertone = { (frame: Int, key: Int) in
            let near = max(0, frame - 3)..<min(frames, frame + 4)
            let level = highest(notes, frame - 1..<near.upperBound, key)
            return Self.overtones.contains { distance in
                key >= distance && highest(onsets, near, key - distance) >= Self.overtoneSourceThreshold
                    && highest(notes, near, key - distance) > level
            }
        }
        let isNearStrike = { (frame: Int) in
            strikes?.contains { abs($0.timeIntervalSince(time(frame))) < Self.strikeDistance } ?? true
        }
        let isCertain = { (frame: Int, key: Int) in
            value(onsets, frame, key) >= Self.certainOnsetThreshold
                && highest(notes, frame..<min(frames, frame + 4), key) >= Self.certainNoteThreshold
        }
        // The note level a key struck at this frame starts with at least, or nil when it was not struck.
        let strikeLevel = { (frame: Int, key: Int) -> Float? in
            let onset = value(onsets, frame, key), note = value(notes, frame, key)
            guard onset >= Self.expectedOnsetThreshold, onset >= value(onsets, frame - 1, key), onset >= value(onsets, frame + 1, key) else { return nil }
            guard !expected.isEmpty else {
                guard onset >= self.onsetThreshold, note >= self.noteThreshold else { return nil }
                return isNearStrike(frame) || isCertain(frame, key) ? self.noteThreshold : nil
            }
            let isSure = onset >= Self.unexpectedOnsetThreshold && note >= Self.unexpectedNoteThreshold
            guard expected.contains(Self.lowestNote + key) else {
                guard isSure, isNearStrike(frame) || isCertain(frame, key) else { return nil }
                return isOvertone(frame, key) ? nil : Self.unexpectedNoteThreshold
            }
            let level = Self.expectedNoteThreshold
            guard note >= level else { return nil }
            let isRinging = highest(notes, max(0, frame - 6)..<max(1, frame - 2), key) >= level
            if isRinging, onset < Self.ringingOnsetThreshold { return nil }
            guard isNearStrike(frame) || isCertain(frame, key) else { return nil }
            let lasts = { (frame..<min(frames, frame + Self.expectedFrames + 1)).allSatisfy { value(notes, $0, key) >= level } }
            return isSure || lasts() ? level : nil
        }
        // Not this key again within `shortestRepeat`, and not before a strike of it that was heard already.
        let isNew = { (midi: Int, time: Date) in self.lastOnset[midi].map { time.timeIntervalSince($0) >= Self.shortestRepeat } ?? true }
        var events: [Event] = []
        let strike = { (midi: Int, time: Date, level: Float) in
            if self.sounding[midi] != nil { events.append(.off(midi)) }
            self.sounding[midi] = level
            self.lastOnset[midi] = time
            events.append(.on(midi, at: time))
        }

        // The oldest moments first, so that the strikes come in order.
        for (index, later) in laterLooks.enumerated().reversed() {
            let readFrom = max(laterReadUntil[index], windowStart)
            laterReadUntil[index] = end.addingTimeInterval(-later)
            for frame in 1..<frames - 1 where time(frame) >= readFrom && time(frame) < laterReadUntil[index] {
                for key in 0..<keys {
                    guard let level = strikeLevel(frame, key), isNew(Self.lowestNote + key, time(frame)) else { continue }
                    strike(Self.lowestNote + key, time(frame), level)
                }
            }
        }

        let readFrom = max(readUntil, windowStart)
        readUntil = end.addingTimeInterval(-lookahead)
        for frame in 1..<frames - 1 where time(frame) >= readFrom && time(frame) < readUntil {
            for key in 0..<keys {
                let midi = Self.lowestNote + key
                guard isNew(midi, time(frame)) else { continue }
                if let level = strikeLevel(frame, key) {
                    strike(midi, time(frame), level)
                } else if let level = sounding[midi], value(notes, frame, key) < level {
                    sounding[midi] = nil
                    events.append(.off(midi))
                }
            }
        }
        return events
    }
}
