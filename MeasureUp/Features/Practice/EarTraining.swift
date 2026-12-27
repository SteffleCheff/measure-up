import Foundation

struct EarQuestion: Equatable {
    let prompt: String
    /// Played one group after another. A group with several notes is a chord, an empty one a pause.
    let sound: [[Int]]
    let choices: [String]
    let answer: String
    /// To play back: the notes. Empty when the answer is a choice.
    var melody: [Int] = []
    /// How long each group sounds.
    var seconds = 0.9
    /// What to listen for, shown after the first wrong answer. The sound then plays again.
    var hint: String? = nil
    /// The choices as the report of the round names them, like "the fourths". A choice without a name is only counted.
    var reportNames: [String: String]? = nil

    func reportName(of choice: String) -> String? { reportNames == nil ? choice : reportNames?[choice] }
}

enum EarTraining {
    static let modes = ["Intervals", "Major or minor", "Which chord?", "Echo 3 notes", "Home note", "Echo 4 notes", "Up, down or same",
                        "Seconds and thirds", "Echo 5 notes", "Fourths and fifths", "Sixths and octaves", "Finished or waiting", "Echo a melody",
                        "Same key or new", "Echo the lower part", "Three chords", "Echo the lowest of three"]
    static let intervals = [("Major 2nd", 2), ("Minor 3rd", 3), ("Major 3rd", 4), ("Perfect 4th", 5), ("Perfect 5th", 7), ("Octave", 12)]
    static let familyDegrees = [1, 4, 5, 6]

    static func question(mode: Int) -> EarQuestion {
        switch mode {
        case 0:
            let root = Int.random(in: 55...67)
            let (name, semitones) = intervals.randomElement()!
            let others = intervals.map(\.0).filter { $0 != name }.shuffled().prefix(3)
            return EarQuestion(prompt: "Which interval is this?", sound: [[root], [root + semitones]],
                               choices: ([name] + others).shuffled(), answer: name)
        case 1:
            let quality: ChordQuality = Bool.random() ? .major : .minor
            let chord = Chord(root: Int.random(in: 0..<12), quality: quality)
            return EarQuestion(prompt: "Is this chord major or minor?", sound: [chord.midiNotes],
                               choices: ["Major", "Minor"], answer: quality == .major ? "Major" : "Minor")
        case 2:
            let key = Key.allMajor.randomElement()!
            let degree = familyDegrees.randomElement()!
            return EarQuestion(prompt: "First you hear I, the home chord. Which chord comes next?",
                               sound: [key.chord(degree: 1).midiNotes, key.chord(degree: degree).midiNotes],
                               choices: familyDegrees.map { key.numerals[$0 - 1] }, answer: key.numerals[degree - 1])
        case 4: return homeNote()
        case 5: return echo(melody(length: 4, highest: 4, leap: 2), "Listen to all 4 notes, then play them.")
        case 6: return upDownSame()
        case 7: return interval([.second, .third], hint: "A second goes to the next note. A third skips one.")
        case 8: return echo(melody(length: 5, highest: 7, leap: 3), "Listen to all 5 notes, then play them.")
        case 9: return interval([.third, .fourth, .fifth], hint: "Sing up from the low note, step by step, and count.")
        case 10: return interval([.fifth, .sixth, .octave], hint: "An octave is the same note again. A sixth stops short of it.")
        case 11: return cadence()
        case 12: return echo(melody(length: 8, highest: 7, leap: 3, key: melodyKeys.randomElement()!), "Listen to the melody, then play it.")
        case 13: return keyChange()
        case 14: return lowestPart(voices: 2)
        case 15: return threeChords()
        case 16: return lowestPart(voices: 3)
        default:
            let melody = echoMelody()
            return EarQuestion(prompt: "Listen, then play the same 3 notes.", sound: melody.map { [$0] },
                               choices: [], answer: "", melody: melody, seconds: 0.6)
        }
    }

    /// Three different neighbouring notes from the C major scale, starting on middle C, E or G.
    static func echoMelody() -> [Int] {
        let scale = [60, 62, 64, 65, 67, 69, 71, 72]
        var index = [0, 2, 4].randomElement()!
        var melody = [scale[index]]
        while melody.count < 3 {
            let next = index + [-2, -1, 1, 2].randomElement()!
            guard scale.indices.contains(next) else { continue }
            index = next
            melody.append(scale[index])
        }
        return melody
    }

    // MARK: Play back

    /// Keys with at most two signs, so a melody lies well under the hand.
    private static let melodyKeys = [0, 7, 5, 2].map { Key(tonic: $0, mode: .major) }

