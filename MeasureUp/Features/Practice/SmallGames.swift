import Foundation

// The small games of the learning map. Each has its questions here; `GameSession` plays them.

/// A letter, to be found on the piano in any octave.
enum KeyFinder {
    static let letters = [0, 2, 4, 5, 7, 9, 11]

    static func question(previous: Int? = nil) -> Int { letters.filter { $0 != previous }.randomElement()! }

    /// Where the key lies between the black keys, which is how the hand finds it.
    static func hint(for pitchClass: Int) -> String {
        switch pitchClass {
        case 0: "C is left of the two black keys"
        case 2: "D is between the two black keys"
        case 4: "E is right of the two black keys"
        case 5: "F is left of the three black keys"
        case 7: "G is between the first and second of the three black keys"
        case 9: "A is between the second and third of the three black keys"
        default: "B is right of the three black keys"
        }
    }
}

/// One key with the beat, while the click goes silent for a few bars.
enum Pulse {
    /// Tempo and silent bars of each run. The silence grows.
    static let runs: [(tempo: Int, bars: Int, silent: Set<Int>)] = [(72, 6, [3, 4]), (92, 8, [3, 4, 5, 6])]

    static func run(_ index: Int) -> TimedRun {
        let plan = runs[index % runs.count]
        let events = (0..<plan.bars * 4).map { ScoreEvent(start: Double($0), beats: 1, midi: [RhythmTap.pitch], hand: .right, finger: nil) }
        let score = Score(id: UUID().uuidString, title: "Steady beat", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4],
                          tempo: plan.tempo, events: events)
        return TimedRun(score: score, silentBars: plan.silent, forgivingBars: plan.silent, staysUntilPassed: false)
    }

    /// The mean of a few beats may be this far off, in seconds, and still count as steady.
    static let steadyBand: TimeInterval = 0.06

    /// What happened in the silence, from how early (below 0) or late each beat of the last silent bar came, in seconds.
    static func verdict(offsets: [TimeInterval]) -> String {
        guard !offsets.isEmpty else { return "Keep playing when the click stops" }
        let mean = offsets.reduce(0, +) / Double(offsets.count)
        return abs(mean) <= steadyBand ? "Steady, also in the silence!" : mean < 0 ? "In the silence you got faster" : "In the silence you got slower"
    }
}

/// A tune everybody knows, in C.
struct Tune: Hashable {
    let title: String
    let phrase: Phrase
    /// How many notes the app plays before the learner goes on.
    let heard: Int

    init(_ title: String, _ timeSignature: [Int], _ tempo: Int, heard: Int, _ notes: String) {
        self.title = title
        self.heard = heard
        phrase = Phrase(key: "C", timeSignature: timeSignature, tempo: tempo, right: notes)
    }

    var events: [ScoreEvent] { Phrase.events(phrase.right, hand: .right) }
    var notes: [Int] { events.map { $0.midi[0] } }

