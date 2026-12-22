import AVFAudio
import Foundation
import Observation

/// Optional input for a piano without MIDI: hears the notes through the microphone, chords too, and feeds `NoteInput`.
@Observable
final class MicrophoneListener {
    /// Remembers that the learner turned the microphone on, so it starts again on the next launch.
    static let isWantedKey = "listensWithMicrophone"

    private(set) var isListening = false
    private(set) var isDenied = false
    /// The notes the song on screen has next. The microphone listens more closely for these. Empty without a song.
    @ObservationIgnored var expectedNotes: Set<Int> = [] {
        didSet { if expectedNotes != oldValue { stream?.expect(expectedNotes) } }
    }

    @ObservationIgnored private let input: NoteInput
    @ObservationIgnored private let sound: PianoSound
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var sink: AVAudioSinkNode?
    @ObservationIgnored private var stream: ListeningStream?

    init(input: NoteInput, sound: PianoSound) {
        self.input = input
        self.sound = sound
        let center = NotificationCenter.default
        let restart: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isListening else { return }
                self.isListening = false
                Task { await self.start() }
            }
        }
        // A new route (headphones) or a phone call stops the engine.
        observers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main, using: restart),
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { notification in
                let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if type == AVAudioSession.InterruptionType.ended.rawValue { restart(notification) }
            },
        ]
    }

    func start() async {
        guard !isListening else { return }
        guard await AVAudioApplication.requestRecordPermission() else {
            isDenied = true
            return
        }
        isDenied = false
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, options: [.defaultToSpeaker, .mixWithOthers, .allowBluetoothA2DP])
        // Small buffers bring the sound in a hundredth of a second after it was heard, not a tenth.
        try? session.setPreferredIOBufferDuration(0.01)
        try? session.setActive(true)
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, let recognizer = try? NoteRecognizer() else { return }
        let stream = ListeningStream(sampleRate: format.sampleRate, recognizer: recognizer) { [weak self] in self?.handle($0) }
        stream.expect(expectedNotes)
        self.stream = stream
        let sink = Self.makeSink(stream: stream)
        if let oldSink = self.sink { engine.detach(oldSink) }
        self.sink = sink
        engine.attach(sink)
        engine.connect(engine.inputNode, to: sink, format: format)
        isListening = (try? engine.start()) != nil
        UserDefaults.standard.set(isListening, forKey: Self.isWantedKey)
    }

    func stop() {
        engine.stop()
        if let sink {
            engine.detach(sink)
            self.sink = nil
        }
        stream = nil
        isListening = false
        UserDefaults.standard.set(false, forKey: Self.isWantedKey)
        input.releaseAll()
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
    }

    private func handle(_ events: [NoteRecognizer.Event]) {
        for event in events {
            switch event {
            // The microphone also hears MeasureUp's own sound, so notes it is playing do not count.
            case .on(let note, let time) where !sound.isSounding(note): input.noteOn(note, source: .microphone, at: time)
            case .on: break
            case .off(let note): input.noteOff(note, source: .microphone)
            }
        }
    }

    /// A sink gets every buffer as soon as the hardware has it; a tap gathers them into bigger ones first.
    /// Its block runs on the real-time audio thread, so it only copies the samples.
    nonisolated static func makeSink(stream: ListeningStream) -> AVAudioSinkNode {
        AVAudioSinkNode { timestamp, frameCount, buffers in
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffers))
            guard let channel = list.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let time = timestamp.pointee
            stream.receive(Array(UnsafeBufferPointer(start: channel, count: Int(frameCount))),
                           hostTime: time.mFlags.contains(.hostTimeValid) ? time.mHostTime : 0)
            return noErr
        }
    }
}

