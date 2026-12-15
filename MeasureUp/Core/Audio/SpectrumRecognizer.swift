import Accelerate
import Foundation

/// Finds the notes in one window of microphone samples, also several at once (a chord, or both hands), without a model.
/// Each candidate note sums the strength of its overtones. The strongest note wins, its overtones leave the
/// spectrum, and the search repeats (Klapuri, "Multiple fundamental frequency estimation by summing harmonic amplitudes", 2006).
/// It looks at a twelfth of a second at a time, so it hears a key sooner than `NoteRecognizer`, but it is easier to fool.
nonisolated struct Pitch {
    static let windowSize = 4096
    /// Zeros after the window place the spectrum's bins closer together.
    private static let spectrumSize = 4 * windowSize
    /// G1 to C8.
    private static let candidates = Array(28...108)
    private static let partials = 12
    private static let mostNotes = 8
    /// Half the width of a peak in bins: a Hann window spreads it over two bins each side, times the zeros.
    private static let peakWidth = 2 * spectrumSize / windowSize
    /// A note counts when it is at least this strong next to the strongest note.
    private static let quietestNote: Float = 0.3
    private static let lowerOctave: Float = 0.25

    private let dft: vDSP.DFT<Float>
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: windowSize, isHalfWindow: false)
    /// For each candidate, the bins where each of its overtones can be.
    private let partialBins: [[ClosedRange<Int>]]
    private let weights: [[Float]]

    init(sampleRate: Double) {
        dft = vDSP.DFT(count: Self.spectrumSize, direction: .forward, transformType: .complexComplex, ofType: Float.self)!
        let binWidth = sampleRate / Double(Self.spectrumSize)
        let lastBin = Self.spectrumSize / 2 - 1
        partialBins = Self.candidates.map { note in
            let fundamental = Note.frequency(note)
            return (1...Self.partials).compactMap { partial in
                // Piano strings are stiff, so their overtones sit a little above whole multiples.
                let frequency = fundamental * Double(partial) * (1 + 0.0002 * Double(partial * partial)).squareRoot()
                let low = Int(frequency * pow(2, -0.4 / 12) / binWidth), high = Int(frequency * pow(2, 0.4 / 12) / binWidth) + 1
                return high < lastBin ? low...high : nil
            }
        }
        // Low overtones count more, so a note does not win only with the overtones of other notes.
        weights = Self.candidates.map { note in
            let fundamental = Float(Note.frequency(note))
            return (1...Self.partials).map { (fundamental + 52) / (Float($0) * fundamental + 320) }
        }
    }

    /// The notes in `samples` (`windowSize` long) with how strong each one is.
    func notes(in samples: [Float]) -> [Int: Float] {
        var spectrum = spectrum(of: samples)
        // Noise has no peaks, so its notes are no stronger than a flat spectrum.
        let flatStrength = vDSP.mean(spectrum) * 6
        var found: [Int: Float] = [:]
        var strongest: Float = 0
        while found.count < Self.mostNotes {
            var (index, strength) = Self.candidates.indices
                .filter { found[Self.candidates[$0]] == nil }
                .map { ($0, strength(of: $0, in: spectrum)) }
                .max { $0.1 < $1.1 }!
            // Every overtone of a C4 is also one of a C3. When the C3's own lowest tone is there too, it is the C3.
            if index >= 12, found[Self.candidates[index - 12]] == nil,
               peaks(of: index - 12, in: spectrum)[0].amplitude > peaks(of: index, in: spectrum)[0].amplitude * Self.lowerOctave {
                index -= 12
                strength = self.strength(of: index, in: spectrum)
            }
            guard strength > flatStrength, strength >= strongest * Self.quietestNote else { break }
            strongest = max(strongest, strength)
            found[Self.candidates[index]] = strength
            remove(index, from: &spectrum)
        }
        return found
    }

    private func spectrum(of samples: [Float]) -> [Float] {
        let real = vDSP.multiply(samples, window) + [Float](repeating: 0, count: Self.spectrumSize - Self.windowSize)
        let (outReal, outImaginary) = dft.transform(inputReal: real, inputImaginary: [Float](repeating: 0, count: Self.spectrumSize))
        // The square root keeps quiet overtones in play next to a loud fundamental.
        return vForce.sqrt(vDSP.hypot(outReal[..<(Self.spectrumSize / 2)], outImaginary[..<(Self.spectrumSize / 2)]))
    }

    /// The peak of each overtone of the note: its bin and its height, or 0 when there is no peak in place.
    /// A slope of a neighbouring note's peak does not count.
    private func peaks(of index: Int, in spectrum: [Float]) -> [(bin: Int, amplitude: Float)] {
        partialBins[index].map { bins in
            let bin = bins.max { spectrum[$0] < spectrum[$1] }!
            let isPeak = spectrum[bin] >= spectrum[bin - 1] && spectrum[bin] >= spectrum[bin + 1]
            return (bin, isPeak ? spectrum[bin] : 0)
        }
    }

    private func strength(of index: Int, in spectrum: [Float]) -> Float {
        vDSP.dot(peaks(of: index, in: spectrum).map(\.amplitude), Array(weights[index].prefix(partialBins[index].count)))
    }

    /// Takes the note's overtones out of the spectrum. An overtone much stronger than its neighbours
    /// is shared with another note (a C4 and C5 share every second one), so only the neighbours' share leaves.
    private func remove(_ index: Int, from spectrum: inout [Float]) {
        let peaks = peaks(of: index, in: spectrum)
        for (partial, peak) in peaks.enumerated() where peak.amplitude > 0 {
            let neighbours = peaks[max(0, partial - 1)...min(peaks.count - 1, partial + 1)].map(\.amplitude)
            let share = min(1, neighbours.reduce(0, +) / Float(neighbours.count) / peak.amplitude)
            // The window spreads a peak over its neighbouring bins.
            for bin in max(0, peak.bin - Self.peakWidth)...min(spectrum.count - 1, peak.bin + Self.peakWidth) { spectrum[bin] *= 1 - share }
        }
    }
}

