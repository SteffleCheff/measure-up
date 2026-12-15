import AVFAudio
import Accelerate
import Foundation
import Observation

/// Optional input for a piano without MIDI: hears the notes through the microphone, chords too, and feeds `NoteInput`.
@Observable
final class MicrophoneListener {
    /// Remembers that the learner turned the microphone on, so it starts again on the next launch.
    static let isWantedKey = "listensWithMicrophone"
    /// Hears with `Pitch` and `NoteTracker` (quicker, no model) instead of Basic Pitch. A test to compare the two.
    static let usesSpectrumKey = "listensWithSpectrum"

    private(set) var isListening = false
    private(set) var isDenied = false

    @ObservationIgnored private let input: NoteInput
    @ObservationIgnored private let sound: PianoSound
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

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
        try? session.setActive(true)
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return }
        let tap: AVAudioNodeTapBlock
        if UserDefaults.standard.bool(forKey: Self.usesSpectrumKey) {
            tap = Self.makeSpectrumTap(sampleRate: format.sampleRate) { [weak self] in self?.handle($0) }
        } else {
            guard let recognizer = try? NoteRecognizer() else { return }
            tap = Self.makeTap(format: format, recognizer: recognizer) { [weak self] in self?.handle($0) }
        }
        engine.inputNode.removeTap(onBus: 0)
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format, block: tap)
        isListening = (try? engine.start()) != nil
        UserDefaults.standard.set(isListening, forKey: Self.isWantedKey)
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        isListening = false
        UserDefaults.standard.set(false, forKey: Self.isWantedKey)
        input.releaseAll()
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
    }

    /// Starts again with the way of hearing that is chosen now.
    func restart() async {
        guard isListening else { return }
        stop()
        await start()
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

    /// The tap runs on an audio thread. It keeps the last two seconds of sound at the model's sample rate.
    /// Every `hop` samples the model looks at them on a queue of its own, and the events hop to the main queue.
    nonisolated static func makeTap(format: AVAudioFormat, recognizer: NoteRecognizer,
                                    onEvents: @escaping @MainActor ([NoteRecognizer.Event]) -> Void) -> AVAudioNodeTapBlock {
        let state = TapState(from: format)
        return { buffer, time in
            let window: (samples: [Float], end: Date)? = state.lock.withLock {
                if state.firstSample == nil { state.firstSample = MIDIManager.date(of: time.isHostTimeValid ? time.hostTime : 0) }
                let samples = state.convert(buffer)
                state.samples = Array((state.samples + samples).suffix(NoteRecognizer.windowLength))
                state.converted += samples.count
                state.sinceLastWindow += samples.count
                guard state.sinceLastWindow >= TapState.hop else { return nil }
                state.sinceLastWindow = 0
                let padding = [Float](repeating: 0, count: NoteRecognizer.windowLength - state.samples.count)
                return (padding + state.samples, state.firstSample!.addingTimeInterval(Double(state.converted) / NoteRecognizer.sampleRate))
            }
            guard let window else { return }
            state.queue.async {
                guard let events = try? recognizer.events(in: window.samples, endingAt: window.end), !events.isEmpty else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { onEvents(events) } }
            }
        }
    }

    /// The tap runs on an audio thread. It looks at `Pitch.windowSize` samples every 1024 on a queue of its own,
    /// and the events hop to the main queue.
    nonisolated static func makeSpectrumTap(sampleRate: Double,
                                            onEvents: @escaping @MainActor ([NoteRecognizer.Event]) -> Void) -> AVAudioNodeTapBlock {
        let state = SpectrumTapState(sampleRate: sampleRate)
        return { buffer, time in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            let start = MIDIManager.date(of: time.isHostTimeValid ? time.hostTime : 0)
            state.queue.async {
                if state.samples.isEmpty { state.windowStart = start }
                state.samples += samples
                var events: [NoteRecognizer.Event] = []
                while state.samples.count >= Pitch.windowSize {
                    let window = Array(state.samples.prefix(Pitch.windowSize))
                    // A note is heard first once its start is in the last part of the window.
                    events += state.tracker.update(notes: state.pitch.notes(in: window),
                                                   level: vDSP.rootMeanSquare(window),
                                                   at: state.windowStart.addingTimeInterval(Double(Pitch.windowSize) * 0.75 / sampleRate))
                    state.samples.removeFirst(1024)
                    state.windowStart.addTimeInterval(1024 / sampleRate)
                }
                guard !events.isEmpty else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { onEvents(events) } }
            }
        }
    }
}

/// Only touched on `queue`, one buffer after another.
nonisolated private final class SpectrumTapState: @unchecked Sendable {
    let queue = DispatchQueue(label: "SpectrumRecognizer")
    var samples: [Float] = []
    var windowStart = Date()
    var tracker = NoteTracker()
    let pitch: Pitch

    init(sampleRate: Double) { pitch = Pitch(sampleRate: sampleRate) }
}

nonisolated private final class TapState: @unchecked Sendable {
    /// A tenth of a second.
    static let hop = 2_205

    let lock = NSLock()
    let queue = DispatchQueue(label: "NoteRecognizer")
    let converter: AVAudioConverter
    var samples: [Float] = []
    var firstSample: Date?
    var converted = 0
    var sinceLastWindow = 0

    init(from format: AVAudioFormat) {
        converter = AVAudioConverter(from: format, to: AVAudioFormat(standardFormatWithSampleRate: NoteRecognizer.sampleRate, channels: 1)!)!
        converter.downmix = true
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * NoteRecognizer.sampleRate / buffer.format.sampleRate) + 32
        let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)!
        var isGiven = false
        converter.convert(to: output, error: nil) { _, status in
            status.pointee = isGiven ? .noDataNow : .haveData
            defer { isGiven = true }
            return isGiven ? nil : buffer
        }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }
}
