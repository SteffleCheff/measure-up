import AVFoundation
import Observation

/// A small built-in synth with a piano-like sound, because iOS has no General MIDI sound bank.
@Observable
final class PianoSound {
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let synth = Synth()
    @ObservationIgnored private let reverb = AVAudioUnitReverb()
    @ObservationIgnored private var node: AVAudioSourceNode?
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var stoppedAt: Date?
    @ObservationIgnored private var idleCheck: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    @ObservationIgnored private let isEnabled: Bool

    /// A phone call, Siri or new headphones stop the engine, so restart it on the next note.
    init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.isStarted = false }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.isStarted = false }
            },
        ]
    }

    /// The time from handing a note to the engine until it is heard.
    var outputLatency: TimeInterval {
        AVAudioSession.sharedInstance().outputLatency + AVAudioSession.sharedInstance().ioBufferDuration
    }

    func noteOn(_ note: Int, velocity: Int = 90) {
        startIfNeeded()
        synth.add(note: note, velocity: velocity, delay: 0, duration: nil)
    }

    func noteOff(_ note: Int) {
        synth.release(note: note)
    }

    /// Plays notes together, or one after another when `spacing` is above 0 (arpeggio, melody).
    func play(_ notes: [Int], duration: Double = 1.2, spacing: Double = 0, velocity: Int = 90) {
        startIfNeeded()
        for (index, note) in notes.enumerated() {
            synth.add(note: note, velocity: velocity, delay: Double(index) * spacing, duration: duration)
        }
    }

    /// Plays chords one after another, e.g. a progression, starting `delay` seconds from now.
    func play(chords: [[Int]], secondsPerChord: Double = 1, delay: Double = 0) {
        startIfNeeded()
        for (index, chord) in chords.enumerated() {
            for note in chord {
                synth.add(note: note, velocity: 80, delay: delay + Double(index) * secondsPerChord, duration: secondsPerChord * 0.95)
            }
        }
    }

    /// The audio frame heard at `date`. Notes placed on frames keep exact time between them, however late the caller runs.
    func frame(heardAt date: Date) -> Int {
        startIfNeeded()
        return synth.frame(after: date.timeIntervalSinceNow - outputLatency)
    }

    /// Plays notes at an exact audio frame from `frame(heardAt:)`, `offset` seconds after it.
    /// Notes of a `group` that have not started yet can be taken back with `cancel(group:)`.
    func play(_ notes: [Int], atFrame frame: Int, offset: TimeInterval, duration: Double, velocity: Int = 90, group: Int) {
        guard isEnabled else { return }
        startIfNeeded()
        for note in notes {
            synth.add(note: note, velocity: velocity, startFrame: frame + synth.frames(offset), duration: duration, group: group)
        }
    }

    /// Drops the notes of a group that are scheduled but not started yet; the ones sounding ring on.
    func cancel(group: Int) { synth.cancel(group: group) }

    /// Schedules metronome clicks so they are heard at their dates. The synth places each on an exact audio frame, so they do not drift.
    func playClicks(_ clicks: [(at: Date, isBarStart: Bool)]) {
        startIfNeeded()
        let latency = outputLatency
        for click in clicks {
            synth.add(note: click.isBarStart ? 96 : 91, velocity: click.isBarStart ? 70 : 45,
                      delay: max(0, click.at.timeIntervalSinceNow - latency), duration: 0.08)
        }
    }

    /// Also drops sounds that are scheduled but not started yet, like pending clicks. Sounding notes fade out quickly, without a click.
    func stopAll() { synth.stopAll() }

    func isSounding(_ note: Int) -> Bool { synth.isSounding(note) }

    private func startIfNeeded() {
        guard isEnabled, !isStarted else { return }
        // `MicrophoneListener` sets `.playAndRecord`, which also plays.
        if AVAudioSession.sharedInstance().category != .playAndRecord {
            try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        if node == nil {
            let node = synth.makeSourceNode()
            engine.attach(node)
            engine.attach(reverb)
            reverb.loadFactoryPreset(.mediumRoom)
            reverb.wetDryMix = 14
            self.node = node
        }
        // The output format can change with the route, so connect again on every start.
        engine.stop()
        let sampleRate = engine.outputNode.inputFormat(forBus: 0).sampleRate
        synth.sampleRate = sampleRate
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
        engine.connect(node!, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.9
        isStarted = (try? engine.start()) != nil
        // The synth's frames keep counting the time it was stopped, so frames from `frame(heardAt:)` stay on time.
        if let stoppedAt { synth.skip(seconds: Date().timeIntervalSince(stoppedAt)) }
        stoppedAt = nil
        idleCheck?.invalidate()
        idleCheck = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopIfQuiet() }
        }
    }

    /// A running engine keeps the audio thread busy even when silent, so stop it when nothing has played for a while.
    private func stopIfQuiet() {
        guard isStarted, synth.secondsQuiet > 10 else { return }
        engine.stop()
        isStarted = false
        stoppedAt = Date()
        idleCheck?.invalidate()
        idleCheck = nil
    }
}

