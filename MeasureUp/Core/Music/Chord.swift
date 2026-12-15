import Foundation

nonisolated enum ChordQuality: String, CaseIterable, Sendable {
    case major, minor, dominant7, major7, minor7, diminished, sus2, sus4, add9

    var suffix: String {
        switch self {
        case .major: ""
        case .minor: "m"
        case .dominant7: "7"
        case .major7: "maj7"
        case .minor7: "m7"
        case .diminished: "dim"
        case .sus2: "sus2"
        case .sus4: "sus4"
        case .add9: "add9"
        }
    }

    var intervals: [Int] {
        switch self {
        case .major: [0, 4, 7]
        case .minor: [0, 3, 7]
        case .dominant7: [0, 4, 7, 10]
        case .major7: [0, 4, 7, 11]
        case .minor7: [0, 3, 7, 10]
        case .diminished: [0, 3, 6]
        case .sus2: [0, 2, 7]
        case .sus4: [0, 5, 7]
        case .add9: [0, 4, 7, 14]
        }
    }
}

nonisolated struct Chord: Hashable, Sendable {
    let root: Int
    let quality: ChordQuality
    var bass: Int?
    var flats = false

    init(root: Int, quality: ChordQuality, bass: Int? = nil, flats: Bool = false) {
        self.root = Note.pitchClass(root)
        self.quality = quality
        self.bass = bass.map(Note.pitchClass)
        self.flats = flats
    }

    /// Parses names like "C", "F#m", "Bbmaj7", "Dm7", "Bdim", "Csus4", "C4", "Fadd9", "C/E".
    init?(name: String) {
        let parts = name.trimmingCharacters(in: .whitespaces).split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let symbol = parts.first, !symbol.isEmpty else { return nil }
        let rootLength = symbol.dropFirst().prefix { $0 == "#" || $0 == "b" || $0 == "♯" || $0 == "♭" }.count + 1
        guard let root = Note.pitchClass(named: symbol.prefix(rootLength)) else { return nil }
        let suffix = String(symbol.dropFirst(rootLength))
        // Some lead sheets write a sus4 chord as "C4".
        guard let quality = suffix == "4" ? .sus4 : ChordQuality.allCases.first(where: { $0.suffix == suffix }) else { return nil }
        var bass: Int?
        if parts.count == 2 {
            guard let parsed = Note.pitchClass(named: parts[1]) else { return nil }
            bass = parsed
        }
        self.init(root: root, quality: quality, bass: bass, flats: symbol.contains("b") || symbol.contains("♭"))
    }

    var name: String {
        let rootName = Note.name(pitchClass: root, flats: flats) + quality.suffix
        guard let bass, bass != root else { return rootName }
        return rootName + "/" + Note.name(pitchClass: bass, flats: flats)
    }

    var pitchClasses: Set<Int> { Set(quality.intervals.map { Note.pitchClass(root + $0) }) }

    /// A close voicing around middle C, with the slash bass an octave below.
    var midiNotes: [Int] {
        let rootNote = Note.middleC + root
        let chord = quality.intervals.map { rootNote + $0 }
        guard let bass, bass != root else { return chord }
        return [Note.middleC - 12 + bass] + chord
    }

    /// True when the played notes contain exactly this chord's pitch classes, in any inversion or octave.
    func matches(_ notes: Set<Int>) -> Bool {
        Set(notes.map(Note.pitchClass)) == pitchClasses
    }

    /// Names the chord in a set of pressed MIDI notes. The lowest note becomes the slash bass.
    static func recognize(_ notes: Set<Int>) -> Chord? {
        guard let lowest = notes.min() else { return nil }
        let played = Set(notes.map(Note.pitchClass))
        let bass = Note.pitchClass(lowest)
        let candidates = played.flatMap { root in
            ChordQuality.allCases.map { Chord(root: root, quality: $0, bass: bass) }
        }.filter { $0.pitchClasses == played }
        return candidates.first { $0.root == bass } ?? candidates.min { $0.root < $1.root }
    }
}

import Foundation