/// Turns the microphone's sound into note events with `NoteRecognizer`.
/// The audio thread only copies the samples. On `audioQueue` they are brought to the model's sample rate and kept
/// for a few seconds. When `LookPlanner` says so, the model looks at the newest two seconds on `modelQueue`, one look at a time.
/// When a look takes long, the next one comes as soon as it is done, so the model looks less often but never falls behind.
/// Only when the device is so busy that a look takes most of the window does the model look at older sound first,
/// so that no key goes unheard; those keys come late, but with the time they went down.
nonisolated final class ListeningStream: @unchecked Sendable {
    /// How far one look may move on from the last one: the model reads the end of a window again half a second later,
    /// so a look must keep more than that of the last one's sound.
    static let longestStep = NoteRecognizer.windowLength - Int(NoteRecognizer.sampleRate)
    /// The sound kept to catch up on when the device is busy.
    static let keptLength = 3 * NoteRecognizer.windowLength

    private let audioQueue = DispatchQueue(label: "ListeningStream.audio", qos: .userInitiated)
    /// Each look frees its memory right away: Core ML's buffers otherwise pile up until it runs out.
    private let modelQueue = DispatchQueue(label: "ListeningStream.model", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private let recognizer: NoteRecognizer
    private let onEvents: @MainActor ([NoteRecognizer.Event]) -> Void
    private let resampler: Resampler

    // Only touched on `audioQueue`.
    private var planner: LookPlanner
    private var samples: [Float] = []
    private var firstSample: Date?
    /// How many samples came in so far, and how many of them the last look saw.
    private var converted = 0
    private var lookedUntil = 0
    private var isRecognizing = false
    private var expectedNotes: Set<Int> = []
    /// Waiting for the model to have looked at all the sound it was given.
    private var idleWaiters: [@Sendable () -> Void] = []

    /// Without a `planner`, the stream plans its looks for the recognizer's `lookahead` and `laterLooks`.
    init(sampleRate: Double, recognizer: NoteRecognizer, planner: LookPlanner? = nil,
         onEvents: @escaping @MainActor ([NoteRecognizer.Event]) -> Void) {
        self.recognizer = recognizer
        self.planner = planner ?? LookPlanner(lookahead: recognizer.lookahead, laterLooks: recognizer.laterLooks)
        self.onEvents = onEvents
        resampler = Resampler(from: sampleRate)
    }

    /// Called on the audio thread with the samples of one buffer, the first of them heard at `hostTime` (0 when unknown).
    func receive(_ newSamples: [Float], hostTime: UInt64) {
        audioQueue.async { [self] in
            if firstSample == nil { firstSample = MIDIManager.date(of: hostTime) }
            let resampled = resampler.convert(newSamples)
            samples.append(contentsOf: resampled)
            planner.add(resampled)
            if samples.count > Self.keptLength { samples.removeFirst(samples.count - Self.keptLength) }
            converted += resampled.count
            recognizeIfDue()
        }
    }

    /// The notes the song has next, from the next look on.
    func expect(_ notes: Set<Int>) {
        audioQueue.async { [self] in expectedNotes = notes }
    }

    /// Calls `body` on the main queue once the model has looked at all the sound given so far, after that look's events.
    /// It looks at sound the planner would wait with, unless it is shorter than the planner's shortest hop.
    /// Tests use this instead of waiting a guessed time.
    func whenIdle(_ body: @escaping @Sendable () -> Void) {
        audioQueue.async { [self] in
            idleWaiters.append(body)
            recognizeIfDue()
        }
    }

    /// On `audioQueue`.
    private func recognizeIfDue() {
        guard !isRecognizing else { return }
        guard let firstSample,
              planner.shouldLook(heard: converted, lookedUntil: lookedUntil, isSounding: recognizer.isSounding, flush: !idleWaiters.isEmpty)
        else {
            let waiters = idleWaiters
            idleWaiters = []
            // Behind the events of the last look, which are already on the main queue.
            for waiter in waiters { DispatchQueue.main.async(execute: waiter) }
            return
        }
        // The sample after the last one kept, and the first one kept.
        let keptFrom = converted - samples.count
        let end = max(min(converted, lookedUntil + Self.longestStep), keptFrom + min(samples.count, NoteRecognizer.windowLength))
        lookedUntil = end
        isRecognizing = true
        let start = end - NoteRecognizer.windowLength
        let window = [Float](repeating: 0, count: max(0, keptFrom - start))
            + samples[max(start, keptFrom) - keptFrom..<end - keptFrom]
        let endTime = firstSample.addingTimeInterval(Double(end) / NoteRecognizer.sampleRate)
        let expected = expectedNotes
        let strikes = planner.recentStrikes?.map { firstSample.addingTimeInterval(Double($0) / NoteRecognizer.sampleRate) }
        modelQueue.async { [self] in
            let events = (try? recognizer.events(in: window, endingAt: endTime, expecting: expected, strikes: strikes)) ?? []
            if !events.isEmpty {
                let onEvents = onEvents
                DispatchQueue.main.async { MainActor.assumeIsolated { onEvents(events) } }
            }
            audioQueue.async { [self] in
                isRecognizing = false
                recognizeIfDue()
            }
        }
    }
}

/// Brings the microphone's samples to the model's sample rate, one buffer after another, as one continuous sound.
nonisolated final class Resampler {
    private let inputFormat: AVAudioFormat
    private let converter: AVAudioConverter

    init(from sampleRate: Double) {
        inputFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        converter = AVAudioConverter(from: inputFormat, to: AVAudioFormat(standardFormatWithSampleRate: NoteRecognizer.sampleRate, channels: 1)!)!
    }

    func convert(_ input: [Float]) -> [Float] {
        guard !input.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: AVAudioFrameCount(input.count)) else { return [] }
        buffer.frameLength = AVAudioFrameCount(input.count)
        input.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: input.count) }
        let capacity = AVAudioFrameCount(Double(input.count) * NoteRecognizer.sampleRate / inputFormat.sampleRate) + 32
        let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)!
        // The converter asks for input until it gets none; it gets this one buffer once.
        let given = GivenFlag()
        converter.convert(to: output, error: nil) { _, status in
            status.pointee = given.isGiven ? .noDataNow : .haveData
            defer { given.isGiven = true }
            return given.isGiven ? nil : buffer
        }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }
}

/// A flag the converter's input block can set. The block runs synchronously inside `convert`,
/// so no lock is needed; the class only tells Swift 6 the capture is safe.
nonisolated private final class GivenFlag: @unchecked Sendable {
    var isGiven = false
}
