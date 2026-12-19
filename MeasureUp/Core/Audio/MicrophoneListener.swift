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
        guard format.sampleRate > 0, let recognizer = try? NoteRecognizer() else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format,
                                    block: Self.makeTap(format: format, recognizer: recognizer) { [weak self] in self?.handle($0) })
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
    /// Every `hop` samples the model looks at them on `queue`, a serial queue of its own, and the events hop to the main queue.
    /// A test passes its own queue, so it can wait until the model has looked at all it was given.
    nonisolated static func makeTap(format: AVAudioFormat, recognizer: NoteRecognizer, queue: DispatchQueue = DispatchQueue(label: "NoteRecognizer"),
                                    onEvents: @escaping @MainActor ([NoteRecognizer.Event]) -> Void) -> AVAudioNodeTapBlock {
        let state = TapState(from: format, queue: queue)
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
}

nonisolated private final class TapState: @unchecked Sendable {
    /// A tenth of a second.
    static let hop = 2_205

    let lock = NSLock()
    let queue: DispatchQueue
    let converter: AVAudioConverter
    var samples: [Float] = []
    var firstSample: Date?
    var converted = 0
    var sinceLastWindow = 0

    init(from format: AVAudioFormat, queue: DispatchQueue) {
        self.queue = queue
        converter = AVAudioConverter(from: format, to: AVAudioFormat(standardFormatWithSampleRate: NoteRecognizer.sampleRate, channels: 1)!)!
        converter.downmix = true
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * NoteRecognizer.sampleRate / buffer.format.sampleRate) + 32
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
