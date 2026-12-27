import Foundation
import Testing
@testable import MeasureUp

struct ChordParsingTests {
    @Test(arguments: [
        ("C", 0, ChordQuality.major), ("F#m", 6, .minor), ("Bb", 10, .major), ("Dm7", 2, .minor7),
        ("Ebmaj7", 3, .major7), ("G7", 7, .dominant7), ("Bdim", 11, .diminished), ("Asus2", 9, .sus2),
        ("Dsus4", 2, .sus4), ("Fadd9", 5, .add9),
    ])
    func parses(name: String, root: Int, quality: ChordQuality) throws {
        let chord = try #require(Chord(name: name))
        #expect(chord.root == root)
        #expect(chord.quality == quality)
        #expect(chord.name == name)
    }

    @Test func parsesSlashChord() throws {
        let chord = try #require(Chord(name: "C/E"))
        #expect(chord.bass == 4)
        #expect(chord.name == "C/E")
        #expect(chord.midiNotes.first == 52)
    }

    @Test func readsAFourAsSus4() throws {
        let chord = try #require(Chord(name: "C4"))
        #expect(chord.quality == .sus4)
        #expect(chord.name == "Csus4")
    }

    @Test(arguments: ["", "H", "Cx", "C/", "C/H", "Cmaj13", "m"])
    func rejectsInvalid(name: String) {
        #expect(Chord(name: name) == nil)
    }
}

struct ChordRecognitionTests {
    @Test func rootPosition() {
        #expect(Chord.recognize([60, 64, 67])?.name == "C")
        #expect(Chord.recognize([57, 60, 64])?.name == "Am")
    }

    @Test func inversionsAndOctavesGiveSlashNames() {
        #expect(Chord.recognize([64, 67, 72])?.name == "C/E")
        #expect(Chord.recognize([43, 72, 76, 79, 84])?.name == "C/G")
    }

    @Test func seventhAndAdd9() {
        #expect(Chord.recognize([55, 59, 62, 65])?.name == "G7")
        #expect(Chord.recognize([53, 57, 60, 67])?.name == "Fadd9")
    }

    @Test func nothingOrNoise() {
        #expect(Chord.recognize([]) == nil)
        #expect(Chord.recognize([60, 61, 62]) == nil)
    }

    @Test func matchesAnyInversionAndOctave() throws {
        let am = try #require(Chord(name: "Am"))
        #expect(am.matches([60, 64, 69]))
        #expect(am.matches([45, 64, 72, 81]))
        #expect(!am.matches([60, 64, 67]))
    }
}

struct KeyTests {
    @Test func cMajorFamily() {
        let key = Key(tonic: 0, mode: .major)
        #expect(key.diatonicChords.map(\.name) == ["C", "Dm", "Em", "F", "G", "Am", "Bdim"])
        #expect(key.numerals == ["I", "ii", "iii", "IV", "V", "vi", "vii°"])
    }

    @Test func flatKeysUseFlatNames() throws {
        let key = try #require(Key(name: "Bb"))
        #expect(key.diatonicChords.map(\.name) == ["Bb", "Cm", "Dm", "Eb", "F", "Gm", "Adim"])
    }

    @Test func numberSystem() throws {
        let key = try #require(Key(name: "G"))
        #expect([1, 5, 6, 4].map { key.chord(degree: $0).name } == ["G", "D", "Em", "C"])
        #expect(key.numeral(for: Chord(name: "Em")!) == "vi")
        #expect(key.numeral(for: Chord(name: "Fm")!) == nil)
    }

    @Test func minorKey() throws {
        let key = try #require(Key(name: "Am"))
        #expect(key.diatonicChords.map(\.name) == ["Am", "Bdim", "C", "Dm", "Em", "F", "G"])
        #expect(key.numerals.first == "i")
    }
}