    /// The note `step` steps up the major scale of `key`, from the tonic at or above middle C, or below it for keys from G up.
    private static func note(_ step: Int, in key: Key) -> Int {
        let octave = Int((Double(step) / 7).rounded(.down))
        return Note.middleC + (key.tonic > 6 ? key.tonic - 12 : key.tonic) + 12 * octave + [0, 2, 4, 5, 7, 9, 11][step - 7 * octave]
    }

    /// Mostly steps, now and then a leap of up to `leap` steps, from 0 to `highest` steps above the tonic. After a leap the
    /// melody turns back, as sung melodies do, and it ends on a note of the home chord.
    static func melody(length: Int, highest: Int, leap: Int, key: Key = Key(tonic: 0, mode: .major)) -> [Int] {
        let homeChord = [0, 2, 4, 7]
        while true {
            var steps = [homeChord.filter { $0 <= highest }.randomElement()!]
            var lastMove = 0
            while steps.count < length {
                let size = Int.random(in: 0..<4) == 0 ? Int.random(in: 2...leap) : 1
                let isTurning = abs(lastMove) > 1
                let move = isTurning ? -lastMove.signum() : Bool.random() ? size : -size
                let next = steps.last! + move
                // Off the edge: start again rather than bend the melody.
                guard (0...highest).contains(next) else { break }
                steps.append(next)
                lastMove = move
            }
            if steps.count == length, homeChord.contains(steps.last!), Set(steps).count >= min(3, length) { return steps.map { note($0, in: key) } }
        }
    }

    /// The first note is told: finding the pitch is not the task, hearing the way of the melody is.
    private static func echo(_ melody: [Int], _ prompt: String) -> EarQuestion {
        EarQuestion(prompt: "\(prompt) It starts on \(name(melody[0])).", sound: melody.map { [$0] }, choices: [], answer: "", melody: melody,
                    seconds: melody.count > 5 ? 0.5 : 0.6)
    }

    /// Melodies here stay in keys with sharps or F, whose only black key is B flat.
    private static func name(_ note: Int) -> String { Note.name(pitchClass: note, flats: Note.pitchClass(note) == 10) }

    /// Chord by chord, with the lowest voice to play back. The voices above it stay more than an octave away.
    private static func lowestPart(voices: Int) -> EarQuestion {
        let part = melody(length: 4, highest: 4, leap: 2).map { $0 - 12 }
        let key = Key(tonic: 0, mode: .major)
        let sound: [[Int]] = part.map { low in
            let step = (0...7).first { note($0, in: key) == low + 12 }!
            // A third or a sixth over the low note, an octave up, so the voices blend but the upper one goes its own way.
            let upper = Bool.random() ? step + 2 : step + 5
            return [low, note(upper, in: key)] + (voices == 3 ? [note(upper == step + 2 ? step + 4 : step + 7, in: key)] : [])
        }
        return EarQuestion(prompt: "\(voices == 2 ? "Two" : "Three") parts at once. Play back the lowest one. It starts on \(name(part[0])).",
                           sound: sound, choices: [], answer: "", melody: part, seconds: 0.9)
    }

    // MARK: Choose

    /// A phrase that stops before it comes home, then three notes: only one of them brings rest.
    private static func homeNote() -> EarQuestion {
        let key = melodyKeys.randomElement()!
        let phrase = [[0, 2, 4, 3, 2, 1], [4, 3, 2, 3, 1, 1], [0, 1, 2, 3, 4, 1], [2, 1, 0, 1, 2, 1], [0, 4, 3, 2, 1, 6]].randomElement()!
        let candidates = ([0] + [1, 3, 5, 6].shuffled().prefix(2)).shuffled()
        let choices = ["First", "Second", "Third"]
        let pause: [[Int]] = [[]]
        let tune = phrase.map { [note($0, in: key)] }, ends = candidates.map { [note($0, in: key)] }
        return EarQuestion(prompt: "A tune stops before its end. Then come three notes. Which one brings it home?",
                           sound: tune + pause + ends,
                           choices: choices, answer: choices[candidates.firstIndex(of: 0)!], seconds: 0.6,
                           hint: "Hum the tune to its end. Home is where it comes to rest.", reportNames: [:])
    }

