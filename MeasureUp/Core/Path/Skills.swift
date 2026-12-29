import Foundation

/// The groups of skills in the path. Each runs on its own, from easy to hard.
enum Strand: String, CaseIterable, Identifiable {
    case technique, reading, rhythm, chords, ear, expression

    var id: String { rawValue }

    var title: String {
        switch self {
        case .technique: "Technique"
        case .reading: "Reading"
        case .rhythm: "Rhythm"
        case .chords: "Chords and harmony"
        case .ear: "Ear"
        case .expression: "Expression"
        }
    }
}

/// The three stages of the path. Each ends with a level piece: a song of the level, finished.
enum PathLevel: Int, CaseIterable, Identifiable, Comparable {
    case foundations, building, repertoire

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .foundations: "Foundations"
        case .building: "Building"
        case .repertoire: "Repertoire"
        }
    }

    /// The level of a song, from its difficulty and `PathTuning.levelBounds`.
    init(difficulty: Double) {
        self = Self.allCases[PathTuning.levelBounds.firstIndex { difficulty <= $0 } ?? PathTuning.levelBounds.count]
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One step of the path, and the test that proves it. The app checks the test by itself, from the games and songs the
/// learner plays. The order follows the ABRSM and RCM syllabi and adult method books (see research/skill-path.md).
struct Skill: Identifiable {
    enum Test {
        /// A round of the game at this level, in any key, with `PathTuning.gameAccuracy` over enough answers.
        case game(PracticeGame, level: Int)
        /// A song that trains the skill, played clean in time at `PathTuning.songTempo`. With `bothHands` only both hands count.
        case song(bothHands: Bool)
        /// Each exercise played clean in time with both parts at `PathTuning.songTempo`. Runs on different days count.
        case exercises([TechniqueExercise])
        /// A song that trains the skill and was never played before, read at my pace without mistakes.
        case reading
    }

    let id: String
    let name: String
    let why: String
    let strand: Strand
    let test: Test
    var level = PathLevel.foundations
    /// The songs this is true for train the skill. nil when no song is listed under the skill.
    var trainedBy: ((SongAnalysis) -> Bool)? = nil
    /// Only a run of the whole song shows it, because its length is the point.
    var needsWholeSong = false

    /// The pass mark in a few words, such as "90% right first time".
    var goal: String {
        switch test {
        case .game: "\(Self.percent(PathTuning.gameAccuracy)) right first time"
        case .song, .exercises: "\(Self.percent(PathTuning.songCleanShare)) of the bars clean"
        case .reading: "Right on the first read"
        }
    }

    /// Where and how the test is played, in one short line.
    var goalDetail: String {
        let tempo = "In time at \(Self.percent(PathTuning.songTempo)) tempo"
        return switch test {
        case .game(let game, let level): "\(game.title), \(game.levels[level]). \(PathTuning.minimumAnswers) answers or more."
        case .song(let bothHands): "\(tempo)\(bothHands ? ", both hands" : ""). Bars from different runs count."
        case .exercises(let exercises): exercises.count > 1 ? "\(tempo), each of the \(exercises.count)." : "\(tempo)."
        case .reading: "A song you never played, at your own pace. \(Self.percent(PathTuning.readingCleanShare)) of \(PathTuning.readingBars) bars or more."
        }
    }

    /// The name in at most two short lines, for the notes on home.
    var shortName: String {
        if case .exercises(let exercises) = test, exercises.count == 1 { exercises[0].shortTitle } else { name }
    }

    private static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

    static func game(_ id: String, _ name: String, _ why: String, _ strand: Strand, _ game: PracticeGame, level: Int,
                     trainedBy: ((SongAnalysis) -> Bool)? = nil) -> Skill {
        Skill(id: id, name: name, why: why, strand: strand, test: .game(game, level: level), trainedBy: trainedBy)
    }

    static func exercise(_ id: String, _ why: String, _ exercise: TechniqueExercise) -> Skill {
        Skill(id: id, name: exercise.title, why: why, strand: .technique, test: .exercises([exercise]))
    }

    /// Scales and arpeggios in `keys`, every one of them needed.
    static func keys(_ id: String, _ name: String, _ why: String, _ keys: [TechniqueExercise.ExerciseKey], arpeggios: Bool = true) -> Skill {
        let patterns: [TechniqueExercise.Pattern] = arpeggios ? [.scale, .arpeggio] : [.scale]
        return Skill(id: id, name: name, why: why, strand: .technique,
                     test: .exercises(keys.flatMap { key in patterns.map { TechniqueExercise(pattern: $0, key: key) } }))
    }

    /// Within a strand the order is the path's order, so each level lists its skills strand by strand.
    static let all: [Skill] = at(.foundations, [
        exercise("five-finger-right", "Five fingers over five keys is the hand position of the first songs.", .fiveFingerRight),
        exercise("five-finger-left", "The left hand needs the same even fingers as the right.", .fiveFingerLeft),
        exercise("contrary-motion", "Hands that mirror each other are the easiest way to play hands together.", .contraryMotion),
        Skill(id: "hands-together", name: "Hands together in a song", why: "Most songs need both hands at the same time.",
              strand: .technique, test: .song(bothHands: true), trainedBy: { $0.handsTogether }),
        exercise("scale", "The thumb passing under lets the hand play more than five notes.", .scale),

        game("treble", "Treble clef", "The right hand reads the treble clef.", .reading, .noteReading, level: 0),
        game("bass", "Bass clef", "The left hand reads the bass clef. Its bottom line is G, its top line is A.", .reading, .noteReading, level: 1),
        game("both-clefs", "Both clefs", "Piano music switches between the two staffs all the time.", .reading, .noteReading, level: 2),
        game("ledger-lines", "Ledger lines", "Middle C and the notes around it sit on short lines between the staffs.", .reading, .noteReading, level: 3),
        game("intervals-staff", "Intervals on the staff", "Reading the distance between two notes is faster than naming each one.",
             .reading, .noteReading, level: 5),
        Skill(id: "read-five-finger", name: "Read a five-finger song", why: "Reading a new song, not one you know by heart, is the real test of reading.",
              strand: .reading, test: .reading, trainedBy: { $0.isFiveFinger }),

        game("quarters", "Quarters and halves", "The steady beat is the base of every rhythm.", .rhythm, .rhythmTap, level: 0,
             trainedBy: { $0.shortestNote >= 1 }),
        game("eighths", "Eighths", "Two notes to a beat are in almost every song.", .rhythm, .rhythmTap, level: 1, trainedBy: { $0.hasEighths }),
        game("dots-rests", "Dots and rests", "A dot makes a note half as long again. Rests are counted, not skipped.", .rhythm, .rhythmTap, level: 2,
             trainedBy: { $0.hasDots }),

        game("major-chords", "Major chords", "Major triads are the most common chords.", .chords, .chordSprint, level: 0,
             trainedBy: { $0.leftChords || $0.rightChords }),
        game("families-145", "I, IV and V", "These three chords carry a great many songs.", .chords, .chordFamilies, level: 0),

        game("major-minor", "Hear major or minor", "Hearing the colour of a chord comes before naming it.", .ear, .earTraining, level: 1),
        game("intervals", "Hear intervals", "Intervals are the steps a melody is made of.", .ear, .earTraining, level: 0),

        game("soft-loud", "Soft and loud", "The same notes played soft or loud tell a different story.", .expression, .touch, level: 0),
        game("legato-staccato", "Legato and staccato", "Joined or short notes are the first marks of how to play a phrase.",
             .expression, .touch, level: 1),
    ]) + at(.building, [
        exercise("triads", "Triads are the chords of most songs. Inversions move between them with little motion.", .triads),
        exercise("scale-hands-together", "Both hands passing the thumb at different moments trains independence.", .scaleHandsTogether),
        exercise("arpeggio", "Broken chords over the whole hand are in many accompaniments.", .arpeggio),
        keys("scales-one", "Scales with one sharp or flat", "G and F major are the next keys after C. Their scales put the hand on a black key.",
             [.g, .f]),
        keys("harmonic-minor", "Harmonic minor scales", "The raised seventh gives minor songs their pull home.", [.aMinor, .eMinor, .dMinor],
             arpeggios: false),

        Skill(id: "key-one", name: "Keys with one sharp or flat", why: "G, F, E minor and D minor are the next most common keys.",
              strand: .reading, test: .song(bothHands: false), trainedBy: { $0.accidentals == 1 }),
        Skill(id: "read-wide", name: "Read a song that moves the hand", why: "Most songs leave the five-finger position.",
              strand: .reading, test: .reading, trainedBy: { !$0.isFiveFinger }),
        game("accidentals", "Sharps and flats", "Sharps and flats that are not in the key are written by the note.", .reading, .noteReading, level: 4),
        Skill(id: "key-two", name: "Keys with two sharps or flats", why: "D, B flat, B minor and G minor open many more songs.",
              strand: .reading, test: .song(bothHands: false), trainedBy: { $0.accidentals == 2 }),

        Skill(id: "three-four", name: "3/4 time", why: "Waltzes and many folk songs count in three.", strand: .rhythm,
              test: .song(bothHands: false), trainedBy: { $0.meter == .triple }),
        Skill(id: "six-eight", name: "6/8 time", why: "In 6/8 the beat splits in three, which feels different from 4/4.", strand: .rhythm,
              test: .song(bothHands: false), trainedBy: { $0.meter == .compound }),

        game("minor-chords", "Minor chords", "Minor chords give a song its darker colour.", .chords, .chordSprint, level: 1, trainedBy: { $0.hasMinorChords }),
        game("families-1456", "I, IV, V and vi", "vi is the next most common chord, as in I–V–vi–IV.", .chords, .chordFamilies, level: 1),
        game("families-all", "All six chords of a key", "The whole chord family lets you follow any simple song.", .chords, .chordFamilies, level: 2),
        game("progression", "A progression in time", "Changing chords on the beat makes chords sound like music.", .chords, .progression, level: 0),

        game("which-chord", "Hear I, IV, V and vi", "Hearing which chord comes lets you play songs by ear.", .ear, .earTraining, level: 2),

        game("crescendo", "Crescendo", "Growing louder note by note shapes a phrase.", .expression, .touch, level: 2),
        game("pedal", "Changing the pedal", "A pedal changed after the new chord joins the chords without blurring them.", .expression, .touch, level: 3),
    ]) + at(.repertoire, [
        exercise("chromatic", "All twelve keys in a row train an even hand on black and white keys.", .chromatic),
        keys("scales-two", "Scales with two sharps or flats", "D major puts two black keys under the hand.", [.d]),
        Skill(id: "leaps", name: "Leaps", why: "Jumps of more than an octave need the hand to find the keys without looking.", strand: .technique,
              test: .song(bothHands: false), trainedBy: { $0.largestLeap > PathTuning.leapSemitones }),
        Skill(id: "long-piece", name: "A long piece", why: "Playing a long piece through trains focus and stamina.", strand: .technique,
              test: .song(bothHands: true), trainedBy: { $0.bars >= PathTuning.longPieceBars }, needsWholeSong: true),

        Skill(id: "key-more", name: "Keys with 3 or 4 sharps or flats", why: "A, E flat, F sharp minor and C minor are common in classical pieces.",
              strand: .reading, test: .song(bothHands: false), trainedBy: { (3...4).contains($0.accidentals) }),
        Skill(id: "key-many", name: "Keys with 5 or more", why: "Many romantic pieces use keys with many sharps or flats.",
              strand: .reading, test: .song(bothHands: false), trainedBy: { $0.accidentals >= 5 }),

        Skill(id: "sixteenths", name: "Sixteenths", why: "Four notes to a beat are in faster pieces.", strand: .rhythm,
              test: .song(bothHands: false), trainedBy: { $0.shortestNote <= 0.25 }),
        game("syncopation", "Syncopation", "Notes between the beats give pop and ragtime their swing.", .rhythm, .rhythmTap, level: 3,
             trainedBy: { $0.isSyncopated }),

        game("sevenths", "7th chords", "7th chords pull to the next chord. Jazz and pop use them a lot.", .chords, .chordSprint, level: 2,
             trainedBy: { $0.hasSevenths }),

        game("echo", "Play back a melody", "Playing what you hear joins the ear and the hands.", .ear, .earTraining, level: 3),

        game("balance", "Melody over accompaniment", "A melody that sings over a soft accompaniment is what makes piano playing musical.",
             .expression, .touch, level: 4),
    ])

    private static func at(_ level: PathLevel, _ skills: [Skill]) -> [Skill] {
        skills.map { skill in
            var skill = skill
            skill.level = level
            return skill
        }
    }
}
