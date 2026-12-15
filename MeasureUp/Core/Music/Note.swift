import Foundation

nonisolated enum Note {
    static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    static let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
    static let middleC = 60

    static func pitchClass(_ midi: Int) -> Int { ((midi % 12) + 12) % 12 }

    static func isBlack(_ midi: Int) -> Bool { [1, 3, 6, 8, 10].contains(pitchClass(midi)) }

    static func name(pitchClass: Int, flats: Bool = false) -> String {
        (flats ? flatNames : sharpNames)[Self.pitchClass(pitchClass)]
    }

    /// "C4" for 60, scientific pitch notation.
    static func name(_ midi: Int, flats: Bool = false) -> String {
        name(pitchClass: midi, flats: flats) + String(midi / 12 - 1)
    }

    /// Accepts "C", "F#", "Bb", "E#" etc. Returns the pitch class 0-11.
    static func pitchClass(named name: Substring) -> Int? {
        guard let letter = name.first, let base = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][String(letter)]
        else { return nil }
        var value = base
        for accidental in name.dropFirst() {
            switch accidental {
            case "#", "♯": value += 1
            case "b", "♭": value -= 1
            default: return nil
            }
        }
        return pitchClass(value)
    }

    static func frequency(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }
}

import Foundation