    static let all = [
        Tune("Ode to Joy", [4, 4], 108, heard: 4, "E4 E4 F4 G4 G4 F4 E4 D4 C4 C4 D4 E4"),
        Tune("Twinkle, Twinkle, Little Star", [4, 4], 100, heard: 4, "C4 C4 G4 G4 A4 A4 G4h F4 F4 E4 E4 D4 D4 C4h"),
        Tune("Mary Had a Little Lamb", [4, 4], 112, heard: 4, "E4 D4 C4 D4 E4 E4 E4h D4 D4 D4h"),
        Tune("Frère Jacques", [4, 4], 108, heard: 4, "C4 D4 E4 C4 C4 D4 E4 C4 E4 F4 G4h"),
        Tune("London Bridge", [4, 4], 108, heard: 4, "G4. A4e G4 F4 E4 F4 G4h D4 E4 F4h"),
        Tune("Au clair de la lune", [4, 4], 108, heard: 4, "C4 C4 C4 D4 E4h D4h C4 E4 D4 D4 C4h"),
        Tune("Für Elise", [3, 8], 70, heard: 5, "E5s D#5s E5s D#5s E5s B4s D5s C5s A4"),
        Tune("Brahms' Lullaby", [3, 4], 84, heard: 3, "E4e E4e G4h E4e E4e G4h E4e G4e C5 B4 A4 A4 G4"),
        Tune("New World Symphony", [4, 4], 72, heard: 3, "E4e. G4s G4h E4e. D4s C4h D4e. E4s G4e. E4s D4h"),
        Tune("Can-can", [4, 4], 120, heard: 5, "C4h D4e F4e E4e D4e G4 G4 G4e A4e E4e F4e D4 D4"),
        Tune("Spring by Vivaldi", [4, 4], 104, heard: 4, "C4 E4 E4 E4 D4e C4e G4. G4e F4e E4 E4 E4 D4e C4e G4"),
        Tune("Morning Mood", [6, 8], 84, heard: 6, "G4e E4e D4e C4e D4e E4e G4e E4e D4e C4e D4s E4s D4s E4s"),
    ]
}

/// A phrase in C to play in another key.
enum Transpose {
    struct Question: Equatable {
        let title: String
        /// The phrase in C, as shown.
        let score: Score
        let key: Key
        /// The number of each note in the scale: 1 is home.
        let numbers: [Int]
        /// The notes to play, in any octave.
        let notes: [Int]
    }

    /// Phrases that everybody can check by ear, with only the notes of the scale.
    static let phrases = [("Ode to Joy", "E4 E4 F4 G4 G4 F4 E4 D4"), ("Twinkle, Twinkle", "C4 C4 G4 G4 A4 A4 G4h"), ("Mary Had a Little Lamb", "E4 D4 C4 D4 E4 E4 E4h"),
                          ("Frère Jacques", "C4 D4 E4 C4 C4 D4 E4 C4"), ("London Bridge", "G4 A4 G4 F4 E4 F4 G4h"), ("Au clair de la lune", "C4 C4 C4 D4 E4h D4h")]
    /// The easy keys come first.
    static let keys = [7, 5, 2, 10, 9, 3]

    /// `index` is the number of the question in the round.
    static func question(_ index: Int, previous: Question? = nil) -> Question {
        let key = Key(tonic: keys[..<min(2 + index / 2, keys.count)].filter { $0 != previous?.key.tonic }.randomElement()!, mode: .major)
        let (title, notes) = phrases.filter { $0.0 != previous?.title }.randomElement()!
        let score = Phrase(key: "C", timeSignature: [4, 4], tempo: 96, right: notes).score(id: UUID().uuidString, title: title)
        let inC = score.events.map { $0.midi[0] }, scale = Key(tonic: 0, mode: .major).scale
        return Question(title: title, score: score, key: key, numbers: inC.map { scale.firstIndex(of: Note.pitchClass($0))! + 1 },
                        notes: inC.map { $0 + key.tonic - (key.tonic > 6 ? 12 : 0) })
    }
}

/// Two different rhythms on two keys. First each hand alone, then both.
enum TwoHandRhythm {
    static let levels = ["Two against three", "Three against four"]

    /// How many equal notes the right and the left hand play in a bar, which hands play, and the tempo.
    private static func plans(level: Int) -> [(right: Int, left: Int, hands: Hands, tempo: Int)] {
        let (more, less) = level == 0 ? (3, 2) : (4, 3), tempo = level == 0 ? 66 : 60
        return [(more, less, .right, tempo), (more, less, .left, tempo), (more, less, .both, tempo), (more, less, .both, tempo + 12),
                (less, more, .both, tempo), (less, more, .both, tempo + 12)]
    }

    static func runCount(level: Int) -> Int { plans(level: level).count }

