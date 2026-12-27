nonisolated struct Key: Hashable, Sendable {
    enum Mode: Sendable { case major, minor }

    let tonic: Int
    let mode: Mode
    /// F# major and C# major sound like Gb and Db, but are written with sharps. True only when the name asks for it.
    private(set) var isWrittenInSharps = false

    static func == (a: Key, b: Key) -> Bool { a.tonic == b.tonic && a.mode == b.mode }

    func hash(into hasher: inout Hasher) {
        hasher.combine(tonic)
        hasher.combine(mode)
    }

    init(tonic: Int, mode: Mode) {
        self.tonic = Note.pitchClass(tonic)
        self.mode = mode
    }

    /// "C", "Bb", "F#m", "Am".
    init?(name: String) {
        let isMinor = name.hasSuffix("m")
        guard let tonic = Note.pitchClass(named: isMinor ? name.dropLast() : Substring(name)) else { return nil }
        self.init(tonic: tonic, mode: isMinor ? .minor : .major)
        isWrittenInSharps = ["F#", "C#", "D#m", "A#m"].contains(name)
    }

    static let allMajor = (0..<12).map { Key(tonic: $0, mode: .major) }
    static let allMinor = (0..<12).map { Key(tonic: $0, mode: .minor) }

    var usesFlats: Bool {
        let relativeMajor = mode == .major ? tonic : Note.pitchClass(tonic + 3)
        return !isWrittenInSharps && [5, 10, 3, 8, 1, 6].contains(relativeMajor)
    }

    var name: String { Note.name(pitchClass: tonic, flats: usesFlats) + (mode == .minor ? "m" : "") }

    var scale: [Int] {
        let steps = mode == .major ? [0, 2, 4, 5, 7, 9, 11] : [0, 2, 3, 5, 7, 8, 10]
        return steps.map { Note.pitchClass(tonic + $0) }
    }

    /// The seven triads built on the scale degrees: the chord family of this key.
    var diatonicChords: [Chord] {
        let scale = scale
        return scale.indices.map { degree in
            let third = Note.pitchClass(scale[(degree + 2) % 7] - scale[degree])
            let fifth = Note.pitchClass(scale[(degree + 4) % 7] - scale[degree])
            let quality: ChordQuality = switch (third, fifth) {
            case (4, _): .major
            case (3, 6): .diminished
            default: .minor
            }
            return Chord(root: scale[degree], quality: quality, flats: usesFlats)
        }
    }

    /// Degree 1-7 ("number system": 1-4-5-6).
    func chord(degree: Int) -> Chord { diatonicChords[(degree - 1) % 7] }

    /// Roman numeral like "I", "vi", "vii°" for a chord in this key, or nil if it is not diatonic.
    func numeral(for chord: Chord) -> String? {
        guard let index = diatonicChords.firstIndex(where: { $0.root == chord.root && $0.quality == chord.quality }) else { return nil }
        return Self.numeral(degree: index + 1, quality: chord.quality)
    }

    var numerals: [String] {
        diatonicChords.enumerated().map { Self.numeral(degree: $0.offset + 1, quality: $0.element.quality) }
    }

    static func numeral(degree: Int, quality: ChordQuality) -> String {
        let roman = ["I", "II", "III", "IV", "V", "VI", "VII"][degree - 1]
        return switch quality {
        case .major: roman
        case .diminished: roman.lowercased() + "°"
        case .dominant7: roman + "7"
        default: roman.lowercased()
        }
    }
}
