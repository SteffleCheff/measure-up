import Foundation

/// The lessons of chapter 1, "First notes": from finding the keys to a first tune in each hand. It starts without
/// a staff, as method books for adults do: first the keys, the fingers, the beat and the ear, then the notation.
extension Lesson {
    static let firstNotes: [Lesson] = [keys, fingers, rightFive, beat, leftFive, copy, firstTune, leftTune]

    private static let keys = Lesson(
        id: "keys", title: "Find your way on the keys", goal: "Find C, F and middle C without help", strand: .reading,
        steps: [
            LessonStep(title: "Sit well first", text: "A good seat makes playing easy. The app cannot see you, so check these three yourself.",
                       task: .read(checks: ["You sit in front of the middle of the keys, with both feet on the floor",
                                            "Your elbows are about as high as the keys",
                                            "Your fingers are round, as if they hold a ball"])),
            LessonStep(title: "Black keys show the way", text: "The black keys come in groups of two and three, over and over. The groups of two are lit.",
                       task: .read(lit: lit([49, 51, 61, 63]))),
            LessonStep(title: "Find C", text: "C is the white key just left of a group of two black keys. Play three different Cs.",
                       task: .find(.init(pitchClass: 0, count: 3, lit: [49, 51, 61, 63]))),
            LessonStep(title: "Find F", text: "F is the white key just left of a group of three black keys. Play two different Fs.",
                       task: .find(.init(pitchClass: 5, count: 2, lit: [54, 56, 58, 66, 68, 70]))),
            LessonStep(title: "Find D", text: "D sits between the two black keys of a group of two. Play two different Ds.",
                       task: .find(.init(pitchClass: 2, count: 2, lit: [49, 51, 61, 63]))),
            LessonStep(title: "Middle C", text: "The C nearest the middle of the piano is called middle C. Your right thumb starts there. Play it.",
                       task: .find(.init(pitchClass: 0, count: 1, exactly: 60, lit: [61, 63]))),
        ],
        proof: [
            LessonStep(title: "Find C", text: "Play three different Cs.", task: .find(.init(pitchClass: 0, count: 3))),
            LessonStep(title: "Find F", text: "Play two different Fs.", task: .find(.init(pitchClass: 5, count: 2))),
            LessonStep(title: "Middle C", text: "Play the C nearest the middle of the piano.", task: .find(.init(pitchClass: 0, count: 1, exactly: 60))),
        ],
        knownFrom: ["five-finger-right"])

