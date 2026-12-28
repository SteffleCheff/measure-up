import Foundation

/// One change of the learner to the phrase starts. Kept apart from the suggestions, so it stays when a later
/// version of the app suggests other starts.
nonisolated struct PhraseEdit: Codable, Hashable, Sendable {
    /// The suggested start it changes, nil for a start the learner added.
    let suggested: Double?
    /// Where the learner has the start, nil for a removed one. The suggested beat again means confirmed.
    let beat: Double?
}

/// The starts of one song with the learner's edits on them. The first note is a start that the caller leaves alone.
nonisolated struct PhraseEditor: Sendable {
    struct Start: Equatable, Sendable {
        let beat: Double
        let isSure: Bool
        /// Confirmed, moved or added by the learner.
        let isYours: Bool
        /// The suggestion it came from, nil for an added start.
        let suggested: Double?
    }

    let suggestions: [PhraseStart]
    /// The beats a start can be on: each note or chord that is played, tied ones left out.
    let onsets: [Double]
    private(set) var edits: [PhraseEdit]
    private var history: [[PhraseEdit]] = []

    init(score: Score) {
        suggestions = score.phraseStarts()
        onsets = Set(score.events.filter { !$0.isTied }.map(\.start)).sorted()
        edits = score.phraseEdits ?? []
    }

    var starts: [Start] {
        let yours = edits.compactMap { edit in edit.beat.map { Start(beat: $0, isSure: true, isYours: true, suggested: edit.suggested) } }
        let taken = Set(yours.map(\.beat)), edited = Set(edits.compactMap(\.suggested))
        let others = suggestions.filter { !taken.contains($0.beat) && !edited.contains($0.beat) }
            .map { Start(beat: $0.beat, isSure: $0.isSure, isYours: false, suggested: $0.beat) }
        return (yours + others).sorted { $0.beat < $1.beat }
    }

    var canUndo: Bool { !history.isEmpty }
    var canRestoreAll: Bool { !edits.isEmpty }

    /// The onsets a line can stand on: those without a start, and the one of the start being moved.
    func places(moving start: Start? = nil) -> [Double] {
        let taken = Set(starts.map(\.beat).filter { $0 != start?.beat })
        return onsets.filter { !taken.contains($0) }
    }

    /// Whether the suggestion of this start still exists and no other start stands on it.
    func canRestore(_ start: Start) -> Bool {
        guard start.isYours, let suggested = start.suggested else { return false }
        return suggestions.contains { $0.beat == suggested } && !starts.contains { $0.beat == suggested && $0 != start }
    }

    /// Confirms the start where it is, or moves it.
    mutating func set(_ start: Start, to beat: Double) {
        change { $0 = Self.without(start, in: $0) + [PhraseEdit(suggested: start.suggested, beat: beat)] }
    }

    mutating func add(at beat: Double) {
        guard places().contains(beat) else { return }
        // On a removed suggestion it is that start again, not a second one.
        let removed = PhraseEdit(suggested: beat, beat: nil)
        change { edits in
            let suggested = edits.contains(removed) ? beat : nil
            edits.removeAll { $0 == removed }
            edits.append(PhraseEdit(suggested: suggested, beat: beat))
        }
    }

    mutating func remove(_ start: Start) {
        change { edits in
            edits = Self.without(start, in: edits)
            // Also at the beat it stood on, so a later version that suggests that beat does not bring it back.
            for beat in [start.suggested, start.beat].compactMap({ $0 }) where !edits.contains(where: { $0.suggested == beat }) {
                edits.append(PhraseEdit(suggested: beat, beat: nil))
            }
        }
    }

    mutating func restore(_ start: Start) {
        guard canRestore(start) else { return }
        change { $0 = Self.without(start, in: $0) }
    }

    mutating func restoreAll() {
        change { $0 = [] }
    }

    mutating func undo() {
        if let last = history.popLast() { edits = last }
    }

    private static func without(_ start: Start, in edits: [PhraseEdit]) -> [PhraseEdit] {
        edits.filter { edit in
            if let suggested = start.suggested { edit.suggested != suggested } else { edit.suggested != nil || edit.beat != start.beat }
        }
    }

    private mutating func change(_ apply: (inout [PhraseEdit]) -> Void) {
        let before = edits
        apply(&edits)
        if edits != before { history.append(before) }
    }
}

nonisolated extension Score {
    /// The phrase starts to use: the suggestions with the learner's edits. A start the learner set is sure.
    func finalPhraseStarts() -> [PhraseStart] {
        PhraseEditor(score: self).starts.map { PhraseStart(beat: $0.beat, isSure: $0.isSure) }
    }

    /// "Bar 16, beat 1", counted in the lower number of the time signature, so 6/8 has six beats.
    func location(ofBeat beat: Double) -> String {
        let bar = bar(atBeat: beat)
        let count = (beat - startBeat(ofBar: bar)) * Double(timeSignature(ofBar: bar)[1]) / 4 + 1
        return "Bar \(bar), beat \(count.formatted(.number.precision(.fractionLength(0...2))))"
    }
}
