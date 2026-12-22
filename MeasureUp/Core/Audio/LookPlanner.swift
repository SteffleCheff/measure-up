import Accelerate
import Foundation

/// Decides when the model looks at the microphone's sound. A look costs the same whatever the sound, so the planner
/// looks when a look can tell something new: right after a key was struck, as soon as the model can read that
/// moment, and otherwise only now and then, for keys let go and for soft keys the planner did not notice.
/// In silence, with no key sounding, it does not look at all.
///
/// A strike shows as new energy at some pitches from one frame to the next (spectral flux): a key struck while
/// others ring adds its own partials, even when the whole sound gets no louder. The planner works in samples at
/// `NoteRecognizer.sampleRate`, with the model's frames.
nonisolated struct LookPlanner {
    /// The model's frame: it reads the sound in steps of this many samples.
    static let frame = 256

    /// How long before the end of the sound the model reads its first look, in samples.
    let lookahead: Int
    /// How long before the end the model looks again after a strike, the shortest of `NoteRecognizer.laterLooks`
    /// below `restHop`, in samples, or nil.
    let followUp: Int?
    /// The longest of the later looks: until it has read past the start of a quiet, the planner keeps looking.
    let lastLook: Int
    /// The shortest time between two looks.
    let shortestHop: Int
    /// The time between looks when no key was struck. With `listensForStrikes` off, every look comes this often.
    let restHop: Int
    let listensForStrikes: Bool
    let skipsSilence: Bool
    /// Below this loudness (RMS) a frame is never a strike.
    let silence: Float

    /// The strikes heard, by their first sample, that no look has read yet, and those that the follow-up look has not.
    private(set) var strikes: [Int] = []
    private(set) var followUps: [Int] = []
    /// All strikes of the last two seconds, read or not: notes only count near them. Nil without `listensForStrikes`.
    private(set) var recentStrikes: [Int]?
    /// The first sample of the quiet that lasts until now, or nil while there is sound.
    private(set) var quietSince: Int? = 0
    /// Where the sound after the last quiet began: the rest of the time between looks counts from there,
    /// because a look right as the sound comes back can not read it yet.
    private var soundSince = 0
    private var analysed = 0
    private var pending: [Float] = []
    /// The spectrum of the last frame, and the flux of the recent frames, newest last.
    private var lastSpectrum: [Float]?
    private var recentFlux: [Float] = []
    private var lastFrame = [Float](repeating: 0, count: frame)
    /// A strike is a peak of the flux this many times its median lately, plus `fluxFloor`.
    private static let fluxRise: Float = 1.5
    private static let fluxFloor: Float = 0.5
    private static let fluxHistory = 20
    nonisolated(unsafe) private static let dft = vDSP.DFT(count: 2 * frame, direction: .forward, transformType: .complexComplex, ofType: Float.self)!
    private static let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 2 * frame, isHalfWindow: false)
    private static let zeros = [Float](repeating: 0, count: 2 * frame)
    /// The loudness of the room: the quietest frame lately, which rises slowly so that it follows a noisier room.
    private var roomLoudness: Float?

    init(lookahead: TimeInterval = 0.07, laterLooks: [TimeInterval] = [0.15, 0.5], shortestHop: TimeInterval = 0.02,
         restHop: TimeInterval = 0.25, listensForStrikes: Bool = true, skipsSilence: Bool = true, silence: Float = 0.002) {
        let samples = { (seconds: TimeInterval) in Int(seconds * NoteRecognizer.sampleRate) }
        self.lookahead = samples(lookahead)
        followUp = laterLooks.filter { $0 < restHop }.min().map(samples)
        lastLook = samples(laterLooks.max() ?? lookahead)
        self.shortestHop = samples(shortestHop)
        self.restHop = samples(restHop)
        self.listensForStrikes = listensForStrikes
        recentStrikes = listensForStrikes ? [] : nil
        self.skipsSilence = skipsSilence
        self.silence = silence
    }

    /// How the app looked before the planner: every twentieth of a second, whatever the sound.
    static let everyHop = LookPlanner(lookahead: 0.12, laterLooks: [0.5], shortestHop: 0.05, restHop: 0.05, listensForStrikes: false, skipsSilence: false)

    /// Takes in the next samples of the sound.
    mutating func add(_ samples: [Float]) {
        pending += samples
        var offset = 0
        while pending.count - offset >= Self.frame {
            let frameStart = analysed
            let current = Array(pending[offset..<offset + Self.frame])
            offset += Self.frame
            analysed += Self.frame
            let loudness = vDSP.rootMeanSquare(current)
            let room = min(0.01, loudness < (roomLoudness ?? .infinity) ? loudness : roomLoudness! * 1.001)
            roomLoudness = room
            // A room can hum or hiss: a frame is quiet when it is not much louder than the room.
            if loudness < max(silence, 2 * room) {
                if quietSince == nil { quietSince = frameStart }
            } else {
                if quietSince != nil { soundSince = frameStart }
                quietSince = nil
            }
            if listensForStrikes { listen(to: current, startingAt: frameStart, loudness: loudness) }
            lastFrame = current
        }
        pending.removeFirst(offset)
    }

    /// Finds strikes: a frame whose flux peaks above the recent flux. A peak is known one frame later,
    /// and it is put at the start of the two frames that showed it.
    private mutating func listen(to current: [Float], startingAt frameStart: Int, loudness: Float) {
        let (real, imaginary) = Self.dft.transform(inputReal: vDSP.multiply(lastFrame + current, Self.window), inputImaginary: Self.zeros)
        let magnitudes = vDSP.hypot(real[...Self.frame], imaginary[...Self.frame])
        let spectrum = magnitudes.map { log1p(100 * $0 / Float(2 * Self.frame)) }
        let flux = lastSpectrum.map { zip(spectrum, $0).reduce(0) { $0 + max(0, $1.0 - $1.1) } } ?? 0
        lastSpectrum = spectrum
        recentFlux.append(flux)
        if recentFlux.count > Self.fluxHistory + 3 { recentFlux.removeFirst() }
        guard recentFlux.count >= 3, loudness >= silence else { return }
        let (before, peak, after) = (recentFlux[recentFlux.count - 3], recentFlux[recentFlux.count - 2], recentFlux[recentFlux.count - 1])
        let history = recentFlux.dropLast(3).sorted()
        let median = history.isEmpty ? 0 : history[history.count / 2]
        if peak >= before, peak >= after, peak > Self.fluxRise * median + Self.fluxFloor {
            strikes.append(frameStart - 2 * Self.frame)
            recentStrikes?.removeAll { $0 < frameStart - NoteRecognizer.windowLength }
            recentStrikes?.append(frameStart - 2 * Self.frame)
        }
    }

    /// Whether the model should look at the sound now. `heard` samples came in so far, the last look ended at
    /// `lookedUntil`, and `isSounding` says if the model hears keys down. `flush` looks at all sound not seen yet.
    mutating func shouldLook(heard: Int, lookedUntil: Int, isSounding: Bool, flush: Bool = false) -> Bool {
        let sinceLastLook = heard - lookedUntil
        // A strike can be read once it is `lookahead` old, and the model's frame after it is in the window too.
        let margin = 2 * Self.frame
        // A look that ended that long after a strike read it already.
        let read = strikes.filter { $0 <= lookedUntil - lookahead - margin }
        strikes.removeAll { $0 <= lookedUntil - lookahead - margin }
        if followUp != nil { followUps += read }
        if let followUp { followUps.removeAll { $0 <= lookedUntil - followUp - margin } }
        guard sinceLastLook >= shortestHop else { return false }
        if flush { return true }
        if listensForStrikes, let first = strikes.first, first <= heard - lookahead - margin { return true }
        if listensForStrikes, let followUp, let first = followUps.first, first <= heard - followUp - margin { return true }
        // Quiet, nothing sounding, and the last look has read past the start of the quiet: nothing left to hear.
        if skipsSilence, !isSounding, let quietSince, lookedUntil - lastLook > quietSince { return false }
        return heard - max(lookedUntil, skipsSilence ? soundSince : 0) >= restHop
    }
}
