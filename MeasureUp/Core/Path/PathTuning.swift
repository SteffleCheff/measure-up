import Foundation

/// Every number of the skill path that is a choice, not a fact: the song difficulty marks and weights, and the pass rules.
/// Tune them here, not in the songs or the skills.
nonisolated enum PathTuning {
    /// This many clean takes of a phrase hide its help. A first guess, to test at the piano.
    static let cleanTakesToHideHelp = 2

    // MARK: Song difficulty

    /// The upper bound of marks 1, 2 and 3 of an axis; anything above the last bound is mark 4.
    /// The model is Score Analyzer (Sébastien et al., ISMIR 2012): each axis gets a mark from 1 (beginner) to 4.
    static let accidentalBounds = [0.0, 1, 2]
    static let notesPerSecondBounds = [1.5, 2.5, 4]
    /// Semitones from the lowest to the highest note of the right hand. 7 is a fifth, one hand position.
    static let rangeBounds = [7.0, 12, 19]
    /// The share of a hand's notes that are chords, in the hand with the most.
    static let chordShareBounds = [0.1, 0.3, 0.6]
    static let barBounds = [8.0, 16, 32]

    /// Hands and speed weigh most, key and meter least. The difficulty is the weighted mean of the marks.
    static let weights: [SongAnalysis.Axis: Double] = [
        .speed: 3, .range: 2, .chords: 2, .noteValues: 2, .length: 1, .key: 1, .meter: 1,
    ]

    /// A song is syncopated when at least this share of its notes start off the beat and sound over the next beat.
    static let syncopatedShare = 0.05

    /// The "Leaps" skill: songs with a jump of more than this, in semitones.
    static let leapSemitones = 12
    /// The "A long piece" skill: songs with at least this many bars.
    static let longPieceBars = 32

    // MARK: Levels

    /// The upper difficulty of a Foundations and of a Building song; anything harder is Repertoire.
    static let levelBounds = [1.8, 2.6]
    /// The next piece misses at most this many skills, which are its warm-ups.
    static let pieceMissingSkills = 2
    /// A song is finished when every bar was played clean in time with both hands at this share of its tempo,
    /// and the whole song was too, with `songCleanShare` of its bars clean, on two days.
    static let finishedTempo = 1.0

    // MARK: Pass rules

    /// A game round's accuracy counts only with at least this many answers, so 1 right of 1 is not 100%.
    static let minimumAnswers = 10
    /// A game round passes a skill with at least this accuracy.
    static let gameAccuracy = 0.9
    /// A song or exercise passes when this share of its bars was played clean in time at `songTempo` or faster.
    static let songCleanShare = 0.8
    static let songTempo = 0.75
    /// Reading an unseen song passes when this share of the bars played at my pace on the first try were clean,
    /// over at least `readingBars` bars.
    static let readingCleanShare = 0.8
    static let readingBars = 4

    // MARK: Touch

    /// Soft and loud: the notes at the learner's usual touch that set the middle, and how far from it soft and loud must be,
    /// in MIDI velocity (1 to 127).
    static let touchCalibrationNotes = 4
    static let touchVelocityMargin = 12.0
    /// Legato: a key may stay down this long after the next one went down, in seconds.
    static let touchLegatoOverlap = 0.25
    /// Staccato: each key held shorter than this, in seconds.
    static let touchStaccatoMax = 0.25
    /// Pedal: up and down again within this time after the new chord, in seconds.
    static let touchPedalWindow = 1.0
    /// Melody over accompaniment: the melody note at least this much louder than the chord, in MIDI velocity.
    static let touchBalanceMargin = 15.0
    /// One voice of a chord: at least this much louder than each other note.
    static let touchVoiceMargin = 10
    /// Phrases: the last note at least this much softer than the one before.
    static let touchPhraseEnding = 5
    /// Shape a phrase: the top note at least this much louder than the first and the last, and how far a note on the way may
    /// go against the shape.
    static let touchShapeRise = 10
    static let touchShapeSlack = 4
    /// The pedal of a piano that sends positions, from 0 (up) to 127: from here on it is down, and in this range half way.
    static let pedalDown = 105
    static let halfPedal = 25...90

    // MARK: Re-tests

    /// A passed skill comes back as "check again" when its test was last passed longer ago than this.
    static let retestDays = 21

    // MARK: The learning map

    /// A practised thing is learned when it is shown again this many days later.
    static let showAgainDays = 3
    /// The days until a learned thing is due again: after it was learned, and after each time it was shown again.
    static let reviewDays = [7, 21, 60, 120]
    /// A song run uses a thing when it covers this many of the bars that need it, or all of them if there are fewer.
    static let demandBars = 4
    /// A song with at most this many things missing is near.
    static let nearThings = 3
    /// A song that became ready is new for the learner for this many days, or until it is played.
    static let freshSongDays = 7
}
