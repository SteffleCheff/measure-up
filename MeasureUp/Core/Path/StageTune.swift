import Foundation

/// The famous tune of a stage. It has one note for each thing of the stage, and each thing learned fills in one more.
struct StageTune {
    let title: String
    let phrase: Phrase

    /// The notes, like "F#4", in the order they are played.
    var names: [Substring] {
        phrase.right.split(separator: " ").compactMap { $0.prefixMatch(of: #/[A-G][#b]?\d/#)?.output }
    }

    /// Where each note sits on a treble staff: 0 is the bottom line, 8 the top line. The tune moves by whole octaves so
    /// that it stays near the staff.
    var steps: [Int] {
        let steps = names.compactMap { name -> Int? in
            guard let letter = "CDEFGAB".firstIndex(of: name.first!), let octave = name.last?.wholeNumberValue else { return nil }
            return octave * 7 + "CDEFGAB".distance(from: "CDEFGAB".startIndex, to: letter) - 30
        }
        guard !steps.isEmpty else { return [] }
        // From the middle line. As long as the middle of the tune is on the staff, it stays where it is written.
        let distance = Double(steps.reduce(0, +)) / Double(steps.count) - 4
        let octaves = abs(distance) <= 4.5 ? 0 : Int((distance / 7).rounded())
        return steps.map { $0 - octaves * 7 }
    }

    func score(stage: Int) -> Score { phrase.score(id: "stage-tune-\(stage)", title: title) }

    /// By stage. Stages 7 and 8 have goals in place of things, so they have no tune.
    static let all: [Int: StageTune] = [
        1: StageTune(title: "Ode to Joy", phrase: Phrase(key: "C", timeSignature: [4, 4], tempo: 100, right:
            "E4 E4 F4 G4 G4 F4 E4 D4 C4 C4 D4 E4 E4q. D4e D4h E4")),
        2: StageTune(title: "Minuet in G", phrase: Phrase(key: "G", timeSignature: [3, 4], tempo: 100, right:
            "D5 G4e A4e B4e C5e D5 G4 G4 E5 C5e D5e E5e F#5e G5 G4 G4 C5 D5e C5e")),
        3: StageTune(title: "Bach's Prelude in C", phrase: Phrase(key: "C", timeSignature: [4, 4], tempo: 60, right:
            "C4s E4s G4s C5s E5s G4s C5s E5s C4s E4s G4s C5s E5s G4s C5s E5s C4s D4s A4s D5s F5s")),
        4: StageTune(title: "Für Elise", phrase: Phrase(key: "Am", timeSignature: [3, 8], tempo: 72, right:
            "E5s D#5s E5s D#5s E5s B4s D5s C5s A4e. C4s E4s A4s B4e. E4s G#4s B4s C5e. E4s E5s D#5s E5s D#5s E5s B4s D5s")),
        5: StageTune(title: "Chopin's Nocturne", phrase: Phrase(key: "Eb", timeSignature: [12, 8], tempo: 66, right:
            "Bb4e G5h F5e G5e F5q. Eb5 Bb4e G5 C5e C6 G5e Bb5q. Ab5 G5e F5q. G5 D5e Eb5q. C5q. Bb4e D6e")),
        6: StageTune(title: "Turkish March", phrase: Phrase(key: "Am", timeSignature: [2, 4], tempo: 120, right:
            "B4s A4s G#4s A4s C5 D5s C5s B4s C5s E5 F5s E5s D#5s E5s B5s A5s G#5s A5s")),
    ]
}