    private static func upDownSame() -> EarQuestion {
        let first = Int.random(in: 57...69)
        let answer = ["Up", "Down", "The same"].randomElement()!
        let distance = Int.random(in: 1...9)
        let second = answer == "Up" ? first + distance : answer == "Down" ? first - distance : first
        return EarQuestion(prompt: "Does the second note go up, down or stay the same?", sound: [[first], [second]],
                           choices: ["Up", "Down", "The same"], answer: answer, hint: "Hum both notes. Does your voice go up or down?",
                           reportNames: ["Up": "up", "Down": "down", "The same": "the same"])
    }

    enum Distance: String, CaseIterable {
        case second = "Second", third = "Third", fourth = "Fourth", fifth = "Fifth", sixth = "Sixth", octave = "Octave"

        /// Major and minor count alike.
        var semitones: [Int] {
            switch self {
            case .second: [1, 2]
            case .third: [3, 4]
            case .fourth: [5]
            case .fifth: [7]
            case .sixth: [8, 9]
            case .octave: [12]
            }
        }

        var plural: String { "the \(rawValue.lowercased())s" }
    }

    /// The choices are always in order of size, so the learner finds them without reading.
    private static func interval(_ distances: [Distance], hint: String) -> EarQuestion {
        let distance = distances.randomElement()!, low = Int.random(in: 55...65)
        let notes = [low, low + distance.semitones.randomElement()!]
        let order: [Int] = Bool.random() ? notes : notes.reversed()
        // One after the other, then both together.
        return EarQuestion(prompt: "How far apart are the two notes?", sound: order.map { [$0] } + [notes],
                           choices: distances.map(\.rawValue), answer: distance.rawValue, hint: hint,
                           reportNames: Dictionary(uniqueKeysWithValues: distances.map { ($0.rawValue, $0.plural) }))
    }

    /// Chords with the root in the bass, the way a left hand and a right hand share them.
    private static func voiced(_ degrees: [Int], in key: Key) -> [[Int]] {
        degrees.map { degree in
            let chord = key.chord(degree: degree)
            return [36 + chord.root] + chord.pitchClasses.map { 60 + $0 }.sorted()
        }
    }

    private static func cadence() -> EarQuestion {
        let key = Key.allMajor.randomElement()!, isFinished = Bool.random()
        let degrees = (isFinished ? [[1, 4, 5, 1], [1, 6, 5, 1], [1, 2, 5, 1]] : [[1, 4, 1, 5], [1, 6, 4, 5], [1, 1, 2, 5]]).randomElement()!
        return EarQuestion(prompt: "Listen to the last chord. Is the music finished, or still waiting?", sound: voiced(degrees, in: key),
                           choices: ["Finished", "Waiting"], answer: isFinished ? "Finished" : "Waiting",
                           hint: "Does the last chord rest, or does it want one more?",
                           reportNames: ["Finished": "the finished ones", "Waiting": "the waiting ones"])
    }

    private static func keyChange() -> EarQuestion {
        let key = Key.allMajor.randomElement()!, isNew = Bool.random()
        let opening = voiced([1, 4, 5, 1], in: key)
        // Up a fifth, up a fourth or up a tone, each with its own way home.
        let other = isNew ? Key(tonic: key.tonic + [7, 5, 2].randomElement()!, mode: .major) : key
        return EarQuestion(prompt: "Does the music end in the key it started in?", sound: opening + voiced([[2, 5, 1], [4, 5, 1]].randomElement()!, in: other),
                           choices: ["Same key", "New key"], answer: isNew ? "New key" : "Same key", seconds: 0.8,
                           hint: "Keep humming the first bass note. Does it still fit at the end?",
                           reportNames: ["Same key": "the ones that stay", "New key": "the key changes"])
    }

    private static func threeChords() -> EarQuestion {
        let key = Key.allMajor.randomElement()!
        var degrees = [familyDegrees.randomElement()!]
        while degrees.count < 3 { degrees.append(familyDegrees.filter { $0 != degrees.last }.randomElement()!) }
        let pause: [[Int]] = [[]]
        // Wrong choices differ in one chord, so every chord has to be heard.
        var rows = [degrees]
        while rows.count < 4 {
            var row = degrees
            row[Int.random(in: 0..<3)] = familyDegrees.randomElement()!
            if !rows.contains(row), row[0] != row[1], row[1] != row[2] { rows.append(row) }
        }
        let name = { (row: [Int]) in row.map { key.numerals[$0 - 1] }.joined(separator: " ") }
        return EarQuestion(prompt: "First you hear I, the home chord. Which three chords follow?", sound: voiced([1], in: key) + pause + voiced(degrees, in: key),
                           choices: rows.shuffled().map(name), answer: name(degrees), hint: "Follow the bass and count its steps from home.", reportNames: [:])
    }
}