    static func run(level: Int, _ index: Int) -> TimedRun {
        let plans = plans(level: level), plan = plans[index % plans.count], bars = 2
        let events = { (count: Int, hand: ScoreEvent.Hand) in
            (0..<count * bars).map { ScoreEvent(start: Double($0) * 3 / Double(count), beats: 3 / Double(count), midi: [hand == .right ? 71 : 50], hand: hand, finger: nil) }
        }
        // Three quarters fill the bar, so two against three is dotted quarters and three against four dotted eighths: exact, without small numbers.
        let score = Score(id: UUID().uuidString, title: "Two hands", composer: "", arranger: nil, source: "", key: "C", timeSignature: [3, 4], tempo: plan.tempo,
                          events: (events(plan.right, .right) + events(plan.left, .left)).sorted { $0.start < $1.start })
        let title = plan.hands == .right ? "Right hand alone: \(plan.right) in a bar" : plan.hands == .left ? "Left hand alone: \(plan.left) in a bar"
            : "\(plan.right) in the right, \(plan.left) in the left"
        return TimedRun(score: score, hands: plan.hands, keys: .anyInEachHand, title: title)
    }

    /// The order of the hands in a bar, to say while playing.
    static func saying(level: Int, isSwapped: Bool) -> String {
        let (more, less) = isSwapped ? ("left", "right") : ("right", "left")
        return level == 0 ? "both, \(more), \(less), \(more)" : "both, \(more), \(less), \(more), \(less), \(more)"
    }
}

/// A tune for the right hand with chord names for the left, played in any inversion.
enum LeadSheet {
    static let levels = ["One chord a bar", "A whole lead sheet"]

    struct Song {
        let title: String
        let phrase: Phrase
        /// Chord names with the beat each starts on.
        let chords: [(Double, String)]

        init(_ title: String, _ timeSignature: [Int], _ tempo: Int, _ tune: String, chords: [(Double, String)]) {
            self.title = title
            phrase = Phrase(key: "C", timeSignature: timeSignature, tempo: tempo, right: tune)
            self.chords = chords
        }

        /// One chord for each bar.
        init(_ title: String, _ timeSignature: [Int], _ tempo: Int, _ tune: String, eachBar: String) {
            let beats = Score.beats(in: timeSignature)
            self.init(title, timeSignature, tempo, tune, chords: eachBar.split(separator: " ").enumerated().map { (Double($0) * beats, String($1)) })
        }

        /// The chords lie as close together as they can, below middle C.
        var score: Score {
            var score = phrase.score(id: UUID().uuidString, title: title)
            let end = score.startBeat(ofBar: score.barCount + 1)
            let left = chords.enumerated().map { index, chord in
                ScoreEvent(start: chord.0, beats: (index + 1 < chords.count ? chords[index + 1].0 : end) - chord.0,
                           midi: LeadSheet.closeNotes(of: Chord(name: chord.1)!), hand: .left, finger: nil)
            }
            score = Score(id: score.id, title: title, composer: "", arranger: nil, source: "", key: score.key, timeSignature: score.timeSignature, tempo: score.tempo,
                          chords: chords.map { ScoreChord(start: $0.0, name: $0.1) }, events: (score.events + left).sorted { $0.start < $1.start })
            return score
        }
    }

    static func closeNotes(of chord: Chord) -> [Int] { chord.pitchClasses.map { 47 + Note.pitchClass($0 - 47) }.sorted() }

    static let easy = [
        Song("Twinkle, Twinkle, Little Star", [2, 4], 60, "C4 C4 G4 G4 A4 A4 G4h F4 F4 E4 E4 D4 D4 C4h", eachBar: "C C F C F C G C"),
        Song("Mary Had a Little Lamb", [4, 4], 80, "E4 D4 C4 D4 E4 E4 E4h D4 D4 D4h E4 G4 G4h E4 D4 C4 D4 E4 E4 E4 E4 D4 D4 E4 D4 C4w", eachBar: "C C G C C C G C"),
        Song("London Bridge", [4, 4], 80, "G4. A4e G4 F4 E4 F4 G4h D4 E4 F4h E4 F4 G4h G4. A4e G4 F4 E4 F4 G4h D4h G4h E4 C4h.", eachBar: "C C G C C C G C"),
        Song("Lightly Row", [4, 4], 80, "G4 E4 E4h F4 D4 D4h C4 D4 E4 F4 G4 G4 G4h G4 E4 E4h F4 D4 D4h C4 E4 G4 G4 C4w", eachBar: "C G C C C G C C"),
    ]

