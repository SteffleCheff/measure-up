import Foundation

/// Where the parts of a chord stand around its stem, in staff spaces from the middle of its column.
nonisolated extension ScoreNotation {
    /// Two notes a second apart cannot share a side of the stem, so the upper one moves to the other side.
    static func headOffsets(steps: [Int], stemUp: Bool) -> [Double] {
        var offsets: [Double] = []
        for (index, step) in steps.enumerated() {
            let isShifted = index > 0 && step - steps[index - 1] == 1 && offsets[index - 1] == 0
            offsets.append(isShifted ? (stemUp ? 1.2 : -1.2) : 0)
        }
        return offsets
    }

    /// The column of each sign before a chord, 0 next to the heads. Signs less than six steps apart never share a column.
    static func signColumns(of notes: [WrittenNote]) -> [Int?] {
        var columns: [Int?] = []
        for note in notes {
            let near = zip(notes, columns).filter { note.step - $0.0.step < 6 }.compactMap(\.1)
            columns.append(note.accidental == nil ? nil : (0...).first { !near.contains($0) })
        }
        return columns
    }

    /// The space each dot of a chord stands in. The dot of a note on a line moves to the space above, or below in the lower voice
    /// and where the space above has a dot already.
    static func dotSteps(of steps: [Int], isLowerVoice: Bool) -> [Int] {
        var taken = Set(steps.filter { !$0.isMultiple(of: 2) })
        let dots = steps.reversed().map { step in
            guard step.isMultiple(of: 2) else { return step }
            let first = isLowerVoice ? step - 1 : step + 1, second = isLowerVoice ? step + 1 : step - 1
            let dot = taken.contains(first) && !taken.contains(second) ? second : first
            taken.insert(dot)
            return dot
        }
        return dots.reversed()
    }
}

nonisolated extension ScoreLayout {
    /// An event of the score as it is drawn, with its notes from low to high.
    struct Shown {
        var event: ScoreEvent
        var notes: [ScoreNotation.WrittenNote]
        /// Which of the notes go on from the ones before.
        var held: [Bool]
        /// The keys stay down after the written length, shown by a short open tie.
        var rings = false

        init(event: ScoreEvent, notes: [ScoreNotation.WrittenNote]) {
            self.event = event
            self.notes = notes
            held = notes.map { _ in event.isTied }
        }
    }

    /// Writes a chord that is built up note by note, as a fast roll, with each note once: the score holds every key in a voice of
    /// its own, and drawn like that the voices cover each other. `goesOn` tells whether a note of an event is tied to a later one.
    /// `notes` are of one hand on one staff in one bar, in the order they start. Other bars come back as they are.
    static func readable(_ notes: [Shown], goesOn: (Int, ScoreEvent) -> Bool) -> [Shown] {
        // The held notes under a new short one say nothing new: the tie of the first one reaches the chord at the end.
        let struck = notes.filter { note in
            guard note.event.isTied, note.event.beats < 0.5 else { return true }
            return !notes.contains { !$0.event.isTied && $0.event.start == note.event.start && $0.event.beats == note.event.beats }
                || !note.event.midi.allSatisfy { goesOn($0, note.event) }
        }
        let rolled = withoutStairs(struck)
        let merged = withHeldNotesInTheirChords(rolled)
        if merged.count < notes.count || merged.contains(where: \.rings), zip(merged, merged.dropFirst()).allSatisfy({ $0.event.end <= $1.event.start }) {
            return merged.map { note in
                var note = note
                note.event = note.event.with(voice: nil)
                return note
            }
        }
        return rolled
    }

    /// Three or more notes that start one after the other and end together get the length up to the next one.
    private static func withoutStairs(_ notes: [Shown]) -> [Shown] {
        var notes = notes, first = 0
        while first < notes.count {
            var last = first
            while last + 1 < notes.count, notes[last + 1].event.start > notes[last].event.start, notes[last + 1].event.end == notes[first].event.end { last += 1 }
            let gaps = (first..<last).map { notes[$0 + 1].event.start - notes[$0].event.start }
            if last - first >= 2, notes[first].event.beats <= 1, gaps.allSatisfy({ gap in WrittenLength.lengths.contains { abs($0 - gap) < BeatGrid.tolerance } }) {
                for (index, gap) in zip(first..<last, gaps) {
                    notes[index].event = notes[index].event.with(beats: gap, voice: notes[last].event.voice)
                    notes[index].rings = true
                }
            }
            first = last + 1
        }
        return notes
    }

    /// Joins the held and the new notes of a chord, which are two events in the score. Two full chords stay apart, one to be held
    /// and one to be played.
    private static func withHeldNotesInTheirChords(_ notes: [Shown]) -> [Shown] {
        notes.reduce(into: []) { result, note in
            guard let last = result.last, last.event.start == note.event.start, last.event.beats == note.event.beats, last.event.isTied != note.event.isTied,
                  min(last.notes.count, note.notes.count) == 1 else {
                result.append(note)
                return
            }
            let parts = [last, note].flatMap { part in zip(part.event.midi.sorted(), zip(part.notes, part.held)).map { (midi: $0, note: $1.0, isHeld: $1.1) } }
                .sorted { $0.midi < $1.midi }
            let event = ScoreEvent(start: note.event.start, beats: note.event.beats, midi: parts.map(\.midi), hand: note.event.hand,
                                   finger: last.event.finger ?? note.event.finger, voice: last.event.voice, tuplet: note.event.tuplet, staff: note.event.staff)
            result[result.count - 1] = Shown(event: event, notes: parts.map(\.note))
            result[result.count - 1].held = parts.map(\.isHeld)
        }
    }
}

private nonisolated extension ScoreEvent {
    func with(beats: Double? = nil, voice: Int?) -> ScoreEvent {
        ScoreEvent(start: start, beats: beats ?? self.beats, midi: midi, hand: hand, finger: finger, tie: tie, voice: voice, tuplet: beats == nil ? tuplet : nil,
                   staff: staff, names: names)
    }
}
