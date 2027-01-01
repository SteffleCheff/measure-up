import Foundation

/// The keys of one try at a moment, from MIDI or the on-screen keys, to show on the sheet and to say in VoiceOver.
/// It only watches. `ScoreFollower` alone decides what counts.
struct PlayedKeys: Hashable {
    /// The moment the keys were played at, also after the cursor has moved on.
    let moment: ScoreMoment
    /// Each pitch once, with the time it last went down.
    private(set) var strikes: [Int: Date] = [:]
    private(set) var lastStrike = Date.distantPast
    private var lastWrongStrike: Date?
    private(set) var isComplete = false

    var matched: Set<Int> { moment.notes.intersection(strikes.keys) }
    var extras: Set<Int> { Set(strikes.keys).subtracting(moment.notes) }

    /// The picture after a key went down at `moment`. `completed` says that the follower moved on with this key.
    static func after(_ noteOn: NoteInput.NoteOn, at moment: ScoreMoment, completed: Bool, previous: PlayedKeys?) -> PlayedKeys {
        var keys = previous ?? PlayedKeys(moment: moment)
        // A key of the chord just completed, struck again, keeps its rings, as the teacher counts no mistake either.
        // A key that is due now is not a repeat.
        if keys.isComplete, keys.moment.notes.count > 1, keys.moment.notes.contains(noteOn.note), !moment.notes.contains(noteOn.note),
           (noteOn.time.timeIntervalSince(keys.lastStrike) * 1000).rounded() <= Double(PassageTeacher.repeatWindow) {
            keys.lastStrike = noteOn.time
            return keys
        }
        // A wrong key resets the chord, so a key after the follower's lockout starts a new try.
        let isAfterSlip = keys.lastWrongStrike.map { noteOn.time.timeIntervalSince($0) >= ScoreFollower.wrongNoteLockout } ?? false
        if keys.moment != moment || keys.isComplete || isAfterSlip { keys = PlayedKeys(moment: moment) }
        // Keys that no longer count for the chord: let go, and too long ago.
        if keys.lastWrongStrike == nil {
            keys.strikes = keys.strikes.filter { noteOn.held.contains($0.key) || noteOn.time.timeIntervalSince($0.value) <= ScoreFollower.chordWindow }
        }
        keys.strikes[noteOn.note] = noteOn.time
        keys.lastStrike = noteOn.time
        if !moment.notes.contains(noteOn.note) { keys.lastWrongStrike = noteOn.time }
        keys.isComplete = completed
        return keys
    }

    /// One short flash. A new cursor position must never inherit the previous mistake.
    struct Flash {
        let strike: NoteInput.NoteOn
        let beat: Double
        let onSheet: Bool

        init?(strike: NoteInput.NoteOn, at moment: ScoreMoment, after previous: ScoreMoment?, inTime: Bool, heardSeveral: Bool) {
            let red = PlayedKeys.redNote(strike.note, inTime: inTime, microphone: strike.source == .microphone,
                                         heardSeveral: heardSeveral, due: moment, before: previous)
            guard red.keyboard else { return nil }
            self.strike = strike
            beat = moment.start
            onSheet = red.sheet
        }

        func note(at cursor: Double?) -> Int? { cursor == beat ? strike.note : nil }
    }

    /// A second pitch discredits the first microphone guess even if the follower accepts the second.
    struct Feedback {
        var flash: Flash?
        private var lastHeard = Date.distantPast

        mutating func heardSeveral(_ strike: NoteInput.NoteOn) -> Bool {
            guard strike.source == .microphone else { return false }
            // Pitches reported less than a tenth of a second apart may be one chord or noise.
            let several = strike.time.timeIntervalSince(lastHeard) < 0.1
            lastHeard = strike.time
            if several && flash?.strike.source == .microphone { flash = nil }
            return several
        }
    }

    /// Only a single, unambiguous microphone pitch can flash. In time MIDI and screen keys
    /// still flash on the keyboard when the sheet cannot place them against one note.
    static func redNote(_ note: Int, inTime: Bool, microphone: Bool, heardSeveral: Bool,
                        due: ScoreMoment?, before: ScoreMoment?) -> (keyboard: Bool, sheet: Bool) {
        let isLate = before.map { $0.notes.count > 1 && $0.notes.contains(note) } ?? false
        let single = due?.notes.count == 1 && !isLate
        if microphone {
            let show = single && !heardSeveral
            return (show, show)
        }
        return (inTime, inTime && single)
    }

    /// What VoiceOver says once the keys pause, the pitches low to high, spelled as they are on the sheet.
    func announcement(in score: Score) -> String {
        let matched = names(matched.sorted(), in: score), extras = names(extras.sorted(), in: score)
        if isComplete { return "Played \(matched.joined(separator: ", ")). Correct." }
        var sentences: [String] = []
        if !matched.isEmpty { sentences.append("\(matched.formatted(.list(type: .and).locale(Self.english))) \(matched.count == 1 ? "matches" : "match").") }
        if !extras.isEmpty {
            sentences.append("\(extras.formatted(.list(type: .and).locale(Self.english))) extra.")
            // With some notes right, say that they do not count on their own.
            if !matched.isEmpty { sentences.append(moment.notes.count > 1 ? "Try the whole chord again." : "Try again.") }
        }
        return sentences.joined(separator: " ")
    }

    private static let english = Locale(identifier: "en_US")

    /// "F sharp four".
    private func names(_ notes: [Int], in score: Score) -> [String] {
        let key = score.keySignature(ofBar: score.bar(atBeat: moment.start))
        let chord = score.chords?.last { $0.start <= moment.start }?.name
        let numbers = NumberFormatter()
        numbers.locale = Self.english
        numbers.numberStyle = .spellOut
        return notes.map { midi in
            let written = moment.events.lazy.compactMap { event -> String? in
                guard let names = event.names, names.count == event.midi.count, let index = event.midi.firstIndex(of: midi) else { return nil }
                return names[index]
            }.first
            let (diatonic, alteration) = written.flatMap { ScoreNotation.spelling(of: midi, named: $0) }
                ?? ScoreNotation.spelling(of: midi, in: key, chord: moment.notes.contains(midi) ? chord : nil)
            let sign = ["double flat ", "flat ", "", "sharp ", "double sharp "][min(max(alteration, -2), 2) + 2]
            return "\(Array("CDEFGAB")[diatonic % 7]) \(sign)\(numbers.string(from: (diatonic / 7 - 1) as NSNumber) ?? "")"
        }
    }
}