    private static let ode = "E4 E4 F4 G4 G4 F4 E4 D4 C4 C4 D4 E4 E4. D4e D4h E4 E4 F4 G4 G4 F4 E4 D4 C4 C4 D4 E4 D4. C4e C4h "
        + "D4 D4 E4 C4 D4 E4e F4e E4 C4 D4 E4e F4e E4 D4 C4 D4 G4h E4 E4 F4 G4 G4 F4 E4 D4 C4 C4 D4 E4 D4. C4e C4h"
    private static let twinkle = "C4 C4 G4 G4 A4 A4 G4h F4 F4 E4 E4 D4 D4 C4h G4 G4 F4 F4 E4 E4 D4h G4 G4 F4 F4 E4 E4 D4h C4 C4 G4 G4 A4 A4 G4h F4 F4 E4 E4 D4 D4 C4h"

    static let whole = [
        Song("Ode to Joy", [4, 4], 76, ode, chords: [(0, "C"), (4, "G"), (8, "C"), (12, "C"), (14, "G"), (16, "C"), (20, "G"), (24, "C"), (28, "G"), (30, "C"),
                                                      (32, "G"), (34, "C"), (36, "G"), (38, "C"), (40, "G"), (42, "E7"), (44, "Am"), (46, "G"),
                                                      (48, "C"), (52, "G"), (56, "C"), (60, "G"), (62, "C")]),
        Song("Twinkle, Twinkle, Little Star", [4, 4], 76, twinkle, chords: [(0, "C"), (4, "F"), (6, "C"), (8, "F"), (10, "C"), (12, "G7"), (14, "C"),
                                                                            (16, "C"), (18, "F"), (20, "C"), (22, "G"), (24, "C"), (26, "F"), (28, "C"), (30, "G"),
                                                                            (32, "C"), (36, "F"), (38, "C"), (40, "F"), (42, "C"), (44, "G7"), (46, "C")]),
    ]

    static func songs(level: Int) -> Int { level == 0 ? 2 : 1 }

    /// The songs of a round, each once for the left hand alone while the app plays the tune, then for both hands.
    static func runs(level: Int) -> [TimedRun] {
        (level == 0 ? easy : whole).shuffled().prefix(songs(level: level)).flatMap { song in
            let score = song.score, bars = Set(1...score.barCount)
            return [TimedRun(score: score, hands: .left, keys: .tuneAndChords, title: "\(song.title): the chords, while the app plays the tune", forgivingBars: bars,
                             staysUntilPassed: false, appPlaysOtherHand: true, lookSeconds: 10),
                    TimedRun(score: score, hands: .both, keys: .tuneAndChords, title: "\(song.title): both hands", forgivingBars: bars, staysUntilPassed: false, lookSeconds: 10)]
        }
    }
}

/// Free playing over a band. The app plays a short idea, the learner answers. Only the notes and the time are checked, never the taste.
struct Improvisation: Equatable {
    static let levels = ["Blues in C", "Over four chords"]

    let level: Int
    let tempo: Int
    /// One chord for each bar.
    let chords: [Chord]

    static func make(level: Int) -> Improvisation {
        let names = level == 0 ? "C7 C7 C7 C7 F7 F7 C7 C7 G7 F7 C7 G7" : "C G Am F C G Am F C G Am F C G Am F"
        return Improvisation(level: level, tempo: level == 0 ? 96 : 84, chords: names.split(separator: " ").map { Chord(name: String($0))! })
    }

