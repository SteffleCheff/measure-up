import Foundation

/// Decides when the model looks at the microphone's sound. A look costs the same whatever the sound, so the planner
/// looks when a look can tell something new: right after a key was struck, as soon as the model can read that
/// moment, and otherwise only now and then, for keys let go and for soft keys the planner did not notice.
/// In silence, with no key sounding, it does not look at all.
///
/// A strike shows as a jump in the loudness of the sound's changes from one sample to the next, which stresses the
/// hammer's click over the ringing of keys already down. The planner works in samples at `NoteRecognizer.sampleRate`.
nonisolated struct LookPlanner {
    /// The model's frame: it reads the sound in steps of this many samples.
    static let frame = 256

    /// How long before the end of the sound the model reads its first look, in samples.
    let lookahead: Int
    /// How long before the end the model looks again (`NoteRecognizer.secondLook`), in samples.
    let secondLook: Int
    /// The shortest time between two looks.
    let shortestHop: Int
    /// The time between looks when no key was struck. With `listensForStrikes` off, every look comes this often.
    let restHop: Int
    let listensForStrikes: Bool
    let skipsSilence: Bool
    /// Below this loudness (RMS) a frame is never a strike.
    let silence: Float

    /// The strikes heard, by their first sample, that no look has read yet.
    private(set) var strikes: [Int] = []
    /// The first sample of the quiet that lasts until now, or nil while there is sound.
    private(set) var quietSince: Int? = 0
    /// Where the sound after the last quiet began: the rest of the time between looks counts from there,
    /// because a look right as the sound comes back can not read it yet.
    private var soundSince = 0
    private var analysed = 0
    private var pending: [Float] = []
    private var lastSample: Float = 0
    /// The loudness of the changes in the last few frames.
    private var recentChange: [Float] = []
    /// The loudness of the room: the quietest frame lately, which rises slowly so that it follows a noisier room.
    private var roomLoudness: Float?

    init(lookahead: TimeInterval = 0.12, secondLook: TimeInterval = 0.5, shortestHop: TimeInterval = 0.02,
         restHop: TimeInterval = 0.25, listensForStrikes: Bool = true, skipsSilence: Bool = true, silence: Float = 0.002) {
        let samples = { (seconds: TimeInterval) in Int(seconds * NoteRecognizer.sampleRate) }
        self.lookahead = samples(lookahead)
        self.secondLook = samples(secondLook)
        self.shortestHop = samples(shortestHop)
        self.restHop = samples(restHop)
        self.listensForStrikes = listensForStrikes
        self.skipsSilence = skipsSilence
        self.silence = silence
    }

    /// How the app looked before the planner: every twentieth of a second, whatever the sound.
    static let everyHop = LookPlanner(shortestHop: 0.05, restHop: 0.05, listensForStrikes: false, skipsSilence: false)

    /// Takes in the next samples of the sound.
    mutating func add(_ samples: [Float]) {
        pending += samples
        var offset = 0
        while pending.count - offset >= Self.frame {
            let frameStart = analysed
            var energy: Float = 0
            var change: Float = 0
            for index in offset..<offset + Self.frame {
                let sample = pending[index]
                energy += sample * sample
                change += (sample - lastSample) * (sample - lastSample)
                lastSample = sample
            }
            offset += Self.frame
            analysed += Self.frame
            let loudness = (energy / Float(Self.frame)).squareRoot()
            let changeLoudness = (change / Float(Self.frame)).squareRoot()
            let room = min(0.01, loudness < (roomLoudness ?? .infinity) ? loudness : roomLoudness! * 1.001)
            roomLoudness = room
            // A room can hum or hiss: a frame is quiet when it is not much louder than the room.
            if loudness < max(silence, 2 * room) {
                if quietSince == nil { quietSince = frameStart }
            } else {
                if quietSince != nil { soundSince = frameStart }
                quietSince = nil
            }
            if listensForStrikes, loudness >= silence, changeLoudness > 2 * (recentChange.max() ?? 0) { strikes.append(frameStart) }
            recentChange.append(changeLoudness)
            if recentChange.count > 3 { recentChange.removeFirst() }
        }
        pending.removeFirst(offset)
    }

    /// Whether the model should look at the sound now. `heard` samples came in so far, the last look ended at
    /// `lookedUntil`, and `isSounding` says if the model hears keys down. `flush` looks at all sound not seen yet.
    mutating func shouldLook(heard: Int, lookedUntil: Int, isSounding: Bool, flush: Bool = false) -> Bool {
        let sinceLastLook = heard - lookedUntil
        // A look that ended `lookahead` after a strike read it already.
        strikes.removeAll { $0 <= lookedUntil - lookahead - 2 * Self.frame }
        guard sinceLastLook >= shortestHop else { return false }
        if flush { return true }
        // A strike can be read once it is `lookahead` old, and the model's frame after it is in the window too.
        let readable = heard - lookahead - 2 * Self.frame
        if listensForStrikes, let first = strikes.first, first <= readable {
            strikes.removeAll { $0 <= readable }
            return true
        }
        // Quiet, nothing sounding, and the second look has read past the start of the quiet: nothing left to hear.
        if skipsSilence, !isSounding, let quietSince, lookedUntil - secondLook > quietSince { return false }
        return heard - max(lookedUntil, skipsSilence ? soundSince : 0) >= restHop
    }
}