/// The synth itself. The main thread only queues commands under a short lock; the audio thread renders the voices
/// on its own, so a note played on the screen never waits for the audio and the audio never waits for the screen.
nonisolated private final class Synth: @unchecked Sendable {
    nonisolated struct Voice {
        var note: Int
        var group: Int
        var startFrame: Int
        /// `Int.max` while the key is held.
        var releaseFrame: Int
        // Two strings, a little out of tune with each other, as on a piano. Phases count wavetable samples.
        var phase1 = 0.0, phase2 = 0.0
        var step1: Double, step2: Double
        // A piano note fades fast at first, then slowly; its brightness fades fastest.
        var prompt: Double, promptDecay: Double
        var after: Double, afterDecay: Double
        var bright: Double, brightDecay: Double
        var attack = 0.0, attackStep: Double
        var damper = 1.0, damperDecay: Double
        var isDamped = false

        var level: Double { (prompt + after + bright) * damper }
    }

    nonisolated private enum Command {
        case add(Voice)
        case release(note: Int)
        case cancel(group: Int)
        case stopAll
    }

    static let maxVoices = 48
    private static let tableSize = 2048
    private static let maxChunk = 4096

    var sampleRate: Double {
        get { lock.withLock { rate } }
        set { lock.withLock { rate = newValue } }
    }

    // Shared with the main thread, under `lock`.
    private let lock = NSLock()
    private var rate = 44_100.0
    private var frame = 0
    private var lastSoundFrame = 0
    private var commands: [Command] = []
    private var soundingCount = [Int](repeating: 0, count: 128)

    // The audio thread's own.
    private var pending: [Voice] = []
    private var active: [Voice] = []
    private let mix = UnsafeMutablePointer<Double>.allocate(capacity: maxChunk)
    /// The body of the tone: the fundamental with a little of the 2nd and 3rd harmonic.
    private let mellow = UnsafeMutablePointer<Double>.allocate(capacity: tableSize + 1)
    /// The hammer's brightness: harmonics 2 to 8, which fade away quickly.
    private let brightTable = UnsafeMutablePointer<Double>.allocate(capacity: tableSize + 1)

    init() {
        commands.reserveCapacity(1024)
        pending.reserveCapacity(1024)
        active.reserveCapacity(Self.maxVoices + 8)
        let size = Self.tableSize
        for index in 0...size {
            let x = 2 * Double.pi * Double(index) / Double(size)
            mellow[index] = 0.5 * (sin(x) + 0.28 * sin(2 * x) + 0.08 * sin(3 * x))
            var bright = 0.0
            for harmonic in 2...8 { bright += sin(Double(harmonic) * x) / pow(Double(harmonic), 1.3) }
            brightTable[index] = 0.5 * bright
        }
    }

    deinit {
        mix.deallocate()
        mellow.deallocate()
        brightTable.deallocate()
    }

    func frames(_ seconds: TimeInterval) -> Int { Int(seconds * sampleRate) }

    func frame(after seconds: TimeInterval) -> Int {
        lock.withLock { frame + Int(max(0, seconds) * rate) }
    }

    /// How long nothing has been queued, waiting or sounding.
    var secondsQuiet: Double {
        lock.withLock { commands.isEmpty ? Double(frame - lastSoundFrame) / rate : 0 }
    }

    func skip(seconds: TimeInterval) {
        lock.withLock { frame += Int(max(0, seconds) * rate) }
    }

    func add(note: Int, velocity: Int, delay: Double, duration: Double?) {
        lock.withLock {
            let start = frame + Int(max(0, delay) * rate)
            commands.append(.add(makeVoice(note: note, velocity: velocity, startFrame: start, duration: duration, group: 0)))
        }
    }

    func add(note: Int, velocity: Int, startFrame: Int, duration: Double?, group: Int) {
        lock.withLock {
            commands.append(.add(makeVoice(note: note, velocity: velocity, startFrame: startFrame, duration: duration, group: group)))
        }
    }

    func release(note: Int) { lock.withLock { commands.append(.release(note: note)) } }

    func cancel(group: Int) { lock.withLock { commands.append(.cancel(group: group)) } }

    func stopAll() { lock.withLock { commands.append(.stopAll) } }

    func isSounding(_ note: Int) -> Bool {
        guard (0..<128).contains(note) else { return false }
        return lock.withLock { soundingCount[note] > 0 }
    }

    /// Called under `lock`.
    private func makeVoice(note: Int, velocity: Int, startFrame: Int, duration: Double?, group: Int) -> Voice {
        let rate = self.rate
        let frequency = Note.frequency(note)
        // 0 at the lowest piano key, 1 at the highest: low strings ring longer and are louder.
        let height = min(max(Double(note - 21) / 87, 0), 1)
        let strength = pow(Double(min(max(velocity, 1), 127)) / 127, 1.4)
        let level = 0.2 * strength * (1 - 0.35 * height)
        // Keep the bright harmonics below the Nyquist frequency, so high notes do not alias.
        let brightLimit = min(max((rate * 0.45 / 8 - frequency) / 1000, 0), 1)
        let step = frequency * Double(Self.tableSize) / rate
        let perSecond = { (rate: Double) in exp(-rate / self.rate) }
        return Voice(
            note: note,
            group: group,
            startFrame: startFrame,
            releaseFrame: duration.map { startFrame + Int(max(0, $0) * rate) } ?? .max,
            step1: step,
            step2: step * 1.0008,
            prompt: level * 0.65, promptDecay: perSecond(2 + 5 * height),
            after: level * 0.35, afterDecay: perSecond(0.3 + 1.6 * height),
            bright: level * 0.6 * strength * brightLimit, brightDecay: perSecond(6 + 10 * height),
            attackStep: 1 / (0.003 * rate),
            damperDecay: perSecond(1 / 0.09)
        )
    }

    func makeSourceNode() -> AVAudioSourceNode {
        AVAudioSourceNode { [self] _, _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            var done = 0
            let total = Int(frameCount)
            while done < total {
                let count = min(Self.maxChunk, total - done)
                render(count: count)
                for buffer in buffers {
                    let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
                    for index in 0..<count { samples[done + index] = Float(mix[index]) }
                }
                done += count
            }
            return noErr
        }
    }

    private func render(count: Int) {
        lock.lock()
        let first = frame
        let rate = self.rate
        for command in commands { apply(command, at: first, rate: rate) }
        commands.removeAll(keepingCapacity: true)
        lock.unlock()

        // Start the voices due in this chunk.
        let end = first + count
        var index = 0
        while index < pending.count {
            guard pending[index].startFrame < end else { index += 1; continue }
            let voice = pending.remove(at: index)
            start(voice, rate: rate)
        }

        for index in 0..<count { mix[index] = 0 }
        for index in active.indices { renderVoice(&active[index], from: first, count: count) }
        // A soft limit: chords stay clean instead of clipping harshly.
        for index in 0..<count { mix[index] = tanh(mix[index]) }
        active.removeAll { $0.startFrame < end && ($0.level < 0.00005 || $0.damper < 0.0005) }

        lock.lock()
        frame = end
        if !active.isEmpty || !pending.isEmpty { lastSoundFrame = end }
        for note in soundingCount.indices { soundingCount[note] = 0 }
        for voice in active where voice.startFrame < end && (0..<128).contains(voice.note) { soundingCount[voice.note] += 1 }
        lock.unlock()
    }

    private func apply(_ command: Command, at now: Int, rate: Double) {
        switch command {
        case .add(let voice):
            pending.append(voice)
        case .release(let note):
            for index in active.indices where active[index].note == note && active[index].releaseFrame == .max {
                active[index].releaseFrame = max(now, active[index].startFrame)
            }
            for index in pending.indices where pending[index].note == note && pending[index].releaseFrame == .max {
                pending[index].releaseFrame = pending[index].startFrame
            }
        case .cancel(let group):
            pending.removeAll { $0.group == group }
        case .stopAll:
            pending.removeAll(keepingCapacity: true)
            let fade = exp(-1 / (0.015 * rate))
            for index in active.indices {
                active[index].releaseFrame = min(active[index].releaseFrame, now)
                active[index].damperDecay = fade
            }
        }
    }

    /// A key struck again damps the string it is already sounding, as on a piano, so the two do not cancel out.
    private func start(_ voice: Voice, rate: Double) {
        let fade = exp(-1 / (0.03 * rate))
        for index in active.indices where active[index].note == voice.note {
            active[index].releaseFrame = min(active[index].releaseFrame, voice.startFrame)
            active[index].damperDecay = min(active[index].damperDecay, fade)
        }
        if active.count >= Self.maxVoices, let quietest = active.indices.min(by: { active[$0].level < active[$1].level }) {
            active.remove(at: quietest)
        }
        active.append(voice)
    }

    private func renderVoice(_ voice: inout Voice, from first: Int, count: Int) {
        let begin = max(0, voice.startFrame - first)
        guard begin < count else { return }
        let size = Double(Self.tableSize)
        let mask = Self.tableSize - 1
        for offset in begin..<count {
            if !voice.isDamped, first + offset >= voice.releaseFrame { voice.isDamped = true }
            if voice.isDamped { voice.damper *= voice.damperDecay }
            voice.attack = min(1, voice.attack + voice.attackStep)
            voice.prompt *= voice.promptDecay
            voice.after *= voice.afterDecay
            voice.bright *= voice.brightDecay

            let i1 = Int(voice.phase1), f1 = voice.phase1 - Double(i1)
            let i2 = Int(voice.phase2), f2 = voice.phase2 - Double(i2)
            let body = mellow[i1] + (mellow[(i1 + 1) & mask] - mellow[i1]) * f1
                + mellow[i2] + (mellow[(i2 + 1) & mask] - mellow[i2]) * f2
            let shine = brightTable[i1] + (brightTable[(i1 + 1) & mask] - brightTable[i1]) * f1
                + brightTable[i2] + (brightTable[(i2 + 1) & mask] - brightTable[i2]) * f2
            mix[offset] += voice.attack * voice.damper * ((voice.prompt + voice.after) * body + voice.bright * shine)

            voice.phase1 += voice.step1
            if voice.phase1 >= size { voice.phase1 -= size }
            voice.phase2 += voice.step2
            if voice.phase2 >= size { voice.phase2 -= size }
        }
    }
}