/// Turns the notes of each window into note-ons and note-offs.
/// A note counts when it is struck: it jumps in strength and then `windowsToCount` windows hear it soon after.
/// So a glitch, or a held note that comes back after a quiet moment, does not count. It ends once two windows in a row miss it.
nonisolated struct NoteTracker {
    typealias Event = NoteRecognizer.Event

    /// Below this loudness (RMS) the microphone hears silence.
    static let silence: Float = 0.005
    /// A note grows over a few windows while its start moves into them, which is not a new strike.
    static let shortestRepeat: TimeInterval = 0.1
    /// The start of a note is a short noise that sounds like many notes, so a struck note counts once
    /// this many windows heard it within `countWithin` seconds.
    static let windowsToCount = 3
    static let countWithin: TimeInterval = 0.25

    private(set) var current: Set<Int> = []
    /// Per note, the lowest strength since it last jumped, and when it was last struck.
    private var quietest: [Int: Float] = [:]
    private var struckAt: [Int: Date] = [:]
    /// Struck notes not counted yet, with how many windows heard them since the strike.
    private var heardSinceStrike: [Int: Int] = [:]
    /// Held notes the last window did not hear.
    private var missed: Set<Int> = []

    mutating func update(notes: [Int: Float], level: Float, at time: Date) -> [Event] {
        guard level >= Self.silence else {
            defer { self = NoteTracker() }
            return current.sorted().map { .off($0) }
        }
        var events: [Event] = []
        for note in current.subtracting(notes.keys).sorted() where !missed.insert(note).inserted {
            current.remove(note)
            missed.remove(note)
            events.append(.off(note))
        }

        for (note, strength) in notes.sorted(by: { $0.key < $1.key }) {
            missed.remove(note)
            if strength > (quietest[note] ?? 0) * 2 {
                quietest[note] = strength
                if struckAt[note].map({ time.timeIntervalSince($0) >= Self.shortestRepeat }) ?? true {
                    struckAt[note] = time
                    heardSinceStrike[note] = 0
                }
            } else {
                quietest[note] = min(quietest[note] ?? strength, strength)
            }
            guard let heard = heardSinceStrike[note], let struck = struckAt[note] else { continue }
            if time.timeIntervalSince(struck) > Self.countWithin {
                heardSinceStrike[note] = nil
            } else if heard + 1 < Self.windowsToCount {
                heardSinceStrike[note] = heard + 1
            } else {
                heardSinceStrike[note] = nil
                if current.contains(note) { events.append(.off(note)) }
                current.insert(note)
                events.append(.on(note, at: struck))
            }
        }
        return events
    }
}