    private static let fingers = Lesson(
        id: "fingers", title: "Finger numbers", goal: "Play from finger numbers", strand: .technique,
        steps: [
            LessonStep(title: "Every finger has a number", text: "The thumb is 1 and the little finger is 5, in both hands. Put your right thumb on middle C and let each finger rest on its own white key.",
                       task: .read(lit: [60: 1, 62: 2, 64: 3, 65: 4, 67: 5])),
            LessonStep(title: "One finger after the other", text: "Play the lit key with the finger it shows. Keep the other fingers resting on their keys.",
                       task: .play(right("fingers-1", [(60, 1), (62, 1), (64, 1), (65, 1), (67, 4)]), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "Skip a finger", text: "Fingers 1, 3 and 5. The ones between stay still.",
                       task: .play(right("fingers-2", [(60, 1), (64, 1), (67, 1), (64, 1), (60, 4)]), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "Only the numbers", text: "Now the keys do not light up. Your fingers already rest on them, so just use the finger you see.",
                       task: .play(right("fingers-3", [(60, 1), (62, 1), (64, 1), (62, 1), (67, 1), (65, 1), (64, 2)]), show: .fingers, pace: .waits)),
        ],
        proof: [
            LessonStep(title: "Only the numbers", text: "Right thumb on middle C, one finger on each white key. Play the fingers you see.",
                       task: .play(right("fingers-proof", [(60, 1), (64, 1), (62, 1), (67, 1), (65, 1), (62, 1), (60, 2)]), show: .fingers, pace: .waits)),
        ],
        knownFrom: ["five-finger-right"])

    private static let rightFive = Lesson(
        id: "right-five", title: "Five notes, right hand", goal: "Play C to G and back, evenly, with the click", strand: .technique,
        steps: [
            LessonStep(title: "Hear it first", text: "C, D, E, F, G: five notes, five fingers. Listen how even they are, then play the first three.",
                       task: .play(right("right-five-1", [(60, 1), (62, 1), (64, 2)]), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "On to the weak fingers", text: "Fingers 4 and 5 are the weakest. Play these three slowly and let each one sink to the bottom of its key.",
                       task: .play(right("right-five-2", [(64, 1), (65, 1), (67, 2)]), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "Up and down", text: "All five, up and back. Say the names as you play them.",
                       task: .play(fiveRight, show: .names, pace: .waits)),
            LessonStep(title: "With the click", text: "Listen to the four clicks before you start. Then play one note on each click.",
                       task: .play(fiveRight, show: .keys, pace: .inTime(0.75))),
        ],
        proof: [
            LessonStep(title: "Up and down, by heart", text: "Right hand, from middle C up to G and back, one note on each click.",
                       task: .play(fiveRight, show: .nothing, pace: .inTime(0.75))),
        ],
        proves: .fiveFingerRight,
        knownFrom: ["five-finger-right"])

    private static let beat = Lesson(
        id: "beat", title: "A steady beat", goal: "Play one-beat and two-beat notes in time", strand: .rhythm,
        steps: [
            LessonStep(title: "The beat walks", text: "The beat is like steps when you walk: always the same. A click counts four beats first. Then play C on every click.",
                       task: .play(right("beat-1", [(60, 1), (60, 1), (60, 1), (60, 1), (60, 1), (60, 1), (60, 1), (60, 1)]), show: .keys, pace: .inTime(1))),
            LessonStep(title: "Hold it for two", text: "A long bar lasts two clicks. Press on the first one, hold through the second, and count \"one, two\".",
                       task: .play(right("beat-2", [(60, 2), (60, 2), (60, 2), (60, 2)]), show: .keys, pace: .inTime(1)), playsFirst: true),
            LessonStep(title: "Short and long", text: "Two short, one long. The length of each bar shows how long to hold it.",
                       task: .play(right("beat-3", [(60, 1), (62, 1), (64, 2), (64, 1), (62, 1), (60, 2)]), show: .keys, pace: .inTime(1)), playsFirst: true),
        ],
        proof: [
            LessonStep(title: "Short and long, in time", text: "Right thumb on middle C. Four clicks, then play.",
                       task: .play(right("beat-proof", [(60, 2), (62, 1), (64, 1), (65, 1), (64, 1), (62, 2)]), show: .names, pace: .inTime(1))),
        ],
        knownFrom: ["quarters"])

    private static let leftFive = Lesson(
        id: "left-five", title: "Five notes, left hand", goal: "Play the same five notes with the left hand", strand: .technique,
        steps: [
            LessonStep(title: "The hand is turned around", text: "In the left hand the little finger, 5, is on the left. Put it on the C below middle C, one finger on each white key.",
                       task: .read(lit: [48: 5, 50: 4, 52: 3, 53: 2, 55: 1])),
            LessonStep(title: "The strong side", text: "Start with the thumb: 1, 2, 3, going down.",
                       task: .play(left("left-five-1", [(55, 1), (53, 1), (52, 2)]), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "The weak side", text: "Fingers 5, 4 and 3, going up. Slowly, each key down to the bottom.",
                       task: .play(left("left-five-2", [(48, 1), (50, 1), (52, 2)]), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "Up and down", text: "All five, up and back. Say the names as you play them.",
                       task: .play(fiveLeft, show: .names, pace: .waits)),
            LessonStep(title: "With the click", text: "Four clicks first, then one note on each click.",
                       task: .play(fiveLeft, show: .keys, pace: .inTime(0.75))),
        ],
        proof: [
            LessonStep(title: "Up and down, by heart", text: "Left hand, from the C below middle C up to G and back, one note on each click.",
                       task: .play(fiveLeft, show: .nothing, pace: .inTime(0.75))),
        ],
        proves: .fiveFingerLeft,
        knownFrom: ["five-finger-left"])

    private static let copy = Lesson(
        id: "copy", title: "Listen and copy", goal: "Play back a few notes you hear", strand: .ear,
        steps: [
            LessonStep(title: "The same, a step, a skip", text: "A tune can stay on a note, step to the next key, or skip one. Listen and play this one: it stays, then it steps.",
                       task: .play(right("copy-1", [(60, 1), (60, 1), (62, 2)]), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "Now only your ear", text: "Right thumb on middle C. It starts on C and steps up. Listen, then play it back.",
                       task: .play(right("copy-2", [(60, 1), (62, 1), (64, 2)]), show: .nothing, pace: .waits), playsFirst: true),
            LessonStep(title: "Does it step or skip?", text: "It starts on C again. Listen closely to the first two notes.",
                       task: .play(right("copy-3", [(60, 1), (64, 1), (62, 2)]), show: .nothing, pace: .waits), playsFirst: true),
            LessonStep(title: "Going down", text: "This one starts on G, with your little finger.",
                       task: .play(right("copy-4", [(67, 1), (65, 1), (64, 1), (64, 1)]), show: .nothing, pace: .waits), playsFirst: true),
        ],
        proof: [
            LessonStep(title: "Play it back", text: "It starts on E. Listen, then play.",
                       task: .play(right("copy-proof-1", [(64, 1), (65, 1), (67, 2)]), show: .nothing, pace: .waits), playsFirst: true),
            LessonStep(title: "One more", text: "It starts on C.",
                       task: .play(right("copy-proof-2", [(60, 1), (64, 1), (62, 1), (60, 1)]), show: .nothing, pace: .waits), playsFirst: true),
        ],
        knownFrom: ["intervals"])

    private static let firstTune = Lesson(
        id: "first-tune", title: "Your first tune", goal: "Play the first line of Au clair de la lune in time", strand: .technique,
        steps: [
            LessonStep(title: "The first half", text: "This is the start of Au clair de la lune, a French folk song. You know every note of it. Listen, then play the first half.",
                       task: .play(right("first-tune-1", Array(auClair.prefix(6))), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "The second half", text: "Here is a skip, from C to E. The last note lasts four beats.",
                       task: .play(right("first-tune-2", Array(auClair.dropFirst(6))), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "The whole line", text: "Put both halves together from the names. Do not look at your hand if you can.",
                       task: .play(right("first-tune-3", auClair), show: .names, pace: .waits)),
            LessonStep(title: "In time", text: "Four clicks, then the whole line. If a note goes wrong, go on: the beat does not stop.",
                       task: .play(right("first-tune-4", auClair), show: .keys, pace: .inTime(1)), playsFirst: true),
        ],
        proof: [
            LessonStep(title: "Your first tune, in time", text: "Right thumb on middle C. Four clicks, then play the line.",
                       task: .play(right("first-tune-proof", auClair), show: .names, pace: .inTime(1))),
        ],
        knownFrom: ["five-finger-right", "quarters"])

    private static let leftTune = Lesson(
        id: "left-tune", title: "A tune for the left hand", goal: "Play the start of Summ, summ, summ with the left hand", strand: .technique,
        steps: [
            LessonStep(title: "A new place", text: "The left hand moves up: the little finger goes on the G below middle C, the thumb on D. Your hand keeps the same shape.",
                       task: .read(lit: [55: 5, 57: 4, 59: 3, 60: 2, 62: 1])),
            LessonStep(title: "Three notes down", text: "This is the start of Summ, summ, summ, a German children's song about a bee. Listen, then play.",
                       task: .play(left("left-tune-1", Array(summ.prefix(3))), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "Two notes on one click", text: "The short bars are quick: two of them fit on one click. First play them at your own pace.",
                       task: .play(left("left-tune-2", Array(summ.dropFirst(4))), show: .keys, pace: .waits), playsFirst: true),
            LessonStep(title: "All of it", text: "Both parts together from the names. There is one beat of silence in the middle.",
                       task: .play(left("left-tune-3", summ), show: .names, pace: .waits)),
            LessonStep(title: "In time", text: "Four clicks, then play. Let the silence last its whole beat.",
                       task: .play(left("left-tune-4", summ), show: .keys, pace: .inTime(1)), playsFirst: true),
        ],
        proof: [
            LessonStep(title: "The left hand tune, in time", text: "Left little finger on the G below middle C. Four clicks, then play.",
                       task: .play(left("left-tune-proof", summ), show: .names, pace: .inTime(1))),
        ],
        knownFrom: ["five-finger-left", "quarters"])

    // MARK: Phrases

    /// A key and its length in beats. A key of 0 is a rest.
    typealias Phrase = [(key: Int, beats: Double)]

    /// The first four bars of Au clair de la lune, as in the songbook.
    static let auClair: Phrase = [(60, 1), (60, 1), (60, 1), (62, 1), (64, 2), (62, 2), (60, 1), (64, 1), (62, 1), (62, 1), (60, 4)]
    /// The first four bars of Summ, summ, summ, as in the songbook.
    static let summ: Phrase = [(62, 1), (60, 1), (59, 1), (0, 1), (57, 0.5), (59, 0.5), (60, 0.5), (57, 0.5), (55, 1)]

    private static let fiveRight = TechniqueExercise.fiveFingerRight.score
    private static let fiveLeft = TechniqueExercise.fiveFingerLeft.score

    static func right(_ id: String, _ notes: Phrase, time: [Int] = [4, 4]) -> Score {
        score(id, events(notes, hand: .right, fingers: rightFingers), time: time)
    }

    /// From the C below middle C, or with a note above G from the G below middle C.
    static func left(_ id: String, _ notes: Phrase) -> Score {
        let isHigh = notes.contains { $0.key > 55 }
        return score(id, events(notes, hand: .left, fingers: isHigh ? [55: 5, 57: 4, 59: 3, 60: 2, 62: 1] : leftFingers))
    }

    /// One hand after the other, each on its five keys from C.
    static func both(_ id: String, _ parts: [(hand: ScoreEvent.Hand, notes: Phrase)]) -> Score {
        var start = 0.0
        var all: [ScoreEvent] = []
        for part in parts {
            all += events(part.notes, hand: part.hand, fingers: part.hand == .right ? rightFingers : leftFingers, from: start)
            start += part.notes.reduce(0) { $0 + $1.beats }
        }
        return score(id, all)
    }

    private static let rightFingers = [60: 1, 62: 2, 64: 3, 65: 4, 67: 5]
    private static let leftFingers = [48: 5, 50: 4, 52: 3, 53: 2, 55: 1]

    private static func events(_ notes: Phrase, hand: ScoreEvent.Hand, fingers: [Int: Int], from first: Double = 0) -> [ScoreEvent] {
        var start = first
        var events: [ScoreEvent] = []
        for note in notes {
            if note.key > 0 { events.append(ScoreEvent(start: start, beats: note.beats, midi: [note.key], hand: hand, finger: fingers[note.key])) }
            start += note.beats
        }
        return events
    }

    /// One beat a second, so there is time to think.
    private static func score(_ id: String, _ events: [ScoreEvent], time: [Int] = [4, 4]) -> Score {
        Score(id: "lesson-\(id)", title: "Lesson", composer: "", arranger: nil, source: "MeasureUp lesson", key: "C",
              timeSignature: time, tempo: 60, events: events)
    }

    private static func lit(_ keys: [Int]) -> [Int: Int?] { Dictionary(uniqueKeysWithValues: keys.map { ($0, Int?.none) }) }
}