    /// Two bars of the app, then two of the learner.
    static func isLearnersTurn(bar: Int) -> Bool { (bar - 1) % 4 >= 2 }

    func chord(atBar bar: Int) -> Chord { chords[(bar - 1) % chords.count] }

    /// The notes that fit in a bar: the five of the blues, or the scale.
    func fitting() -> Set<Int> { level == 0 ? [0, 3, 5, 7, 10] : Set(Key(tonic: 0, mode: .major).scale) }

    /// The notes to light up: those that always fit now.
    func lit(atBar bar: Int) -> Set<Int> { level == 0 ? fitting() : chord(atBar: bar).pitchClasses }

    enum Slip: Equatable { case note, time, strongBeat }

    /// How far from the grid of eighths a note may be, in seconds.
    static let timing: TimeInterval = 0.1

    /// Judges a note at `beat`, counted from 0 at the first bar. On beats 1 and 3 over four chords only chord notes fit.
    func slip(note: Int, beat: Double) -> Slip? {
        let seconds = 60 / Double(tempo), nearest = (beat * 2).rounded() / 2
        let bar = Int((nearest / 4).rounded(.down)) + 1, pitchClass = Note.pitchClass(note)
        guard fitting().contains(pitchClass) else { return .note }
        if level == 1, nearest.truncatingRemainder(dividingBy: 2) == 0, !chord(atBar: bar).pitchClasses.contains(pitchClass) { return .strongBeat }
        return abs(beat - nearest) * seconds <= Self.timing ? nil : .time
    }

    /// The band below middle C: a bass note on each beat and the chord off the beat. In its own bars the app also plays an idea above it.
    func backing() -> Score {
        let ideas: [[(Double, Double, Int)]] = level == 0
            ? [[(0, 1, 60), (1, 0.5, 63), (1.5, 0.5, 65), (2, 2, 67), (4, 1, 70), (5, 1, 67), (6, 1.5, 65)], [(0, 0.5, 67), (0.5, 0.5, 70), (1, 2, 72), (4, 0.5, 67), (4.5, 0.5, 65), (5, 1, 63), (6, 1.5, 60)],
               [(0.5, 0.5, 63), (1, 0.5, 65), (1.5, 1.5, 67), (4.5, 0.5, 65), (5, 0.5, 63), (5.5, 1.5, 60)]]
            : [[(0, 1, 64), (1, 1, 65), (2, 2, 67), (4, 1, 67), (5, 1, 69), (6, 1.5, 71)], [(0, 1.5, 67), (1.5, 0.5, 65), (2, 2, 64), (4, 1, 62), (5, 1, 64), (6, 1.5, 62)]]
        var events: [ScoreEvent] = []
        for bar in 1...chords.count {
            let start = Double(bar - 1) * 4, chord = chord(atBar: bar), root = 36 + chord.root
            let bass = [root, root + chord.quality.intervals[1], root + 7, root + chord.quality.intervals[1]]
            for beat in 0..<4 {
                events.append(ScoreEvent(start: start + Double(beat), beats: 1, midi: [bass[beat]], hand: .left, finger: nil))
                if beat % 2 == 1 { events.append(ScoreEvent(start: start + Double(beat) + 0.5, beats: 0.5, midi: LeadSheet.closeNotes(of: chord), hand: .left, finger: nil)) }
            }
            if bar % 4 == 1 {
                events += ideas[(bar / 4) % ideas.count].map { ScoreEvent(start: start + $0.0, beats: $0.1, midi: [$0.2], hand: .right, finger: nil) }
            }
        }
        return Score(id: UUID().uuidString, title: "Band", composer: "", arranger: nil, source: "", key: "C", timeSignature: [4, 4], tempo: tempo,
                     events: events.sorted { $0.start < $1.start })
    }
}
